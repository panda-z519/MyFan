import MyFanCore
import SwiftUI

/// 270° 环形温度仪表：冷 → 暖 → 热渐变弧，中心显示温度与档位。
struct TemperatureGauge: View {
    let celsius: Double?
    let unit: TemperatureUnit
    let band: TemperatureBand
    var diameter: CGFloat = 140

    /// 仪表刻度覆盖的温度范围（°C）。
    static let scale: ClosedRange<Double> = 30...100
    private static let sweep: Double = 0.75

    var body: some View {
        ZStack {
            arc(to: Self.sweep)
                .stroke(Theme.HUD.track, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(135))

            arc(to: Self.sweep * fraction)
                .stroke(
                    AngularGradient(
                        gradient: Theme.HUD.heatGradient,
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360 * Self.sweep)
                    ),
                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                )
                .rotationEffect(.degrees(135))
                .shadow(color: tint.opacity(0.55), radius: 6)
                .animation(Theme.Anim.value, value: fraction)

            ForEach(0..<5) { index in
                Capsule()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 1.5, height: 6)
                    .offset(y: -(diameter / 2 - 2))
                    .rotationEffect(.degrees(-135 + Double(index) * 67.5))
            }

            VStack(spacing: 2) {
                temperatureText
                    .foregroundStyle(band == .normal ? Theme.HUD.textPrimary : tint)
                    .contentTransition(.numericText())
                    .animation(Theme.Anim.value, value: celsius)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text("popover.temperature.caption".localized(band.localizedName))
                    .font(.caption)
                    .foregroundStyle(Theme.HUD.textSecondary)
            }
            .padding(.horizontal, 18)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .combine)
    }

    private var tint: Color { Theme.HUD.tint(for: band) }

    /// 大号数字 + 小号“°C/°F”。
    private var temperatureText: Text {
        guard let celsius else {
            return Text(AppFormatters.temperaturePrecise(nil, unit: unit))
                .font(.system(size: 18, weight: .semibold, design: .rounded))
        }
        let number = Text(String(format: "%.1f", unit.convert(celsius: celsius)))
            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
        let suffix = Text("°\(unit.suffix)")
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundColor(Theme.HUD.textSecondary)
        return Text("\(number)\(suffix)")
    }

    /// 从 3 点钟方向起画的弧，调用处统一旋转 135° 到左下起点，
    /// 这样角度渐变的 0° 恰好落在弧的起点。
    private func arc(to end: Double) -> some Shape {
        Circle()
            .inset(by: 5)
            .trim(from: 0, to: max(0.001, end))
    }

    private var fraction: Double {
        guard let celsius else { return 0 }
        let span = Self.scale.upperBound - Self.scale.lowerBound
        return max(0, min(1, (celsius - Self.scale.lowerBound) / span))
    }
}

extension TemperatureBand {
    var localizedName: String {
        switch self {
        case .normal: "settings.display.normal".localized
        case .medium: "settings.display.medium".localized
        case .hot: "settings.display.hot".localized
        }
    }
}

/// 单个风扇读数卡片：名称、占最大转速百分比、RPM 与进度条。
struct FanCard: View {
    let fan: FanInfo
    var fallbackRPMText: String?
    var tint: Color = Theme.HUD.cool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(fan.name ?? "popover.fan_fallback".localized(fan.index + 1))
                Spacer(minLength: 4)
                if let fraction {
                    Text(AppFormatters.percent(fraction * 100))
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.HUD.textSecondary)

            Text(rpmText)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.HUD.textPrimary)
                .contentTransition(.numericText())
                .animation(Theme.Anim.value, value: fan.currentRPM)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            HUDProgressBar(fraction: fraction ?? 0, colors: [Theme.HUD.cool, tint == Theme.HUD.cool ? Theme.HUD.violet : tint])

            // 风扇物理加速需要几秒：先把目标显示出来，用户能立刻看到操作已生效。
            // 这一行始终占位、只切换透明度，避免卡片和整个弹出面板的高度跳动。
            Text(targetText ?? " ")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.HUD.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .opacity(targetText == nil ? 0 : 1)
                .animation(Theme.Anim.easeOut, value: targetText == nil)
                .accessibilityHidden(targetText == nil)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard()
        .accessibilityElement(children: .combine)
    }

    /// 目标与实际相差明显时才显示，转速到位后自动隐藏。
    private var targetText: String? {
        guard let target = fan.targetRPM, let current = fan.currentRPM, abs(target - current) > 150 else { return nil }
        let text = "popover.fan.target".localized(AppFormatters.rpm(target))
        // 风扇从停转启动时固件会先等 2–3 秒再缓慢加速，提示用户这是正常的。
        return current < 100 && target > 0 ? text + " · " + "popover.fan.starting".localized : text
    }

    private var rpmText: String {
        if fan.currentRPM == nil, let fallbackRPMText { return fallbackRPMText }
        return AppFormatters.rpm(fan.currentRPM)
    }

    private var fraction: Double? {
        guard let current = fan.currentRPM, let max = fan.maxRPM, max > 0 else { return nil }
        return Swift.max(0, Swift.min(1, current / max))
    }
}

