import AppKit
import Combine
import SwiftUI

/// One system-module menu bar item (CPU, RAM, network, or battery): a pure AppKit
/// `MenuBarModulesView` embedded in the status button plus a detail popover. Each
/// module stays an independent item with its own click target and drag position.
@MainActor
final class MetricStatusItemController: NSObject {
    struct Configuration {
        let module: SystemModuleKind
        let autosaveName: String
        let display: MenuBarModulesDisplay
        let settings: AppSettingsStore
        /// Closure so the title re-resolves on language change.
        let makeAccessibilityTitle: () -> String
        let makeDetail: () -> AnyView
        var onPopoverOpen: (() -> Void)?
    }

    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let configuration: Configuration
    private let modulesView: MenuBarModulesView
    private var labelWidthConstraint: NSLayoutConstraint?
    private var cancellables = Set<AnyCancellable>()

    init(configuration: Configuration) {
        self.configuration = configuration
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = configuration.autosaveName
        modulesView = MenuBarModulesView(modules: [configuration.module], fused: false)

        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.appearance = Theme.HUD.appearance
        // Detail content is built on show and dropped on close: a hosting
        // controller that merely exists keeps its whole SwiftUI graph live,
        // re-rendering and animating on every stats tick while closed.
        popover.delegate = self

        modulesView.onWidthChange = { [weak self] width in
            self?.applyLength(labelWidth: width)
        }
        modulesView.apply(values: configuration.display.values, settings: configuration.settings)

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover)
            button.setAccessibilityTitle(configuration.makeAccessibilityTitle())

            let initialWidth = max(1, ceil(modulesView.totalWidth))
            modulesView.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(modulesView)
            let width = modulesView.widthAnchor.constraint(equalToConstant: initialWidth)
            NSLayoutConstraint.activate([
                modulesView.centerXAnchor.constraint(equalTo: button.centerXAnchor),
                modulesView.centerYAnchor.constraint(equalTo: button.centerYAnchor),
                width,
                modulesView.heightAnchor.constraint(equalToConstant: MenuBarModulesLayout.barHeight),
            ])
            labelWidthConstraint = width
            applyLength(labelWidth: initialWidth)
        }

        configuration.display.$values
            .dropFirst()
            .sink { [weak self] values in
                guard let self else { return }
                self.modulesView.apply(values: values, settings: self.configuration.settings)
            }
            .store(in: &cancellables)

        MenuBarModulesView.styleChangesPublisher(for: [configuration.module], settings: configuration.settings)
            .sink { [weak self] _ in
                // @Published 在 willSet 发出，跳一拍 runloop 读取已提交的设置值。
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.modulesView.apply(
                        values: self.configuration.display.values,
                        settings: self.configuration.settings
                    )
                }
            }
            .store(in: &cancellables)

        // Rebuild both views when the app language changes.
        LocalizationManager.shared.$bundle
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.rebuildViews()
                }
            }
            .store(in: &cancellables)
    }

    deinit {
        // NSStatusBar keeps items alive until they are explicitly removed.
        MainActor.assumeIsolated {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
    }

    func rebuildViews() {
        statusItem.button?.setAccessibilityTitle(configuration.makeAccessibilityTitle())
        modulesView.apply(values: configuration.display.values, settings: configuration.settings)
        applyLength(labelWidth: modulesView.totalWidth)
        (popover.contentViewController as? NSHostingController<AnyView>)?.rootView = detailRoot()
    }

    private func detailRoot() -> AnyView {
        AnyView(configuration.makeDetail())
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            button.bounce()
            UpdateManager.shared.popoverDidOpen()
            configuration.onPopoverOpen?()
            let detailController = NSHostingController(rootView: detailRoot())
            detailController.sizingOptions = [.preferredContentSize]
            popover.contentViewController = detailController
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func applyLength(labelWidth: CGFloat) {
        guard labelWidth > 0 else { return }
        let width = ceil(labelWidth)
        if let labelWidthConstraint, abs(labelWidthConstraint.constant - width) > 0.5 {
            labelWidthConstraint.constant = width
        }
        if abs(statusItem.length - width) > 0.5 {
            statusItem.length = width
        }
    }
}

extension MetricStatusItemController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        // Drop the SwiftUI graph so a closed popover costs nothing.
        popover.contentViewController = nil
    }
}
