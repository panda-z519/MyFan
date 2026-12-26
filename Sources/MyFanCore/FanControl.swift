import Foundation

public struct FanInfo: Sendable {
    public let index: Int
    public let name: String?
    public let currentRPM: Double?
    public let minRPM: Double?
    public let maxRPM: Double?
    public let targetRPM: Double?
    public let mode: Int?
    public let modeKey: String?
}

public enum FanWriteStrategy: String, Sendable {
    case direct
    case ftstUnlock
}

public struct FanWriteResult: Sendable {
    public let strategy: FanWriteStrategy
    public let actualRPM: Double?
    public let mode: Int?
    public let contested: Bool
    public let targetReadback: Double?

    public init(
        strategy: FanWriteStrategy,
        actualRPM: Double?,
        mode: Int?,
        contested: Bool,
        targetReadback: Double? = nil
    ) {
        self.strategy = strategy
        self.actualRPM = actualRPM
        self.mode = mode
        self.contested = contested
        self.targetReadback = targetReadback
    }
}

public enum FanContestedRules {
    public static let manualModeValue = 1
    public static let contestedRPMThreshold = 400.0
    // fpe2 stores quarter-RPM steps, so a faithful readback can differ from
    // the requested value by fractions of an RPM.
    public static let targetReadbackToleranceRPM = 2.0

    public static func isContested(mode: Int?, actualRPM: Double?, targetRPM: Double?) -> Bool {
        let modeReverted = mode.map { $0 != manualModeValue } ?? false
        let targetMissed =
            actualRPM.flatMap { actual in
                targetRPM.map { target in abs(actual - target) > contestedRPMThreshold }
            } ?? false
        return modeReverted || targetMissed
    }

    /// 目标转速刚变化时风扇需要几秒加速或减速，这段宽限期内转速对不上是正常的。
    public static let rampGraceSeconds: TimeInterval = 10
    /// 宽限期可能因目标反复变化而被不断刷新；转速连续对不上超过这个时长，
    /// 不管目标最近有没有变，都必须提示。
    public static let maxMismatchSeconds: TimeInterval = 30

    /// 面向用户提示的判定：宽限期内只把“模式被改回自动”算作不一致；
    /// 过了宽限期仍然对不上，或已连续对不上太久，才算被接管或卡住。
    public static func isContested(
        mode: Int?,
        actualRPM: Double?,
        targetRPM: Double?,
        secondsSinceTargetChange: TimeInterval,
        secondsMismatched: TimeInterval = 0
    ) -> Bool {
        let modeReverted = mode.map { $0 != manualModeValue } ?? false
        if modeReverted { return true }
        guard isContested(mode: mode, actualRPM: actualRPM, targetRPM: targetRPM) else { return false }
        return secondsSinceTargetChange >= rampGraceSeconds || secondsMismatched >= maxMismatchSeconds
    }

    // At-write check: the fan has not spun to the target yet, so compare the
    // F{i}Tg readback instead of the instantaneous RPM.
    public static func isContestedAtWrite(mode: Int?, targetReadback: Double?, requestedRPM: Double) -> Bool {
        let modeReverted = mode.map { $0 != manualModeValue } ?? false
        let targetMissed = targetReadback.map { abs($0 - requestedRPM) > targetReadbackToleranceRPM } ?? false
        return modeReverted || targetMissed
    }
}

public struct FanTargetRules: Sendable {
    public init() {}

    public func targetRPM(forPercent percent: Double, fan: FanInfo) throws -> Double {
        guard let maxRPM = fan.maxRPM, maxRPM > 0 else {
            throw MyFanError("Cannot convert percent to RPM because F\(fan.index)Mx is unavailable.")
        }
        let boundedPercent = max(0, min(100, percent))
        let requestedRPM = boundedPercent / 100.0 * maxRPM
        guard let minRPM = fan.minRPM, minRPM > 0, boundedPercent > 0 else {
            return requestedRPM
        }
        return max(minRPM, requestedRPM)
    }

    /// Lowest safe manual percent across the given fans: the strictest
    /// min/max floor, never below the 20% guard rail unless dangerous ranges
    /// are unlocked.
    public func minimumPercentFloor(fans: [FanInfo], dangerousUnlocked: Bool) -> Double {
        let floors = fans.compactMap { fan -> Double? in
            guard let minRPM = fan.minRPM, let maxRPM = fan.maxRPM, maxRPM > 0 else { return nil }
            return min(100, minRPM / maxRPM * 100)
        }
        guard let strictestFloor = floors.max() else {
            return dangerousUnlocked ? 0 : 20
        }
        return max(dangerousUnlocked ? 0 : 20, strictestFloor)
    }

    public func manualPercentRange(fans: [FanInfo], dangerousUnlocked: Bool) -> ClosedRange<Double> {
        let lower = minimumPercentFloor(fans: fans, dangerousUnlocked: dangerousUnlocked)
        let upper = min(100, max(lower, dangerousUnlocked ? 100 : 90))
        return lower...upper
    }
}

