import AppKit
import MyFanCore
import SwiftUI

// 电池模块的菜单栏标签、电池图形、配色与文案格式化。菜单栏里的电池图形
// 不带任何动画：数值变化时直接重画一帧（见 AGENTS.md 菜单栏性能规则）。

/// 电池模块的配色解析，菜单栏、详情弹窗和设置预览共用，保证三处颜色一致。
@MainActor
enum BatteryColorResolver {
    /// 按电量变色的三档颜色：玫红、琥珀、青色（固定深色 HUD 用原色）。
    static func levelColor(_ band: BatteryLevelBand, adaptsToMenuBar: Bool) -> Color {
        switch band {
        case .low:
            return adaptsToMenuBar ? menuBarRose : Theme.HUD.hot
        case .medium:
            return adaptsToMenuBar ? menuBarAmber : Theme.HUD.warm
        case .normal:
            return adaptsToMenuBar ? menuBarCyan : Theme.HUD.cool
        }
    }

    /// 菜单栏电池图形的填充色。
    static func menuBarFill(percent: Double?, mode: BatteryColorMode) -> Color {
        switch mode {
        case .level:
            return levelColor(BatteryRules.levelBand(forPercent: percent), adaptsToMenuBar: true)
        case .mono:
            return .primary
        case .gray:
            return menuBarGray
        }
    }

    /// 菜单栏电池外框颜色：单色/按电量时跟随文字色，灰色模式整体变灰。
    static func menuBarOutline(mode: BatteryColorMode) -> Color {
        mode == .gray ? menuBarGray : Color.primary.opacity(0.6)
    }

    /// 详情弹窗与迷你卡片（固定深色 HUD）的主色：始终按电量变色。
    static func hudTint(percent: Double?) -> Color {
        levelColor(BatteryRules.levelBand(forPercent: percent), adaptsToMenuBar: false)
    }

    /// 纯 AppKit 菜单栏电池填充色（按外观缓存，零 SwiftUI 桥接）。
    static func menuBarFillNSColor(percent: Double?, mode: BatteryColorMode, isDarkBar: Bool) -> NSColor {
        switch mode {
        case .level:
            switch BatteryRules.levelBand(forPercent: percent) {
            case .low:
                return isDarkBar ? darkMenuBarRose : lightMenuBarRose
            case .medium:
                return isDarkBar ? darkMenuBarAmber : lightMenuBarAmber
            case .normal:
                return isDarkBar ? darkMenuBarCyan : lightMenuBarCyan
            }
        case .mono:
            return ModuleColorResolver.menuBarGlyphColor(isDarkBar: isDarkBar)
        case .gray:
            return ModuleColorResolver.menuBarGrayColor(isDarkBar: isDarkBar)
        }
    }

    /// 纯 AppKit 菜单栏电池外框色。
    static func menuBarOutlineNSColor(mode: BatteryColorMode, isDarkBar: Bool) -> NSColor {
        if mode == .gray {
            return ModuleColorResolver.menuBarGrayColor(isDarkBar: isDarkBar)
        }
        return isDarkBar ? darkMenuBarOutline : lightMenuBarOutline
    }

    /// 与其他模块一致：状态栏里用半透明而不是 `.secondary`，避免发灰发脏。
    private static let menuBarGray = Color.primary.opacity(0.55)
    private static let menuBarRose = AppearancePalette.menuBarAdapted(NSColor(Theme.HUD.hot))
    private static let menuBarAmber = AppearancePalette.menuBarAdapted(NSColor(Theme.HUD.warm))
    private static let menuBarCyan = AppearancePalette.menuBarAdapted(NSColor(Theme.HUD.cool))
    private static let darkMenuBarRose = AppearancePalette.menuBarVariant(of: NSColor(Theme.HUD.hot), isDark: true)
    private static let lightMenuBarRose = AppearancePalette.menuBarVariant(of: NSColor(Theme.HUD.hot), isDark: false)
    private static let darkMenuBarAmber = AppearancePalette.menuBarVariant(of: NSColor(Theme.HUD.warm), isDark: true)
    private static let lightMenuBarAmber = AppearancePalette.menuBarVariant(of: NSColor(Theme.HUD.warm), isDark: false)
    private static let darkMenuBarCyan = AppearancePalette.menuBarVariant(of: NSColor(Theme.HUD.cool), isDark: true)
    private static let lightMenuBarCyan = AppearancePalette.menuBarVariant(of: NSColor(Theme.HUD.cool), isDark: false)
    private static let darkMenuBarOutline = NSColor.white.withAlphaComponent(0.6)
    private static let lightMenuBarOutline = NSColor.black.withAlphaComponent(0.6)
}

