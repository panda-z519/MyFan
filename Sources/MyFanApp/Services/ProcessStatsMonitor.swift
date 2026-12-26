import AppKit
import Darwin
import Foundation
import MyFanCore

/// The two figures every row of the top lists carries, so app rows and their
/// per-process breakdown rows share one value / bar formatter.
protocol ResourceAmounts {
    /// Activity Monitor convention: 100 means one full core.
    var cpuPercent: Double { get }
    /// `phys_footprint` — what Activity Monitor's Memory column shows.
    var memoryBytes: UInt64 { get }
}

/// One process inside an app's breakdown, or the "N other processes" tail.
struct ProcessUsage: Identifiable, ResourceAmounts, Equatable {
    /// "<pid>", or "others" for the merged tail.
    let id: String
    let name: String
    /// nil for the merged tail.
    let pid: pid_t?
    /// 1 for a single process; the merged tail's process count otherwise.
    let processCount: Int
    let cpuPercent: Double
    let memoryBytes: UInt64

    var isOthers: Bool { pid == nil }
}

/// One row of the top lists: an app with every process it owns summed, or a
/// lone process that belongs to no app.
struct AppResourceUsage: Identifiable, ResourceAmounts {
    /// Owning .app bundle path, or "pid:<n>" for a lone process.
    let id: String
    let name: String
    /// Icon of the owning .app; nil means the row is a lone process without
    /// an app bundle and shows a placeholder.
    let icon: NSImage?
    /// Activity Monitor convention: 100 means one full core. Summed over the
    /// group's processes.
    var cpuPercent: Double
    /// Summed `phys_footprint` — the figure Activity Monitor's Memory column
    /// shows per process.
    var memoryBytes: UInt64
    /// 是否有多个子进程可展开查看明细（实际明细在点击展开时按需排序与解析名称）。
    var canExpand = false
    /// 兼容预填或单测直接传入明细的场景；实时列表由 `ProcessStatsMonitor.breakdown(for:metric:)` 按需提供。
    var processes: [ProcessUsage] = []
}

/// Groups processes under the app that owns them, so an app with dozens of
/// helper / renderer processes (Chrome, Electron apps, Claude) reports its
/// real total instead of only its main process.
enum AppGrouping {
    /// `/Applications/Foo.app/Contents/Frameworks/Foo Helper.app/Contents/MacOS/Foo Helper`
    /// → `/Applications/Foo.app`. Nil when no path component is an .app.
    static func outermostAppBundlePath(_ executablePath: String) -> String? {
        var bundle = ""
        for component in executablePath.split(separator: "/", omittingEmptySubsequences: true) {
            bundle += "/" + component
            if component.hasSuffix(".app") { return bundle }
        }
        return nil
    }

    /// The app a process counts toward. `lineage` is the executable paths
    /// from the process itself up through its parents (launchd excluded);
    /// the topmost .app wins, so a CLI an app spawned (and that CLI's own
    /// children) count toward the app that launched it. Processes with no
    /// .app in their lineage — XPC services such as WebKit's WebContent —
    /// fall back to the app of their responsible process.
    static func ownerAppPath(lineage: [String?], responsiblePath: String?) -> String? {
        for path in lineage.reversed() {
            if let path, let app = outermostAppBundlePath(path) { return app }
        }
        return responsiblePath.flatMap(outermostAppBundlePath)
    }

    enum Metric {
        case cpu
        case memory
    }

    /// Processes listed under an expanded app before the rest merge into
    /// "N other processes".
    static let breakdownLimit = 8

    struct Member: Equatable, Sendable {
        let pid: pid_t
        let ownerAppPath: String?
        let cpuPercent: Double
        let memoryBytes: UInt64
    }

    struct Group: Equatable, Sendable {
        let key: String
        let ownerAppPath: String?
        /// Lowest pid in the group; names lone processes.
        let firstPID: pid_t
        var cpuPercent: Double
        var memoryBytes: UInt64
        var processCount: Int
        var members: [Member] = []
    }

    /// The busiest `limit` members by `metric` (ties broken by pid so rows
    /// do not swap between samples), plus the remainder summed, if any.
    static func breakdown(
        of members: [Member],
        by metric: Metric,
        limit: Int = breakdownLimit
    ) -> (shown: [Member], others: (count: Int, cpuPercent: Double, memoryBytes: UInt64)?) {
        let sorted = members.sorted { lhs, rhs in
            let (left, right) =
                metric == .cpu
                ? (lhs.cpuPercent, rhs.cpuPercent)
                : (Double(lhs.memoryBytes), Double(rhs.memoryBytes))
            return left != right ? left > right : lhs.pid < rhs.pid
        }
        let shown = Array(sorted.prefix(limit))
        let rest = sorted.dropFirst(limit)
        guard !rest.isEmpty else { return (shown, nil) }
        return (
            shown,
            (rest.count, rest.reduce(0) { $0 + $1.cpuPercent }, rest.reduce(0) { $0 + $1.memoryBytes })
        )
    }

