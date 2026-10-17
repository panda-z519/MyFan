import Foundation
import IOKit
import IOKit.ps

/// 一次电池读数。读不到的字段为 nil，界面显示“不可用”。
public struct BatterySnapshot: Equatable, Sendable {
    public var percent: Double?
    public var state: BatteryChargeState
    /// 用电池时的剩余分钟数（已清洗，未知为 nil）。
    public var timeToEmptyMinutes: Int?
    /// 充电时充满所需分钟数（已清洗，未知为 nil）。
    public var timeToFullMinutes: Int?
    public var healthPercent: Double?
    public var cycleCount: Int?
    public var designCycleCount: Int?
    public var fullChargeCapacity: Int?
    public var designCapacity: Int?
    public var temperatureCelsius: Double?
    public var adapterWatts: Double?

    public init(
        percent: Double? = nil,
        state: BatteryChargeState = .discharging,
        timeToEmptyMinutes: Int? = nil,
        timeToFullMinutes: Int? = nil,
        healthPercent: Double? = nil,
        cycleCount: Int? = nil,
        designCycleCount: Int? = nil,
        fullChargeCapacity: Int? = nil,
        designCapacity: Int? = nil,
        temperatureCelsius: Double? = nil,
        adapterWatts: Double? = nil
    ) {
        self.percent = percent
        self.state = state
        self.timeToEmptyMinutes = timeToEmptyMinutes
        self.timeToFullMinutes = timeToFullMinutes
        self.healthPercent = healthPercent
        self.cycleCount = cycleCount
        self.designCycleCount = designCycleCount
        self.fullChargeCapacity = fullChargeCapacity
        self.designCapacity = designCapacity
        self.temperatureCelsius = temperatureCelsius
        self.adapterWatts = adapterWatts
    }

    /// 当前状态下应显示的时间（充满时间或剩余时间）。
    public var relevantMinutes: Int? {
        BatteryRules.relevantMinutes(state: state, timeToEmpty: timeToEmptyMinutes, timeToFull: timeToFullMinutes)
    }
}

/// 只读的电池读取器：IOPowerSources 提供电量与充电状态，AppleSmartBattery
/// 提供循环次数和容量，SMC 电池传感器补充新系统里缺失的温度。不写任何东西，
/// 也不需要额外权限。本身不持有 SMC 连接：温度由调用方经共享的 SMC 客户端池
/// 读取后注入，且只在注册表没有温度字段时才会调用。
public final class BatteryReader: @unchecked Sendable {
    /// SMC 电池温度键，按机型存在其中一部分。
    private static let smcTemperatureKeys = ["TB0T", "TB1T", "TB2T"]

    public init() {}

    /// 本机是否有内置电池；台式 Mac 返回 false。
    public static func hasInternalBattery() -> Bool {
        internalBatteryDescription() != nil
    }

