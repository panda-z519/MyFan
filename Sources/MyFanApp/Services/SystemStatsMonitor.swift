import AppKit
import Darwin
import Foundation
import MyFanCore

struct SystemLoadSnapshot: Sendable {
    var cpuPercent: Double?
    var memoryPercent: Double?
    var memoryUsedBytes: UInt64?
    var memoryTotalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    /// Activity Monitor rows (app / wired / compressed / cached files).
    var memoryBreakdown: MemoryBreakdown?
    /// Swap in use (`vm.swapusage`), if readable.
    var swapUsedBytes: UInt64?
    /// Raw kern.memorystatus_vm_pressure_level reading (1/2/4), if available.
    var memoryPressureSysctlLevel: Int?
    var downloadBytesPerSecond: Double?
    var uploadBytesPerSecond: Double?
    /// Bytes moved since monitoring began (survives module toggles).
    var sessionReceivedBytes: UInt64 = 0
    var sessionSentBytes: UInt64 = 0
}

/// Polls host-wide CPU, memory, and network counters on the same tick as the
/// fan monitor and keeps a short history per metric for the popover charts.
/// Uses Mach/BSD host statistics only, so it works on every Apple Silicon Mac.
@MainActor
final class SystemStatsMonitor: ObservableObject {
    static let historyCapacity = 60

    struct EnabledMetrics: OptionSet, Sendable {
        let rawValue: UInt8

        static let cpu = EnabledMetrics(rawValue: 1 << 0)
        static let memory = EnabledMetrics(rawValue: 1 << 1)
        static let network = EnabledMetrics(rawValue: 1 << 2)
        /// 仅在内存详情面板打开时采样 swap 与内存压力，避免后台每秒多两次 sysctl。
        static let memoryDetail = EnabledMetrics(rawValue: 1 << 3)
        static let allModules: EnabledMetrics = [.cpu, .memory, .network]
    }

    @Published private(set) var snapshot = SystemLoadSnapshot()
    // 随 snapshot 在同一次 publish 中原子更新，避免单 tick 发出 5 次 objectWillChange。
    private(set) var cpuHistory: [Double] = []
    private(set) var memoryHistory: [Double] = []
    private(set) var downloadHistory: [Double] = []
    private(set) var uploadHistory: [Double] = []

    private var refreshIntervalNanoseconds: UInt64 = SystemStatsMonitor.nanoseconds(forInterval: 1)
    private var enabledModules: EnabledMetrics = .allModules
    private var memoryDetailClientCount = 0
    private var isMonitoringRequested = false
    private var isDisplayAsleep = false
    private var pollTask: Task<Void, Never>?
    private var workspaceObservers: [NSObjectProtocol] = []
    private let sampler = SystemLoadSampler()
    private let readQueue = DispatchQueue(label: "io.github.pandaz519.MyFan.systemstats.read", qos: .utility)

