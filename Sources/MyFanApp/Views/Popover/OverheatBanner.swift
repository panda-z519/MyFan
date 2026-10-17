import MyFanCore
import SwiftUI

/// 弹出面板顶部的高温横幅：只在过热提醒判定为过热时出现。
/// 附带的“切换到全速”沿用手动档位选择器的同一条写入路径（设置手动百分比后
/// 应用），全速同样遵守“极限范围”安全锁。
struct OverheatBanner: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var overheat: OverheatAlertService
    @ObservedObject private var settings: AppSettingsStore
    @ObservedObject private var monitor: FanMonitor
    @ObservedObject private var helperService: HelperCommandService

    init(model: AppModel) {
        self.model = model
        _overheat = ObservedObject(initialValue: model.overheatAlerts)
        _settings = ObservedObject(initialValue: model.settings)
        _monitor = ObservedObject(initialValue: model.monitor)
        _helperService = ObservedObject(initialValue: model.helperService)
    }

    /// 不过热时不产出任何视图，父级 VStack 也就不会多出一段间距。
    @ViewBuilder
    var body: some View {
        if overheat.isOverheated {
            StatusBanner(
                severity: .error,
                icon: .temperature,
                message: message,
                actionTitle: showsFullSpeedAction ? "overheat.banner.action.full_speed".localized : nil,
                actionDisabled: !helperService.isReady || model.isWriting,
                action: showsFullSpeedAction ? switchToFullSpeed : nil
            )
        }
    }

    /// 当前温度已在下方温度仪表上实时显示，横幅只说明超过了哪个阈值。
    private var message: String {
        "overheat.banner.message".localized(
            AppFormatters.temperature(settings.overheatThresholdCelsius, unit: settings.temperatureUnit)
        )
    }

    private var fullSpeedPercent: Double {
        ManualPreset.full.percent(in: model.manualPercentRange)
    }

    /// 无风扇机型没有可调的东西；已经在手动全速时也不再提示。
    private var showsFullSpeedAction: Bool {
        guard !monitor.snapshot.isFanless else { return false }
        let alreadyFull =
            settings.controlMode == .manual
            && model.isManualControlActive
            && abs(model.manualDisplayPercent - fullSpeedPercent) < 0.5
        return !alreadyFull
    }

    private func switchToFullSpeed() {
        model.takeManualControl(at: fullSpeedPercent)
    }
}