public final class FanController {
    private struct StaticFanInfo {
        let name: String?
        let minRPM: Double?
        let maxRPM: Double?
    }

    private let smc: SMCClient
    private let targetRules = FanTargetRules()
    // 风扇数量、名称、转速上下限与模式键名开机不变，随 SMCClient 存活复用，
    // 避免 1 Hz 轮询与助手写入时反复陷入内核读取常量键。
    private var cachedFanCount: Int?
    private var cachedStaticInfo: [Int: StaticFanInfo] = [:]
    private var cachedModeKeys: [Int: String] = [:]

    public init(smc: SMCClient) {
        self.smc = smc
    }

    public func fanCount() throws -> Int {
        if let cachedFanCount { return cachedFanCount }
        let count: Double?
        do {
            count = try smc.readKey("FNum").number
        } catch SMCError.firmware(_, let result) where result == SMCResult.notFound.rawValue {
            // Fanless Macs simply have no FNum key.
            cachedFanCount = 0
            return 0
        }
        guard let count, count.isFinite else { return 0 }
        let bounded = Int(max(0, min(20, count)))
        cachedFanCount = bounded
        return bounded
    }

    public func allFans() throws -> [FanInfo] {
        let count = try fanCount()
        return try (0..<count).map { try fanInfo(index: $0) }
    }

    public func fanInfo(index: Int) throws -> FanInfo {
        let info = try staticFanInfo(index: index)
        let mode = try ignoreNonConnectionError { try readMode(index: index) }
        return FanInfo(
            index: index,
            name: info.name,
            currentRPM: try ignoreNonConnectionError { try readNumber("F\(index)Ac") },
            minRPM: info.minRPM,
            maxRPM: info.maxRPM,
            targetRPM: try ignoreNonConnectionError { try readNumber("F\(index)Tg") },
            mode: mode?.mode,
            modeKey: mode?.key
        )
    }

    public func readMode(index: Int) throws -> (key: String, mode: Int) {
        if let cached = cachedModeKeys[index],
            let value = try ignoreNonConnectionError({ try smc.readKey(cached) }),
            let number = value.number
        {
            return (cached, Int(number))
        }
        let candidates = ["F\(index)Md", "F\(index)md"]
        for key in candidates {
            if let value = try ignoreNonConnectionError({ try smc.readKey(key) }), let number = value.number {
                cachedModeKeys[index] = key
                return (key, Int(number))
            }
        }
        throw MyFanError("No readable fan mode key found for fan \(index). Tried \(candidates.joined(separator: ", ")).")
    }

    private func staticFanInfo(index: Int) throws -> StaticFanInfo {
        if let cached = cachedStaticInfo[index] { return cached }
        let info = StaticFanInfo(
            name: try ignoreNonConnectionError { try fanName(index: index) },
            minRPM: try ignoreNonConnectionError { try readNumber("F\(index)Mn") },
            maxRPM: try ignoreNonConnectionError { try readNumber("F\(index)Mx") }
        )
        // 仅在读到有限且合理的上下限时缓存，避免休眠刚醒或瞬态返回 0/NaN 被永久锁死。
        if let minRPM = info.minRPM, let maxRPM = info.maxRPM,
            minRPM.isFinite, maxRPM.isFinite, minRPM >= 0, maxRPM > 0, maxRPM >= minRPM
        {
            cachedStaticInfo[index] = info
        }
        return info
    }

    /// 透传 IOKit 连接级错误以便上层连接池重建 SMCClient，仅忽略单键固件缺失等非连接错误。
    private func ignoreNonConnectionError<T>(_ body: () throws -> T?) throws -> T? {
        do {
            return try body()
        } catch let error as SMCError where error.isConnectionError {
            throw error
        } catch {
            return nil
        }
    }

    public func forceTestAvailable() -> Bool {
        smc.keyExists("Ftst")
    }

    public func forceTestValue() -> Int? {
        guard let value = try? smc.readKey("Ftst").number else { return nil }
        return Int(value)
    }

    public func setTargetRPM(index: Int, rpm: Double) throws -> FanWriteStrategy {
        let strategy = try enableManualMode(index: index)
        do {
            try writeTarget(index: index, rpm: rpm)
        } catch {
            rollBackManualMode(index: index, strategy: strategy)
            throw error
        }
        return strategy
    }

