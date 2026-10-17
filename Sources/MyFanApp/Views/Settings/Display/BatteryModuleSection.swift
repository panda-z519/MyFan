import SwiftUI

/// 电池模块设置卡片：示例预览、台式 Mac 的不可用说明，以及着色方式。
/// 电池变化很慢，预览用固定示例值，不需要模拟器逐秒驱动。
struct BatteryModuleSection: View {
    @ObservedObject var settings: AppSettingsStore

    var body: some View {
        SettingsSurface(icon: .battery, title: "settings.display.module_battery".localized) {
            SimulatedPreviewCapsule {
                HStack(spacing: SimulatedModulesBarPreview.separateItemGap) {
                    ForEach(Self.samples, id: \.percent) { sample in
                        BatteryModuleSegment(
                            percent: sample.percent,
                            isCharging: sample.isCharging,
                            mode: settings.batteryColorMode
                        )
                        .frame(height: 22)
                    }
                }
            }

            if BatteryMonitor.hasBattery {
                HiddenModuleHint(isShown: settings.showsBatteryModule)
            } else {
                BatteryUnavailableNotice()
            }

            SettingsDivider()

            SettingsGroupHeader(
                title: "settings.display.modules.color".localized,
                caption: "settings.display.battery.color.caption".localized
            )

            OptionTilePicker(
                options: BatteryColorMode.allCases,
                selection: $settings.batteryColorMode,
                label: \.localizedName
            ) { mode in
                HStack(spacing: 6) {
                    BatteryModuleSegment(percent: 15, isCharging: false, mode: mode)
                    BatteryModuleSegment(percent: 82, isCharging: true, mode: mode)
                }
            }

            Text("settings.display.battery.refresh_note".localized)
                .font(.caption)
                .foregroundStyle(Theme.HUD.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .animation(Theme.Anim.smooth, value: settings.batteryColorMode)
    }

    /// 低、中、高三档各一个示例，充电状态带闪电。
    private static let samples: [(percent: Double, isCharging: Bool)] = [
        (12, false),
        (38, false),
        (86, true),
    ]
}

/// 没有内置电池（台式 Mac）时的说明。
private struct BatteryUnavailableNotice: View {
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            MyFanIcon(.battery, size: 14)
                .foregroundStyle(Theme.HUD.warm)
            VStack(alignment: .leading, spacing: 2) {
                Text("settings.display.battery.unavailable.title".localized)
                    .font(.callout.weight(.semibold))
                Text("settings.display.battery.unavailable.detail".localized)
                    .font(.caption)
                    .foregroundStyle(Theme.HUD.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.HUD.warm.opacity(0.1))
        )
    }
}

/// 模块总览里的电池预览：模块已开启时显示真实读数，否则显示示例值。
struct LiveBatteryModulePreview: View {
    @ObservedObject var settings: AppSettingsStore
    @ObservedObject private var battery = BatteryMonitor.shared

    var body: some View {
        BatteryModuleSegment(
            percent: battery.snapshot?.percent ?? 76,
            isCharging: battery.snapshot?.state == .charging,
            mode: settings.batteryColorMode,
            compact: settings.usesCompactModules
        )
        .frame(height: 22)
    }
}
