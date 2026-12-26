import Foundation
import MyFanCore

struct FanSnapshot: Sendable {
    var model = SystemInfo.hardwareModel
    var chip = SystemInfo.chipName
    var thermalState = SystemInfo.thermalState
    /// Smoothed hotter-of-CPU/GPU temperature: menu bar, curve, and alerts.
    var temperatureCelsius: Double?
    /// Raw per-poll CPU core and GPU averages, shown next to the gauge.
    var cpuTemperatureCelsius: Double?
    var gpuTemperatureCelsius: Double?
    var fans: [FanInfo] = []
    var error: String?
    var updatedAt: Date?

    var fan: FanInfo? { fans.first }
    var fanCount: Int { fans.count }
    /// True once a successful read confirmed the machine has no fans (e.g. MacBook Air).
    var isFanless: Bool { error == nil && updatedAt != nil && fans.isEmpty }
}

@MainActor
final class FanMonitor: ObservableObject {
    @Published private(set) var snapshot = FanSnapshot()

    private var refreshIntervalNanoseconds: UInt64 = FanMonitor.nanoseconds(forInterval: 1)
    private var pollTask: Task<Void, Never>?
    /// 用户切换档位或模式后，短时间内加快读数刷新，让转速变化及时显示。
    private var boostUntil: TimeInterval = 0
    private static let boostIntervalNanoseconds = FanMonitor.nanoseconds(forInterval: 0.25)
    private var refreshTask: Task<FanSnapshot, Never>?
    private var refreshRunID: UUID?
    private var temperatureSmoother = TemperatureSmoother()
    private let pool = SMCPool()
    private let readQueue = DispatchQueue(label: "io.github.pandaz519.MyFan.fanmonitor.read", qos: .userInitiated)

    func start(refreshIntervalSeconds: Double = 1) {
        stop()
        temperatureSmoother.reset()
        refreshIntervalNanoseconds = Self.nanoseconds(forInterval: refreshIntervalSeconds)
        refresh()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let boosted = ProcessInfo.processInfo.systemUptime < self.boostUntil
                let interval =
                    boosted
                    ? min(self.refreshIntervalNanoseconds, Self.boostIntervalNanoseconds)
                    : self.refreshIntervalNanoseconds
                try? await Task.sleep(nanoseconds: interval)
                guard !Task.isCancelled else { return }
                self.refresh()
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        refreshTask?.cancel()
        pollTask = nil
        refreshTask = nil
        refreshRunID = nil
    }

    func setRefreshInterval(seconds: Double) {
        let interval = Self.nanoseconds(forInterval: seconds)
        guard interval != refreshIntervalNanoseconds else { return }
        refreshIntervalNanoseconds = interval
    }

    /// 接下来几秒按 0.25 秒刷新一次，之后自动回到常规间隔。
    func boostRefresh(seconds: TimeInterval = 6) {
        boostUntil = ProcessInfo.processInfo.systemUptime + seconds
        refresh()
    }

    func refresh() {
        Task { [weak self] in
            _ = await self?.refreshNow()
        }
    }

    @discardableResult
    func refreshNow() async -> FanSnapshot {
        if let refreshTask {
            return await refreshTask.value
        }

        let runID = UUID()
        refreshRunID = runID

        let task = Task { [weak self, pool, readQueue] in
            let rawSnapshot = await Self.readSnapshotAsync(pool: pool, queue: readQueue)
            guard let self else { return rawSnapshot }
            guard !Task.isCancelled, self.refreshRunID == runID else {
                return self.snapshot
            }

            var nextSnapshot = rawSnapshot
            nextSnapshot.temperatureCelsius = self.temperatureSmoother.update(with: nextSnapshot.temperatureCelsius)
            self.refreshTask = nil
            self.refreshRunID = nil
            self.publish(nextSnapshot)
            return nextSnapshot
        }
        refreshTask = task
        return await task.value
    }

    private func publish(_ nextSnapshot: FanSnapshot) {
        guard snapshot.isMeaningfullyDifferent(from: nextSnapshot) else { return }
        snapshot = nextSnapshot
    }

    nonisolated private static func readSnapshotAsync(pool: SMCPool, queue: DispatchQueue) async -> FanSnapshot {
        await withCheckedContinuation { (continuation: CheckedContinuation<FanSnapshot, Never>) in
            queue.async {
                continuation.resume(returning: Self.readSnapshot(using: pool))
            }
        }
    }