    public func setTargetRPMVerified(index: Int, rpm: Double) throws -> FanWriteResult {
        var strategy = try enableManualMode(index: index)
        var mode: Int?
        var actual: Double?
        do {
            try writeTarget(index: index, rpm: rpm)

            mode = (try? readMode(index: index))?.mode
            actual = try? readNumber("F\(index)Ac")

            let maxReassertions = 3
            var attempts = 0
            while mode != FanContestedRules.manualModeValue, attempts < maxReassertions {
                Thread.sleep(forTimeInterval: 0.08)
                strategy = (try? enableManualMode(index: index)) ?? strategy
                try writeTarget(index: index, rpm: rpm)
                mode = (try? readMode(index: index))?.mode
                actual = try? readNumber("F\(index)Ac")
                attempts += 1
            }
        } catch {
            rollBackManualMode(index: index, strategy: strategy)
            throw error
        }

        var targetReadback = try? readNumber("F\(index)Tg")
        var contested = FanContestedRules.isContestedAtWrite(mode: mode, targetReadback: targetReadback, requestedRPM: rpm)
        // 部分 Apple Silicon 固件在大幅降速瞬间 F{i}Tg 回读有短促滞后；
        // 模式已切到手动但目标回读暂时不符时，短暂等 60ms 复核一次再判定，减少瞬态误报。
        if contested, mode == FanContestedRules.manualModeValue {
            Thread.sleep(forTimeInterval: 0.06)
            targetReadback = try ignoreNonConnectionError { try readNumber("F\(index)Tg") }
            mode = (try ignoreNonConnectionError { try readMode(index: index) })?.mode ?? mode
            contested = FanContestedRules.isContestedAtWrite(mode: mode, targetReadback: targetReadback, requestedRPM: rpm)
            if contested, mode == FanContestedRules.manualModeValue {
                try? writeTarget(index: index, rpm: rpm)
                Thread.sleep(forTimeInterval: 0.06)
                targetReadback = try ignoreNonConnectionError { try readNumber("F\(index)Tg") }
                mode = (try ignoreNonConnectionError { try readMode(index: index) })?.mode ?? mode
                actual = (try ignoreNonConnectionError { try readNumber("F\(index)Ac") }) ?? actual
                contested = FanContestedRules.isContestedAtWrite(mode: mode, targetReadback: targetReadback, requestedRPM: rpm)
            }
        }
        return FanWriteResult(
            strategy: strategy,
            actualRPM: actual,
            mode: mode,
            contested: contested,
            targetReadback: targetReadback
        )
    }

    // A failed target write must not leave the fan pinned in manual mode with
    // a stale target.
    private func rollBackManualMode(index: Int, strategy: FanWriteStrategy) {
        try? returnToAutomatic(index: index)
        if strategy == .ftstUnlock {
            try? resetForceTestIfAvailable()
        }
    }

    private func writeTarget(index: Int, rpm: Double) throws {
        let targetKey = "F\(index)Tg"
        let info = try smc.keyInfo(targetKey)
        try smc.writeKey(targetKey, bytes: SMCCodec.encodeNumber(rpm, for: info))
    }

    public func returnToAutomatic(index: Int) throws {
        let mode = try readMode(index: index)
        let info = try smc.keyInfo(mode.key)
        try smc.writeKey(mode.key, bytes: SMCCodec.encodeNumber(0, for: info))
    }

    public func resetForceTestIfAvailable() throws {
        guard smc.keyExists("Ftst") else { return }
        let info = try smc.keyInfo("Ftst")
        try smc.writeKey("Ftst", bytes: SMCCodec.encodeNumber(0, for: info))
    }

    public func targetRPM(forPercent percent: Double, fan: FanInfo) throws -> Double {
        try targetRules.targetRPM(forPercent: percent, fan: fan)
    }

    private func enableManualMode(index: Int) throws -> FanWriteStrategy {
        let mode = try readMode(index: index)
        let modeInfo = try smc.keyInfo(mode.key)

        do {
            try smc.writeKey(mode.key, bytes: SMCCodec.encodeNumber(1, for: modeInfo))
            return .direct
        } catch {
            guard smc.keyExists("Ftst") else { throw error }
        }

        let ftstInfo = try smc.keyInfo("Ftst")
        try smc.writeKey("Ftst", bytes: SMCCodec.encodeNumber(1, for: ftstInfo))

        let deadline = Date().addingTimeInterval(10)
        var lastError: Error?
        while Date() < deadline {
            do {
                try smc.writeKey(mode.key, bytes: SMCCodec.encodeNumber(1, for: modeInfo))
                return .ftstUnlock
            } catch {
                lastError = error
                Thread.sleep(forTimeInterval: 0.1)
            }
        }

        throw lastError ?? MyFanError("Timed out waiting for thermalmonitord to yield fan \(index).")
    }

    private func fanName(index: Int) throws -> String? {
        let value = try smc.readKey("F\(index)ID")
        guard value.bytes.count >= 16 else { return nil }
        let nameBytes = value.bytes.dropFirst(4).prefix(12).filter { $0 >= 32 && $0 < 127 }
        let name = String(bytes: nameBytes, encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return name?.isEmpty == false ? name : nil
    }

    private func readNumber(_ key: String) throws -> Double? {
        try smc.readKey(key).number
    }
}
