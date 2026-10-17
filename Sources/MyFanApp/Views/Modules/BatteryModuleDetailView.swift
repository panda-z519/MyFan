import MyFanCore
import SwiftUI

/// 电池详情弹窗（固定深色 HUD）：电量环、状态、时间、健康度、循环次数、
/// 温度与适配器功率。读不到的字段显示“不可用”。
struct BatteryModuleDetailView: View {
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var settings: AppSettingsStore

    private var snapshot: BatterySnapshot? { battery.snapshot }

    private var tint: Color {
        BatteryColorResolver.hudTint(percent: snapshot?.percent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModuleDetailHeader(icon: headerIcon, title: "system.battery".localized, tint: tint) {
                StatusPill(text: stateText, tint: tint)
            }

            HStack(spacing: 14) {
                BatteryLevelRing(percent: snapshot?.percent, tint: tint)
                    .frame(width: 96, height: 96)

                VStack(alignment: .leading, spacing: 4) {
                    Text(timeTitle)
                        .font(.caption)
                        .foregroundStyle(Theme.HUD.textSecondary)
                    Text(timeValue)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    BatteryGlyph(
                        percent: snapshot?.percent,
                        isCharging: snapshot?.state == .charging,
                        fill: tint,
                        outline: Theme.HUD.textSecondary,
                        width: 34,
                        height: 15
                    )
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .hudInset(radius: 10)

            ModuleCard {
                ModuleInfoRow(label: "module.battery.health".localized, value: healthText)
                ModuleInfoRow(label: "module.battery.capacity".localized, value: capacityText)
                ModuleInfoRow(label: "module.battery.cycles".localized, value: cyclesText)
                ModuleInfoRow(
                    label: "module.battery.temperature".localized,
                    value: AppFormatters.temperaturePrecise(snapshot?.temperatureCelsius, unit: settings.temperatureUnit)
                )
                ModuleInfoRow(label: "module.battery.adapter".localized, value: adapterText)
            }
        }
        .padding(14)
        .frame(width: 300)
        .foregroundStyle(Theme.HUD.textPrimary)
        .background(HUDPanelBackground(glow: tint))
        .environment(\.colorScheme, .dark)
        // 打开时补读一次，保证看到的是最新值（不改变刷新节奏）。
        .onAppear { battery.refresh() }
    }

    // MARK: - 文案

    private var headerIcon: MyFanGlyph {
        if snapshot?.state == .charging { return .batteryCharging }
        switch BatteryRules.levelBand(forPercent: snapshot?.percent) {
        case .low: return .batteryLow
        case .medium: return .batteryHalf
        case .normal: return .battery
        }
    }

    private var stateText: String {
        guard let snapshot else { return BatteryFormatters.unavailable }
        return BatteryFormatters.stateLabel(snapshot.state)
    }

    private var timeTitle: String {
        snapshot?.state == .charging
            ? "module.battery.time_to_full".localized
            : "module.battery.time_remaining".localized
    }

    private var timeValue: String {
        guard let snapshot else { return BatteryFormatters.unavailable }
        switch snapshot.state {
        case .charged:
            return "module.battery.state.charged".localized
        case .pluggedNotCharging:
            return "module.battery.time.on_power".localized
        case .charging, .discharging:
            return BatteryFormatters.duration(minutes: snapshot.relevantMinutes)
                ?? "module.battery.time.estimating".localized
        }
    }

    private var healthText: String {
        snapshot?.healthPercent.map { AppFormatters.percent($0) } ?? BatteryFormatters.unavailable
    }

    private var capacityText: String {
        guard let full = snapshot?.fullChargeCapacity, let design = snapshot?.designCapacity else {
            return BatteryFormatters.unavailable
        }
        return "\(full) / \(design) mAh"
    }

    private var cyclesText: String {
        snapshot?.cycleCount.map(String.init) ?? BatteryFormatters.unavailable
    }

    private var adapterText: String {
        guard let snapshot else { return BatteryFormatters.unavailable }
        if snapshot.state == .discharging {
            return "module.battery.adapter.none".localized
        }
        return snapshot.adapterWatts.map { String(format: "%.0f W", $0) } ?? BatteryFormatters.unavailable
    }
}

/// 大号电量环：轨道 + 按电量的圆弧，中间是百分比。
private struct BatteryLevelRing: View {
    let percent: Double?
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.HUD.track, lineWidth: 9)
            Circle()
                .trim(from: 0, to: min(1, max(0, (percent ?? 0) / 100)))
                .stroke(
                    AngularGradient(colors: [tint.opacity(0.55), tint], center: .center),
                    style: StrokeStyle(lineWidth: 9, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(0.45), radius: 6)
            Text(BatteryFormatters.percent(percent))
                .font(.system(size: 24, weight: .bold, design: .monospaced))
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 12)
        }
        .animation(Theme.Anim.content, value: percent)
        .accessibilityElement(children: .combine)
    }
}

private struct StatusPill: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.callout.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule(style: .continuous).fill(tint.opacity(0.16)))
            .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.35), lineWidth: 1))
    }
}
