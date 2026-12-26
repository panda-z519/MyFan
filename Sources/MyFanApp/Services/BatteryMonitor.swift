import Foundation
import IOKit.ps
import MyFanCore

/// 电池模块的数据源。电池变化很慢，所以不跟随每秒的统计节拍：
/// 由 IOPowerSources 的变更通知驱动，再加一个 60 秒的兜底刷新（用于温度、
/// 剩余时间这类不一定触发通知的字段）。只在电池模块开启时运行。
@MainActor
final class BatteryMonitor: ObservableObject {
    static let shared = BatteryMonitor()
    static let fallbackRefreshSeconds: TimeInterval = 60

    /// 硬件不会变，启动时判断一次即可；台式 Mac 为 false。
    static let hasBattery = BatteryReader.hasInternalBattery()

    @Published private(set) var snapshot: BatterySnapshot?

    private let reader = BatteryReader()
    /// 电池温度只在注册表缺字段时走 SMC；默认复用全进程共享连接池（锁内串行读取）。
    private let smcPool: SMCPool
    private let readQueue = DispatchQueue(label: "io.github.pandaz519.MyFan.battery.read", qos: .utility)
    private let hasBatteryHardware: Bool
    private let makeNotificationSource: (UnsafeMutableRawPointer) -> CFRunLoopSource?
    private var runLoopSource: CFRunLoopSource?
    private var fallbackTimer: Timer?
    private var isReading = false
    private var readPending = false

    /// 是否处于启动状态。与通知源是否创建成功无关，保证 start() 幂等。
    private(set) var isRunning = false

    init(
        hasBattery: Bool? = nil,
        smcPool: SMCPool = .shared,
        makeNotificationSource: @escaping (UnsafeMutableRawPointer) -> CFRunLoopSource? =
            BatteryMonitor.systemNotificationSource
    ) {
        hasBatteryHardware = hasBattery ?? Self.hasBattery
        self.smcPool = smcPool
        self.makeNotificationSource = makeNotificationSource
    }

    var hasNotificationSource: Bool { runLoopSource != nil }
    var hasFallbackTimer: Bool { fallbackTimer?.isValid == true }

    func start() {
        guard hasBatteryHardware, !isRunning else { return }
        isRunning = true
        // 防御：清掉任何残留，确保最多只有一个通知源和一个兜底定时器。
        tearDownSources()

        // 通知源创建失败时仍靠兜底定时器刷新。
        if let source = makeNotificationSource(Unmanaged.passUnretained(self).toOpaque()) {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }

        let timer = Timer(timeInterval: Self.fallbackRefreshSeconds, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                self.refresh()
            }
        }
        // 允许系统合并唤醒，进一步降低空闲开销。
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        fallbackTimer = timer

        refresh()
    }

    func stop() {
        isRunning = false
        tearDownSources()
    }

    private func tearDownSources() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        }
        runLoopSource = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    /// 监听器常驻（单例）或在通知源移除前一直存活，传未持有的指针即可。
    nonisolated private static func systemNotificationSource(context: UnsafeMutableRawPointer) -> CFRunLoopSource? {
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            // 通知在主线程的 run loop 上回调。
            MainActor.assumeIsolated {
                monitor.refresh()
            }
        }
        return IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue()
    }

    /// 读取放在后台队列；读取进行中再来的请求合并成一次。
    func refresh() {
        guard hasBatteryHardware else { return }
        guard !isReading else {
            readPending = true
            return
        }
        isReading = true
        let reader = self.reader
        let smcPool = self.smcPool
        readQueue.async { [weak self] in
            let next = reader.read(smcTemperatures: {
                (try? smcPool.withClient { smc, _ in try BatteryReader.smcBatteryTemperatures(using: smc) }) ?? []
            })
            DispatchQueue.main.async {
                guard let self else { return }
                self.isReading = false
                // 相同读数不发布，避免菜单栏标签无谓重绘。
                if next != self.snapshot {
                    self.snapshot = next
                }
                if self.readPending {
                    self.readPending = false
                    self.refresh()
                }
            }
        }
    }
}