    static func groupKey(for member: Member) -> String {
        member.ownerAppPath ?? "pid:\(member.pid)"
    }

    static func aggregate(_ members: [Member]) -> [Group] {
        var groups: [String: Group] = [:]
        for member in members {
            let key = groupKey(for: member)
            if var group = groups[key] {
                group.cpuPercent += member.cpuPercent
                group.memoryBytes += member.memoryBytes
                group.processCount += 1
                group.members.append(member)
                if member.pid < group.firstPID {
                    group = Group(
                        key: key, ownerAppPath: group.ownerAppPath, firstPID: member.pid,
                        cpuPercent: group.cpuPercent, memoryBytes: group.memoryBytes,
                        processCount: group.processCount, members: group.members)
                }
                groups[key] = group
            } else {
                groups[key] = Group(
                    key: key, ownerAppPath: member.ownerAppPath, firstPID: member.pid,
                    cpuPercent: member.cpuPercent, memoryBytes: member.memoryBytes, processCount: 1,
                    members: [member])
            }
        }
        return Array(groups.values)
    }
}

/// Samples per-process CPU and memory (`proc_pid_rusage`) across every
/// process the user can read — GUI apps, helpers, and command-line work like
/// compilers — and sums them per owning app (`AppGrouping`). Only polls while
/// a CPU/RAM detail popover is open.
@MainActor
final class ProcessStatsMonitor: ObservableObject {
    /// Rows shown collapsed / after "Show more".
    static let collapsedCount = 5
    static let expandedCount = 15

    @Published private(set) var topCPUApps: [AppResourceUsage] = []
    @Published private(set) var topMemoryApps: [AppResourceUsage] = []
    @Published private(set) var hasSampledCPU = false

    private var pollTask: Task<Void, Never>?
    /// Detail views come and go out of order when the user switches between
    /// the CPU and RAM popovers (the new view's onAppear can land before the
    /// old view's onDisappear), so start/stop are reference-counted — a late
    /// stop from the closing popover must not kill the poll the open one
    /// depends on.
    private var clientCount = 0
    /// 使用系统单调运行时间（systemUptime）计算进程 CPU%，避免校时或休眠唤醒导致失真。
    private var previousCPUTimes: [pid_t: (nanoseconds: UInt64, uptime: TimeInterval)] = [:]
    /// Owner and fallback name are stable per pid; cached so each sweep only
    /// walks the parent chain and resolves names for pids it has not seen.
    private var processCache: [pid_t: ProcessIdentity] = [:]
    /// 仅保留本轮 Top 15 的分组数据；子进程排序与名称 IPC 延迟到用户点击展开某行时再算。
    private var topCPUGroups: [String: AppGrouping.Group] = [:]
    private var topMemoryGroups: [String: AppGrouping.Group] = [:]
    /// Display name and row-sized icon per .app bundle path. Survives stop()
    /// so reopening a popover never refetches; capped to bound long-run memory.
    private static let appIdentityCacheLimit = 128
    private var appIdentityCache: [String: (name: String, icon: NSImage)] = [:]
    /// Breakdown row names per pid ("Claude Helper (Renderer)"), resolved
    /// only for processes that actually appear in a breakdown; pruned with
    /// `processCache`.
    private var processNameCache: [pid_t: String] = [:]
    private let readQueue = DispatchQueue(label: "io.github.pandaz519.MyFan.processstats.read", qos: .utility)
    /// Root-level readings from the privileged helper, so system processes
    /// (WindowServer, kernel_task) rank too. Nil or a nil reply falls back to
    /// what the app can read itself.
    var privilegedSource: (@MainActor () async -> [HelperProcessUsage]?)?

