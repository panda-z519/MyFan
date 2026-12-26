import AppKit
import Combine
import MyFanCore

/// 纯值布局输入：仅在这些参数变化时才需要重算模块位置与状态项宽度。
struct MenuBarModulesLayoutConfig: Equatable {
    let modules: [SystemModuleKind]
    let fused: Bool
    let compact: Bool
    let horizontalPadding: CGFloat
    let cpuGraphWidth: CGFloat
    let memoryGraphWidth: CGFloat
    let cpuTitle: String
    let memoryTitle: String
}

/// 纯值布局结果：模块段坐标与总宽，供渲染、点击路由和单元测试共用。
struct MenuBarModulesLayout: Equatable {
    static let barHeight: CGFloat = 22
    static let fusedHorizontalPadding: CGFloat = 2

    let totalWidth: CGFloat
    let segmentFrames: [SystemModuleKind: CGRect]

    static let empty = MenuBarModulesLayout(totalWidth: 0, segmentFrames: [:])
}

/// CPU / 内存单段渲染状态。
struct PercentSegmentRenderState: Equatable {
    let title: String
    let percent: Int?
    let history: [Double]
    let color: NSColor
    let compact: Bool
    let graphWidth: CGFloat
    let isDarkBar: Bool
}

/// 网络单段渲染状态。
struct NetworkSegmentRenderState: Equatable {
    let uploadText: String
    let downloadText: String
    let uploadActive: Bool
    let downloadActive: Bool
    let upColor: NSColor
    let downColor: NSColor
    let compact: Bool
    let isDarkBar: Bool
}

/// 电池单段渲染状态。
struct BatterySegmentRenderState: Equatable {
    let percent: Int?
    let isCharging: Bool
    let fillColor: NSColor
    let outlineColor: NSColor
    let compact: Bool
    let isDarkBar: Bool
}

/// 整条模块视图的差量渲染快照：数值更新时按模块比对，只标脏实际变化的那一段。
struct MenuBarModulesRenderSnapshot: Equatable {
    var network: NetworkSegmentRenderState?
    var cpu: PercentSegmentRenderState?
    var memory: PercentSegmentRenderState?
    var battery: BatterySegmentRenderState?

    func dirtyModules(comparedTo previous: MenuBarModulesRenderSnapshot?) -> [SystemModuleKind] {
        guard let previous else {
            return SystemModuleKind.allCases.filter { hasState(for: $0) }
        }
        var dirty: [SystemModuleKind] = []
        if network != previous.network { dirty.append(.network) }
        if cpu != previous.cpu { dirty.append(.cpu) }
        if memory != previous.memory { dirty.append(.memory) }
        if battery != previous.battery { dirty.append(.battery) }
        return dirty
    }

    private func hasState(for module: SystemModuleKind) -> Bool {
        switch module {
        case .network: return network != nil
        case .cpu: return cpu != nil
        case .memory: return memory != nil
        case .battery: return battery != nil
        }
    }
}

/// 菜单栏系统模块的纯 AppKit 自绘视图（合并模式多段、独立模式单段共用）。
///
/// 不使用 `NSHostingView`、`GeometryReader` 和实时 `.shadow` 高斯模糊：
/// - 尺寸与每段坐标直接按固定最宽模板一次算出；
/// - 数值刷新按模块做差量比对，仅对变化段调用 `setNeedsDisplay(_:)`；
/// - 菜单栏始终一拍一步（无逐帧补间动画），避免触发 AppKit `_updateReplicants` 热点。
@MainActor
final class MenuBarModulesView: NSView {
    private(set) var modules: [SystemModuleKind]
    private let fused: Bool

    private var layoutConfig: MenuBarModulesLayoutConfig?
    private(set) var layout: MenuBarModulesLayout = .empty
    private var renderSnapshot: MenuBarModulesRenderSnapshot?

    private var lastValues: ModuleDisplayValues?
    private weak var lastSettings: AppSettingsStore?

    /// 离屏复用位图缓冲：只在模块数值/布局/外观变化时（最多 1Hz）局部重画脏段并写入
    /// `layer.contents`，Full 模式下风扇每帧旋转触发快照合成时零 CoreText、零重绘。
    private var backingContext: CGContext?
    private var backingSize: CGSize = .zero
    private var backingScale: CGFloat = 0
    private var pendingDirtyModules: Set<SystemModuleKind> = []
    private var needsFullRedraw = true

    /// 宽度变化时回调给宿主（合并条更新宽度约束，独立项更新 `statusItem.length`）。
    var onWidthChange: ((CGFloat) -> Void)?