/// 发光渐变进度条。
struct HUDProgressBar: View {
    let fraction: Double
    var colors: [Color] = [Theme.HUD.cool, Theme.HUD.violet]
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.HUD.track)
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: proxy.size.width * max(0, min(1, fraction)))
                    .shadow(color: (colors.first ?? Theme.HUD.cool).opacity(0.5), radius: 4)
                    .animation(Theme.Anim.value, value: fraction)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// 小号状态胶囊：圆点 + 文案。
struct HUDStatusPill: View {
    let title: String
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
                .shadow(color: tint, radius: 3)
            Text(title)
                .lineLimit(1)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(tint.opacity(0.1)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 1))
    }
}

/// 发光分段控件：每段可以有自己的强调色。
struct HUDSegmentedControl<Value: Hashable>: View {
    struct Segment {
        let value: Value
        let title: String
        let tint: Color
    }

    @Binding var selection: Value
    let segments: [Segment]
    var isDisabled = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(segments, id: \.value) { segment in
                let isSelected = segment.value == selection
                Button {
                    selection = segment.value
                } label: {
                    Text(segment.title)
                        .font(.callout.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.black.opacity(0.85) : Theme.HUD.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [segment.tint, segment.tint.opacity(0.75)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .shadow(color: segment.tint.opacity(0.45), radius: 8)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: Theme.HUD.Radius.control + 2, style: .continuous)
                .fill(Color.black.opacity(0.35))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.HUD.Radius.control + 2, style: .continuous)
                        .strokeBorder(Theme.HUD.cardStroke, lineWidth: 1)
                )
        )
        .opacity(isDisabled ? 0.5 : 1)
        .disabled(isDisabled)
        .animation(Theme.Anim.spring, value: selection)
    }
}

/// 玻璃次级按钮：悬停提亮，按下轻微缩小。
struct HUDButtonStyle: ButtonStyle {
    var tint: Color = Theme.HUD.textPrimary
    var isDestructive = false

    func makeBody(configuration: Configuration) -> some View {
        HUDButtonBody(configuration: configuration, tint: isDestructive ? Theme.HUD.hot : tint, isDestructive: isDestructive)
    }

    private struct HUDButtonBody: View {
        let configuration: ButtonStyle.Configuration
        let tint: Color
        let isDestructive: Bool
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.callout)
                .foregroundStyle(isDestructive ? tint.opacity(0.9) : tint)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(minHeight: 30)
                .background(
                    RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous)
                        .fill(Color.white.opacity(isHovered ? 0.1 : 0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous)
                        .strokeBorder(
                            isDestructive ? tint.opacity(0.35) : Theme.HUD.cardStroke,
                            lineWidth: 1
                        )
                )
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(RoundedRectangle(cornerRadius: Theme.HUD.Radius.control, style: .continuous))
                .onHover { hovering in
                    withAnimation(Theme.Anim.easeOut) { isHovered = hovering }
                }
                .animation(Theme.Anim.hover, value: configuration.isPressed)
        }
    }
}

/// 弹出面板里的迷你指标卡：数值 + 走势。
struct MiniMetricCard: View {
    let title: String
    let value: String
    let history: [Double]
    let peak: Double
    let color: Color
    let lineColor: Color
    let tickSeconds: Double
    /// 与菜单栏图表同一开关：只有 Full 模式才逐帧滑动，Efficient 每个周期跳一步。
    var animated = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(Theme.HUD.textSecondary)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            SparklineChart(
                values: history,
                capacity: SystemStatsMonitor.historyCapacity,
                peak: peak,
                color: lineColor,
                fillOpacity: 0.3,
                tickSeconds: tickSeconds,
                animated: animated
            )
            .frame(height: 20)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hudCard(radius: Theme.HUD.Radius.control)
        .accessibilityElement(children: .combine)
    }
}
