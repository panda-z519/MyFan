import Combine
import Foundation
import MyFanCore

/// 菜单栏模块真正要画的内容：格式化后的数值和档位输入。只有这些变了，
/// 状态项才需要重绘。精简样式不画走势图，所以不带历史数组，历史每秒变化
/// 也不会触发重绘。
struct ModuleDisplayValues: Equatable {
    var compact = false
    var cpuPercent: Int?
    var memoryPercent: Int?
    /// 仅图表样式下携带；精简样式为空数组。
    var cpuHistory: [Double] = []
    var memoryHistory: [Double] = []
    var uploadText = "--"
    var downloadText = "--"
    var uploadActive = false
    var downloadActive = false
    var batteryPercent: Int?
    var batteryCharging = false

    /// 网络箭头点亮阈值，与原先标签内的判断一致。
    static let activeRateBytesPerSecond: Double = 1_024

    static func make(
        stats: SystemLoadSnapshot,
        cpuHistory: [Double],
        memoryHistory: [Double],
        battery: BatterySnapshot?,
        compact: Bool
    ) -> ModuleDisplayValues {
        let upload = stats.uploadBytesPerSecond
        let download = stats.downloadBytesPerSecond
        return ModuleDisplayValues(
            compact: compact,
            cpuPercent: stats.cpuPercent.map { Int($0.rounded()) },
            memoryPercent: stats.memoryPercent.map { Int($0.rounded()) },
            cpuHistory: compact ? [] : cpuHistory,
            memoryHistory: compact ? [] : memoryHistory,
            uploadText: compact ? AppFormatters.byteRateTiny(upload) : AppFormatters.byteRateCompact(upload),
            downloadText: compact ? AppFormatters.byteRateTiny(download) : AppFormatters.byteRateCompact(download),
            uploadActive: (upload ?? 0) >= activeRateBytesPerSecond,
            downloadActive: (download ?? 0) >= activeRateBytesPerSecond,
            batteryPercent: battery?.percent.map { Int($0.rounded()) },
            batteryCharging: battery?.state == .charging
        )
    }
}

/// 把统计、电池、设置的变化合并成一次去重后的显示更新：
/// - 同一轮 run loop 里的多次发布（快照 + 各条历史）只重算一次；
/// - 结果与当前相同就不发布，菜单栏标签不会重绘；
/// - “合并”模式下与风扇读数对齐：新值先挂起，等风扇项刷新时一起提交，
///   一秒内状态项只重绘一次；风扇长时间不刷新时由兜底定时器提交。
@MainActor
final class MenuBarModulesDisplay: ObservableObject {
    static let fanTickFallbackSeconds: TimeInterval = 1.5

    @Published private(set) var values = ModuleDisplayValues()

    private let stats: SystemStatsMonitor
    private let battery: BatteryMonitor
    private let settings: AppSettingsStore
    private var pending: ModuleDisplayValues?
    private var recomputeScheduled = false
    private var fallbackTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    /// 为 true 时新值等风扇刷新（`fanDidTick()`）再提交。
    var holdsUntilFanTick = false {
        didSet {
            if !holdsUntilFanTick { flushPending() }
        }
    }

    init(stats: SystemStatsMonitor, battery: BatteryMonitor, settings: AppSettingsStore) {
        self.stats = stats
        self.battery = battery
        self.settings = settings

        // objectWillChange 在赋值之前发出，统一跳一轮 run loop 再读已提交的值。
        Publishers.Merge3(stats.objectWillChange, battery.objectWillChange, settings.objectWillChange)
            .sink { [weak self] _ in
                self?.scheduleRecompute()
            }
            .store(in: &cancellables)
        values = makeValues()
    }

    /// 风扇项刚刷新：把挂起的模块数值一起提交。
    func fanDidTick() {
        flushPending()
    }

    private func scheduleRecompute() {
        guard !recomputeScheduled else { return }
        recomputeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.recomputeScheduled = false
            self.recompute()
        }
    }

    private func recompute() {
        let next = makeValues()
        guard next != (pending ?? values) else { return }
        // 样式切换（精简/图表）要立刻生效，不等风扇。
        guard holdsUntilFanTick, next.compact == values.compact else {
            pending = nil
            cancelFallback()
            values = next
            return
        }
        pending = next
        armFallback()
    }

    private func flushPending() {
        cancelFallback()
        guard let pending else { return }
        self.pending = nil
        if pending != values {
            values = pending
        }
    }

    private func armFallback() {
        guard fallbackTimer == nil else { return }
        let timer = Timer(timeInterval: Self.fanTickFallbackSeconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.flushPending()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fallbackTimer = timer
    }

    private func cancelFallback() {
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    private func makeValues() -> ModuleDisplayValues {
        ModuleDisplayValues.make(
            stats: stats.snapshot,
            cpuHistory: stats.cpuHistory,
            memoryHistory: stats.memoryHistory,
            battery: battery.snapshot,
            compact: settings.usesCompactModules
        )
    }
}