    nonisolated private static func readSnapshot(using pool: SMCPool) -> FanSnapshot {
        do {
            return try pool.withFanAndTemp { _, temperatureReader, fanController in
                let fans = try fanController.allFans()
                let thermal = try temperatureReader.summary()
                return FanSnapshot(
                    model: SystemInfo.hardwareModel,
                    chip: SystemInfo.chipName,
                    thermalState: SystemInfo.thermalState,
                    temperatureCelsius: thermal?.representative,
                    cpuTemperatureCelsius: thermal?.cpuAverage,
                    gpuTemperatureCelsius: thermal?.gpuAverage,
                    fans: fans,
                    error: nil,
                    updatedAt: Date()
                )
            }
        } catch {
            return FanSnapshot(error: error.localizedDescription, updatedAt: Date())
        }
    }

    private static func nanoseconds(forInterval seconds: Double) -> UInt64 {
        let bounded = min(max(seconds, 0.5), 10)
        return UInt64(bounded * 1_000_000_000)
    }
}

extension FanSnapshot {
    fileprivate func isMeaningfullyDifferent(from other: FanSnapshot) -> Bool {
        model != other.model
            || chip != other.chip
            || thermalState != other.thermalState
            || fanCount != other.fanCount
            || error != other.error
            // Core sensors jitter by a degree or two every poll; the menu bar
            // shows whole degrees, so sub-0.5° moves are not worth a redraw.
            || valueChanged(temperatureCelsius, other.temperatureCelsius, tolerance: 0.5)
            // The CPU/GPU breakdown is popover-only: it rides along with the
            // publishes above instead of adding status item redraws of its own.
            || zip(fans, other.fans).contains { fanChanged($0, $1) }
    }

    private func fanChanged(_ lhs: FanInfo?, _ rhs: FanInfo?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return false
        case (let lhs?, let rhs?):
            return lhs.index != rhs.index
                || lhs.name != rhs.name
                || lhs.mode != rhs.mode
                || lhs.modeKey != rhs.modeKey
                || valueChanged(lhs.currentRPM, rhs.currentRPM, tolerance: 20)
                || valueChanged(lhs.targetRPM, rhs.targetRPM, tolerance: 20)
                || valueChanged(lhs.minRPM, rhs.minRPM, tolerance: 1)
                || valueChanged(lhs.maxRPM, rhs.maxRPM, tolerance: 1)
        default:
            return true
        }
    }

    private func valueChanged(_ lhs: Double?, _ rhs: Double?, tolerance: Double) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return false
        case (let lhs?, let rhs?):
            return abs(lhs - rhs) >= tolerance
        default:
            return true
        }
    }
}

final class SMCPool: @unchecked Sendable {
    private var client: SMCClient?
    // Lives with the client so the temperature key discovery and static fan
    // metadata (count, names, min/max RPM, mode keys) run once per client
    // instead of on every poll.
    private var temperatureReader: TemperatureReader?
    private var fanController: FanController?
    private let lock = NSLock()

    func withClient<T>(_ body: (SMCClient, TemperatureReader) throws -> T) throws -> T {
        try withFanAndTemp { smc, reader, _ in
            try body(smc, reader)
        }
    }

    func withFanAndTemp<T>(_ body: (SMCClient, TemperatureReader, FanController) throws -> T) throws -> T {
        let reused = try clientOrReuse()
        do {
            return try body(reused.client, reused.temperatureReader, reused.fanController)
        } catch let error as SMCError where error.isConnectionError {
            invalidate()
            let fresh = try clientOrReuse()
            return try body(fresh.client, fresh.temperatureReader, fresh.fanController)
        }
    }

    func invalidate() {
        lock.lock()
        client = nil
        temperatureReader = nil
        fanController = nil
        lock.unlock()
    }

    private func clientOrReuse() throws -> (
        client: SMCClient, temperatureReader: TemperatureReader, fanController: FanController
    ) {
        lock.lock()
        if let client, let temperatureReader, let fanController {
            lock.unlock()
            return (client, temperatureReader, fanController)
        }
        lock.unlock()
        let new = try SMCClient()
        let reader = TemperatureReader(smc: new)
        let controller = FanController(smc: new)
        lock.lock()
        client = new
        temperatureReader = reader
        fanController = controller
        lock.unlock()
        return (new, reader, controller)
    }
}
