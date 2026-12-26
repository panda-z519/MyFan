import AppKit
import Combine
import SwiftUI

/// The system modules at Together spacing: every enabled module renders to
/// the right of the fan inside the fan's own status item (fan first), so the whole group
/// is one menu bar item that ⌘-drag moves together. Clicks stay per module —
/// each click on a module segment opens that module's detail popover,
/// anchored to the segment, using the frames computed by `MenuBarModulesView`.
@MainActor
final class FusedModulesStrip: NSObject, FanItemLeadingContent {
    private let model: AppModel
    private let display: MenuBarModulesDisplay
    private let networkInfoMonitor: NetworkInfoMonitor
    private weak var host: StatusItemController?
    /// Injected by the coordinator so the detail-view construction lives in
    /// exactly one place, shared with the split per-module items.
    private let makeDetail: (SystemModuleKind) -> AnyView

    private let modulesView: MenuBarModulesView
    private var popovers: [SystemModuleKind: NSPopover] = [:]
    private var widthConstraint: NSLayoutConstraint?
    private(set) var modules: [SystemModuleKind]

    /// 模块条宽度：直接由 `MenuBarModulesView` 计算，只在布局（样式、模块、间距）变化时更新。
    private(set) var contentWidth: CGFloat = 0
    private var cancellables = Set<AnyCancellable>()
    private var styleCancellable: AnyCancellable?

    var view: NSView { modulesView }

    var accessibilityTitle: String {
        modules.map(\.localizedName).joined(separator: ", ")
    }

