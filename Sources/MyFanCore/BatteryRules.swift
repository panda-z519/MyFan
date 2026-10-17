import Foundation

/// 电量着色分档：低于 20% 为低电量，20%–50% 为偏低，其余为正常。
public enum BatteryLevelBand: Equatable, Sendable {
    case low
    case medium
    case normal
}

/// 电池当前的供电状态。
public enum BatteryChargeState: Equatable, Sendable {
    /// 接通电源且正在充电。
    case charging
    /// 未接电源，由电池供电。
    case discharging
    /// 接通电源且已充满。
    case charged
    /// 接通电源但暂停充电（优化充电、温度保护等）。
    case pluggedNotCharging
}

/// 电池模块的纯计算逻辑，不依赖 IOKit 与界面，便于单元测试。
public enum BatteryRules {
    public static let lowUpperPercent: Double = 20
    public static let mediumUpperPercent: Double = 50
    /// IORegistry 用 65535 表示“未知时间”。
    public static let unknownMinutesSentinel = 65_535

    public static func levelBand(forPercent percent: Double?) -> BatteryLevelBand {
        guard let percent else { return .normal }
        if percent < lowUpperPercent { return .low }
        if percent < mediumUpperPercent { return .medium }
        return .normal
    }

    /// 电池健康度（当前满充容量 / 设计容量），上限 100%，任一值缺失或非正时为 nil。
    public static func healthPercent(fullChargeCapacity: Int?, designCapacity: Int?) -> Double? {
        guard let fullChargeCapacity, let designCapacity, fullChargeCapacity > 0, designCapacity > 0 else {
            return nil
        }
        return min(100, Double(fullChargeCapacity) / Double(designCapacity) * 100)
    }

    /// 当前满充容量（mAh）：优先 NominalChargeCapacity（与系统信息的“最大容量”一致），
    /// 其次 AppleRawMaxCapacity，最后 FullChargeCapacity。
    public static func fullChargeCapacity(nominal: Int?, rawMax: Int?, fullCharge: Int?) -> Int? {
        [nominal, rawMax, fullCharge].compactMap { $0 }.first { $0 > 0 }
    }

    public static func chargeState(
        onExternalPower: Bool,
        isCharging: Bool,
        isCharged: Bool,
        percent: Double?
    ) -> BatteryChargeState {
        guard onExternalPower else { return .discharging }
        if isCharging { return .charging }
        if isCharged || (percent ?? 0) >= 100 { return .charged }
        return .pluggedNotCharging
    }

    /// 把 IOPS / IORegistry 的分钟数清洗成可显示的值：负数（仍在估算）、
    /// 0 和 65535 哨兵值都视为未知。
    public static func validMinutes(_ minutes: Int?) -> Int? {
        guard let minutes, minutes > 0, minutes < unknownMinutesSentinel else { return nil }
        return minutes
    }

    /// 当前状态下有意义的时间：充电中看充满时间，用电池看剩余时间，其余不显示。
    public static func relevantMinutes(
        state: BatteryChargeState,
        timeToEmpty: Int?,
        timeToFull: Int?
    ) -> Int? {
        switch state {
        case .charging:
            return validMinutes(timeToFull)
        case .discharging:
            return validMinutes(timeToEmpty)
        case .charged, .pluggedNotCharging:
            return nil
        }
    }

    public static func durationComponents(minutes: Int?) -> (hours: Int, minutes: Int)? {
        guard let minutes = validMinutes(minutes) else { return nil }
        return (minutes / 60, minutes % 60)
    }

    /// 紧凑时长，例如 "2:05"；未知时为 nil。
    public static func compactDuration(minutes: Int?) -> String? {
        guard let parts = durationComponents(minutes: minutes) else { return nil }
        return String(format: "%d:%02d", parts.hours, parts.minutes)
    }

    /// 电池温度（°C）：优先 IORegistry 的 Temperature（单位 0.01 °C），
    /// 新系统没有该字段时取 SMC 电池传感器读数（TB0T…）的平均值，并丢弃离谱值。
    public static func temperatureCelsius(registryCentiCelsius: Int?, smcCelsius: [Double]) -> Double? {
        if let registryCentiCelsius {
            let celsius = Double(registryCentiCelsius) / 100
            if isPlausibleTemperature(celsius) { return celsius }
        }
        let valid = smcCelsius.filter(isPlausibleTemperature)
        guard !valid.isEmpty else { return nil }
        return valid.reduce(0, +) / Double(valid.count)
    }

    private static func isPlausibleTemperature(_ celsius: Double) -> Bool {
        celsius.isFinite && celsius > 0 && celsius < 100
    }
}
