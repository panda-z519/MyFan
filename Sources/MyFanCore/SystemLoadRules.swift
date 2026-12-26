import Foundation

/// One reading of the host CPU tick counters (HOST_CPU_LOAD_INFO). Ticks are
/// cumulative since boot, so usage is always derived from two samples.
public struct CPULoadTicks: Equatable, Sendable {
    public var user: UInt64
    public var system: UInt64
    public var idle: UInt64
    public var nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

/// Memory pressure band shown next to the RAM stats.
public enum MemoryPressureLevel: Equatable, Sendable {
    case normal
    case elevated
    case high
}

/// Activity Monitor's memory categories, in bytes. `usedBytes` (app + wired
/// + compressed) is exactly `SystemLoadRules.memoryUsedBytes`, so the rows
/// in the detail view always add up to the headline figure.
public struct MemoryBreakdown: Equatable, Sendable {
    public let appBytes: UInt64
    public let wiredBytes: UInt64
    public let compressedBytes: UInt64
    /// File-backed plus purgeable pages: reclaimable, not counted as used.
    public let cachedFilesBytes: UInt64

    public var usedBytes: UInt64 { appBytes + wiredBytes + compressedBytes }
}

/// Coarse effort band for the load-tinted menu bar charts. Maps onto the
/// same normal → medium → hot colors the fan temperature bands use.
public enum LoadBand: Equatable, Sendable {
    case normal
    case elevated
    case high
}

/// Pure math for the system load charts (CPU, memory, network). Kept UI-free
/// and chip-agnostic so it behaves identically on every Apple Silicon Mac.
public enum SystemLoadRules {
    /// Busy percent between two cumulative tick samples, or nil when the
    /// samples cannot produce a meaningful delta (first read, counter reset).
    public static func cpuUsagePercent(previous: CPULoadTicks, current: CPULoadTicks) -> Double? {
        guard current.user >= previous.user,
            current.system >= previous.system,
            current.idle >= previous.idle,
            current.nice >= previous.nice
        else {
            return nil
        }
        let busy = (current.user - previous.user) + (current.system - previous.system) + (current.nice - previous.nice)
        let total = busy + (current.idle - previous.idle)
        guard total > 0 else { return nil }
        return Double(busy) / Double(total) * 100
    }

    /// Activity Monitor's "Memory Used": app memory (anonymous/internal pages
    /// minus purgeable) + wired + compressed (pages occupied by the
    /// compressor). File-backed cache, inactive, and speculative pages are
    /// reclaimable and deliberately left out. Inputs are `vm_statistics64`
    /// page counts.
    public static func memoryUsedBytes(
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressorPages: UInt64,
        pageSize: UInt64
    ) -> UInt64 {
        let appPages = internalPages - min(internalPages, purgeablePages)
        return (appPages + wiredPages + compressorPages) * pageSize
    }

    /// Splits `vm_statistics64` page counts into Activity Monitor's rows:
    /// App Memory, Wired, Compressed, and Cached Files (file-backed +
    /// purgeable).
    public static func memoryBreakdown(
        internalPages: UInt64,
        purgeablePages: UInt64,
        externalPages: UInt64,
        wiredPages: UInt64,
        compressorPages: UInt64,
        pageSize: UInt64
    ) -> MemoryBreakdown {
        let appPages = internalPages - min(internalPages, purgeablePages)
        return MemoryBreakdown(
            appBytes: appPages * pageSize,
            wiredBytes: wiredPages * pageSize,
            compressedBytes: compressorPages * pageSize,
            cachedFilesBytes: (externalPages + purgeablePages) * pageSize
        )
    }

    /// Used-memory percent clamped to 0...100.
    public static func memoryUsedPercent(usedBytes: UInt64, totalBytes: UInt64) -> Double? {
        guard totalBytes > 0 else { return nil }
        return min(100, Double(usedBytes) / Double(totalBytes) * 100)
    }

    /// Bytes per second between two cumulative interface counters, or nil when
    /// the counter reset (interface re-created) or no time elapsed.
    public static func byteRate(previousBytes: UInt64, currentBytes: UInt64, elapsedSeconds: Double) -> Double? {
        guard elapsedSeconds > 0, currentBytes >= previousBytes else { return nil }
        return Double(currentBytes - previousBytes) / elapsedSeconds
    }

    /// Band from user-configurable percent thresholds (the customizable
    /// "By load" colors). Thresholds are clamped to 0...100 and kept ordered
    /// so a misconfigured pair can never invert the bands.
    public static func loadBand(
        forPercent percent: Double?,
        normalUpperPercent: Double,
        hotLowerPercent: Double
    ) -> LoadBand {
        let normalUpper = min(max(normalUpperPercent, 0), 100)
        let hotLower = min(max(hotLowerPercent, normalUpper), 100)
        switch percent ?? 0 {
        case ..<normalUpper:
            return .normal
        case ..<hotLower:
            return .elevated
        default:
            return .high
        }
    }

    /// Band from the kernel's own pressure level
    /// (`kern.memorystatus_vm_pressure_level`: 1 normal, 2 warning,
    /// 4 critical), falling back to used-percent thresholds when the sysctl
    /// is unavailable.
    public static func memoryPressureLevel(sysctlLevel: Int?, usedPercent: Double?) -> MemoryPressureLevel {
        switch sysctlLevel {
        case 1:
            return .normal
        case 2:
            return .elevated
        case 4:
            return .high
        default:
            break
        }
        switch usedPercent ?? 0 {
        case ..<75:
            return .normal
        case ..<90:
            return .elevated
        default:
            return .high
        }
    }
}