    init(
        model: AppModel,
        display: MenuBarModulesDisplay,
        networkInfoMonitor: NetworkInfoMonitor,
        modules: [SystemModuleKind],
        host: StatusItemController,
        makeDetail: @escaping (SystemModuleKind) -> AnyView
    ) {
        self.model = model
        self.display = display
        self.networkInfoMonitor = networkInfoMonitor
        self.modules = modules
        self.host = host
        self.makeDetail = makeDetail
        modulesView = MenuBarModulesView(modules: modules, fused: true)

        super.init()

        modulesView.translatesAutoresizingMaskIntoConstraints = false
        let width = modulesView.widthAnchor.constraint(equalToConstant: 1)
        NSLayoutConstraint.activate([
            width,
            modulesView.heightAnchor.constraint(equalToConstant: MenuBarModulesLayout.barHeight),
        ])
        widthConstraint = width

        modulesView.onWidthChange = { [weak self] newWidth in
            self?.applyWidth(newWidth)
        }
        modulesView.apply(values: display.values, settings: model.settings)
        applyWidth(modulesView.totalWidth)
        syncPopovers()

        // 数值变化同步落盘到纯 AppKit 视图，确保与风扇同拍进入同一帧提交。
        display.$values
            .dropFirst()
            .sink { [weak self] values in
                guard let self else { return }
                self.modulesView.apply(values: values, settings: self.model.settings)
            }
            .store(in: &cancellables)

        bindStyleChanges()

        // 语言切换时重绘菜单栏标题和已打开的详情弹窗。
        LocalizationManager.shared.$bundle
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.rebuildViews()
                }
            }
            .store(in: &cancellables)
    }

    func setModules(_ modules: [SystemModuleKind]) {
        guard modules != self.modules else { return }
        self.modules = modules
        syncPopovers()
        bindStyleChanges()
        modulesView.setModules(modules, values: display.values, settings: model.settings)
        applyWidth(modulesView.totalWidth)
    }

    func fanDidTick() {
        display.fanDidTick()
    }

    func rebuildViews() {
        modulesView.apply(values: display.values, settings: model.settings)
        applyWidth(modulesView.totalWidth)
        for (module, popover) in popovers where popover.contentViewController != nil {
            (popover.contentViewController as? NSHostingController<AnyView>)?.rootView = detailRoot(module)
        }
        host?.leadingContentDidResize()
    }

    // MARK: - 布局与订阅

    private func bindStyleChanges() {
        styleCancellable = MenuBarModulesView.styleChangesPublisher(for: modules, settings: model.settings)
            .sink { [weak self] _ in
                // @Published 在 willSet 发出，跳一拍 runloop 读已提交的设置值。
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.modulesView.apply(values: self.display.values, settings: self.model.settings)
                }
            }
    }

    private func applyWidth(_ width: CGFloat) {
        let rounded = ceil(width)
        guard abs(rounded - contentWidth) > 0.5 || contentWidth == 0 else { return }
        contentWidth = rounded
        widthConstraint?.constant = max(1, rounded)
        host?.leadingContentDidResize()
    }

    // MARK: - Popovers

    private func detailRoot(_ module: SystemModuleKind) -> AnyView {
        AnyView(makeDetail(module))
    }

    private func syncPopovers() {
        for module in SystemModuleKind.allCases {
            if modules.contains(module) {
                if popovers[module] == nil {
                    popovers[module] = makePopover()
                }
            } else if let popover = popovers[module] {
                popover.performClose(nil)
                popovers[module] = nil
            }
        }
    }

    private func makePopover() -> NSPopover {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.appearance = Theme.HUD.appearance
        // Detail content is built on show and dropped on close: a hosting
        // controller that merely exists keeps its whole SwiftUI graph live,
        // re-rendering and animating on every stats tick while closed.
        popover.delegate = self
        return popover
    }

    func closePopovers() {
        for popover in popovers.values where popover.isShown {
            popover.performClose(nil)
        }
    }

    func handleClick(in button: NSStatusBarButton) -> Bool {
        guard let x = clickX(in: button) else { return false }
        // 风扇在模块条左侧：落在风扇上（含间距左半边）的点击交还给风扇。
        let target = MenuBarModuleLayoutRules.clickTarget(
            atX: x,
            fanGap: ModuleSpacingLevel.fusedModuleGap,
            segmentFrames: modulesView.segmentFrames,
            fallback: modules.first
        )
        guard target != .fan else { return false }

        var clicked: SystemModuleKind?
        if case .module(let module) = target {
            clicked = module
        }
        if let shown = popovers.first(where: { $0.value.isShown }) {
            shown.value.performClose(nil)
            guard shown.key != clicked else { return true }
        }
        guard let clicked, let popover = popovers[clicked] else { return true }

        UpdateManager.shared.popoverDidOpen()
        if clicked == .network {
            networkInfoMonitor.refresh()
        }
        let controller = NSHostingController(rootView: detailRoot(clicked))
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        popover.show(relativeTo: anchorRect(for: clicked, in: button), of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        return true
    }

    /// From the pointer, not the event: since macOS 27 the menu bar agent
    /// forwards every status item click located at the button's center.
    private func clickX(in button: NSStatusBarButton) -> CGFloat? {
        guard let window = button.window else { return nil }
        let mouse = NSEvent.mouseLocation
        let pointInWindow: NSPoint
        if NSMouseInRect(mouse, window.frame, false) {
            pointInWindow = window.convertPoint(fromScreen: mouse)
        } else if let event = NSApp.currentEvent {
            pointInWindow = event.locationInWindow
        } else {
            return nil
        }
        return modulesView.convert(pointInWindow, from: nil).x
    }

    private func anchorRect(for module: SystemModuleKind, in button: NSStatusBarButton) -> NSRect {
        guard let frame = modulesView.segmentFrames[module] else { return button.bounds }
        let rectInButton = modulesView.convert(frame, to: button)
        return NSRect(
            x: rectInButton.minX,
            y: button.bounds.minY,
            width: rectInButton.width,
            height: button.bounds.height
        )
    }
}

extension FusedModulesStrip: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        // Drop the SwiftUI graph so a closed popover costs nothing.
        guard let closed = notification.object as? NSPopover else { return }
        closed.contentViewController = nil
    }
}