/// 电池相关文案。
enum BatteryFormatters {
    static func percent(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))%" } ?? "--%"
    }

    static func stateLabel(_ state: BatteryChargeState) -> String {
        switch state {
        case .charging:
            return "module.battery.state.charging".localized
        case .discharging:
            return "module.battery.state.discharging".localized
        case .charged:
            return "module.battery.state.charged".localized
        case .pluggedNotCharging:
            return "module.battery.state.not_charging".localized
        }
    }

    /// 本地化时长，例如“2 小时 5 分钟”“45 分钟”；未知为 nil。
    static func duration(minutes: Int?) -> String? {
        guard let parts = BatteryRules.durationComponents(minutes: minutes) else { return nil }
        if parts.hours == 0 {
            return "module.battery.duration.m".localized(parts.minutes)
        }
        return "module.battery.duration.hm".localized(parts.hours, parts.minutes)
    }

    static var unavailable: String {
        "module.battery.unavailable".localized
    }
}

/// 电池形状：外框 + 正极凸点 + 按电量填充，充电时叠一个闪电。纯形状绘制，
/// 无动画；菜单栏、设置预览、详情弹窗都用它。
struct BatteryGlyph: View {
    let percent: Double?
    let isCharging: Bool
    let fill: Color
    let outline: Color
    var width: CGFloat = 22
    var height: CGFloat = 11

    var body: some View {
        HStack(spacing: 1) {
            ZStack {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(outline, lineWidth: 1)
                    RoundedRectangle(cornerRadius: max(1, corner - 1.5), style: .continuous)
                        .fill(fill)
                        .frame(width: fillWidth)
                        .padding(inset)
                }
                if isCharging {
                    // 先挖掉一个略大的闪电，留出一圈透明缝隙，闪电压在
                    // 同色填充（单色模式满电）上也能看清。
                    bolt(scale: 1.3)
                        .blendMode(.destinationOut)
                }
            }
            .compositingGroup()
            .frame(width: bodyWidth, height: height)
            .overlay {
                if isCharging {
                    bolt(scale: 1)
                        .foregroundStyle(Color.primary)
                }
            }

            RoundedRectangle(cornerRadius: 0.8, style: .continuous)
                .fill(outline)
                .frame(width: 1.5, height: height * 0.38)
        }
        .fixedSize()
        .accessibilityHidden(true)
    }

    private func bolt(scale: CGFloat) -> some View {
        Image(systemName: "bolt.fill")
            .font(.system(size: height * 0.72 * scale, weight: .heavy))
    }

    private var corner: CGFloat { height * 0.3 }
    /// 精简样式的小图形内边距收一点，填充仍然看得清。
    private var inset: CGFloat { height < 10 ? 1.5 : 2 }
    private var bodyWidth: CGFloat { width - 2.5 }

    private var fillWidth: CGFloat {
        let fraction = min(1, max(0, (percent ?? 0) / 100))
        let available = bodyWidth - inset * 2
        // 有电量时至少留一条细线，避免 1% 时看起来像没读到。
        return percent == nil ? 0 : max(1.5, available * fraction)
    }
}

/// 菜单栏里的电池模块：百分比 + 电池图形。也用于设置页预览（传入示例值）。
struct BatteryModuleSegment: View {
    let percent: Double?
    let isCharging: Bool
    let mode: BatteryColorMode
    /// 精简样式：小电池图形在上、数值在下，与 CPU/内存的双行样式对齐。
    var compact = false

    var body: some View {
        if compact {
            VStack(spacing: 1) {
                glyph(width: 15, height: 7.5)
                CompactPercentText(percent: percent)
            }
            .fixedSize()
        } else {
            HStack(spacing: 3) {
                value
                glyph(width: 22, height: 11)
            }
            .fixedSize()
        }
    }

    /// 隐藏的最宽模板让宽度在 9% → 100% 之间保持不变。
    private var value: some View {
        ZStack(alignment: .trailing) {
            Text(verbatim: "100%")
                .hidden()
            Text(BatteryFormatters.percent(percent))
        }
        .font(.system(size: 10.5, weight: .semibold))
        .monospacedDigit()
    }

    private func glyph(width: CGFloat, height: CGFloat) -> some View {
        BatteryGlyph(
            percent: percent,
            isCharging: isCharging,
            fill: BatteryColorResolver.menuBarFill(percent: percent, mode: mode),
            outline: BatteryColorResolver.menuBarOutline(mode: mode),
            width: width,
            height: height
        )
    }
}

/// 弹出面板迷你指标条里的电池卡片：电量 + 一条电量条（电池没有逐秒历史）。
struct BatteryMiniCard: View {
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        let percent = battery.snapshot?.percent
        let tint = BatteryColorResolver.hudTint(percent: percent)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Text("system.battery".localized)
                if battery.snapshot?.state == .charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(tint)
                }
            }
            .font(.caption2)
            .foregroundStyle(Theme.HUD.textSecondary)
            Text(BatteryFormatters.percent(percent))
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            UsageBar(fraction: (percent ?? 0) / 100, tint: tint)
                .frame(height: 20, alignment: .center)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard(radius: Theme.HUD.Radius.control)
        .accessibilityElement(children: .combine)
    }
}
