import AppKit
import Combine
import SwiftUI

/// The system modules at Together spacing: every enabled module renders to
/// the right of the fan inside the fan's own status item (fan first), so the whole group
/// is one menu bar item that ⌘-drag moves together. Clicks stay per module —
/// each click on a module segment opens that module's detail popover,
/// anchored to the segment, using the frames the label reports back from
/// SwiftUI layout.
@MainActor
final class FusedModulesStrip: NSObject, FanItemLeadingContent {
    private let model: AppModel
    private let display: MenuBarModulesDisplay
    private let networkInfoMonitor: NetworkInfoMonitor
    private weak var host: StatusItemController?
    /// Injected by the coordinator so the detail-view construction lives in
    /// exactly one place, shared with the split per-module items.
    private let makeDetail: (SystemModuleKind) -> AnyView

    private let hostingView: NSHostingView<AnyView>
    private var popovers: [SystemModuleKind: NSPopover] = [:]
    private var segmentFrames: [SystemModuleKind: CGRect] = [:]
    private var widthConstraint: NSLayoutConstraint?
    private(set) var modules: [SystemModuleKind]

    /// 模块条宽度：由各段上报的位置算出，只在布局（样式、模块、间距）变化时
    /// 更新；风扇每次刷新都直接读它，不再让 SwiftUI 重新测量整条。
    private(set) var contentWidth: CGFloat = 0
    private static let contentHeight: CGFloat = 22
    /// FusedModulesStatusLabel 两侧的内边距。
    private static let horizontalPadding: CGFloat = 2
    private var cancellables = Set<AnyCancellable>()

    var view: NSView { hostingView }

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
        hostingView = NSHostingView(rootView: AnyView(EmptyView()))

        super.init()

        // 不让 NSHostingView 自己维护尺寸约束：状态项每次重绘快照时都会触发
        // minSize → 整条文字重新测量。尺寸改由下面的固定约束给出。
        hostingView.sizingOptions = []
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        let width = hostingView.widthAnchor.constraint(equalToConstant: 1)
        NSLayoutConstraint.activate([
            width,
            hostingView.heightAnchor.constraint(equalToConstant: Self.contentHeight),
        ])
        widthConstraint = width
        hostingView.rootView = makeLabel()
        syncPopovers()

        // Rebuild every view when the app language changes.
        LocalizationManager.shared.$bundle
            .dropFirst()
            .sink { [weak self] _ in
                self?.rebuildViews()
            }
            .store(in: &cancellables)
    }

    func setModules(_ modules: [SystemModuleKind]) {
        guard modules != self.modules else { return }
        self.modules = modules
        syncPopovers()
        rebuildViews()
    }

    func fanDidTick() {
        display.fanDidTick()
    }

    func rebuildViews() {
        hostingView.rootView = makeLabel()
        for (module, popover) in popovers where popover.contentViewController != nil {
            (popover.contentViewController as? NSHostingController<AnyView>)?.rootView = detailRoot(module)
        }
        host?.leadingContentDidResize()
    }

    // MARK: - Views

    private func detailRoot(_ module: SystemModuleKind) -> AnyView {
        AnyView(makeDetail(module))
    }

    private func makeLabel() -> AnyView {
        AnyView(
            FusedModulesStatusLabel(
                display: display,
                settings: model.settings,
                modules: modules
            )
            // 只在各段位置变化（布局变化）时触发；数值刷新不会改变位置。
            .onPreferenceChange(ModuleSegmentFramesKey.self) { [weak self] frames in
                Task { @MainActor in
                    self?.applySegmentFrames(frames)
                }
            }
        )
    }

    private func applySegmentFrames(_ frames: [SystemModuleKind: CGRect]) {
        segmentFrames = frames
        let width = ceil((frames.values.map(\.maxX).max() ?? 0) + Self.horizontalPadding)
        guard abs(width - contentWidth) > 0.5 else { return }
        contentWidth = width
        widthConstraint?.constant = max(1, width)
        host?.leadingContentDidResize()
    }

    // MARK: - Popovers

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
            segmentFrames: segmentFrames,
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
        return hostingView.convert(pointInWindow, from: nil).x
    }

    private func anchorRect(for module: SystemModuleKind, in button: NSStatusBarButton) -> NSRect {
        guard let frame = segmentFrames[module] else { return button.bounds }
        let rectInButton = hostingView.convert(frame, to: button)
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