    init(observeDisplaySleep: Bool = true) {
        guard observeDisplaySleep else { return }
        let center = NSWorkspace.shared.notificationCenter
        let sleepObserver = center.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.setDisplayAsleep(true)
            }
        }
        let wakeObserver = center.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.setDisplayAsleep(false)
            }
        }
        workspaceObservers = [sleepObserver, wakeObserver]
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
    }

    var isPolling: Bool {
        pollTask != nil
    }

    func start(refreshIntervalSeconds: Double = 1, metrics: EnabledMetrics = .allModules) {
        enabledModules = metrics
        refreshIntervalNanoseconds = Self.nanoseconds(forInterval: refreshIntervalSeconds)
        isMonitoringRequested = !metrics.isEmpty
        reconcilePolling(restart: true)
    }

    func update(metrics: EnabledMetrics, refreshIntervalSeconds: Double) {
        let previous = enabledModules
        enabledModules = metrics
        refreshIntervalNanoseconds = Self.nanoseconds(forInterval: refreshIntervalSeconds)
        isMonitoringRequested = !metrics.isEmpty
        let newlyEnabled = metrics.subtracting(previous)
        if !newlyEnabled.isEmpty {
            let sampler = self.sampler
            readQueue.async {
                sampler.resetDeltas(for: newlyEnabled)
            }
        }
        reconcilePolling(restart: false)
    }

    func stop() {
        isMonitoringRequested = false
        stopPolling()
    }

    func setRefreshInterval(seconds: Double) {
        refreshIntervalNanoseconds = Self.nanoseconds(forInterval: seconds)
    }

    /// 内存详情弹窗打开时开启 swap / 内存压力采样并立刻单独刷新一次 memoryDetail，
    /// 不触碰 CPU / 网络的 delta 基线，也不向 4 条历史数组额外插点。
    func setMemoryDetailOpen(_ open: Bool) {
        if open {
            memoryDetailClientCount += 1
            if memoryDetailClientCount == 1, isMonitoringRequested, !isDisplayAsleep {
                Task { [weak self] in
                    await self?.sampleOnce(metrics: [.memoryDetail])
                }
            }
        } else {
            memoryDetailClientCount = max(0, memoryDetailClientCount - 1)
        }
    }

    func setDisplayAsleep(_ asleep: Bool) {
        guard isDisplayAsleep != asleep else { return }
        isDisplayAsleep = asleep
        if asleep {
            stopPolling()
            let sampler = self.sampler
            readQueue.async {
                sampler.resetDeltas(for: .allModules)
            }
        } else {
            reconcilePolling(restart: false)
        }
    }

    private var activeMetrics: EnabledMetrics {
        var metrics = enabledModules
        if memoryDetailClientCount > 0 {
            metrics.insert(.memoryDetail)
        }
        return metrics
    }

    private func reconcilePolling(restart: Bool) {
        guard isMonitoringRequested, !isDisplayAsleep else {
            stopPolling()
            return
        }
        if restart {
            stopPolling()
        }
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.sampleOnce()
                guard !Task.isCancelled else { return }
                try? await Task.sleep(nanoseconds: self.refreshIntervalNanoseconds)
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func sampleOnce(metrics overrideMetrics: EnabledMetrics? = nil) async {
        let metrics = overrideMetrics ?? activeMetrics
        guard !metrics.isEmpty else { return }
        let sampled = await Self.readSampleAsync(sampler: sampler, metrics: metrics, queue: readQueue)
        guard !Task.isCancelled else { return }
        publish(sampled, metrics: metrics)
    }

    private func publish(_ sampled: SystemLoadSnapshot, metrics: EnabledMetrics) {
        var next = sampled
        // Keep the previous value when a tick could not produce one (first
        // read or counter reset) so the charts and labels never flicker.
        next.cpuPercent = sampled.cpuPercent ?? snapshot.cpuPercent
        next.memoryPercent = sampled.memoryPercent ?? snapshot.memoryPercent
        next.memoryUsedBytes = sampled.memoryUsedBytes ?? snapshot.memoryUsedBytes
        next.memoryBreakdown = sampled.memoryBreakdown ?? snapshot.memoryBreakdown
        next.swapUsedBytes = sampled.swapUsedBytes ?? snapshot.swapUsedBytes
        next.memoryPressureSysctlLevel = sampled.memoryPressureSysctlLevel ?? snapshot.memoryPressureSysctlLevel
        next.downloadBytesPerSecond = sampled.downloadBytesPerSecond ?? snapshot.downloadBytesPerSecond
        next.uploadBytesPerSecond = sampled.uploadBytesPerSecond ?? snapshot.uploadBytesPerSecond

        if metrics.contains(.cpu), let cpu = next.cpuPercent {
            append(cpu, to: &cpuHistory)
        }
        if metrics.contains(.memory), let memory = next.memoryPercent {
            append(memory, to: &memoryHistory)
        }
        if metrics.contains(.network) {
            if let download = next.downloadBytesPerSecond {
                append(download, to: &downloadHistory)
            }
            if let upload = next.uploadBytesPerSecond {
                append(upload, to: &uploadHistory)
            }
        }
        // 最后发布 snapshot：单次 objectWillChange 即可让所有观察者拿到最新的数值和历史。
        snapshot = next
    }

    private func append(_ value: Double, to history: inout [Double]) {
        // Seed a full flat baseline from the first sample so charts start as
        // a line at the current level instead of climbing out of zero while
        // the real history builds up.
        guard !history.isEmpty else {
            history = [Double](repeating: value, count: Self.historyCapacity)
            return
        }
        history.append(value)
        if history.count > Self.historyCapacity {
            history.removeFirst(history.count - Self.historyCapacity)
        }
    }

    nonisolated private static func readSampleAsync(
        sampler: SystemLoadSampler,
        metrics: EnabledMetrics,
        queue: DispatchQueue
    ) async -> SystemLoadSnapshot {
        await withCheckedContinuation { (continuation: CheckedContinuation<SystemLoadSnapshot, Never>) in
            queue.async {
                continuation.resume(returning: sampler.sample(metrics: metrics))
            }
        }
    }

    private static func nanoseconds(forInterval seconds: Double) -> UInt64 {
        let bounded = min(max(seconds, 0.5), 10)
        return UInt64(bounded * 1_000_000_000)
    }
}

