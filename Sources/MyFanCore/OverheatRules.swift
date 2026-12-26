import Foundation

/// 过热提醒的参数：阈值、需要持续的时长、恢复滞回和两次通知的最小间隔。
public struct OverheatPolicy: Sendable, Equatable {
    /// 上限放宽到 105°C：提醒跟随 CPU 核心温度，M3/M4 Max 正常满载时可长时间高于 90°C。
    public static let thresholdRange: ClosedRange<Double> = 50...105
    public static let sustainRange: ClosedRange<Double> = 5...300
    public static let defaultThresholdCelsius: Double = 85
    public static let defaultSustainSeconds: Double = 30

    public var thresholdCelsius: Double
    public var sustainSeconds: TimeInterval
    /// 回落到“阈值 - 滞回”及以下才算恢复，避免在阈值附近反复进出。
    public var recoveryMarginCelsius: Double
    /// 上一次通知后至少隔这么久才再通知。
    public var renotifyIntervalSeconds: TimeInterval

    public init(
        thresholdCelsius: Double = OverheatPolicy.defaultThresholdCelsius,
        sustainSeconds: TimeInterval = OverheatPolicy.defaultSustainSeconds,
        recoveryMarginCelsius: Double = 5,
        renotifyIntervalSeconds: TimeInterval = 600
    ) {
        self.thresholdCelsius = thresholdCelsius
        self.sustainSeconds = sustainSeconds
        self.recoveryMarginCelsius = recoveryMarginCelsius
        self.renotifyIntervalSeconds = renotifyIntervalSeconds
    }

    public var recoveryCelsius: Double {
        thresholdCelsius - recoveryMarginCelsius
    }
}

/// 过热判定的纯状态机，按每次温度采样推进。
///
/// - 温度持续不低于阈值达到 `sustainSeconds` 才进入过热；中途跌回阈值以下就重新计时。
/// - 进入过热后，只有回落到 `recoveryCelsius` 及以下才恢复（滞回）。
/// - 同一次过热最多通知一次；距上次通知不足 `renotifyIntervalSeconds` 时先不通知，
///   若这次过热一直持续到间隔期满，再补发一次。
/// - 温度读数为空时无法确认“持续”，所以清空计时；已进入的过热保持不变，
///   等拿到有效读数再决定是否恢复，避免传感器偶发缺数导致横幅闪烁。
///
/// 时间戳使用单调递增的秒数（例如系统运行时间），不要用墙上时钟。
public struct OverheatTracker: Sendable, Equatable {
    public private(set) var isOverheated = false
    private var aboveSince: TimeInterval?
    private var lastNotifiedAt: TimeInterval?
    private var notifiedThisEpisode = false

    public init() {}

    /// 记录一次采样；返回 true 表示此刻应该发系统通知。
    public mutating func record(
        temperatureCelsius: Double?,
        now: TimeInterval,
        policy: OverheatPolicy
    ) -> Bool {
        guard let temperature = temperatureCelsius, temperature.isFinite else {
            aboveSince = nil
            return false
        }

        if temperature >= policy.thresholdCelsius {
            let since = aboveSince ?? now
            aboveSince = since
            if !isOverheated, now - since >= policy.sustainSeconds {
                isOverheated = true
                notifiedThisEpisode = false
            }
        } else {
            aboveSince = nil
            if isOverheated, temperature <= policy.recoveryCelsius {
                isOverheated = false
                notifiedThisEpisode = false
            }
        }

        guard isOverheated, !notifiedThisEpisode else { return false }
        if let lastNotifiedAt, now - lastNotifiedAt < policy.renotifyIntervalSeconds {
            return false
        }
        lastNotifiedAt = now
        notifiedThisEpisode = true
        return true
    }

    /// 关闭提醒时调用：清掉当前过热与计时，但保留上次通知时间，
    /// 这样反复开关也绕不过通知间隔。
    public mutating func reset() {
        isOverheated = false
        aboveSince = nil
        notifiedThisEpisode = false
    }
}
