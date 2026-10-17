import MyFanCore
import SwiftUI

/// Compact menu-bar content for the system modules. Each module is its own
/// independent status item; the labels observe the settings store so the
/// spacing, graph-length, and color-style choices apply live. Hit testing
/// stays off so clicks reach the status item button. Every live text sits on
/// a hidden widest-case template so items keep a constant width while values
/// change digit count.

struct PercentModuleStatusLabel: View {
    enum Metric {
        case cpu
        case memory
    }

    /// 只观察去重后的显示值：数值不变时不重绘（见 MenuBarModulesDisplay）。
    @ObservedObject var display: MenuBarModulesDisplay
    @ObservedObject var settings: AppSettingsStore
    let metric: Metric

    var body: some View {
        PercentModuleSegment(
            title: title,
            percent: percent,
            history: history,
            color: chartColor,
            graphWidth: graphWidth.width,
            tickSeconds: settings.controlTickSeconds,
            animated: settings.performanceMode == .full,
            compact: display.values.compact
        )
        .padding(.horizontal, settings.moduleSpacing.padding)
        .frame(height: 22)
        .fixedSize()
        .animation(Theme.Anim.smooth, value: settings.moduleSpacing)
        .animation(Theme.Anim.smooth, value: graphWidth)
        .allowsHitTesting(false)
    }

    private var title: String {
        metric == .cpu ? "system.cpu".localized : "system.memory".localized
    }

    private var percent: Double? {
        let value = metric == .cpu ? display.values.cpuPercent : display.values.memoryPercent
        return value.map(Double.init)
    }

    private var history: [Double] {
        metric == .cpu ? display.values.cpuHistory : display.values.memoryHistory
    }

    private var graphWidth: ModuleGraphWidth {
        metric == .cpu ? settings.cpuGraphWidth : settings.memoryGraphWidth
    }

    private var chartColor: Color {
        switch metric {
        case .cpu:
            return ModuleColorResolver.cpuChartColor(percent: percent, settings: settings)
        case .memory:
            return ModuleColorResolver.memoryChartColor(percent: percent, settings: settings)
        }
    }
}

struct ModuleSegmentFramesKey: PreferenceKey {
    static let defaultValue: [SystemModuleKind: CGRect] = [:]

    static func reduce(value: inout [SystemModuleKind: CGRect], nextValue: () -> [SystemModuleKind: CGRect]) {
        value.merge(nextValue()) { _, next in next }
    }
}

/// All enabled modules drawn inside the fan's status item (Together spacing):
/// the same per-module labels laid side by side with a small gap, so even the
/// system's own gap between separate items disappears. Each segment reports
/// its frame so the strip routes clicks to the right detail popover.
struct FusedModulesStatusLabel: View {
    let display: MenuBarModulesDisplay
    @ObservedObject var settings: AppSettingsStore
    let modules: [SystemModuleKind]

    private static let coordinateSpace = "fused-modules"

    var body: some View {
        // 精简样式下模块之间的间距也收窄，整组更短。
        HStack(
            spacing: settings.usesCompactModules ? ModuleDisplayStyle.compactFusedGap : ModuleSpacingLevel.fusedModuleGap
        ) {
            ForEach(modules) { module in
                segment(for: module)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(
                                key: ModuleSegmentFramesKey.self,
                                value: [module: proxy.frame(in: .named(Self.coordinateSpace))]
                            )
                        }
                    )
            }
        }
        .padding(.horizontal, 2)
        .fixedSize()
        .coordinateSpace(name: Self.coordinateSpace)
    }

    @ViewBuilder
    private func segment(for module: SystemModuleKind) -> some View {
        switch module {
        case .cpu:
            PercentModuleStatusLabel(display: display, settings: settings, metric: .cpu)
        case .memory:
            PercentModuleStatusLabel(display: display, settings: settings, metric: .memory)
        case .network:
            NetworkModuleStatusLabel(display: display, settings: settings)
        case .battery:
            BatteryModuleStatusLabel(display: display, settings: settings)
        }
    }
}

struct NetworkModuleStatusLabel: View {
    @ObservedObject var display: MenuBarModulesDisplay
    @ObservedObject var settings: AppSettingsStore

    var body: some View {
        let values = display.values
        NetworkModuleSegment(
            upText: values.uploadText,
            downText: values.downloadText,
            upActive: values.uploadActive,
            downActive: values.downloadActive,
            upTint: arrowTints.up,
            downTint: arrowTints.down,
            animated: settings.performanceMode == .full,
            compact: values.compact
        )
        .padding(.horizontal, settings.moduleSpacing.padding)
        .frame(height: 22)
        .fixedSize()
        .animation(Theme.Anim.smooth, value: settings.moduleSpacing)
        .allowsHitTesting(false)
    }

    private var arrowTints: (up: Color, down: Color) {
        ModuleColorResolver.networkArrowTints(settings: settings)
    }
}

