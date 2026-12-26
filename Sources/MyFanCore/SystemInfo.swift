import Darwin
import Foundation

public struct SystemInfo {
    /// 开机后恒定的硬件与芯片信息只读一次，避免 1 Hz 轮询重复陷入 sysctl。
    public static let hardwareModel: String = sysctlString("hw.model") ?? "unknown"

    public static let chipName: String = sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"

    /// Parsed chip generation; nil on Intel or generations without a sensor catalog.
    public static let appleSiliconChip: AppleSiliconChip? = AppleSiliconChip(brandString: chipName)

    public static var osVersion: String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }

    public static var thermalState: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal:
            return "nominal"
        case .fair:
            return "fair"
        case .serious:
            return "serious"
        case .critical:
            return "critical"
        @unknown default:
            return "unknown"
        }
    }

    public static var isRoot: Bool {
        geteuid() == 0
    }

    /// Moment the machine booted, from kern.boottime.
    /// 系统大幅校时时 XNU 会更新 kern.boottime，且仅打开 CPU 详情时读取，保留动态查询。
    public static var bootDate: Date? {
        var bootTime = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &bootTime, &size, nil, 0) == 0, bootTime.tv_sec > 0 else {
            return nil
        }
        return Date(timeIntervalSince1970: Double(bootTime.tv_sec) + Double(bootTime.tv_usec) / 1_000_000)
    }

    public static let logicalCoreCount: Int = sysctlInt("hw.logicalcpu") ?? ProcessInfo.processInfo.processorCount

    /// Performance cores on Apple Silicon (perflevel0); nil when unavailable.
    public static let performanceCoreCount: Int? = sysctlInt("hw.perflevel0.logicalcpu")

    /// Efficiency cores on Apple Silicon (perflevel1); nil when unavailable.
    public static let efficiencyCoreCount: Int? = sysctlInt("hw.perflevel1.logicalcpu")

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0, value > 0 else {
            return nil
        }
        return Int(value)
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }

        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return nil
        }

        return String(cString: buffer)
    }
}