    /// 读取一次；没有内置电池时返回 nil。`smcTemperatures` 只在注册表读不到
    /// 温度时调用，返回 SMC 电池传感器读数（°C）。
    public func read(smcTemperatures: () -> [Double] = { [] }) -> BatterySnapshot? {
        guard let description = Self.internalBatteryDescription() else { return nil }

        let current = Self.int(description[kIOPSCurrentCapacityKey])
        let max = Self.int(description[kIOPSMaxCapacityKey])
        var percent: Double?
        if let current, let max, max > 0 {
            percent = min(100, Swift.max(0, Double(current) / Double(max) * 100))
        }

        let onExternalPower = (description[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        let isCharging = (description[kIOPSIsChargingKey] as? Bool) ?? false
        let isCharged = (description[kIOPSIsChargedKey] as? Bool) ?? false
        var snapshot = BatterySnapshot(
            percent: percent,
            state: BatteryRules.chargeState(
                onExternalPower: onExternalPower,
                isCharging: isCharging,
                isCharged: isCharged,
                percent: percent
            ),
            timeToEmptyMinutes: BatteryRules.validMinutes(Self.int(description[kIOPSTimeToEmptyKey])),
            timeToFullMinutes: BatteryRules.validMinutes(Self.int(description[kIOPSTimeToFullChargeKey])),
            designCycleCount: Self.int(description["DesignCycleCount"])
        )

        let registry = Self.readRegistry()
        snapshot.cycleCount = registry.cycleCount
        snapshot.designCapacity = registry.designCapacity
        snapshot.fullChargeCapacity = registry.fullChargeCapacity
        snapshot.healthPercent = BatteryRules.healthPercent(
            fullChargeCapacity: registry.fullChargeCapacity,
            designCapacity: registry.designCapacity
        )
        snapshot.temperatureCelsius = BatteryRules.temperatureCelsius(
            registryCentiCelsius: registry.centiCelsius,
            smcCelsius: registry.centiCelsius == nil ? smcTemperatures() : []
        )
        if onExternalPower {
            snapshot.adapterWatts = Self.readAdapterWatts() ?? registry.adapterWatts
        }
        return snapshot
    }

    // MARK: - IOPowerSources

    private static func internalBatteryDescription() -> [String: Any]? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return nil
        }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            else { continue }
            let type = description[kIOPSTypeKey] as? String
            let isPresent = (description[kIOPSIsPresentKey] as? Bool) ?? true
            if type == kIOPSInternalBatteryType, isPresent {
                return description
            }
        }
        return nil
    }

    private static func readAdapterWatts() -> Double? {
        guard let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any],
            let watts = int(details[kIOPSPowerAdapterWattsKey]), watts > 0
        else {
            return nil
        }
        return Double(watts)
    }

    // MARK: - AppleSmartBattery

    private struct RegistryValues {
        var cycleCount: Int?
        var designCapacity: Int?
        var fullChargeCapacity: Int?
        var centiCelsius: Int?
        var adapterWatts: Double?
    }

    /// 按键逐个读取，避免把整个 AppleSmartBattery 属性表（含大块二进制）复制出来。
    /// 新系统把设计容量等收进了 BatteryData，旧系统在顶层，两处都看。
    private static func readRegistry() -> RegistryValues {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return RegistryValues() }
        defer { IOObjectRelease(service) }

        func property(_ key: String) -> Any? {
            IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }

        let batteryData = property("BatteryData") as? [String: Any] ?? [:]
        func value(_ key: String) -> Int? {
            int(property(key)) ?? int(batteryData[key])
        }

        var values = RegistryValues()
        values.cycleCount = value("CycleCount")
        values.designCapacity = value("DesignCapacity")
        values.fullChargeCapacity = BatteryRules.fullChargeCapacity(
            nominal: value("NominalChargeCapacity"),
            rawMax: value("AppleRawMaxCapacity"),
            fullCharge: value("FullChargeCapacity")
        )
        values.centiCelsius = int(property("Temperature"))
        if let adapter = property("AdapterDetails") as? [String: Any], let watts = int(adapter["Watts"]), watts > 0 {
            values.adapterWatts = Double(watts)
        }
        return values
    }

    // MARK: - SMC

    /// 用调用方提供的（池化）SMC 客户端读电池温度键。只读固定的几个键，
    /// 不枚举；连接级错误（ioKit/openFailed）向上抛，让客户端池重建后重试，
    /// 单个键不存在或固件拒绝则跳过。
    public static func smcBatteryTemperatures(using smc: SMCClient) throws -> [Double] {
        var readings: [Double] = []
        // 不用 keyExists：它会吞掉连接错误，池就无法发现连接失效。
        for key in smcTemperatureKeys {
            do {
                if let celsius = try smc.readKey(key).number {
                    readings.append(celsius)
                }
            } catch SMCError.firmware, SMCError.badKey {
                continue
            }
        }
        return readings
    }

    private static func int(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber:
            return number.intValue
        case let int as Int:
            return int
        default:
            return nil
        }
    }
}
