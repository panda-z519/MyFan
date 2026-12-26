import AppKit
import Combine
import MyFanCore
import SwiftUI

/// Content that shares the fan's status item, drawn to the right of the fan.
@MainActor
protocol FanItemLeadingContent: AnyObject {
    var view: NSView { get }
    var accessibilityTitle: String { get }
    /// 缓存的内容宽度，只在布局变化时更新；风扇每次刷新时读取，不触发测量。
    var contentWidth: CGFloat { get }
    /// 风扇读数刚刷新：让模块把挂起的数值一起提交，同一状态项一秒只重绘一次。
    func fanDidTick()
    /// Opens or closes the popover of the clicked segment; false when the
    /// click landed on the fan instead.
    func handleClick(in button: NSStatusBarButton) -> Bool
    func closePopovers()
}

@MainActor
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let model: AppModel
    private var cancellables = Set<AnyCancellable>()
    private var animationTimer: Timer?
    private var leadingContent: FanItemLeadingContent?
    private let fanSegment = FanSegmentView()
    private var standaloneHighlight: NSCell.StyleMask = []
    /// 上次设给按钮的标题。AppKit 读回的 attributedTitle 会补上自己的属性，
    /// 和新标题比较可能永远不相等，所以和自己记下的值比较。
    private var lastButtonTitle: NSAttributedString?
    private var lastRenderKey: FanRenderKey?
    private var cachedStatusColor: NSColor?
    private var cachedTitle: NSAttributedString?
    private var appearanceObservation: NSKeyValueObservation?

    private struct FanRenderKey: Equatable {
        let temperatureText: String
        let fanColorStyle: FanColorStyle
        let band: TemperatureBand
        let colorHex: String
        let isDarkBar: Bool
    }

    private static let statusTitleFont = NSFont.monospacedDigitSystemFont(
        ofSize: NSFont.systemFontSize,
        weight: .medium
    )

    var autosaveName: String { statusItem.autosaveName }

    private var rotation: CGFloat = 0
    /// Current animated speed in degrees per second; eases toward
    /// `targetRotationSpeed` every frame so speed changes look fluid.
    private var rotationSpeed: Double = 0
    private var targetRotationSpeed: Double = 0
    private var lastFrameTime: CFTimeInterval?
    private var displayAsleep = false
    private let animationRules = FanAnimationRules()

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        popover = NSPopover()

        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.appearance = Theme.HUD.appearance
        // Content is built on show and dropped on close: a hosting controller
        // that merely exists keeps its whole SwiftUI graph live (sizing keeps
        // the view loaded), re-rendering and animating on every monitor tick
        // even while the popover is closed.
        popover.delegate = self

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleClick)
            button.imagePosition = .imageLeading
            button.imageScaling = .scaleProportionallyDown
            // 监听菜单栏浅/深外观切换，与右侧模块同步即时反色，不等下一次轮询。
            appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                let refresh: @MainActor () -> Void = {
                    guard let self else { return }
                    self.updateStatusItem(snapshot: self.model.monitor.snapshot)
                }
                if Thread.isMainThread {
                    MainActor.assumeIsolated(refresh)
                } else {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated(refresh)
                    }
                }
            }
        }

        model.monitor.$snapshot
            .sink { [weak self] snapshot in
                self?.updateStatusItem(snapshot: snapshot)
            }
            .store(in: &cancellables)

        // 风扇每次轮询结束都通知合并状态栏，即使温度抖动小于 0.5°C 未发布快照，
        // 也能把挂起的模块读数与风扇同拍提交，并在壁纸切换时及时刷新配色。
        model.monitor.onPollTick = { [weak self] in
            self?.handleFanPollTick()
        }

        model.systemStats.$snapshot
            .map(\.cpuPercent)
            .removeDuplicates()
            .sink { [weak self] cpuPercent in
                guard let self else { return }
                self.updateAnimation(snapshot: self.model.monitor.snapshot, cpuPercent: cpuPercent)
            }
            .store(in: &cancellables)

        Publishers.MergeMany(
            model.settings.$temperatureUnit.map { _ in () }.eraseToAnyPublisher(),
            model.settings.$normalUpperCelsius.map { _ in () }.eraseToAnyPublisher(),
            model.settings.$hotLowerCelsius.map { _ in () }.eraseToAnyPublisher(),
            model.settings.$normalColorHex.map { _ in () }.eraseToAnyPublisher(),
            model.settings.$mediumColorHex.map { _ in () }.eraseToAnyPublisher(),
            model.settings.$hotColorHex.map { _ in () }.eraseToAnyPublisher(),
            model.settings.$fanColorStyle.map { _ in () }.eraseToAnyPublisher(),
            model.settings.$animateFanIcon.map { _ in () }.eraseToAnyPublisher()
        )
        .sink { [weak self] _ in
            // @Published emits on willSet; hop one runloop turn so the redraw
            // reads the committed settings values instead of the outgoing ones.
            DispatchQueue.main.async {
                guard let self else { return }
                self.updateStatusItem(snapshot: self.model.monitor.snapshot)
            }
        }
        .store(in: &cancellables)

        // $performanceMode publishes before the property is set, so the
        // received value is what decides whether the fan spins up or coasts
        // down right away.
        model.settings.$performanceMode
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] mode in
                guard let self else { return }
                self.updateAnimation(snapshot: self.model.monitor.snapshot, mode: mode)
            }
            .store(in: &cancellables)

        // Each frame that lands a new image makes AppKit re-snapshot the
        // status item even while the display sleeps; park the spin until
        // the screens come back.
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.publisher(for: NSWorkspace.screensDidSleepNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.displayAsleep = true
                self.stopAnimationTimer()
            }
            .store(in: &cancellables)
        workspaceCenter.publisher(for: NSWorkspace.screensDidWakeNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.displayAsleep = false
                self.updateAnimation(snapshot: self.model.monitor.snapshot)
            }
            .store(in: &cancellables)

        // Reduce Motion toggles do not re-run updateAnimation on their own.
        workspaceCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateAnimation(snapshot: self.model.monitor.snapshot)
            }
            .store(in: &cancellables)

        // Rebuild the popover root when the app language changes so every
        // string in the menu-bar panel re-resolves immediately (closed
        // popovers have no content and resolve strings on next open).
        LocalizationManager.shared.$bundle
            .dropFirst()
            .sink { [weak self] _ in
                guard let self else { return }
                (self.popover.contentViewController as? NSHostingController<MenuBarPopoverView>)?
                    .rootView = MenuBarPopoverView(model: self.model)
            }
            .store(in: &cancellables)

        updateStatusItem(snapshot: model.monitor.snapshot)
    }

    // MARK: - Together block

    /// Draws the modules to the right of the fan inside this one status item,
    /// so ⌘-drag moves the whole block. The button then keeps no image or
    /// title of its own; the fan is drawn by `fanSegment`.
    func attachLeadingContent(_ content: FanItemLeadingContent) {
        guard let button = statusItem.button, leadingContent !== content else { return }
        detachLeadingContent()
        leadingContent = content
        button.image = nil
        button.attributedTitle = NSAttributedString()
        lastButtonTitle = nil
        lastRenderKey = nil
        // No whole-block flash: each segment must keep reading as its own
        // control while they share the item.
        if let cell = button.cell as? NSButtonCell {
            standaloneHighlight = cell.highlightsBy
            cell.highlightsBy = []
        }

        let contentView = content.view
        contentView.translatesAutoresizingMaskIntoConstraints = false
        fanSegment.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(contentView)
        button.addSubview(fanSegment)
        // 风扇在最前（最左），模块条跟在风扇右侧。
        NSLayoutConstraint.activate([
            fanSegment.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: Self.blockLeadingInset),
            fanSegment.topAnchor.constraint(equalTo: button.topAnchor),
            fanSegment.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            contentView.leadingAnchor.constraint(
                equalTo: fanSegment.trailingAnchor,
                constant: ModuleSpacingLevel.fusedModuleGap
            ),
            contentView.centerYAnchor.constraint(equalTo: button.centerYAnchor),
        ])
        updateStatusItem(snapshot: model.monitor.snapshot)
    }

    func detachLeadingContent() {
        guard let content = leadingContent else { return }
        content.closePopovers()
        content.view.removeFromSuperview()
        fanSegment.removeFromSuperview()
        leadingContent = nil
        (statusItem.button?.cell as? NSButtonCell)?.highlightsBy = standaloneHighlight
        statusItem.length = NSStatusItem.variableLength
        statusItem.button?.setAccessibilityTitle(nil)
        lastRenderKey = nil
        updateStatusItem(snapshot: model.monitor.snapshot)
    }

    func leadingContentDidResize() {
        updateBlockLength()
        syncLeadingAccessibilityTitle(temperature: lastRenderKey?.temperatureText)
    }

    private func syncLeadingAccessibilityTitle(temperature: String?) {
        guard let leadingContent else { return }
        let tempText =
            temperature
            ?? AppFormatters.temperature(
                model.monitor.snapshot.temperatureCelsius,
                unit: model.settings.temperatureUnit
            )
        let accessibilityTitle = "\(leadingContent.accessibilityTitle), \(tempText)"
        if statusItem.button?.accessibilityTitle() != accessibilityTitle {
            statusItem.button?.setAccessibilityTitle(accessibilityTitle)
        }
    }

    private func updateBlockLength() {
        guard let leadingContent else { return }
        let width = ceil(
            Self.blockLeadingInset
                + fanSegment.intrinsicContentSize.width
                + ModuleSpacingLevel.fusedModuleGap
                + leadingContent.contentWidth
        )
        if abs(statusItem.length - width) > 0.5 {
            statusItem.length = width
        }
    }

    /// 风扇图标离状态项左缘的留白（模块条自带 2pt 右侧内边距收尾）。
    private static let blockLeadingInset: CGFloat = 4

    // MARK: - Popover

    @objc private func handleClick() {
        guard let button = statusItem.button else { return }
        if let leadingContent {
            if leadingContent.handleClick(in: button) {
                if popover.isShown { popover.performClose(nil) }
                return
            }
            leadingContent.closePopovers()
        }
        togglePopover(from: button)
    }

    private func togglePopover(from button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            button.bounce()
            model.refreshHelperState()
            UpdateManager.shared.popoverDidOpen()
            let controller = NSHostingController(rootView: MenuBarPopoverView(model: model))
            controller.sizingOptions = [.preferredContentSize]
            popover.contentViewController = controller
            popover.show(relativeTo: popoverAnchor(in: button), of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            releasePopoverKeyboardFocus()
        }
    }

    private func popoverAnchor(in button: NSStatusBarButton) -> NSRect {
        guard leadingContent != nil else { return button.bounds }
        return NSRect(
            x: fanSegment.frame.minX,
            y: button.bounds.minY,
            width: fanSegment.frame.width,
            height: button.bounds.height
        )
    }

    private func releasePopoverKeyboardFocus() {
        popover.contentViewController?.view.window?.makeFirstResponder(nil)
    }

    private var currentIsDarkBar: Bool {
        statusItem.button.map { AppearancePalette.isDark($0.effectiveAppearance) } ?? true
    }

    private func handleFanPollTick() {
        if let lastRenderKey, lastRenderKey.isDarkBar != currentIsDarkBar {
            updateStatusItem(snapshot: model.monitor.snapshot)
        }
        leadingContent?.fanDidTick()
    }

    private func renderKey(for temperature: Double?, temperatureText: String, isDarkBar: Bool) -> FanRenderKey {
        let style = model.settings.fanColorStyle
        let band = model.settings.visualRules.band(for: temperature)
        let hex: String
        switch style {
        case .mono, .gray:
            hex = ""
        case .temperature:
            switch band {
            case .normal: hex = model.settings.normalColorHex
            case .medium: hex = model.settings.mediumColorHex
            case .hot: hex = model.settings.hotColorHex
            }
        }
        return FanRenderKey(
            temperatureText: temperatureText,
            fanColorStyle: style,
            band: band,
            colorHex: hex,
            isDarkBar: isDarkBar
        )
    }

    private func updateStatusItem(snapshot: FanSnapshot) {
        let temperature = AppFormatters.temperature(snapshot.temperatureCelsius, unit: model.settings.temperatureUnit)
        let isDarkBar = currentIsDarkBar
        let key = renderKey(for: snapshot.temperatureCelsius, temperatureText: temperature, isDarkBar: isDarkBar)
        let keyChanged = key != lastRenderKey

        let color: NSColor
        let title: NSAttributedString
        if keyChanged || cachedStatusColor == nil || cachedTitle == nil {
            color = resolveStatusColor(for: key)
            let attributes: [NSAttributedString.Key: Any] = [
                .foregroundColor: color,
                .font: Self.statusTitleFont,
                .baselineOffset: -0.5,
            ]
            title = NSAttributedString(string: " \(temperature)", attributes: attributes)
            lastRenderKey = key
            cachedStatusColor = color
            cachedTitle = title
        } else {
            color = cachedStatusColor ?? resolveStatusColor(for: key)
            title = cachedTitle ?? NSAttributedString()
        }

        let image = FanIconRenderer.image(color: color, rotation: rotation)
        if let leadingContent {
            if keyChanged {
                fanSegment.title = title
                updateBlockLength()
            }
            fanSegment.image = image
            syncLeadingAccessibilityTitle(temperature: temperature)
            leadingContent.fanDidTick()
        } else if let button = statusItem.button {
            // The monitor ticks every second; skip the title reassignment when
            // nothing visible changed.
            if lastButtonTitle?.isEqual(title) != true {
                button.attributedTitle = title
                lastButtonTitle = title
            }
            if button.image !== image {
                button.contentTintColor = nil
                button.image = image
            }
        }
        updateAnimation(snapshot: snapshot)
    }

    private func updateAnimation(
        snapshot: FanSnapshot,
        mode: PerformanceMode? = nil,
        cpuPercent: Double?? = nil
    ) {
        // Every frame that lands a new image makes AppKit re-snapshot the
        // status item (several ms each), so the continuous spin is a Full
        // luxury; Efficient keeps the icon still and lets color carry state.
        // Accessibility Reduce Motion gates continuous motion like Efficient.
        let spins =
            model.settings.animateFanIcon
            && (mode ?? model.settings.performanceMode) == .full
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        targetRotationSpeed =
            spins
            ? animationRules.rotationDegreesPerSecond(
                fan: snapshot.fan,
                cpuPercent: cpuPercent ?? model.systemStats.snapshot.cpuPercent,
                temperatureCelsius: snapshot.temperatureCelsius
            )
            : 0

        if targetRotationSpeed > 0 || rotationSpeed > 0 {
            startAnimationTimerIfNeeded()
        }
    }

    /// Slow spins need fewer frames to stay smooth, and each frame costs a
    /// status item redraw.
    private static func frameInterval(forSpeed speed: Double) -> TimeInterval {
        switch speed {
        case ..<90: return 1.0 / 15.0
        case ..<180: return 1.0 / 20.0
        default: return 1.0 / 30.0
        }
    }

    private func startAnimationTimerIfNeeded() {
        guard !displayAsleep else { return }
        let interval = Self.frameInterval(forSpeed: max(targetRotationSpeed, rotationSpeed))
        if let animationTimer {
            guard animationTimer.timeInterval != interval else { return }
            animationTimer.invalidate()
            self.animationTimer = nil
        } else {
            lastFrameTime = nil
        }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                self.stepAnimationFrame()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }

    private func stopAnimationTimer() {
        animationTimer?.invalidate()
        animationTimer = nil
        lastFrameTime = nil
    }

    /// Integrates the rotation each frame while easing the speed toward its
    /// target, so the blades accelerate and coast down instead of jumping
    /// between fixed step rates. The timer stops itself once spun down.
    private func stepAnimationFrame() {
        let now = CACurrentMediaTime()
        let elapsed = min(max(now - (lastFrameTime ?? now), 0), 0.1)
        lastFrameTime = now

        let blend = 1 - exp(-elapsed * 1.5)
        rotationSpeed += (targetRotationSpeed - rotationSpeed) * blend

        if targetRotationSpeed <= 0, rotationSpeed < 4 {
            rotationSpeed = 0
            rotation = 0
            stopAnimationTimer()
            redrawFanIcon()
            return
        }

        rotation = (rotation + rotationSpeed * elapsed).truncatingRemainder(dividingBy: 360)
        redrawFanIcon()
    }

    private func redrawFanIcon() {
        guard let button = statusItem.button else { return }
        let isDarkBar = currentIsDarkBar
        guard let color = cachedStatusColor, lastRenderKey?.isDarkBar == isDarkBar else {
            // 外观刚切换或尚未初始化时走完整刷新，保证温度文字颜色与风扇图标同步更新。
            updateStatusItem(snapshot: model.monitor.snapshot)
            return
        }
        let image = FanIconRenderer.image(color: color, rotation: rotation)
        if leadingContent != nil {
            fanSegment.image = image
            return
        }
        // The renderer caches by rounded degree; skip no-op assignments so
        // slow spins do not redraw the button 30 times a second.
        if button.image !== image {
            button.contentTintColor = nil
            button.image = image
        }
    }

    private func resolveStatusColor(for key: FanRenderKey) -> NSColor {
        // Resolved against the bar itself: the wallpaper decides
        // between white and black glyphs, not the system appearance.
        let glyph: NSColor = key.isDarkBar ? .white : .black
        switch key.fanColorStyle {
        case .mono:
            return glyph
        case .gray:
            return glyph.withAlphaComponent(0.55)
        case .temperature:
            break
        }
        let fallback: NSColor
        switch key.band {
        case .normal: fallback = .white
        case .medium: fallback = .systemOrange
        case .hot: fallback = .systemRed
        }
        let bandColor = NSColor(hexString: key.colorHex) ?? fallback
        return AppearancePalette.menuBarVariant(of: bandColor, isDark: key.isDarkBar)
    }
}

extension StatusItemController: NSPopoverDelegate {
    func popoverDidShow(_ notification: Notification) {
        releasePopoverKeyboardFocus()
    }

    func popoverDidClose(_ notification: Notification) {
        // Drop the SwiftUI graph so a closed popover costs nothing.
        popover.contentViewController = nil
    }
}