/// Reads the raw host counters and turns them into per-tick deltas. Only ever
/// touched from the monitor's read queue, which keeps its state single-threaded.
private final class SystemLoadSampler: @unchecked Sendable {
    /// Cached once: every mach_host_self() call adds a reference to the port.
    private static let host = mach_host_self()

    private var previousTicks: CPULoadTicks?
    /// 用系统单调运行时间（systemUptime）计算速率，避免 NTP 校时或睡眠唤醒导致尖峰。
    private var previousNetwork: (received: UInt64, sent: UInt64, readAtUptime: TimeInterval)?
    private var sessionReceived: UInt64 = 0
    private var sessionSent: UInt64 = 0

    func resetDeltas(for metrics: SystemStatsMonitor.EnabledMetrics) {
        if metrics.contains(.cpu) {
            previousTicks = nil
        }
        if metrics.contains(.network) {
            previousNetwork = nil
        }
    }

    func sample(metrics: SystemStatsMonitor.EnabledMetrics) -> SystemLoadSnapshot {
        var snapshot = SystemLoadSnapshot()

        if metrics.contains(.cpu), let ticks = Self.readCPUTicks() {
            if let previousTicks {
                snapshot.cpuPercent = SystemLoadRules.cpuUsagePercent(previous: previousTicks, current: ticks)
            }
            previousTicks = ticks
        }

        if metrics.contains(.memory) || metrics.contains(.memoryDetail) {
            if let breakdown = Self.readMemoryBreakdown() {
                snapshot.memoryBreakdown = breakdown
                snapshot.memoryUsedBytes = breakdown.usedBytes
                snapshot.memoryPercent = SystemLoadRules.memoryUsedPercent(
                    usedBytes: breakdown.usedBytes,
                    totalBytes: snapshot.memoryTotalBytes
                )
            }
        }
        if metrics.contains(.memoryDetail) {
            snapshot.swapUsedBytes = Self.readSwapUsedBytes()
            snapshot.memoryPressureSysctlLevel = Self.readMemoryPressureLevel()
        }

        if metrics.contains(.network), let counters = Self.readNetworkCounters() {
            let readAtUptime = ProcessInfo.processInfo.systemUptime
            if let previousNetwork {
                let elapsed = readAtUptime - previousNetwork.readAtUptime
                snapshot.downloadBytesPerSecond = SystemLoadRules.byteRate(
                    previousBytes: previousNetwork.received,
                    currentBytes: counters.received,
                    elapsedSeconds: elapsed
                )
                snapshot.uploadBytesPerSecond = SystemLoadRules.byteRate(
                    previousBytes: previousNetwork.sent,
                    currentBytes: counters.sent,
                    elapsedSeconds: elapsed
                )
                if counters.received >= previousNetwork.received {
                    sessionReceived &+= counters.received - previousNetwork.received
                }
                if counters.sent >= previousNetwork.sent {
                    sessionSent &+= counters.sent - previousNetwork.sent
                }
            }
            previousNetwork = (counters.received, counters.sent, readAtUptime)
        }
        snapshot.sessionReceivedBytes = sessionReceived
        snapshot.sessionSentBytes = sessionSent

        return snapshot
    }

