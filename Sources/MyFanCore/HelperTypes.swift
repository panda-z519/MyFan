import Foundation

public enum HelperAction: String, Codable, Sendable {
    case ping
    case setPercent
    case automatic
    case shutdown
    case disarmWatchdog
    /// Read-only, parameterless: CPU time and memory per process, so the app
    /// can rank system processes it cannot read itself.
    case processUsage
}

public struct HelperCommand: Codable, Sendable {
    public var id: String
    public var action: HelperAction
    /// Fans the command applies to; nil means every fan the SMC reports.
    public var fanIndexes: [Int]?
    public var percent: Double?
    public var allowDangerous: Bool
    public var allowZero: Bool
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        action: HelperAction,
        fanIndexes: [Int]? = nil,
        percent: Double? = nil,
        allowDangerous: Bool = false,
        allowZero: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.action = action
        self.fanIndexes = fanIndexes
        self.percent = percent
        self.allowDangerous = allowDangerous
        self.allowZero = allowZero
        self.createdAt = createdAt
    }
}

public struct HelperFanResult: Codable, Sendable {
    public var index: Int
    public var targetRPM: Double
    public var actualRPM: Double?
    public var mode: Int?
    public var contested: Bool

    public init(index: Int, targetRPM: Double, actualRPM: Double?, mode: Int?, contested: Bool) {
        self.index = index
        self.targetRPM = targetRPM
        self.actualRPM = actualRPM
        self.mode = mode
        self.contested = contested
    }
}

public struct HelperResponse: Codable, Sendable {
    /// 6：去掉 removeLegacyHelper，并改为按应用代码哈希校验调用方；
    /// 旧助手会被应用判定为过旧并自动重新载入。
    /// 9：交还系统时只切回自动模式（不再预写最低转速），完全交给 macOS。
    /// 10：新增只读的 processUsage（进程 CPU 时间与内存），用于排行里显示系统进程。
    public static let currentProtocolVersion = 10

    public var id: String
    public var ok: Bool
    public var message: String
    public var completedAt: Date
    public var protocolVersion: Int?
    public var helperVersion: String?
    public var actualRPM: Double?
    public var mode: Int?
    public var contested: Bool?
    /// Per-fan write results; the flat fields above mirror the first fan.
    public var fans: [HelperFanResult]?
    /// `processUsage` replies only.
    public var processes: [HelperProcessUsage]?

    public init(
        id: String,
        ok: Bool,
        message: String,
        completedAt: Date = Date(),
        protocolVersion: Int? = HelperResponse.currentProtocolVersion,
        helperVersion: String? = nil,
        actualRPM: Double? = nil,
        mode: Int? = nil,
        contested: Bool? = nil,
        fans: [HelperFanResult]? = nil,
        processes: [HelperProcessUsage]? = nil
    ) {
        self.id = id
        self.ok = ok
        self.message = message
        self.completedAt = completedAt
        self.protocolVersion = protocolVersion
        self.helperVersion = helperVersion
        self.actualRPM = actualRPM
        self.mode = mode
        self.contested = contested
        self.fans = fans
        self.processes = processes
    }
}