/// Also reused by the Settings > Display previews with simulated values.
struct PercentModuleSegment: View {
    let title: String
    let percent: Double?
    let history: [Double]
    let color: Color
    let graphWidth: CGFloat
    let tickSeconds: Double
    let animated: Bool
    /// 精简样式：只保留标题和数值两行，不画走势图。
    var compact = false

    var body: some View {
        HStack(spacing: 3) {
            VStack(spacing: -1) {
                Text(title)
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(color)
                    .shadow(color: AppearancePalette.menuBarHalo, radius: 1)
                // No rolling digits here: the status item draws text on the
                // CPU, and every in-between frame of a numericText transition
                // left glyph bitmaps behind, about 1 MB/s in Full mode.
                if compact {
                    CompactPercentText(percent: percent)
                } else {
                    ZStack {
                        Text(verbatim: "100%")
                            .hidden()
                        Text(percent.map { "\(Int($0.rounded()))%" } ?? "--%")
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                }
            }

            if !compact {
                SparklineChart(
                    values: history,
                    capacity: SystemStatsMonitor.historyCapacity,
                    peak: 100,
                    color: color,
                    fillOpacity: 0.5,
                    lineWidth: 1.25,
                    tickSeconds: tickSeconds,
                    animated: animated
                )
                .frame(width: graphWidth, height: 15)
                .background(AppearancePalette.menuBarChartPlate)
                .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                .animation(animated ? Theme.Anim.smooth : nil, value: color)
            }
        }
        .fixedSize()
    }
}

/// 精简样式的百分比：数字保持 10.5pt，百分号缩成小字，宽度按 "100" 预留，
/// 比 "100%" 窄约 5pt 且数值变化时不抖动。没有动画，变化时直接换字。
struct CompactPercentText: View {
    let percent: Double?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0.5) {
            ZStack(alignment: .trailing) {
                Text(verbatim: "100")
                    .hidden()
                Text(percent.map { "\(Int($0.rounded()))" } ?? "--")
            }
            .font(.system(size: 10.5, weight: .semibold))
            Text(verbatim: "%")
                .font(.system(size: 7.5, weight: .semibold))
        }
        .monospacedDigit()
        .fixedSize()
    }
}

/// Also reused by the Settings > Display previews with simulated values.
struct NetworkModuleSegment: View {
    let upTint: Color
    let downTint: Color
    let animated: Bool
    /// 精简样式：速率省掉 "B/s"（如 "12K"、"1.2M"），宽度约为原来的一半。
    let compact: Bool

    /// 状态栏标签直接传入已格式化、已去重的文本。
    init(
        upText: String,
        downText: String,
        upActive: Bool,
        downActive: Bool,
        upTint: Color,
        downTint: Color,
        animated: Bool,
        compact: Bool = false
    ) {
        self.upText = upText
        self.downText = downText
        self.upActive = upActive
        self.downActive = downActive
        self.upTint = upTint
        self.downTint = downTint
        self.animated = animated
        self.compact = compact
    }

    /// 设置页预览用原始速率。
    init(
        upload: Double?,
        download: Double?,
        upTint: Color,
        downTint: Color,
        animated: Bool,
        compact: Bool = false
    ) {
        let format: (Double?) -> String = compact ? AppFormatters.byteRateTiny : AppFormatters.byteRateCompact
        self.init(
            upText: format(upload),
            downText: format(download),
            upActive: (upload ?? 0) >= ModuleDisplayValues.activeRateBytesPerSecond,
            downActive: (download ?? 0) >= ModuleDisplayValues.activeRateBytesPerSecond,
            upTint: upTint,
            downTint: downTint,
            animated: animated,
            compact: compact
        )
    }

    private let upText: String
    private let downText: String
    private let upActive: Bool
    private let downActive: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            rateRow(symbol: "arrow.up", text: upText, isActive: upActive, tint: upTint)
            rateRow(symbol: "arrow.down", text: downText, isActive: downActive, tint: downTint)
        }
        .fixedSize()
    }

    // Idle arrows dim so a glance shows which direction is moving data.
    private func rateRow(symbol: String, text: String, isActive: Bool, tint: Color) -> some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: compact ? 1 : 2) {
                Image(systemName: symbol)
                    .font(.system(size: 6.5, weight: .bold))
                Text(verbatim: compact ? "888K" : "888 MB/s")
            }
            .hidden()
            HStack(spacing: compact ? 1 : 2) {
                Image(systemName: symbol)
                    .font(.system(size: 6.5, weight: .bold))
                    .foregroundStyle(tint)
                    .shadow(color: AppearancePalette.menuBarHalo, radius: 1)
                    .opacity(isActive ? 1 : 0.4)
                    .animation(animated ? Theme.Anim.smooth : nil, value: isActive)
                    .animation(animated ? Theme.Anim.smooth : nil, value: tint)
                Text(text)
                    .lineLimit(1)
            }
        }
        .font(.system(size: 8.5, weight: .medium))
        .monospacedDigit()
    }
}
