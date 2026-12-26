import Foundation

public struct TemperatureReading: Sendable {
    public let key: String
    public let type: String
    public let celsius: Double
}

/// Which SMC keys stand for the CPU cores and the GPU on this Mac.
public struct ResolvedThermalKeys: Equatable, Sendable {
    public enum Source: String, Sendable {
        /// Matched the per-generation table in `ThermalSensorCatalog`.
        case catalog
        /// Unknown chip or a table that barely matched: prefix heuristic.
        case heuristic
    }

    public let cpu: [String]
    public let gpu: [String]
    public let source: Source

    public init(cpu: [String], gpu: [String], source: Source) {
        self.cpu = cpu
        self.gpu = gpu
        self.source = source
    }
}

/// CPU and GPU temperatures from one poll. `representative` drives the menu
/// bar, the fan curve, and overheat alerts.
public struct ThermalSummary: Equatable, Sendable {
    public let cpuAverage: Double?
    public let cpuMax: Double?
    public let cpuSensorCount: Int
    public let gpuAverage: Double?
    public let gpuMax: Double?
    public let gpuSensorCount: Int
    public let source: ResolvedThermalKeys.Source

    /// The hotter of the CPU and GPU averages, so GPU-bound work (games,
    /// rendering) also moves the fan curve.
    public var representative: Double? {
        [cpuAverage, gpuAverage].compactMap { $0 }.max()
    }
}

public final class TemperatureReader {
    private let smc: SMCClient
    private let chip: AppleSiliconChip?

    private static let temperatureTypes: Set<String> = ["flt ", "sp78"]
    // Key existence is fixed per boot; resolve once and reuse across polls
    // (enumerating every SMC key costs thousands of kernel calls). Only table
    // hits are kept for good; heuristic or empty results are re-resolved after
    // `TemperatureEstimator.pollsBeforeReresolving` polls so a transient SMC
    // error at launch cannot stick until the next relaunch.
    private var resolvedKeys: ResolvedThermalKeys?
    private var didResolve = false
    private var pollsUntilReresolve = 0
    private var discoveredTemperatureKeys: [String]?

    public init(smc: SMCClient, chip: AppleSiliconChip? = SystemInfo.appleSiliconChip) {
        self.smc = smc
        self.chip = chip
    }

    /// Resolved CPU/GPU keys, or nil when the Mac exposes no usable sensor.
    public func thermalKeys() throws -> ResolvedThermalKeys? {
        if didResolve {
            // Table hits never expire; anything else waits out its cooldown.
            guard TemperatureEstimator.pollsBeforeReresolving(resolvedKeys) != nil else { return resolvedKeys }
            if pollsUntilReresolve > 0 {
                pollsUntilReresolve -= 1
                return resolvedKeys
            }
        }
        return try resolve()
    }

    private func resolve() throws -> ResolvedThermalKeys? {
        // Nothing usable last time: the cached key list may itself be the
        // product of a failed enumeration, so walk the SMC again.
        if didResolve, resolvedKeys == nil { discoveredTemperatureKeys = nil }

        var resolved: ResolvedThermalKeys?
        if let chip, let catalog = ThermalSensorCatalog.keys(for: chip) {
            // Cheap path: only probe the handful of keys the table names.
            let existing = Set((catalog.cpu + catalog.gpu).filter(isTemperatureKey))
            resolved = TemperatureEstimator.resolveKeys(catalog: catalog, existingKeys: existing)
            if resolved?.source != .catalog { resolved = nil }
        }
        if resolved == nil {
            resolved = TemperatureEstimator.resolveKeys(catalog: nil, existingKeys: Set(try discoveredKeys()))
        }
        resolvedKeys = resolved
        didResolve = true
        pollsUntilReresolve = TemperatureEstimator.pollsBeforeReresolving(resolved) ?? 0
        return resolved
    }

    public func summary() throws -> ThermalSummary? {
        guard let keys = try thermalKeys() else { return nil }
        let readings = try readTemperatures(keys: keys.cpu + keys.gpu)
        return TemperatureEstimator.summarize(readings: readings, keys: keys)
    }

    public func representativeTemperature() throws -> Double? {
        try summary()?.representative
    }

    /// CPU and GPU readings by default; every temperature key with `includeAll`.
    public func readings(includeAll: Bool) throws -> [TemperatureReading] {
        let keys: [String]
        if includeAll {
            keys = try discoveredKeys()
        } else if let resolved = try thermalKeys() {
            keys = resolved.cpu + resolved.gpu
        } else {
            keys = []
        }
        return try readTemperatures(keys: keys).sorted { $0.key < $1.key }
    }

    /// 透传 IOKit 连接级错误以便 SMCPool 重建连接，仅忽略单键固件缺失等错误。
    private func readTemperatures(keys: [String]) throws -> [TemperatureReading] {
        var result: [TemperatureReading] = []
        result.reserveCapacity(keys.count)
        for key in keys {
            do {
                if let reading = try readTemperature(key: key) {
                    result.append(reading)
                }
            } catch let error as SMCError where error.isConnectionError {
                throw error
            } catch {
                continue
            }
        }
        return result
    }

    private func discoveredKeys() throws -> [String] {
        if let discoveredTemperatureKeys { return discoveredTemperatureKeys }
        let keys = try smc.enumerateKeys().filter { $0.hasPrefix("T") && isTemperatureKey($0) }
        discoveredTemperatureKeys = keys
        return keys
    }

