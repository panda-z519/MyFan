import SwiftUI

struct GeneralSettingsTab: View {
    @ObservedObject var settings: AppSettingsStore
    @ObservedObject var loginManager: LaunchAtLoginManager
    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var updateManager = UpdateManager.shared

    let setLaunchAtLogin: (Bool) -> Void
    var onShowWelcome: () -> Void = {}

    var body: some View {
        SettingsPane {
            SettingsSurface(icon: .general, title: "settings.general.title".localized) {
                SettingsRow(title: "settings.general.temperature".localized, icon: .temperature) {
                    Picker("settings.general.temperature_unit".localized, selection: $settings.temperatureUnit) {
                        ForEach(TemperatureUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }

                SettingsDivider()

                SettingsRow(title: "settings.general.language".localized, icon: .globe) {
                    Picker("settings.general.language".localized, selection: $localization.language) {
                        Text("English").tag("en")
                        Text("Español").tag("es")
                        Text("简体中文").tag("zh-Hans")
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }

                SettingsDivider()

                performanceModeSection

                SettingsDivider()

                SettingsToggleRow(
                    title: "settings.general.launch_at_login".localized,
                    subtitle: "settings.general.launch_at_login.caption".localized,
                    icon: .power,
                    isOn: Binding(
                        get: { loginManager.isEnabled },
                        set: { setLaunchAtLogin($0) }
                    )
                )

                SettingsDivider()

                SettingsToggleRow(
                    title: "settings.general.restore_on_quit".localized,
                    subtitle: "settings.general.restore_on_quit.caption".localized,
                    icon: .undo,
                    isOn: $settings.restoreAutomaticOnQuit
                )

                SettingsDivider()

                SettingsToggleRow(
                    title: "settings.general.auto_updates".localized,
                    subtitle: "settings.general.auto_updates.caption".localized,
                    icon: .sync,
                    isOn: Binding(
                        get: { updateManager.autoCheckEnabled },
                        set: { updateManager.setAutoCheckEnabled($0) }
                    )
                )

                SettingsDivider()

                updatesRow

                SettingsDivider()

                SettingsRow(title: "welcome.title".localized, icon: .sparkle) {
                    Button("welcome.reopen".localized, action: onShowWelcome)
                }
            }
        }
    }

    private var updatesRow: some View {
        SettingsRow(
            title: "settings.general.updates".localized,
            subtitle: updatesSubtitle,
            icon: .update,
            trailingWidth: 170
        ) {
            updatesControl
        }
    }

    private var updatesSubtitle: String {
        switch updateManager.phase {
        case .idle:
            let version =
                Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                ?? "—"
            return "settings.general.updates.current".localized(version)
        case .available(let version):
            return "settings.general.updates.available".localized(version)
        case .readyToInstall(let version):
            return version.isEmpty
                ? "settings.general.updates.ready.unknown".localized
                : "settings.general.updates.ready".localized(version)
        case .downloading:
            return "settings.general.updates.downloading".localized
        case .installing:
            return "settings.general.updates.installing".localized
        case .failed:
            return "settings.general.updates.failed".localized
        }
    }

    @ViewBuilder
    private var updatesControl: some View {
        switch updateManager.phase {
        case .idle:
            switch updateManager.manualCheckStatus {
            case .checking:
                ProgressView()
                    .controlSize(.small)
            case .upToDate:
                Label(
                    "settings.general.updates.up_to_date".localized,
                    glyph: .checkCircle,
                    size: 12
                )
                .font(.caption)
                .foregroundStyle(Theme.HUD.textSecondary)
            case .idle:
                Button("settings.general.updates.check_now".localized) {
                    updateManager.checkForUpdatesManually()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        case .available:
            VStack(alignment: .trailing, spacing: 4) {
                Button("settings.general.updates.install".localized) {
                    updateManager.installPendingUpdate()
                }
                .prominentActionStyle()
                .controlSize(.small)

                if updateManager.releasePageURL != nil {
                    Button {
                        updateManager.openReleasePage()
                    } label: {
                        Text("settings.general.updates.release_notes".localized)
                            .font(.caption2)
                            .foregroundStyle(Theme.HUD.textSecondary)
                            .underline()
                    }
                    .buttonStyle(.plain)
                }
            }
        case .readyToInstall:
            Button("settings.general.updates.install".localized) {
                updateManager.installNow()
            }
            .prominentActionStyle()
            .controlSize(.small)
        case .downloading, .installing:
            ProgressView()
                .controlSize(.small)
        case .failed:
            Button("settings.general.updates.retry".localized) {
                updateManager.retryPendingUpdate()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var performanceModeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                MyFanIcon(.gauge, size: 17)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22, alignment: .center)
                Text("settings.general.performance".localized)
                    .font(.callout.weight(.semibold))
            }

            HStack(spacing: 10) {
                ForEach(PerformanceMode.allCases) { mode in
                    PerformanceModeCard(
                        mode: mode,
                        isSelected: settings.performanceMode == mode
                    ) {
                        settings.performanceMode = mode
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// One selectable performance-mode card: icon, name, and a one-line promise,
/// so the choice reads at a glance instead of as a bare segmented control.
private struct PerformanceModeCard: View {
    let mode: PerformanceMode
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    MyFanIcon(mode.glyph, size: 17)
                        .foregroundStyle(tint)
                        .frame(width: 30, height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(tint.opacity(isSelected ? 0.22 : 0.12))
                                .shadow(color: tint.opacity(isSelected ? 0.4 : 0), radius: 6)
                        )
                    Text(mode.localizedName)
                        .font(.callout.weight(.semibold))
                    Spacer(minLength: 0)
                    MyFanIcon(isSelected ? .radioOn : .radioOff, size: 16)
                        .foregroundStyle(isSelected ? tint : Color.secondary.opacity(0.5))
                }

                Text(mode.localizedCaption)
                    .font(.caption)
                    .foregroundStyle(Theme.HUD.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? tint.opacity(0.1) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? tint.opacity(0.6) : Color.primary.opacity(0.08),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(Theme.Anim.hover, value: isSelected)
        .accessibilityLabel(mode.localizedName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// 每种模式的强调色：节能用绿色，完整用琥珀色；选中时卡片边框与单选点也跟着着色。
    private var tint: Color {
        switch mode {
        case .efficient: return Theme.HUD.green
        case .full: return Theme.HUD.warm
        }
    }
}