    private static func readCPUTicks() -> CPULoadTicks? {
        var size = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size
        )
        var info = host_cpu_load_info_data_t()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { reboundPointer in
                host_statistics(host, HOST_CPU_LOAD_INFO, reboundPointer, &size)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return CPULoadTicks(
            user: UInt64(info.cpu_ticks.0),
            system: UInt64(info.cpu_ticks.1),
            idle: UInt64(info.cpu_ticks.2),
            nice: UInt64(info.cpu_ticks.3)
        )
    }

    private static func readMemoryBreakdown() -> MemoryBreakdown? {
        var size = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )
        var stats = vm_statistics64_data_t()
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { reboundPointer in
                host_statistics64(host, HOST_VM_INFO64, reboundPointer, &size)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        // Mirrors Activity Monitor's "Memory Used" and its rows (see SystemLoadRules).
        return SystemLoadRules.memoryBreakdown(
            internalPages: UInt64(stats.internal_page_count),
            purgeablePages: UInt64(stats.purgeable_count),
            externalPages: UInt64(stats.external_page_count),
            wiredPages: UInt64(stats.wire_count),
            compressorPages: UInt64(stats.compressor_page_count),
            pageSize: UInt64(vm_kernel_page_size)
        )
    }

    private static func readSwapUsedBytes() -> UInt64? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return usage.xsu_used
    }

    private static func readMemoryPressureLevel() -> Int? {
        var level: UInt32 = 0
        var size = MemoryLayout<UInt32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return nil
        }
        return Int(level)
    }

    private static func readNetworkCounters() -> (received: UInt64, sent: UInt64)? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0 else { return nil }
        defer { freeifaddrs(addresses) }

        var received: UInt64 = 0
        var sent: UInt64 = 0
        var cursor = addresses
        while let entry = cursor {
            let interface = entry.pointee
            cursor = interface.ifa_next

            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK) else { continue }
            let flags = Int32(bitPattern: UInt32(interface.ifa_flags))
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }

            // Skip peer-to-peer side channels (AirDrop/low-latency WLAN) so
            // the chart reflects real user traffic.
            let name = String(cString: interface.ifa_name)
            guard !name.hasPrefix("awdl"), !name.hasPrefix("llw") else { continue }

            // 直接从 sockaddr_dl 读取接口索引，避免在循环内调用 if_nametoindex
            // （Darwin 上 if_nametoindex 内部会再次全量 getifaddrs）。
            // 先校验 sa_len 再做非对齐读取，确保即使遇到非标准虚拟网卡也不会越界。
            let interfaceIndex = Self.linkInterfaceIndex(from: address)

            // getifaddrs only carries 32-bit byte counters, which wrap every
            // 4 GiB and freeze the displayed rate; prefer the 64-bit sysctl
            // row and keep the 32-bit read as the fallback.
            if let counters = read64BitCounters(interfaceIndex: interfaceIndex) {
                received &+= counters.received
                sent &+= counters.sent
            } else if let data = interface.ifa_data?.assumingMemoryBound(to: if_data.self) {
                received &+= UInt64(data.pointee.ifi_ibytes)
                sent &+= UInt64(data.pointee.ifi_obytes)
            }
        }
        return (received, sent)
    }

    private static func linkInterfaceIndex(from address: UnsafePointer<sockaddr>) -> UInt32 {
        guard let indexOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_index),
            Int(address.pointee.sa_len) >= indexOffset + MemoryLayout<UInt16>.size
        else {
            return 0
        }
        return UInt32(UnsafeRawPointer(address).loadUnaligned(fromByteOffset: indexOffset, as: UInt16.self))
    }

    private static func read64BitCounters(interfaceIndex: UInt32) -> (received: UInt64, sent: UInt64)? {
        guard interfaceIndex != 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(interfaceIndex), IFDATA_GENERAL]
        var data = ifmibdata()
        var size = MemoryLayout<ifmibdata>.size
        guard sysctl(&mib, u_int(mib.count), &data, &size, nil, 0) == 0 else { return nil }
        return (data.ifmd_data.ifi_ibytes, data.ifmd_data.ifi_obytes)
    }
}