    func start() {
        clientCount += 1
        guard pollTask == nil else { return }
        previousCPUTimes = [:]
        hasSampledCPU = false
        pollTask = Task { [weak self] in
            // First pass seeds the CPU baselines; the quick second pass gets
            // real percentages on screen fast, then settle into a 2 s cadence.
            await self?.sampleNow()
            try? await Task.sleep(nanoseconds: 500_000_000)
            while !Task.isCancelled {
                guard let self else { return }
                await self.sampleNow()
                self.hasSampledCPU = true
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func stop() {
        clientCount = max(0, clientCount - 1)
        guard clientCount == 0 else { return }
        pollTask?.cancel()
        pollTask = nil
        previousCPUTimes = [:]
        processCache = [:]
        topCPUGroups = [:]
        topMemoryGroups = [:]
        topCPUApps = []
        topMemoryApps = []
        hasSampledCPU = false
        processNameCache = [:]
    }

    private func sampleNow() async {
        // Asked only while a detail popover polls, once per sweep.
        let privilegedList = await privilegedSource?() ?? []
        guard !Task.isCancelled else { return }
        // 索引、系统调用扫描、按应用聚合与 Top 15 排序全部在后台 readQueue 完成；
        // 回到主线程只解析展示用的少数应用名称与图标。
        let batch = await Self.readSamplesAsync(
            previousCPUTimes: previousCPUTimes,
            knownIdentities: processCache,
            privilegedList: privilegedList,
            topLimit: Self.expandedCount,
            queue: readQueue
        )
        // stop() can land while the sweep is off-main; a stale publish would
        // repopulate the cache it just cleared.
        guard !Task.isCancelled else { return }

        previousCPUTimes = batch.nextCPUTimes
        processCache = batch.nextProcessCache
        processNameCache = processNameCache.filter { batch.nextProcessCache[$0.key] != nil }
        topCPUGroups = Dictionary(uniqueKeysWithValues: batch.topCPU.map { ($0.key, $0) })
        topMemoryGroups = Dictionary(uniqueKeysWithValues: batch.topMemory.map { ($0.key, $0) })

        topCPUApps = batch.topCPU.compactMap { usage(for: $0) }
        topMemoryApps = batch.topMemory.compactMap { usage(for: $0) }
    }

    /// 仅在用户点击展开某应用行时计算它的子进程排行与名称，折叠态零排序、零名称 IPC。
    func breakdown(for appID: String, metric: AppGrouping.Metric) -> [ProcessUsage] {
        let groups = metric == .cpu ? topCPUGroups : topMemoryGroups
        guard let group = groups[appID] else { return [] }
        return breakdown(of: group, metric: metric)
    }

    func applyGroupsForTesting(
        cpu: [AppGrouping.Group],
        memory: [AppGrouping.Group],
        names: [pid_t: String]
    ) {
        processCache = names.mapValues { ProcessIdentity(ownerAppPath: nil, bsdName: $0) }
        processNameCache = [:]
        topCPUGroups = Dictionary(uniqueKeysWithValues: cpu.map { ($0.key, $0) })
        topMemoryGroups = Dictionary(uniqueKeysWithValues: memory.map { ($0.key, $0) })
        topCPUApps = cpu.compactMap { usage(for: $0) }
        topMemoryApps = memory.compactMap { usage(for: $0) }
    }

    private func breakdown(of group: AppGrouping.Group, metric: AppGrouping.Metric) -> [ProcessUsage] {
        guard group.members.count > 1 else { return [] }
        let (shown, others) = AppGrouping.breakdown(of: group.members, by: metric)
        var rows = shown.map { member in
            ProcessUsage(
                id: "\(member.pid)", name: processName(for: member.pid), pid: member.pid, processCount: 1,
                cpuPercent: member.cpuPercent, memoryBytes: member.memoryBytes)
        }
        if let others {
            rows.append(
                ProcessUsage(
                    id: "others", name: "module.apps.other_processes".localized(others.count), pid: nil,
                    processCount: others.count, cpuPercent: others.cpuPercent, memoryBytes: others.memoryBytes))
        }
        return rows
    }

    /// GUI helpers register with their full name ("Claude Helper (GPU)");
    /// everything else keeps its BSD name.
    private func processName(for pid: pid_t) -> String {
        if let cached = processNameCache[pid] { return cached }
        let name =
            NSRunningApplication(processIdentifier: pid)?.localizedName
            ?? processCache[pid]?.bsdName ?? "PID \(pid)"
        processNameCache[pid] = name
        return name
    }

    /// App groups show the app's name and icon; lone processes keep their
    /// GUI name if they have one, else the BSD name, with no icon.
    private func usage(for group: AppGrouping.Group) -> AppResourceUsage? {
        let name: String
        let icon: NSImage?
        if let appPath = group.ownerAppPath {
            let identity = appIdentity(forAppBundle: appPath)
            (name, icon) = (identity.name, identity.icon)
        } else {
            guard
                let fallback = NSRunningApplication(processIdentifier: group.firstPID)?.localizedName
                    ?? processCache[group.firstPID]?.bsdName
            else { return nil }
            (name, icon) = (fallback, nil)
        }
        return AppResourceUsage(
            id: group.key, name: name, icon: icon,
            cpuPercent: group.cpuPercent, memoryBytes: group.memoryBytes,
            canExpand: group.members.count > 1)
    }

    private func appIdentity(forAppBundle path: String) -> (name: String, icon: NSImage) {
        if let cached = appIdentityCache[path] { return cached }
        if appIdentityCache.count >= Self.appIdentityCacheLimit {
            let activePaths = Set(processCache.values.compactMap(\.ownerAppPath))
            appIdentityCache = appIdentityCache.filter { activePaths.contains($0.key) }
            if appIdentityCache.count >= Self.appIdentityCacheLimit {
                appIdentityCache.removeAll(keepingCapacity: true)
            }
        }
        let identity = (
            name: Self.appDisplayName(atPath: path),
            icon: Self.rowSizedIcon(NSWorkspace.shared.icon(forFile: path))
        )
        appIdentityCache[path] = identity
        return identity
    }

    /// The running app's localized name — the one Activity Monitor and the
    /// Dock show ("Safari浏览器", "微信") — else the bundle's display name,
    /// else the bundle file name without ".app".
    private static func appDisplayName(atPath path: String) -> String {
        let bundle = Bundle(path: path)
        if let identifier = bundle?.bundleIdentifier,
            let name = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
                .first(where: { $0.bundleURL?.standardizedFileURL.path == path })?.localizedName
        {
            return name
        }
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let name = bundle?.localizedInfoDictionary?[key] as? String ?? bundle?.infoDictionary?[key] as? String,
                !name.isEmpty
            {
                return name
            }
        }
        return ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    /// Workspace icons carry every representation up to 1024 px; rasterizing
    /// once at the row's 18 pt (2x) keeps each row cheap to draw and the cache
    /// small.
    private static func rowSizedIcon(_ source: NSImage) -> NSImage {
        let points: CGFloat = 18
        let pixels = Int(points * 2)
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ),
            let context = NSGraphicsContext(bitmapImageRep: rep)
        else { return source }
        // The context's coordinates are the rep's pixels; the point size is
        // only assigned afterwards so the image reports 18 pt at 2x.
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        source.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        rep.size = NSSize(width: points, height: points)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    nonisolated private static func readSamplesAsync(
        previousCPUTimes: [pid_t: (nanoseconds: UInt64, uptime: TimeInterval)],
        knownIdentities: [pid_t: ProcessIdentity],
        privilegedList: [HelperProcessUsage],
        topLimit: Int,
        queue: DispatchQueue
    ) async -> ProcessSampleBatch {
        await withCheckedContinuation { (continuation: CheckedContinuation<ProcessSampleBatch, Never>) in
            queue.async {
                continuation.resume(
                    returning: ProcessSampler.readSamples(
                        previousCPUTimes: previousCPUTimes,
                        knownIdentities: knownIdentities,
                        privilegedList: privilegedList,
                        topLimit: topLimit
                    )
                )
            }
        }
    }
}

/// What a pid is: the app it counts toward and its own BSD name.
private struct ProcessIdentity: Sendable {
    let ownerAppPath: String?
    let bsdName: String?
}

private struct ProcessSampleBatch: Sendable {
    let topCPU: [AppGrouping.Group]
    let topMemory: [AppGrouping.Group]
    let nextCPUTimes: [pid_t: (nanoseconds: UInt64, uptime: TimeInterval)]
    let nextProcessCache: [pid_t: ProcessIdentity]
}

/// Raw pid sweep (proc_listallpids + per-pid rusage, plus names and the
/// parent chain for unseen pids). Only ever runs on the monitor's read queue,
/// never the main thread.
private enum ProcessSampler {
    private typealias ResponsiblePIDFunction = @convention(c) (pid_t) -> pid_t
    /// libsystem's responsibility lookup (what Activity Monitor uses to tie
    /// XPC services to their app). Not in the public headers, so resolved at
    /// runtime; grouping just skips that fallback if it ever disappears.
    private static let responsiblePID: ResponsiblePIDFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(symbol, to: ResponsiblePIDFunction.self)
    }()
    /// Parent-chain walks stop here; real chains are a handful deep.
    private static let maxLineageDepth = 16

    static func readSamples(
        previousCPUTimes: [pid_t: (nanoseconds: UInt64, uptime: TimeInterval)],
        knownIdentities: [pid_t: ProcessIdentity],
        privilegedList: [HelperProcessUsage] = [],
        topLimit: Int
    ) -> ProcessSampleBatch {
        let nowUptime = ProcessInfo.processInfo.systemUptime
        let privileged = ProcessUsageMerge.index(privilegedList)
        var members: [AppGrouping.Member] = []
        var nextCPUTimes: [pid_t: (nanoseconds: UInt64, uptime: TimeInterval)] = [:]
        var nextProcessCache: [pid_t: ProcessIdentity] = [:]
        // Shared by every unseen pid's walk this sweep: siblings share parents.
        var lineageMemo: [pid_t: (parent: pid_t, path: String?)] = [:]

        // kernel_task (pid 0) only counts when the helper could read it.
        for pid in ProcessUsageMerge.pids(local: allPIDs(), privileged: privileged)
        where pid > 0 || privileged[pid] != nil {
            // Without the helper, other users' and most system processes
            // refuse the rusage read and are skipped.
            guard
                let raw = ProcessUsageMerge.reading(for: pid, privileged: privileged, localRead: readRawUsage)
            else { continue }

            guard let identity = knownIdentities[pid] ?? identity(pid: pid, memo: &lineageMemo) else { continue }

            var cpuPercent = 0.0
            if let previous = previousCPUTimes[pid], raw.cpuNanoseconds >= previous.nanoseconds {
                let elapsed = nowUptime - previous.uptime
                if elapsed > 0 {
                    cpuPercent = Double(raw.cpuNanoseconds - previous.nanoseconds) / 1_000_000_000 / elapsed * 100
                }
            }

            nextProcessCache[pid] = identity
            nextCPUTimes[pid] = (raw.cpuNanoseconds, nowUptime)
            members.append(
                AppGrouping.Member(
                    pid: pid,
                    ownerAppPath: identity.ownerAppPath,
                    cpuPercent: cpuPercent,
                    memoryBytes: raw.memoryBytes
                )
            )
        }

        let groups = AppGrouping.aggregate(members)
        let topCPU = Array(groups.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(topLimit))
        let topMemory = Array(groups.sorted { $0.memoryBytes > $1.memoryBytes }.prefix(topLimit))
        return ProcessSampleBatch(
            topCPU: topCPU,
            topMemory: topMemory,
            nextCPUTimes: nextCPUTimes,
            nextProcessCache: nextProcessCache
        )
    }

    private static func allPIDs() -> [pid_t] {
        let expected = proc_listallpids(nil, 0)
        guard expected > 0 else { return [] }
        // Headroom for processes spawned between the two calls.
        var pids = [pid_t](repeating: 0, count: Int(expected) + 64)
        let filled = pids.withUnsafeMutableBufferPointer { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count * MemoryLayout<pid_t>.size))
        }
        guard filled > 0 else { return [] }
        return Array(pids.prefix(Int(filled)))
    }