    var totalWidth: CGFloat { layout.totalWidth }
    var segmentFrames: [SystemModuleKind: CGRect] { layout.segmentFrames }

    init(modules: [SystemModuleKind], fused: Bool) {
        self.modules = modules
        self.fused = fused
        super.init(frame: NSRect(x: 0, y: 0, width: 1, height: MenuBarModulesLayout.barHeight))
        wantsLayer = true
        layer?.contentsGravity = .resize
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: max(1, layout.totalWidth), height: MenuBarModulesLayout.barHeight)
    }

    /// 所有点击穿透给外层 `NSStatusBarButton` 处理。
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard let values = lastValues, let settings = lastSettings else { return }
        apply(values: values, settings: settings)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = resolvedBackingScale
        if scale != backingScale {
            needsFullRedraw = true
            needsDisplay = true
        }
    }

    func setModules(_ newModules: [SystemModuleKind], values: ModuleDisplayValues, settings: AppSettingsStore) {
        modules = newModules
        apply(values: values, settings: settings)
    }

    func apply(values: ModuleDisplayValues, settings: AppSettingsStore) {
        lastValues = values
        lastSettings = settings

        let cpuTitle = "system.cpu".localized
        let memoryTitle = "system.memory".localized
        let nextConfig = MenuBarModulesLayoutConfig(
            modules: modules,
            fused: fused,
            compact: values.compact,
            horizontalPadding: fused ? MenuBarModulesLayout.fusedHorizontalPadding : settings.moduleSpacing.padding,
            cpuGraphWidth: settings.cpuGraphWidth.width,
            memoryGraphWidth: settings.memoryGraphWidth.width,
            cpuTitle: cpuTitle,
            memoryTitle: memoryTitle
        )

        let isDarkBar = AppearancePalette.isDark(effectiveAppearance)
        let nextSnapshot = Self.makeRenderSnapshot(
            modules: modules,
            values: values,
            settings: settings,
            cpuTitle: cpuTitle,
            memoryTitle: memoryTitle,
            isDarkBar: isDarkBar
        )

        let layoutChanged = nextConfig != layoutConfig
        if layoutChanged {
            let previousWidth = layout.totalWidth
            layoutConfig = nextConfig
            layout = Self.computeLayout(config: nextConfig)
            renderSnapshot = nextSnapshot
            needsFullRedraw = true
            pendingDirtyModules.removeAll(keepingCapacity: true)
            invalidateIntrinsicContentSize()
            needsDisplay = true
            if abs(layout.totalWidth - previousWidth) > 0.5 || previousWidth == 0 {
                onWidthChange?(layout.totalWidth)
            }
            return
        }

        let dirty = nextSnapshot.dirtyModules(comparedTo: renderSnapshot)
        guard !dirty.isEmpty else { return }
        renderSnapshot = nextSnapshot
        pendingDirtyModules.formUnion(dirty)
        needsDisplay = true
    }

    /// 只订阅当前模块实际依赖的外观设置变化，避免无关设置（如手动风扇滑块）打扰菜单栏。
    static func styleChangesPublisher(
        for modules: [SystemModuleKind],
        settings: AppSettingsStore
    ) -> AnyPublisher<Void, Never> {
        var publishers: [AnyPublisher<Void, Never>] = [
            settings.$moduleSpacing.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settings.$moduleDisplayStyle.dropFirst().map { _ in () }.eraseToAnyPublisher(),
        ]
        if modules.contains(.cpu) {
            publishers.append(contentsOf: [
                settings.$cpuGraphWidth.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$cpuColorMode.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$cpuNormalUpperPercent.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$cpuHotLowerPercent.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$cpuNormalColorHex.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$cpuMediumColorHex.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$cpuHotColorHex.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            ])
        }
        if modules.contains(.memory) {
            publishers.append(contentsOf: [
                settings.$memoryGraphWidth.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$memoryColorMode.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$memoryNormalUpperPercent.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$memoryHotLowerPercent.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$memoryNormalColorHex.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$memoryMediumColorHex.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$memoryHotColorHex.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            ])
        }
        if modules.contains(.network) {
            publishers.append(contentsOf: [
                settings.$networkColorMode.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$networkUpColorHex.dropFirst().map { _ in () }.eraseToAnyPublisher(),
                settings.$networkDownColorHex.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            ])
        }
        if modules.contains(.battery) {
            publishers.append(
                settings.$batteryColorMode.dropFirst().map { _ in () }.eraseToAnyPublisher()
            )
        }
        return Publishers.MergeMany(publishers).eraseToAnyPublisher()
    }

    // MARK: - 布局计算

    static func computeLayout(config: MenuBarModulesLayoutConfig) -> MenuBarModulesLayout {
        guard !config.modules.isEmpty else { return .empty }
        let gap: CGFloat =
            config.fused
            ? (config.compact ? ModuleDisplayStyle.compactFusedGap : ModuleSpacingLevel.fusedModuleGap)
            : 0

        var frames: [SystemModuleKind: CGRect] = [:]
        var cursorX = config.horizontalPadding
        for (index, module) in config.modules.enumerated() {
            let width = segmentWidth(for: module, config: config)
            frames[module] = CGRect(x: cursorX, y: 0, width: width, height: MenuBarModulesLayout.barHeight)
            cursorX += width
            if index + 1 < config.modules.count {
                cursorX += gap
            }
        }
        let totalWidth = ceil(cursorX + config.horizontalPadding)
        return MenuBarModulesLayout(totalWidth: totalWidth, segmentFrames: frames)
    }

    private static func segmentWidth(for module: SystemModuleKind, config: MenuBarModulesLayoutConfig) -> CGFloat {
        switch module {
        case .cpu:
            let titleWidth = measuredTitleWidth(config.cpuTitle)
            let valueWidth = config.compact ? Metrics.compactPercentTotalWidth : Metrics.wide100PercentWidth
            let textCol = max(titleWidth, valueWidth)
            return ceil(config.compact ? textCol : (textCol + Metrics.percentGraphGap + config.cpuGraphWidth))
        case .memory:
            let titleWidth = measuredTitleWidth(config.memoryTitle)
            let valueWidth = config.compact ? Metrics.compactPercentTotalWidth : Metrics.wide100PercentWidth
            let textCol = max(titleWidth, valueWidth)
            return ceil(config.compact ? textCol : (textCol + Metrics.percentGraphGap + config.memoryGraphWidth))
        case .network:
            let arrowGap: CGFloat = config.compact ? 1 : 2
            let rateWidth = config.compact ? Metrics.wideNetTinyWidth : Metrics.wideNetCompactWidth
            return ceil(Metrics.arrowSize + arrowGap + rateWidth)
        case .battery:
            if config.compact {
                return ceil(max(Metrics.compactBatterySize.width, Metrics.compactPercentTotalWidth))
            }
            return ceil(Metrics.wide100PercentWidth + Metrics.batteryGap + Metrics.regularBatterySize.width)
        }
    }

    private static func makeRenderSnapshot(
        modules: [SystemModuleKind],
        values: ModuleDisplayValues,
        settings: AppSettingsStore,
        cpuTitle: String,
        memoryTitle: String,
        isDarkBar: Bool
    ) -> MenuBarModulesRenderSnapshot {
        var snapshot = MenuBarModulesRenderSnapshot()
        for module in modules {
            switch module {
            case .network:
                let tints = ModuleColorResolver.menuBarNetworkArrowNSColors(settings: settings, isDarkBar: isDarkBar)
                snapshot.network = NetworkSegmentRenderState(
                    uploadText: values.uploadText,
                    downloadText: values.downloadText,
                    uploadActive: values.uploadActive,
                    downloadActive: values.downloadActive,
                    upColor: tints.up,
                    downColor: tints.down,
                    compact: values.compact,
                    isDarkBar: isDarkBar
                )
            case .cpu:
                let color = ModuleColorResolver.menuBarPercentNSColor(
                    metric: .cpu,
                    percent: values.cpuPercent.map(Double.init),
                    settings: settings,
                    isDarkBar: isDarkBar
                )
                snapshot.cpu = PercentSegmentRenderState(
                    title: cpuTitle,
                    percent: values.cpuPercent,
                    history: values.cpuHistory,
                    color: color,
                    compact: values.compact,
                    graphWidth: settings.cpuGraphWidth.width,
                    isDarkBar: isDarkBar
                )
            case .memory:
                let color = ModuleColorResolver.menuBarPercentNSColor(
                    metric: .memory,
                    percent: values.memoryPercent.map(Double.init),
                    settings: settings,
                    isDarkBar: isDarkBar
                )
                snapshot.memory = PercentSegmentRenderState(
                    title: memoryTitle,
                    percent: values.memoryPercent,
                    history: values.memoryHistory,
                    color: color,
                    compact: values.compact,
                    graphWidth: settings.memoryGraphWidth.width,
                    isDarkBar: isDarkBar
                )
            case .battery:
                let percentDouble = values.batteryPercent.map(Double.init)
                snapshot.battery = BatterySegmentRenderState(
                    percent: values.batteryPercent,
                    isCharging: values.batteryCharging,
                    fillColor: BatteryColorResolver.menuBarFillNSColor(
                        percent: percentDouble,
                        mode: settings.batteryColorMode,
                        isDarkBar: isDarkBar
                    ),
                    outlineColor: BatteryColorResolver.menuBarOutlineNSColor(
                        mode: settings.batteryColorMode,
                        isDarkBar: isDarkBar
                    ),
                    compact: values.compact,
                    isDarkBar: isDarkBar
                )
            }
        }
        return snapshot
    }

    // MARK: - 离屏位图缓存与 CoreGraphics 绘制

    private var resolvedBackingScale: CGFloat {
        max(1, window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
    }

    override func updateLayer() {
        guard let snapshot = renderSnapshot else { return }
        let targetWidth = ceil(layout.totalWidth)
        let targetHeight = MenuBarModulesLayout.barHeight
        guard targetWidth > 0, !modules.isEmpty else {
            backingContext = nil
            backingSize = .zero
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contents = nil
            CATransaction.commit()
            return
        }

        let scale = resolvedBackingScale
        let targetSize = CGSize(width: targetWidth, height: targetHeight)
        if backingContext == nil || backingSize != targetSize || backingScale != scale {
            backingContext = Self.makeBackingContext(size: targetSize, scale: scale)
            backingSize = targetSize
            backingScale = scale
            needsFullRedraw = true
        }
        guard let ctx = backingContext else { return }

        let modulesToDraw: [SystemModuleKind]
        if needsFullRedraw {
            ctx.clear(CGRect(origin: .zero, size: targetSize))
            modulesToDraw = modules
        } else {
            modulesToDraw = modules.filter { pendingDirtyModules.contains($0) }
            guard !modulesToDraw.isEmpty else { return }
            for module in modulesToDraw {
                if let frame = layout.segmentFrames[module] {
                    ctx.clear(frame)
                }
            }
        }
        needsFullRedraw = false
        pendingDirtyModules.removeAll(keepingCapacity: true)

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for module in modulesToDraw {
                guard let frame = self.layout.segmentFrames[module] else { continue }
                switch module {
                case .network:
                    if let state = snapshot.network {
                        self.drawNetworkSegment(state: state, in: frame, ctx: ctx)
                    }
                case .cpu:
                    if let state = snapshot.cpu {
                        self.drawPercentSegment(state: state, in: frame, ctx: ctx)
                    }
                case .memory:
                    if let state = snapshot.memory {
                        self.drawPercentSegment(state: state, in: frame, ctx: ctx)
                    }
                case .battery:
                    if let state = snapshot.battery {
                        self.drawBatterySegment(state: state, in: frame, ctx: ctx)
                    }
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = ctx.makeImage()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = scale
        layer?.contentsGravity = .resize
        layer?.contents = image
        CATransaction.commit()
    }

    private static func makeBackingContext(size: CGSize, scale: CGFloat) -> CGContext? {
        let pixelsW = Int(ceil(size.width * scale))
        let pixelsH = Int(ceil(size.height * scale))
        guard
            pixelsW > 0,
            pixelsH > 0,
            let ctx = CGContext(
                data: nil,
                width: pixelsW,
                height: pixelsH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: Metrics.sRGBColorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        // 翻转 Y 轴使离屏位图坐标系与 `isFlipped == true` 完全一致，复用全部绘制逻辑。
        ctx.translateBy(x: 0, y: CGFloat(pixelsH))
        ctx.scaleBy(x: scale, y: -scale)
        return ctx
    }

    private func drawPercentSegment(state: PercentSegmentRenderState, in frame: CGRect, ctx: CGContext) {
        let textColWidth =
            state.compact ? frame.width : max(0, frame.width - Metrics.percentGraphGap - state.graphWidth)
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: Metrics.titleFont,
            .foregroundColor: state.color,
        ]
        let titleWidth = Self.measuredTitleWidth(state.title)
        let titleHeight = Metrics.titleLineHeight
        let valueHeight = Metrics.valueLineHeight
        let stackHeight = titleHeight + valueHeight - 1.5
        let topY = (frame.height - stackHeight) / 2

        let titleX = frame.minX + (textColWidth - titleWidth) / 2
        (state.title as NSString).draw(at: NSPoint(x: titleX, y: topY), withAttributes: titleAttrs)

        let valueY = topY + titleHeight - 1.5
        if state.compact {
            let blockX = frame.minX + (textColWidth - Metrics.compactPercentTotalWidth) / 2
            drawCompactPercent(percent: state.percent, atX: blockX, valueY: valueY, isDarkBar: state.isDarkBar)
        } else {
            let text = state.percent.map { "\($0)%" } ?? "--%"
            let attrs = Metrics.valueAttributes(isDarkBar: state.isDarkBar)
            let textWidth = (text as NSString).size(withAttributes: attrs).width
            let textX = frame.minX + (textColWidth - textWidth) / 2
            (text as NSString).draw(at: NSPoint(x: textX, y: valueY), withAttributes: attrs)

            let chartRect = CGRect(
                x: frame.minX + textColWidth + Metrics.percentGraphGap,
                y: (frame.height - Metrics.chartHeight) / 2,
                width: state.graphWidth,
                height: Metrics.chartHeight
            )
            drawSparkline(
                history: state.history,
                color: state.color,
                isDarkBar: state.isDarkBar,
                in: chartRect,
                ctx: ctx
            )
        }
    }

    private func drawCompactPercent(percent: Int?, atX blockX: CGFloat, valueY: CGFloat, isDarkBar: Bool) {
        let digits = percent.map { "\($0)" } ?? "--"
        let valueAttrs = Metrics.valueAttributes(isDarkBar: isDarkBar)
        let digitsWidth = (digits as NSString).size(withAttributes: valueAttrs).width
        let digitsX = blockX + Metrics.wide100DigitsWidth - digitsWidth
        (digits as NSString).draw(at: NSPoint(x: digitsX, y: valueY), withAttributes: valueAttrs)

        let percentX = blockX + Metrics.wide100DigitsWidth + Metrics.compactPercentGap
        let percentY = valueY + (Metrics.valueFont.ascender - Metrics.compactPercentSymbolFont.ascender)
        let symbolAttrs = Metrics.compactPercentSymbolAttributes(isDarkBar: isDarkBar)
        ("%" as NSString).draw(at: NSPoint(x: percentX, y: percentY), withAttributes: symbolAttrs)
    }

    private func drawSparkline(
        history: [Double],
        color: NSColor,
        isDarkBar: Bool,
        in chartRect: CGRect,
        ctx: CGContext
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        let clipPath = CGPath(
            roundedRect: chartRect,
            cornerWidth: Metrics.chartCornerRadius,
            cornerHeight: Metrics.chartCornerRadius,
            transform: nil
        )
        ctx.addPath(clipPath)
        ctx.clip()

        let plate = ModuleColorResolver.menuBarChartPlateColor(isDarkBar: isDarkBar)
        ctx.setFillColor(Self.sRGBCGColor(plate))
        ctx.fill(chartRect)

        let count = history.count
        guard count > 1 else { return }

        let capacity = SystemStatsMonitor.historyCapacity
        let step = chartRect.width / CGFloat(max(1, capacity - 1))

        func point(slot: Int) -> CGPoint {
            let value = history[count - 1 - slot]
            let ratio = min(1, max(0, value / 100.0))
            return CGPoint(
                x: chartRect.maxX - CGFloat(slot) * step,
                y: chartRect.maxY - CGFloat(ratio) * chartRect.height
            )
        }

        let fillPath = CGMutablePath()
        let strokePath = CGMutablePath()
        let first = point(slot: 0)
        fillPath.move(to: CGPoint(x: chartRect.maxX, y: chartRect.maxY))
        fillPath.addLine(to: first)
        strokePath.move(to: first)

        var last = first
        for slot in 1..<count {
            let pt = point(slot: slot)
            fillPath.addLine(to: pt)
            strokePath.addLine(to: pt)
            last = pt
        }
        fillPath.addLine(to: CGPoint(x: last.x, y: chartRect.maxY))
        fillPath.closeSubpath()

        let topCG = Self.sRGBCGColor(color.withAlphaComponent(0.5))
        let bottomCG = Self.sRGBCGColor(color.withAlphaComponent(0.03))
        if let gradient = CGGradient(
            colorsSpace: Metrics.sRGBColorSpace,
            colors: [topCG, bottomCG] as CFArray,
            locations: [0, 1]
        ) {
            ctx.saveGState()
            ctx.addPath(fillPath)
            ctx.clip()
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: chartRect.midX, y: chartRect.minY),
                end: CGPoint(x: chartRect.midX, y: chartRect.maxY),
                options: []
            )
            ctx.restoreGState()
        }

        ctx.addPath(strokePath)
        ctx.setStrokeColor(Self.sRGBCGColor(color.withAlphaComponent(0.85)))
        ctx.setLineWidth(1.25)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }

    private func drawNetworkSegment(state: NetworkSegmentRenderState, in frame: CGRect, ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // 裁剪在当前段矩形内，保证极端超长速率也不会绘制到邻段或脏区外。
        ctx.clip(to: frame)

        let rateAttrs = Metrics.networkRateAttributes(isDarkBar: state.isDarkBar)
        let rowHeight = Metrics.networkRowHeight
        let totalHeight = rowHeight * 2
        let topY = (frame.height - totalHeight) / 2
        let arrowGap: CGFloat = state.compact ? 1 : 2

        drawNetworkRow(
            text: state.uploadText,
            upward: true,
            active: state.uploadActive,
            tint: state.upColor,
            rowY: topY,
            rowHeight: rowHeight,
            maxX: frame.maxX,
            arrowGap: arrowGap,
            rateAttrs: rateAttrs,
            ctx: ctx
        )
        drawNetworkRow(
            text: state.downloadText,
            upward: false,
            active: state.downloadActive,
            tint: state.downColor,
            rowY: topY + rowHeight,
            rowHeight: rowHeight,
            maxX: frame.maxX,
            arrowGap: arrowGap,
            rateAttrs: rateAttrs,
            ctx: ctx
        )
    }

    // swiftlint:disable:next function_parameter_count
    private func drawNetworkRow(
        text: String,
        upward: Bool,
        active: Bool,
        tint: NSColor,
        rowY: CGFloat,
        rowHeight: CGFloat,
        maxX: CGFloat,
        arrowGap: CGFloat,
        rateAttrs: [NSAttributedString.Key: Any],
        ctx: CGContext
    ) {
        let textWidth = (text as NSString).size(withAttributes: rateAttrs).width
        let textX = maxX - textWidth
        (text as NSString).draw(at: NSPoint(x: textX, y: rowY), withAttributes: rateAttrs)

        let arrowRect = CGRect(
            x: textX - arrowGap - Metrics.arrowSize,
            y: rowY + (rowHeight - Metrics.arrowSize) / 2,
            width: Metrics.arrowSize,
            height: Metrics.arrowSize
        )
        let alpha: CGFloat = active ? 1 : 0.4
        drawNetworkArrow(upward: upward, color: tint.withAlphaComponent(alpha), in: arrowRect, ctx: ctx)
    }

    private func drawNetworkArrow(upward: Bool, color: NSColor, in rect: CGRect, ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }

        let midX = rect.midX
        let topY = rect.minY + 0.75
        let bottomY = rect.maxY - 0.75
        let headSpan = rect.width * 0.34

        ctx.beginPath()
        ctx.move(to: CGPoint(x: midX, y: topY))
        ctx.addLine(to: CGPoint(x: midX, y: bottomY))
        if upward {
            ctx.move(to: CGPoint(x: midX - headSpan, y: topY + headSpan))
            ctx.addLine(to: CGPoint(x: midX, y: topY))
            ctx.addLine(to: CGPoint(x: midX + headSpan, y: topY + headSpan))
        } else {
            ctx.move(to: CGPoint(x: midX - headSpan, y: bottomY - headSpan))
            ctx.addLine(to: CGPoint(x: midX, y: bottomY))
            ctx.addLine(to: CGPoint(x: midX + headSpan, y: bottomY - headSpan))
        }

        ctx.setStrokeColor(Self.sRGBCGColor(color))
        ctx.setLineWidth(1.25)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }

    private func drawBatterySegment(state: BatterySegmentRenderState, in frame: CGRect, ctx: CGContext) {
        if state.compact {
            let glyphSize = Metrics.compactBatterySize
            let totalHeight = glyphSize.height + 0.5 + Metrics.valueLineHeight
            let topY = (frame.height - totalHeight) / 2
            let glyphRect = CGRect(
                x: frame.minX + (frame.width - glyphSize.width) / 2,
                y: topY,
                width: glyphSize.width,
                height: glyphSize.height
            )
            drawBatteryGlyph(state: state, in: glyphRect, ctx: ctx)

            let blockX = frame.minX + (frame.width - Metrics.compactPercentTotalWidth) / 2
            let valueY = topY + glyphSize.height + 0.5
            drawCompactPercent(percent: state.percent, atX: blockX, valueY: valueY, isDarkBar: state.isDarkBar)
        } else {
            let text = BatteryFormatters.percent(state.percent.map(Double.init))
            let attrs = Metrics.valueAttributes(isDarkBar: state.isDarkBar)
            let textSize = (text as NSString).size(withAttributes: attrs)
            let textX = frame.minX + Metrics.wide100PercentWidth - textSize.width
            let textY = (frame.height - textSize.height) / 2
            (text as NSString).draw(at: NSPoint(x: textX, y: textY), withAttributes: attrs)

            let glyphSize = Metrics.regularBatterySize
            let glyphRect = CGRect(
                x: frame.minX + Metrics.wide100PercentWidth + Metrics.batteryGap,
                y: (frame.height - glyphSize.height) / 2,
                width: glyphSize.width,
                height: glyphSize.height
            )
            drawBatteryGlyph(state: state, in: glyphRect, ctx: ctx)
        }
    }

    private func drawBatteryGlyph(state: BatterySegmentRenderState, in rect: CGRect, ctx: CGContext) {
        let height = rect.height
        let bodyWidth = rect.width - 2.5
        let corner = height * 0.3
        let inset: CGFloat = height < 10 ? 1.5 : 2
        let bodyRect = CGRect(x: rect.minX, y: rect.minY, width: bodyWidth, height: height)

        // 在电池本体范围的独立透明层内绘制电池与挖空闪电，既不挖穿菜单栏壁纸，又最小化离屏合成面积。
        ctx.saveGState()
        ctx.beginTransparencyLayer(in: bodyRect.insetBy(dx: -1, dy: -1), auxiliaryInfo: nil)

        let strokeRect = bodyRect.insetBy(dx: 0.5, dy: 0.5)
        let strokeCorner = max(0.5, corner - 0.5)
        let outlinePath = CGPath(
            roundedRect: strokeRect,
            cornerWidth: strokeCorner,
            cornerHeight: strokeCorner,
            transform: nil
        )
        ctx.addPath(outlinePath)
        ctx.setStrokeColor(Self.sRGBCGColor(state.outlineColor))
        ctx.setLineWidth(1)
        ctx.strokePath()

        if let percent = state.percent {
            let fraction = min(1, max(0, CGFloat(percent) / 100))
            let available = bodyWidth - inset * 2
            let fillWidth = max(1.5, available * fraction)
            let fillRect = CGRect(
                x: bodyRect.minX + inset,
                y: bodyRect.minY + inset,
                width: fillWidth,
                height: height - inset * 2
            )
            let fillCorner = min(max(1, corner - 1.5), min(fillRect.width, fillRect.height) / 2)
            let fillPath = CGPath(
                roundedRect: fillRect,
                cornerWidth: fillCorner,
                cornerHeight: fillCorner,
                transform: nil
            )
            ctx.addPath(fillPath)
            ctx.setFillColor(Self.sRGBCGColor(state.fillColor))
            ctx.fillPath()
        }

        if state.isCharging {
            ctx.setBlendMode(.clear)
            let cutoutPath = Self.boltPath(centeredIn: bodyRect, scale: 1.3)
            ctx.addPath(cutoutPath)
            ctx.fillPath()
        }

        ctx.endTransparencyLayer()
        ctx.restoreGState()

        if state.isCharging {
            ctx.saveGState()
            let glyphColor = ModuleColorResolver.menuBarGlyphColor(isDarkBar: state.isDarkBar)
            ctx.addPath(Self.boltPath(centeredIn: bodyRect, scale: 1.0))
            ctx.setFillColor(Self.sRGBCGColor(glyphColor))
            ctx.fillPath()
            ctx.restoreGState()
        }

        // 正极凸点
        let capHeight = height * 0.38
        let capRect = CGRect(
            x: bodyRect.maxX + 1,
            y: rect.minY + (height - capHeight) / 2,
            width: 1.5,
            height: capHeight
        )
        let capCorner = min(0.8, min(capRect.width, capRect.height) / 2)
        let capPath = CGPath(roundedRect: capRect, cornerWidth: capCorner, cornerHeight: capCorner, transform: nil)
        ctx.saveGState()
        ctx.addPath(capPath)
        ctx.setFillColor(Self.sRGBCGColor(state.outlineColor))
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// 居中闪电矢量轮廓，与 `BatteryGlyph` 的 `bolt.fill` 保持同等视觉比例与饱满度。
    private static func boltPath(centeredIn rect: CGRect, scale: CGFloat) -> CGPath {
        let size = rect.height * 0.80 * scale
        let cx = rect.midX
        let cy = rect.midY
        let points: [(CGFloat, CGFloat)] = [
            (0.13, -0.48),
            (-0.37, 0.06),
            (-0.02, 0.06),
            (-0.13, 0.48),
            (0.37, -0.06),
            (0.02, -0.06),
        ]
        let path = CGMutablePath()
        if let first = points.first {
            path.move(to: CGPoint(x: cx + first.0 * size, y: cy + first.1 * size))
            for pt in points.dropFirst() {
                path.addLine(to: CGPoint(x: cx + pt.0 * size, y: cy + pt.1 * size))
            }
            path.closeSubpath()
        }
        return path
    }

    private static func sRGBCGColor(_ color: NSColor) -> CGColor {
        color.usingColorSpace(.sRGB)?.cgColor ?? color.cgColor
    }

    // MARK: - 静态字体与测量缓存

    private static var titleWidthCache: [String: CGFloat] = [:]
    private static let titleWidthCacheLimit = 32

    private static func measuredTitleWidth(_ title: String) -> CGFloat {
        if let cached = titleWidthCache[title] {
            return cached
        }
        let width = (title as NSString).size(withAttributes: [.font: Metrics.titleFont]).width
        if titleWidthCache.count >= titleWidthCacheLimit {
            titleWidthCache.removeAll(keepingCapacity: true)
        }
        titleWidthCache[title] = width
        return width
    }

    private enum Metrics {
        static let sRGBColorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        static let titleFont = NSFont.systemFont(ofSize: 7, weight: .bold)
        static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        static let compactPercentSymbolFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
        static let networkRateFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)

        static let percentGraphGap: CGFloat = 3
        static let compactPercentGap: CGFloat = 0.5
        static let batteryGap: CGFloat = 3
        static let chartHeight: CGFloat = 15
        static let chartCornerRadius: CGFloat = 2.5
        static let arrowSize: CGFloat = 6.5
        static let compactBatterySize = CGSize(width: 15, height: 7.5)
        static let regularBatterySize = CGSize(width: 22, height: 11)

        static let titleLineHeight = ("CPU" as NSString).size(withAttributes: [.font: titleFont]).height
        static let valueLineHeight = ("100%" as NSString).size(withAttributes: [.font: valueFont]).height
        static let networkRowHeight = ("888K" as NSString).size(withAttributes: [.font: networkRateFont]).height

        static let wide100PercentWidth = ("100%" as NSString).size(withAttributes: [.font: valueFont]).width
        static let wide100DigitsWidth = ("100" as NSString).size(withAttributes: [.font: valueFont]).width
        static let compactPercentSymbolWidth = ("%" as NSString)
            .size(withAttributes: [.font: compactPercentSymbolFont]).width
        static let compactPercentTotalWidth = wide100DigitsWidth + compactPercentGap + compactPercentSymbolWidth
        static let wideNetCompactWidth: CGFloat =
            ["888 KB/s", "888 MB/s", "88.8 GB/s"]
            .map { ($0 as NSString).size(withAttributes: [.font: networkRateFont]).width }
            .max() ?? 0
        static let wideNetTinyWidth: CGFloat =
            ["888K", "888M", "888G"]
            .map { ($0 as NSString).size(withAttributes: [.font: networkRateFont]).width }
            .max() ?? 0

        private static let darkValueAttrs: [NSAttributedString.Key: Any] = [
            .font: valueFont,
            .foregroundColor: NSColor.white,
        ]
        private static let lightValueAttrs: [NSAttributedString.Key: Any] = [
            .font: valueFont,
            .foregroundColor: NSColor.black,
        ]
        private static let darkCompactPercentAttrs: [NSAttributedString.Key: Any] = [
            .font: compactPercentSymbolFont,
            .foregroundColor: NSColor.white,
        ]
        private static let lightCompactPercentAttrs: [NSAttributedString.Key: Any] = [
            .font: compactPercentSymbolFont,
            .foregroundColor: NSColor.black,
        ]
        private static let darkNetworkRateAttrs: [NSAttributedString.Key: Any] = [
            .font: networkRateFont,
            .foregroundColor: NSColor.white,
        ]
        private static let lightNetworkRateAttrs: [NSAttributedString.Key: Any] = [
            .font: networkRateFont,
            .foregroundColor: NSColor.black,
        ]

        static func valueAttributes(isDarkBar: Bool) -> [NSAttributedString.Key: Any] {
            isDarkBar ? darkValueAttrs : lightValueAttrs
        }

        static func compactPercentSymbolAttributes(isDarkBar: Bool) -> [NSAttributedString.Key: Any] {
            isDarkBar ? darkCompactPercentAttrs : lightCompactPercentAttrs
        }

        static func networkRateAttributes(isDarkBar: Bool) -> [NSAttributedString.Key: Any] {
            isDarkBar ? darkNetworkRateAttrs : lightNetworkRateAttrs
        }
    }
}
