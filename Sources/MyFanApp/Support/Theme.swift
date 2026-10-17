import MyFanCore
import SwiftUI

/// Central design tokens: colors, layout metrics, and the two spring
/// families used across the app (fast feedback vs. content motion).
enum Theme {
    /// Menu bar labels draw on the wallpaper instead of a window background,
    /// so they take the menu bar variant; everything on a window uses `accent`.
    static let menuBarAccent = AppearancePalette.menuBarAdapted(.systemTeal)
    static let accent = AppearancePalette.lightAdapted(HUD.cool)

    /// 霓虹仪表盘（Thermal HUD）：弹出面板、模块详情与设置窗口固定深色，
    /// 光晕随温度档位变色。全部是静态图层，不做逐帧动画。
    enum HUD {
        /// 固定深色外观，不跟随系统浅色模式。
        static let appearance = NSAppearance(named: .darkAqua)

        static let cool = Color(red: 0x22 / 255, green: 0xD3 / 255, blue: 0xEE / 255)
        static let warm = Color(red: 0xF5 / 255, green: 0x9E / 255, blue: 0x0B / 255)
        static let hot = Color(red: 0xF4 / 255, green: 0x3F / 255, blue: 0x5E / 255)
        static let violet = Color(red: 0x8B / 255, green: 0x5C / 255, blue: 0xF6 / 255)
        static let violetLight = Color(red: 0xC4 / 255, green: 0xB5 / 255, blue: 0xFD / 255)
        static let cyanLight = Color(red: 0xA5 / 255, green: 0xF3 / 255, blue: 0xFC / 255)
        static let green = Color(red: 0x34 / 255, green: 0xD3 / 255, blue: 0x99 / 255)
        static let greenLight = Color(red: 0x86 / 255, green: 0xEF / 255, blue: 0xAC / 255)

        static let panelTop = Color(red: 26 / 255, green: 36 / 255, blue: 64 / 255)
        static let panelBottom = Color(red: 10 / 255, green: 14 / 255, blue: 28 / 255)
        static let panelStroke = Color(red: 160 / 255, green: 200 / 255, blue: 1).opacity(0.28)
        static let cardFill = Color.white.opacity(0.055)
        static let cardStroke = Color(red: 140 / 255, green: 170 / 255, blue: 1).opacity(0.16)
        static let insetFill = Color.black.opacity(0.28)
        static let track = Color.white.opacity(0.08)

        static let textPrimary = Color(red: 0xEE / 255, green: 0xF3 / 255, blue: 1)
        /// 在面板底色上约 7:1，正文辅助文字用。
        static let textSecondary = Color(red: 0x9A / 255, green: 0xA7 / 255, blue: 0xC7 / 255)
        /// 在面板底色上约 4.6:1，坐标轴与说明用。
        static let textTertiary = Color(red: 0x80 / 255, green: 0x8C / 255, blue: 0xAE / 255)

        /// 冷 → 暖 → 热，用于温度仪表、曲线与滑块轨道。
        static let heatGradient = Gradient(colors: [cool, warm, hot])

        static func tint(for band: TemperatureBand) -> Color {
            switch band {
            case .normal: cool
            case .medium: warm
            case .hot: hot
            }
        }

        enum Radius {
            static let panel: CGFloat = 18
            static let card: CGFloat = 12
            static let control: CGFloat = 10
        }
    }

    enum Layout {
        static let panelWidth: CGFloat = 360
        static let cardRadius: CGFloat = 12
        static let rowRadius: CGFloat = 8
        static let badgeRadius: CGFloat = 6
        static let cardFill = Color.primary.opacity(0.04)
        static let cardStroke = Color.primary.opacity(0.08)
        static let stepCircleDiameter: CGFloat = 24
        static let stepConnectorThickness: CGFloat = 2
        static let swatchDiameter: CGFloat = 20
        static let swatchRingWidth: CGFloat = 2
        static let swatchRingInset: CGFloat = 3.5
    }

    enum Anim {
        /// State changes and general UI feedback.
        static let spring = Animation.spring(response: 0.3, dampingFraction: 0.7)
        /// Hover and press micro-interactions.
        static let hover = Animation.spring(response: 0.2, dampingFraction: 0.7)
        /// Content that moves or resizes (lists, reveals).
        static let content = Animation.spring(duration: 0.35, bounce: 0.15)
        /// Conditional-row reveals in settings.
        static let smooth = Animation.smooth(duration: 0.25)
        static let easeOut = Animation.easeOut(duration: 0.2)
        /// Popover mode/content transitions.
        static let mode = Animation.spring(response: 0.28, dampingFraction: 0.86)
        /// Numeric content transitions (counters, RPM readouts).
        static let value = Animation.default
        /// The curve preview's live marker easing between ticks.
        static let liveMarker = Animation.easeOut(duration: 0.28)
        /// Decorative pulse rings; call sites add `repeatForever`.
        static let pulse = Animation.easeOut(duration: 1.3)
    }
}

/// The recurring card chrome: a rounded fill with a hairline stroke border,
/// applied as a background so each site keeps its exact radius and colors.
private struct CardChrome: ViewModifier {
    let radius: CGFloat
    let fill: Color
    let stroke: Color

    func body(content: Content) -> some View {
        content.background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(stroke, lineWidth: 1)
                )
        )
    }
}

/// 仪表盘面板底色：深蓝渐变，顶部一团随温度档位着色的静态光晕。
struct HUDPanelBackground: View {
    var glow: Color = Theme.HUD.cool

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.HUD.panelTop, Theme.HUD.panelBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [glow.opacity(0.22), glow.opacity(0)],
                center: UnitPoint(x: 0.3, y: 0),
                startRadius: 0,
                endRadius: 280
            )
        }
        .ignoresSafeArea()
    }
}

extension View {
    func cardChrome(radius: CGFloat, fill: Color, stroke: Color) -> some View {
        modifier(CardChrome(radius: radius, fill: fill, stroke: stroke))
    }

    /// 仪表盘玻璃卡片。
    func hudCard(radius: CGFloat = Theme.HUD.Radius.card) -> some View {
        cardChrome(radius: radius, fill: Theme.HUD.cardFill, stroke: Theme.HUD.cardStroke)
    }

    /// 仪表盘内嵌区域（图表底板等），比卡片更暗一层。
    func hudInset(radius: CGFloat = Theme.HUD.Radius.card) -> some View {
        cardChrome(radius: radius, fill: Theme.HUD.insetFill, stroke: Theme.HUD.cardStroke)
    }

    @ViewBuilder
    func prominentActionStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }
}
