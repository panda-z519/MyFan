import MyFanCore
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings: AppSettingsStore
    @ObservedObject private var monitor: FanMonitor
    @ObservedObject private var helperService: HelperCommandService
    @ObservedObject private var systemStats: SystemStatsMonitor
    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var updateManager = UpdateManager.shared

    init(model: AppModel) {
        self.model = model
        _settings = ObservedObject(initialValue: model.settings)
        _monitor = ObservedObject(initialValue: model.monitor)
        _helperService = ObservedObject(initialValue: model.helperService)
        _systemStats = ObservedObject(initialValue: model.systemStats)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            identityHeader
            OverheatBanner(model: model)
            UpdateCard(manager: updateManager)
            hero
            if showsMetricStrip {
                metricStrip
            }
            if monitor.snapshot.isFanless {
                fanlessNotice
            } else {
                controlBar
                if showsHelperBanner {
                    helperBanner
                        .transition(bannerTransition)
                }
                if model.controlContested {
                    StatusBanner(
                        severity: .warning,
                        icon: .warning,
                        message: "banner.contested".localized
                    )
                    .transition(bannerTransition)
                }
                modeContent
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            footer
        }
        .padding(16)
        .frame(width: Theme.Layout.panelWidth)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Theme.HUD.textPrimary)
        .background(HUDPanelBackground(glow: temperatureTint))
        .environment(\.colorScheme, .dark)
        .tint(Theme.HUD.cool)
        .animation(Theme.Anim.mode, value: settings.controlMode)
        .animation(Theme.Anim.mode, value: model.controlContested)
        .animation(Theme.Anim.mode, value: model.curveSuspended)
        .animation(Theme.Anim.mode, value: helperService.state)
        .animation(Theme.Anim.mode, value: monitor.snapshot.isFanless)
        .animation(Theme.Anim.content, value: temperatureBand)
        .id(localization.language)
    }

    private var bannerTransition: AnyTransition {
        .move(edge: .top).combined(with: .opacity)
    }

    private var identityHeader: some View {
        HStack(spacing: 10) {
            MyFanIcon(.fan, size: 18)
                .foregroundStyle(Color.black.opacity(0.8))
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [temperatureTint, temperatureBand == .normal ? Theme.HUD.violet : Theme.HUD.hot],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(color: temperatureTint.opacity(0.45), radius: 9)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text("MyFan")
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.HUD.textSecondary)
            }

            Spacer(minLength: 0)

            if !monitor.snapshot.isFanless {
                HUDStatusPill(title: helperService.state.localizedTitle, tint: helperPillTint)
            }
        }
    }

    private var hero: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(spacing: 4) {
                TemperatureGauge(
                    celsius: monitor.snapshot.temperatureCelsius,
                    unit: settings.temperatureUnit,
                    band: temperatureBand,
                    diameter: monitor.snapshot.isFanless ? 150 : 140
                )
                if let thermalBreakdown {
                    Text(thermalBreakdown)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(Theme.HUD.textSecondary)
                        .lineLimit(1)
                        .help("popover.temperature.breakdown_help".localized)
                }
            }
            if !monitor.snapshot.isFanless, !monitor.snapshot.fans.isEmpty {
                VStack(spacing: 8) {
                    ForEach(monitor.snapshot.fans, id: \.index) { fan in
                        FanCard(fan: fan, fallbackRPMText: fanFallbackRPMText, tint: temperatureTint)
                    }
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: monitor.snapshot.isFanless ? .center : .leading)
    }

    /// “CPU 52° · GPU 50°”: the gauge shows the hotter of the two.
    private var thermalBreakdown: String? {
        let unit = settings.temperatureUnit
        let parts = [
            monitor.snapshot.cpuTemperatureCelsius.map {
                "popover.temperature.cpu".localized(AppFormatters.temperature($0, unit: unit))
            },
            monitor.snapshot.gpuTemperatureCelsius.map {
                "popover.temperature.gpu".localized(AppFormatters.temperature($0, unit: unit))
            },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 只显示已在菜单栏启用的系统模块：电池模块独立运行，也应计入显示判断。
    static func shouldShowMetricStrip(
        showsCPU: Bool,
        showsMemory: Bool,
        showsNetwork: Bool,
        showsBattery: Bool,
        hasBattery: Bool
    ) -> Bool {
        showsCPU || showsMemory || showsNetwork || (showsBattery && hasBattery)
    }

    private var showsMetricStrip: Bool {
        Self.shouldShowMetricStrip(
            showsCPU: settings.showsCPUModule,
            showsMemory: settings.showsMemoryModule,
            showsNetwork: settings.showsNetworkModule,
            showsBattery: settings.showsBatteryModule,
            hasBattery: BatteryMonitor.hasBattery
        )
    }

    /// 迷你图和菜单栏模块一样受“性能模式”与“减少动态效果”约束。
    private var chartsAnimate: Bool {
        settings.performanceMode == .full && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var metricStrip: some View {
        HStack(spacing: 8) {
            if settings.showsCPUModule {
                MiniMetricCard(
                    title: "system.cpu".localized,
                    value: systemStats.snapshot.cpuPercent.map(AppFormatters.percent) ?? "--",
                    history: systemStats.cpuHistory,
                    peak: 100,
                    color: Theme.HUD.violetLight,
                    lineColor: Theme.HUD.violet,
                    tickSeconds: settings.controlTickSeconds,
                    animated: chartsAnimate
                )
            }
            if settings.showsMemoryModule {
                MiniMetricCard(
                    title: "system.memory".localized,
                    value: systemStats.snapshot.memoryPercent.map(AppFormatters.percent) ?? "--",
                    history: systemStats.memoryHistory,
                    peak: 100,
                    color: Theme.HUD.cyanLight,
                    lineColor: Theme.HUD.cool,
                    tickSeconds: settings.controlTickSeconds,
                    animated: chartsAnimate
                )
            }
            if settings.showsNetworkModule {
                MiniMetricCard(
                    title: "system.network".localized,
                    value: AppFormatters.byteRate(systemStats.snapshot.downloadBytesPerSecond),
                    history: systemStats.downloadHistory,
                    peak: max(systemStats.downloadHistory.max() ?? 0, 64 * 1024) * 1.15,
                    color: Theme.HUD.greenLight,
                    lineColor: Theme.HUD.green,
                    tickSeconds: settings.controlTickSeconds,
                    animated: chartsAnimate
                )
            }
            if settings.showsBatteryModule, BatteryMonitor.hasBattery {
                BatteryMiniCard(battery: BatteryMonitor.shared)
            }
        }
    }

    private var fanlessNotice: some View {
        StatusBanner(
            severity: .info,
            icon: .leaf,
            message: "banner.fanless".localized
        )
    }

    private var controlBar: some View {
        HStack(spacing: 8) {
            HUDSegmentedControl(
                selection: $settings.controlMode,
                segments: [
                    .init(value: .manual, title: FanControlMode.manual.label, tint: Theme.HUD.violet),
                    .init(value: .curve, title: FanControlMode.curve.label, tint: Theme.HUD.cool),
                ],
                isDisabled: model.isWriting
            )
            .accessibilityLabel("popover.mode".localized)

        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var modeContent: some View {
        switch settings.controlMode {
        case .manual:
            manualContent
                .transition(.opacity.combined(with: .move(edge: .top)))
        case .curve:
            curveContent
                .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private var manualContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("popover.target".localized)
                    .foregroundStyle(Theme.HUD.textSecondary)
                Spacer()
                Text("\(AppFormatters.percent(model.manualDisplayPercent)) / \(AppFormatters.approximateRPM(model.manualTargetRPM))")
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                    .contentTransition(.numericText())
                    .animation(Theme.Anim.value, value: model.manualDisplayPercent)
            }
            .font(.callout)

            ManualPresetPicker(
                percent: $settings.manualPercent,
                range: model.manualPercentRange,
                isSystemControl: !model.isManualControlActive,
                isDisabled: !helperService.isReady,
                compact: true,
                selectSystem: { model.selectSystemPreset() },
                applyManual: { model.takeManualControl(at: $0) }
            )

            ManualPercentSlider(
                value: $settings.manualPercent,
                range: model.manualPercentRange,
                step: 1,
                isDisabled: !helperService.isReady || model.isWriting
            )
            .opacity(model.isManualControlActive ? 1 : 0.58)
            .animation(Theme.Anim.easeOut, value: model.isManualControlActive)
        }
    }

    private var curveContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.curveSuspended {
                StatusBanner(
                    severity: .info,
                    icon: .refresh,
                    message: "banner.curve_suspended".localized,
                    actionTitle: "banner.action.resume_curve".localized,
                    actionDisabled: !helperService.isReady || model.isWriting,
                    action: { model.startCurveRun() }
                )
                .transition(bannerTransition)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("popover.curve_target".localized)
                        .foregroundStyle(Theme.HUD.textSecondary)
                    Spacer()
                    Text(
                        "\(model.effectiveCurveTargetPercent.map(AppFormatters.percent) ?? "--") / \(AppFormatters.approximateRPM(model.curveTargetRPM))"
                    )
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                    .contentTransition(.numericText())
                    .animation(Theme.Anim.value, value: model.effectiveCurveTargetPercent)
                }
                .font(.callout)

                CurvePreview(
                    points: settings.curvePoints,
                    currentTemperature: monitor.snapshot.temperatureCelsius,
                    targetPercent: model.effectiveCurveTargetPercent,
                    percentRange: model.manualPercentRange,
                    isEditingEnabled: !model.isWriting,
                    animatesLiveMarker: true,
                    estimatedRPM: { model.rpmEquivalent(for: $0) },
                    currentRPM: monitor.snapshot.fan?.currentRPM,
                    updatePoint: { settings.updateCurvePoint($0) },
                    addPoint: { temperature, percent in
                        settings.addCurvePoint(temperatureCelsius: temperature, percent: percent)
                    },
                    deletePoint: { settings.removeCurvePoint(id: $0) },
                    canDeletePoints: settings.curvePoints.count > 2
                )
                .frame(height: 168)
                .clipped()
            }
            .padding(10)
            .hudInset()
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            footerButton(icon: .settings, title: "popover.settings".localized) {
                model.openSettings()
            }
            footerButton(icon: .info, title: "popover.about.short".localized, help: "popover.about".localized) {
                AboutWindowController.shared.showAbout()
            }
            footerButton(
                icon: .power,
                title: "popover.quit.short".localized,
                help: "popover.quit".localized,
                isDestructive: true
            ) {
                model.quit()
            }
        }
        .padding(.top, 12)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.HUD.cardStroke)
                .frame(height: 1)
        }
    }

    private func footerButton(
        icon: MyFanGlyph,
        title: String,
        help: String? = nil,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, glyph: icon)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(HUDButtonStyle(tint: Theme.HUD.textSecondary, isDestructive: isDestructive))
        .help(help ?? title)
        .accessibilityLabel(help ?? title)
    }

    private var fanFallbackRPMText: String? {
        settings.controlMode == .curve ? AppFormatters.approximateRPM(model.curveTargetRPM) : nil
    }

    private var helperPillTint: Color {
        switch helperService.state {
        case .ready: Theme.HUD.green
        case .needsApproval, .stale: Theme.HUD.warm
        case .needsAuthorization, .unknown: Theme.HUD.textSecondary
        case .reloading: Theme.HUD.cool
        case .unavailable, .failed: Theme.HUD.hot
        }
    }

    private var temperatureBand: TemperatureBand {
        settings.visualRules.band(for: monitor.snapshot.temperatureCelsius)
    }

    private var subtitle: String {
        let chip = monitor.snapshot.chip
        if monitor.snapshot.isFanless {
            return chip
        }
        let count = monitor.snapshot.fanCount
        guard count > 0 else { return chip }
        return count == 1
            ? "popover.subtitle.one_fan".localized(chip)
            : "popover.subtitle.fans".localized(chip, count)
    }

    private var temperatureTint: Color {
        Theme.HUD.tint(for: temperatureBand)
    }

    private var showsHelperBanner: Bool {
        HelperApprovalNotice.showsBanner(
            state: helperService.state,
            fanControlAvailable: !monitor.snapshot.isFanless
        )
    }

    private var helperBanner: some View {
        StatusBanner(
            severity: helperBannerSeverity,
            icon: helperBannerIcon,
            message: helperService.statusSummary,
            showsProgress: helperService.isRecovering || helperService.state == .unknown,
            actionTitle: helperBannerActionTitle,
            actionDisabled: model.isWriting,
            action: helperBannerAction
        )
    }

    private var helperBannerAction: (() -> Void)? {
        switch helperService.state {
        case .unknown, .ready, .reloading:
            return nil
        case .needsApproval, .needsAuthorization:
            return { model.showFanControlGuide() }
        case .stale, .unavailable, .failed:
            return { model.authorizeHelper() }
        }
    }

    private var helperBannerSeverity: StatusBanner.Severity {
        switch helperService.state {
        case .failed:
            return .error
        case .stale, .unavailable:
            return .warning
        case .unknown, .ready, .reloading, .needsApproval, .needsAuthorization:
            return .info
        }
    }

    private var helperBannerIcon: MyFanGlyph {
        switch helperService.state {
        case .needsApproval:
            return .shieldWait
        case .failed:
            return .shieldAlert
        default:
            return .shield
        }
    }

    private var helperBannerActionTitle: String? {
        switch helperService.state {
        case .unknown, .ready, .reloading:
            return nil
        case .needsApproval:
            return "banner.action.show_me_how".localized
        case .needsAuthorization:
            return "banner.action.set_up".localized
        case .stale, .unavailable, .failed:
            return "banner.action.fix".localized
        }
    }
}

struct StatusBanner: View {
    enum Severity {
        case info
        case warning
        case error

        var tint: Color {
            switch self {
            case .info: return Theme.HUD.cool
            case .warning: return Theme.HUD.warm
            case .error: return Theme.HUD.hot
            }
        }
    }

    let severity: Severity
    let icon: MyFanGlyph
    let message: String
    var showsProgress = false
    var actionTitle: String?
    var actionDisabled = false
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            if showsProgress {
                ProgressView()
                    .controlSize(.small)
            } else {
                MyFanIcon(icon, size: 15)
                    .foregroundStyle(severity.tint)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(Theme.HUD.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .buttonStyle(.borderless)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(severity.tint)
                        .disabled(actionDisabled)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .cardChrome(
            radius: Theme.HUD.Radius.card,
            fill: severity.tint.opacity(0.1),
            stroke: severity.tint.opacity(0.32)
        )
    }
}