    private func isTemperatureKey(_ key: String) -> Bool {
        (try? smc.keyInfo(key)).map { Self.temperatureTypes.contains($0.typeName) } == true
    }

    private func readTemperature(key: String) throws -> TemperatureReading? {
        let value = try smc.readKey(key)
        guard Self.temperatureTypes.contains(value.info.typeName),
            let celsius = value.number,
            celsius.isFinite,
            celsius >= -20,
            celsius <= 130
        else {
            return nil
        }

        return TemperatureReading(key: key, type: value.info.typeName, celsius: celsius)
    }
}

enum TemperatureEstimator {
    /// Readings outside this band are sensor glitches or idle placeholders.
    /// The ceiling matches `readTemperature`: M3/M4 Max cores pass 110°C under
    /// load, and dropping them would lower the curve input exactly when the
    /// chip is hottest.
    static let plausibleRange: ClosedRange<Double> = 20...130
    /// Fewer catalog hits than this means the table does not describe this
    /// Mac (e.g. a new chip reusing an old key name).
    static let minimumCatalogCPUHits = 2

    /// CPU core (`Tp`/`Te`, plus M3-style `Tf0*`/`Tf4*`) and GPU (`Tg`, plus
    /// M3-style `Tf1*`/`Tf2*`) prefixes used when no catalog matches.
    /// Power-delivery (`TPD`/`TRD`/`TTD`), skin (`Ts`), memory (`Tm`), battery
    /// (`TB`), and board (`TfC`) sensors barely follow load, so they are
    /// excluded on purpose — mixing them in once read 10–16°C low on M1 Max.
    static let heuristicCPUPrefixes = ["Tp", "Te", "Tf0", "Tf4"]
    static let heuristicGPUPrefixes = ["Tg", "Tf1", "Tf2"]

    static func pollsBeforeReresolving(_ keys: ResolvedThermalKeys?) -> Int? {
        switch keys?.source {
        case .catalog?:
            // Table hits are definitive for this boot.
            return nil
        case .heuristic?:
            // Re-probe the cheap catalog path now and then: a transient
            // firmware error at launch can push a known chip onto the heuristic.
            return 300
        case nil:
            return 30
        }
    }

    static func resolveKeys(catalog: ThermalSensorKeys?, existingKeys: Set<String>) -> ResolvedThermalKeys? {
        if let catalog {
            let cpu = catalog.cpu.filter(existingKeys.contains)
            if cpu.count >= minimumCatalogCPUHits {
                return ResolvedThermalKeys(cpu: cpu, gpu: catalog.gpu.filter(existingKeys.contains), source: .catalog)
            }
        }

        let sorted = existingKeys.sorted()
        let cpu = sorted.filter { key in heuristicCPUPrefixes.contains { key.hasPrefix($0) } }
        let gpu = sorted.filter { key in heuristicGPUPrefixes.contains { key.hasPrefix($0) } }
        guard !cpu.isEmpty || !gpu.isEmpty else { return nil }
        return ResolvedThermalKeys(cpu: cpu, gpu: gpu, source: .heuristic)
    }

    static func summarize(readings: [TemperatureReading], keys: ResolvedThermalKeys) -> ThermalSummary? {
        let byKey = readings.reduce(into: [String: Double]()) { result, reading in
            if reading.celsius.isFinite, plausibleRange.contains(reading.celsius) {
                result[reading.key] = reading.celsius
            }
        }
        let cpu = keys.cpu.compactMap { byKey[$0] }
        let gpu = keys.gpu.compactMap { byKey[$0] }
        guard !cpu.isEmpty || !gpu.isEmpty else { return nil }

        // The heuristic may pick up a stray non-core sensor; trim the extremes.
        let trim = keys.source == .heuristic ? 0.15 : 0
        return ThermalSummary(
            cpuAverage: trimmedMean(cpu, trimFraction: trim),
            cpuMax: cpu.max(),
            cpuSensorCount: cpu.count,
            gpuAverage: trimmedMean(gpu, trimFraction: trim),
            gpuMax: gpu.max(),
            gpuSensorCount: gpu.count,
            source: keys.source
        )
    }

    private static func trimmedMean(_ values: [Double], trimFraction: Double) -> Double? {
        var sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let trimCount = Int(Double(sorted.count) * trimFraction)
        if trimCount > 0, sorted.count > trimCount * 2 {
            sorted.removeFirst(trimCount)
            sorted.removeLast(trimCount)
        }
        return sorted.reduce(0, +) / Double(sorted.count)
    }
}

/// Damps sensor noise without hiding real load: rises follow within a few
/// ticks (a 40→80°C jump shows above 70°C after 4 ticks), while falls stay
/// slow so the fan curve does not hunt when a burst ends.
public struct TemperatureSmoother: Sendable {
    private var current: Double?

    public init(initial: Double? = nil) {
        current = initial
    }

    public mutating func reset(to value: Double? = nil) {
        current = value
    }

    public mutating func update(with rawValue: Double?) -> Double? {
        guard let rawValue, rawValue.isFinite else {
            return nil
        }
        guard let currentValue = current else {
            current = rawValue
            return rawValue
        }

        let delta = rawValue - currentValue
        let maxStep = delta >= 0 ? 15.0 : 4.0
        let limited = currentValue + min(max(delta, -maxStep), maxStep)
        let alpha = delta >= 0 ? 0.6 : 0.35
        let next = currentValue + (limited - currentValue) * alpha
        current = next
        return next
    }
}
