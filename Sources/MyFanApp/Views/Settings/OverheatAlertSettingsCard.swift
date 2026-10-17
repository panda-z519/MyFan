import MyFanCore
import SwiftUI

/// “设置 → 安全”里的过热提醒卡片：开关、温度阈值和持续时间。
/// 阈值始终以摄氏度保存，这里按用户选择的温度单位显示。
struct OverheatAlertSettingsCard: View {
    @ObservedObject var settings: AppSettingsStore
    @ObservedObject var overheat: OverheatAlertService

    private static let sustainOptions: [Double] = [10, 20, 30, 60, 120, 300]

    var body: some View {
        SettingsSurface(icon: .temperature, title: "settings.safety.overheat.title".localized) {
            SettingsToggleRow(
                title: "settings.safety.overheat.enabled".localized,
                subtitle: "settings.safety.overheat.caption".localized,
                isOn: $settings.overheatAlertsEnabled
            )

            SettingsDivider()

            SettingsRow(
                title: "settings.safety.overheat.threshold".localized,
                subtitle: "settings.safety.overheat.threshold_caption".localized(
                    AppFormatters.temperature(settings.overheatPolicy.recoveryCelsius, unit: settings.temperatureUnit)
                )
            ) {
                HStack(spacing: 10) {
                    Slider(
                        value: $settings.overheatThresholdCelsius,
                        in: OverheatPolicy.thresholdRange,
                        step: 1
                    )
                    .accessibilityLabel("settings.safety.overheat.threshold".localized)
                    Text(AppFormatters.temperature(settings.overheatThresholdCelsius, unit: settings.temperatureUnit))
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                        .frame(width: 52, alignment: .trailing)
                }
            }
            .disabled(!settings.overheatAlertsEnabled)

            SettingsDivider()

            SettingsRow(title: "settings.safety.overheat.duration".localized) {
                Picker("settings.safety.overheat.duration".localized, selection: $settings.overheatSustainSeconds) {
                    ForEach(Self.sustainOptions, id: \.self) { seconds in
                        Text(durationLabel(seconds)).tag(seconds)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
            .disabled(!settings.overheatAlertsEnabled)

            if settings.overheatAlertsEnabled, overheat.notificationsDenied {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    MyFanIcon(.warning, size: 12)
                    Text("settings.safety.overheat.notifications_denied".localized)
                }
                .font(.caption)
                .foregroundStyle(Theme.HUD.warm)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            overheat.refreshAuthorizationStatus()
        }
    }

    private func durationLabel(_ seconds: Double) -> String {
        let value = Int(seconds)
        return value >= 60
            ? "settings.safety.overheat.minutes".localized(value / 60)
            : "settings.safety.overheat.seconds".localized(value)
    }
}
