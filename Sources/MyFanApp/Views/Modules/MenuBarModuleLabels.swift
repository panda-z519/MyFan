import MyFanCore
import SwiftUI

/// 设置 → 显示 的菜单栏模块模拟预览组件（状态栏自身已改用纯 AppKit `MenuBarModulesView` 自绘）。
/// 保留此处的 SwiftUI 组件仅供设置页实时预览。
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
