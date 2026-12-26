import Darwin
import Foundation

/// One process's cumulative CPU time and memory footprint, as read by the
/// privileged helper. Short coding keys keep a few hundred rows small on XPC.
public struct HelperProcessUsage: Codable, Sendable, Equatable {
    public var pid: Int32
    /// User + system CPU time since the process started, in nanoseconds.
    public var cpuNanoseconds: UInt64
    /// `ri_phys_footprint`, the figure Activity Monitor's Memory column shows.
    public var memoryBytes: UInt64

    public init(pid: Int32, cpuNanoseconds: UInt64, memoryBytes: UInt64) {
        self.pid = pid
        self.cpuNanoseconds = cpuNanoseconds
        self.memoryBytes = memoryBytes
    }

    private enum CodingKeys: String, CodingKey {
        case pid = "p"
        case cpuNanoseconds = "c"
        case memoryBytes = "m"
    }
}

/// Reads `proc_pid_rusage` for every pid. Run by the helper as root it sees
/// system processes (WindowServer, kernel_task) a user-level app cannot; run
/// unprivileged it quietly returns only what the caller may read.
/// Read-only: no input beyond the live pid list, no side effects.
public enum ProcessUsageReader {
    /// Hard cap on rows per reply; real systems run well under a thousand.
    public static let maxProcesses = 8_192

    private static let machTimebaseFactor: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        guard info.denom > 0 else { return 1 }
        return Double(info.numer) / Double(info.denom)
    }()

    public static func snapshot() -> [HelperProcessUsage] {
        var result: [HelperProcessUsage] = []
        for pid in allPIDs() where pid >= 0 {
            guard let usage = usage(pid: pid) else { continue }
            result.append(usage)
            if result.count >= maxProcesses { break }
        }
        return result
    }

    public static func usage(pid: Int32) -> HelperProcessUsage? {
        var info = rusage_info_current()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { reboundPointer in
                proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, reboundPointer)
            }
        }
        guard status == 0 else { return nil }
        // rusage times are Mach absolute units on Apple Silicon, not ns.
        let machTime = info.ri_user_time &+ info.ri_system_time
        return HelperProcessUsage(
            pid: pid,
            cpuNanoseconds: UInt64(Double(machTime) * machTimebaseFactor),
            memoryBytes: info.ri_phys_footprint
        )
    }

    private static func allPIDs() -> [Int32] {
        let expected = proc_listallpids(nil, 0)
        guard expected > 0 else { return [] }
        // Headroom for processes spawned between the two calls.
        var pids = [Int32](repeating: 0, count: Int(expected) + 64)
        let filled = pids.withUnsafeMutableBufferPointer { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count * MemoryLayout<Int32>.size))
        }
        guard filled > 0 else { return [] }
        return Array(pids.prefix(Int(filled)))
    }
}

/// Combines the helper's root-level snapshot with what the app can read on
/// its own, so system processes appear without losing processes that start
/// between the helper's sweep and the app's.
public enum ProcessUsageMerge {
    public struct Reading: Equatable, Sendable {
        public let cpuNanoseconds: UInt64
        public let memoryBytes: UInt64

        public init(cpuNanoseconds: UInt64, memoryBytes: UInt64) {
            self.cpuNanoseconds = cpuNanoseconds
            self.memoryBytes = memoryBytes
        }
    }

    public static func index(_ usage: [HelperProcessUsage]) -> [Int32: HelperProcessUsage] {
        usage.reduce(into: [:]) { $0[$1.pid] = $1 }
    }

    /// The helper's reading when it has one (one consistent snapshot, no extra
    /// syscall); otherwise the app's own read.
    public static func reading(
        for pid: Int32,
        privileged: [Int32: HelperProcessUsage],
        localRead: (Int32) -> Reading?
    ) -> Reading? {
        if let usage = privileged[pid] {
            return Reading(cpuNanoseconds: usage.cpuNanoseconds, memoryBytes: usage.memoryBytes)
        }
        return localRead(pid)
    }

    /// Every pid either source knows, ascending.
    public static func pids(local: [Int32], privileged: [Int32: HelperProcessUsage]) -> [Int32] {
        Set(local).union(privileged.keys).sorted()
    }
}