    private static func identity(
        pid: pid_t,
        memo: inout [pid_t: (parent: pid_t, path: String?)]
    ) -> ProcessIdentity? {
        var lineage: [String?] = []
        var current = pid
        for _ in 0..<maxLineageDepth {
            let node = memo[current] ?? (parentPID(current), executablePath(pid: current))
            memo[current] = node
            lineage.append(node.path)
            // launchd (1) and the kernel (0) own everything; stop below them.
            guard node.parent > 1, node.parent != current else { break }
            current = node.parent
        }

        var responsiblePath: String?
        if let responsible = responsiblePID?(pid), responsible > 1, responsible != pid {
            responsiblePath = memo[responsible]?.path ?? executablePath(pid: responsible)
        }
        let owner = AppGrouping.ownerAppPath(lineage: lineage, responsiblePath: responsiblePath)
        let name = processName(pid: pid, executablePath: lineage.first ?? nil)
        guard owner != nil || name != nil else { return nil }
        return ProcessIdentity(ownerAppPath: owner, bsdName: name)
    }

    private static func parentPID(_ pid: pid_t) -> pid_t {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return 0 }
        return pid_t(info.pbsi_ppid)
    }

    private static func processName(pid: pid_t, executablePath: String?) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 {
            return String(cString: buffer)
        }
        return executablePath.map { ($0 as NSString).lastPathComponent }
    }

    private static func executablePath(pid: pid_t) -> String? {
        // proc_pidpath requires a buffer of at least PROC_PIDPATHINFO_MAXSIZE.
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func readRawUsage(pid: pid_t) -> ProcessUsageMerge.Reading? {
        ProcessUsageReader.usage(pid: pid).map {
            ProcessUsageMerge.Reading(cpuNanoseconds: $0.cpuNanoseconds, memoryBytes: $0.memoryBytes)
        }
    }
}
