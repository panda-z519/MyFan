import Foundation

/// Apple Silicon generation, parsed from `machdep.cpu.brand_string`.
/// SMC temperature keys are reused across generations with different meanings
/// (M1's `Tp09` is an efficiency core, M2's is a performance core), so the
/// catalog below must be selected per generation.
public enum AppleSiliconFamily: String, CaseIterable, Sendable {
    case m1
    case m2
    case m3
    case m4
    case m5
    case m6
    case a18Pro
}

public enum AppleSiliconTier: String, Sendable {
    case base
    case pro
    case max
    case ultra
}

public struct AppleSiliconChip: Equatable, Sendable {
    public let family: AppleSiliconFamily
    public let tier: AppleSiliconTier

    public init(family: AppleSiliconFamily, tier: AppleSiliconTier) {
        self.family = family
        self.tier = tier
    }

    /// Parses brand strings such as "Apple M1 Max" or "Apple A18 Pro";
    /// returns nil for Intel or generations without a catalog.
    public init?(brandString: String) {
        let words = brandString.split(separator: " ").map(String.init)
        guard words.count >= 2, words[0] == "Apple" else { return nil }
        let suffix = words.count >= 3 ? words[2].lowercased() : ""

        if words[1] == "A18" {
            guard suffix == "pro" else { return nil }
            self.init(family: .a18Pro, tier: .base)
            return
        }

        let model = words[1]
        guard model.hasPrefix("M"), let family = AppleSiliconFamily(rawValue: model.lowercased()),
            family != .a18Pro
        else {
            return nil
        }
        switch suffix {
        case "pro":
            self.init(family: family, tier: .pro)
        case "max":
            self.init(family: family, tier: .max)
        case "ultra":
            self.init(family: family, tier: .ultra)
        default:
            // Plain chip, or a qualifier such as "(Virtual)".
            self.init(family: family, tier: .base)
        }
    }

    public var displayName: String {
        let name = family == .a18Pro ? "A18 Pro" : family.rawValue.uppercased()
        return tier == .base ? name : "\(name) \(tier.rawValue.capitalized)"
    }
}

/// CPU core and GPU temperature keys for one chip.
public struct ThermalSensorKeys: Equatable, Sendable {
    public let cpu: [String]
    public let gpu: [String]

    public init(cpu: [String], gpu: [String]) {
        self.cpu = cpu
        self.gpu = gpu
    }
}

/// Per-generation SMC keys for CPU cores and GPU clusters.
///
/// Only the M1 Max table is verified on real hardware in this repo; the other
/// generations use documented community Apple Silicon SMC key layouts, and
/// `TemperatureEstimator.resolveKeys` falls back to a prefix heuristic whenever
/// a table barely matches the keys a Mac actually exposes.
public enum ThermalSensorCatalog {
    public static func keys(for chip: AppleSiliconChip) -> ThermalSensorKeys? {
        switch chip.family {
        case .m1:
            return ThermalSensorKeys(
                cpu: ["Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"],
                gpu: ["Tg05", "Tg0D", "Tg0L", "Tg0T"]
            )
        case .m2:
            return ThermalSensorKeys(
                cpu: [
                    "Tp1h", "Tp1t", "Tp1p", "Tp1l",
                    "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j",
                ],
                gpu: ["Tg0f", "Tg0j"]
            )
        case .m3:
            return ThermalSensorKeys(
                cpu: [
                    "Te05", "Te0L", "Te0P", "Te0S",
                    "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E",
                    "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E",
                ],
                gpu: ["Tf14", "Tf18", "Tf19", "Tf1A", "Tf24", "Tf28", "Tf29", "Tf2A"]
            )
        case .m4:
            let tierGPU = chip.tier == .base ? ["Tg0G", "Tg0H"] : ["Tg1U", "Tg1k"]
            return ThermalSensorKeys(
                cpu: [
                    "Te05", "Te0S", "Te09", "Te0H",
                    "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y", "Tp0b", "Tp0e",
                ],
                gpu: tierGPU + ["Tg0K", "Tg0L", "Tg0d", "Tg0e", "Tg0j", "Tg0k"]
            )
        case .m5:
            return ThermalSensorKeys(
                cpu: [
                    "Tp00", "Tp04", "Tp08", "Tp0C", "Tp0G", "Tp0K",
                    "Tp0O", "Tp0R", "Tp0U", "Tp0X", "Tp0a", "Tp0d",
                    "Tp0g", "Tp0j", "Tp0m", "Tp0p", "Tp0u", "Tp0y",
                ],
                gpu: ["Tg0U", "Tg0X", "Tg0d", "Tg0g", "Tg0j", "Tg1Y", "Tg1c", "Tg1g"]
            )
        case .m6:
            return ThermalSensorKeys(
                cpu: [
                    "Tp0j", "Tp0g", "Tp09", "Tp07",
                    "Tp0m", "Tp0L", "Tp0I", "Tp0d", "Tp0E", "Tp0G", "Tp0b", "Tp05",
                    "Te07", "Te08", "Te09", "Te0c", "Te0h", "Te0i",
                ],
                gpu: [
                    "Tg1e", "Tg0d", "Tg0c", "Tg0b", "Tg1c", "Tg1d",
                    "Tg07", "Tg1f", "Tg09", "Tg0a", "Tg1g", "Tg1h",
                ]
            )
        case .a18Pro:
            return ThermalSensorKeys(cpu: ["Te05", "Te0S", "Tp05", "Tp0D"], gpu: ["Tg05"])
        }
    }
}
