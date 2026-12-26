import Testing

@testable import MyFanCore

/// 2026-12-26 在 M1 Max（MacBookPro18,2）空闲时实测的一组 SMC 读数（截取）。
/// 旧实现取 TPD/TRD 等电源、板级键，得出约 41°C；CPU 核心实际约 52°C。
private let m1MaxIdleReadings: [TemperatureReading] = [
    ("TPD0", 39.2), ("TPD5", 38.9), ("TPD7", 39.2), ("TPDX", 39.4),
    ("TRD5", 41.9), ("TRD6", 42.1), ("TRDX", 44.1),
    ("Ts0P", 40.4), ("Ts00", 26.0), ("Tm00", 40.0), ("TB0T", 27.7),
    ("Tp09", 53.2), ("Tp0T", 52.4), ("Tp01", 54.5), ("Tp05", 52.6), ("Tp0D", 53.1),
    ("Tp0H", 52.6), ("Tp0L", 50.8), ("Tp0P", 52.9), ("Tp0X", 49.9), ("Tp0b", 51.6),
    ("Tg05", 51.2), ("Tg0D", 50.1), ("Tg0L", 48.5), ("Tg0T", 50.2),
].map { TemperatureReading(key: $0.0, type: "flt ", celsius: $0.1) }

// MARK: - 芯片代际解析

@Test func appleSiliconChipParsesBrandStrings() {
    #expect(AppleSiliconChip(brandString: "Apple M1") == AppleSiliconChip(family: .m1, tier: .base))
    #expect(AppleSiliconChip(brandString: "Apple M1 Max") == AppleSiliconChip(family: .m1, tier: .max))
    #expect(AppleSiliconChip(brandString: "Apple M2 Pro") == AppleSiliconChip(family: .m2, tier: .pro))
    #expect(AppleSiliconChip(brandString: "Apple M3 Ultra") == AppleSiliconChip(family: .m3, tier: .ultra))
    #expect(AppleSiliconChip(brandString: "Apple M4 Max") == AppleSiliconChip(family: .m4, tier: .max))
    #expect(AppleSiliconChip(brandString: "Apple M5") == AppleSiliconChip(family: .m5, tier: .base))
    #expect(AppleSiliconChip(brandString: "Apple M6 Pro") == AppleSiliconChip(family: .m6, tier: .pro))
    #expect(AppleSiliconChip(brandString: "Apple A18 Pro") == AppleSiliconChip(family: .a18Pro, tier: .base))
    // 虚拟机等带后缀的型号按同代识别，不降级成启发式。
    #expect(AppleSiliconChip(brandString: "Apple M2 (Virtual)") == AppleSiliconChip(family: .m2, tier: .base))
    #expect(AppleSiliconChip(brandString: "Apple M1 Pro (Virtual)") == AppleSiliconChip(family: .m1, tier: .pro))
}

@Test func appleSiliconChipRejectsUnknownBrandStrings() {
    #expect(AppleSiliconChip(brandString: "Intel(R) Core(TM) i9-9980HK CPU @ 2.40GHz") == nil)
    #expect(AppleSiliconChip(brandString: "Apple M9") == nil)
    #expect(AppleSiliconChip(brandString: "Apple Silicon") == nil)
    #expect(AppleSiliconChip(brandString: "") == nil)
}

// MARK: - 传感器键表

@Test func thermalCatalogUsesM1CoreKeysNotPowerSensors() throws {
    let keys = try #require(ThermalSensorCatalog.keys(for: AppleSiliconChip(family: .m1, tier: .max)))
    #expect(keys.cpu.contains("Tp01"))
    #expect(keys.cpu.contains("Tp09"))
    #expect(keys.gpu == ["Tg05", "Tg0D", "Tg0L", "Tg0T"])
    #expect(!(keys.cpu + keys.gpu).contains { $0.hasPrefix("TPD") || $0.hasPrefix("TRD") })
}

@Test func thermalCatalogSplitsM4GPUKeysByTier() throws {
    let base = try #require(ThermalSensorCatalog.keys(for: AppleSiliconChip(family: .m4, tier: .base)))
    let max = try #require(ThermalSensorCatalog.keys(for: AppleSiliconChip(family: .m4, tier: .max)))
    #expect(base.gpu.contains("Tg0G"))
    #expect(!base.gpu.contains("Tg1U"))
    #expect(max.gpu.contains("Tg1U"))
    #expect(!max.gpu.contains("Tg0G"))
}

@Test func thermalCatalogCoversEveryKnownFamily() {
    for family in AppleSiliconFamily.allCases {
        let keys = ThermalSensorCatalog.keys(for: AppleSiliconChip(family: family, tier: .base))
        #expect(keys != nil, "missing catalog for \(family)")
        #expect((keys?.cpu.count ?? 0) >= 2, "too few CPU keys for \(family)")
    }
}

// MARK: - 键选择

@Test func resolveKeysPrefersCatalogHitsOnM1Max() throws {
    let catalog = ThermalSensorCatalog.keys(for: AppleSiliconChip(family: .m1, tier: .max))
    let resolved = try #require(
        TemperatureEstimator.resolveKeys(catalog: catalog, existingKeys: Set(m1MaxIdleReadings.map(\.key)))
    )
    #expect(resolved.source == .catalog)
    #expect(resolved.cpu.count == 10)
    #expect(resolved.gpu.count == 4)
}

@Test func resolveKeysFallsBackToHeuristicWithoutCatalog() throws {
    let resolved = try #require(
        TemperatureEstimator.resolveKeys(catalog: nil, existingKeys: Set(m1MaxIdleReadings.map(\.key)))
    )
    #expect(resolved.source == .heuristic)
    #expect(resolved.cpu.allSatisfy { $0.hasPrefix("Tp") || $0.hasPrefix("Te") || $0.hasPrefix("Tf") })
    #expect(resolved.gpu.allSatisfy { $0.hasPrefix("Tg") })
    // 电源、板级、外壳、内存、电池传感器一律排除。
    let all = resolved.cpu + resolved.gpu
    for excluded in ["TPD0", "TRD5", "Ts0P", "Ts00", "Tm00", "TB0T"] {
        #expect(!all.contains(excluded))
    }
}

@Test func resolveKeysFallsBackWhenCatalogBarelyMatches() throws {
    // 键表只命中 1 个 CPU 键（例如新机型复用了旧键名），不足以代表 CPU，改走启发式。
    let catalog = ThermalSensorKeys(cpu: ["Tp01", "Tp05", "Tp09"], gpu: ["Tg05"])
    let resolved = try #require(
        TemperatureEstimator.resolveKeys(catalog: catalog, existingKeys: ["Tp01", "Tp0x", "Tp0y", "Tg05", "TPD0"])
    )
    #expect(resolved.source == .heuristic)
    #expect(Set(resolved.cpu) == ["Tp01", "Tp0x", "Tp0y"])
}

@Test func resolveKeysHeuristicSplitsTfFamilyAndSkipsTfC() throws {
    // M3 类布局：Tf0*/Tf4* 是 CPU，Tf1*/Tf2* 是 GPU；TfC* 是板级传感器。
    let resolved = try #require(
        TemperatureEstimator.resolveKeys(
            catalog: nil,
            existingKeys: ["Tf04", "Tf49", "Tf14", "Tf28", "TfC2", "TfC4", "Te05"]
        )
    )
    #expect(Set(resolved.cpu) == ["Tf04", "Tf49", "Te05"])
    #expect(Set(resolved.gpu) == ["Tf14", "Tf28"])
}

@Test func resolveKeysReturnsNilWithoutAnyCPUOrGPUSensor() {
    #expect(TemperatureEstimator.resolveKeys(catalog: nil, existingKeys: ["TPD0", "TRD5", "TB0T"]) == nil)
}

// MARK: - 汇总

@Test func summaryMatchesCPUCoresOnM1MaxInsteadOfPowerSensors() throws {
    let catalog = ThermalSensorCatalog.keys(for: AppleSiliconChip(family: .m1, tier: .max))
    let resolved = try #require(
        TemperatureEstimator.resolveKeys(catalog: catalog, existingKeys: Set(m1MaxIdleReadings.map(\.key)))
    )
    let summary = try #require(TemperatureEstimator.summarize(readings: m1MaxIdleReadings, keys: resolved))

    #expect(abs((summary.cpuAverage ?? 0) - 52.36) < 0.01)
    #expect(summary.cpuMax == 54.5)
    #expect(abs((summary.gpuAverage ?? 0) - 50.0) < 0.01)
    #expect(summary.gpuMax == 51.2)
    // 主温度取 CPU 均值与 GPU 均值中较高者。
    #expect(abs((summary.representative ?? 0) - 52.36) < 0.01)
}

@Test func summaryRepresentativeFollowsHotterGPU() throws {
    let keys = ResolvedThermalKeys(cpu: ["Tp01", "Tp05"], gpu: ["Tg05", "Tg0D"], source: .catalog)
    let summary = try #require(
        TemperatureEstimator.summarize(
            readings: [
                TemperatureReading(key: "Tp01", type: "flt ", celsius: 50),
                TemperatureReading(key: "Tp05", type: "flt ", celsius: 52),
                TemperatureReading(key: "Tg05", type: "flt ", celsius: 70),
                TemperatureReading(key: "Tg0D", type: "flt ", celsius: 74),
            ],
            keys: keys
        )
    )
    #expect(summary.representative == 72)
}

@Test func summaryDropsImplausibleReadings() throws {
    let keys = ResolvedThermalKeys(cpu: ["Tp01", "Tp05", "Tp09"], gpu: ["Tg05"], source: .catalog)
    let summary = try #require(
        TemperatureEstimator.summarize(
            readings: [
                TemperatureReading(key: "Tp01", type: "flt ", celsius: 60),
                TemperatureReading(key: "Tp05", type: "flt ", celsius: 0),
                TemperatureReading(key: "Tp09", type: "flt ", celsius: 135),
                TemperatureReading(key: "Tg05", type: "flt ", celsius: 5),
            ],
            keys: keys
        )
    )
    #expect(summary.cpuAverage == 60)
    #expect(summary.cpuSensorCount == 1)
    #expect(summary.gpuAverage == nil)
    #expect(summary.representative == 60)
}

@Test func summaryKeepsHotCoresAbove110() throws {
    // M3/M4 Max 满载时核心可超过 110°C：最热的时候绝不能把它们丢掉。
    let keys = ResolvedThermalKeys(cpu: ["Tp01", "Tp05"], gpu: ["Tg05"], source: .catalog)
    let summary = try #require(
        TemperatureEstimator.summarize(
            readings: [
                TemperatureReading(key: "Tp01", type: "flt ", celsius: 112),
                TemperatureReading(key: "Tp05", type: "flt ", celsius: 114),
                TemperatureReading(key: "Tg05", type: "flt ", celsius: 75),
            ],
            keys: keys
        )
    )
    #expect(summary.cpuAverage == 113)
    #expect(summary.representative == 113)
}

@Test func unresolvedKeysAreRetriedButCatalogHitsStay() {
    // 启动时一次瞬时 SMC 失败不能永久缓存成“没有传感器”或启发式结果。
    let catalog = ResolvedThermalKeys(cpu: ["Tp01", "Tp05"], gpu: [], source: .catalog)
    let heuristic = ResolvedThermalKeys(cpu: ["Tp01"], gpu: [], source: .heuristic)
    #expect(TemperatureEstimator.pollsBeforeReresolving(catalog) == nil)
    #expect(TemperatureEstimator.pollsBeforeReresolving(nil) == 30)
    #expect(TemperatureEstimator.pollsBeforeReresolving(heuristic) == 300)
}

@Test func summaryIsNilWhenNothingPlausible() {
    let keys = ResolvedThermalKeys(cpu: ["Tp01"], gpu: [], source: .catalog)
    #expect(
        TemperatureEstimator.summarize(
            readings: [TemperatureReading(key: "Tp01", type: "flt ", celsius: 2)],
            keys: keys
        ) == nil
    )
}

// MARK: - 平滑

@Test func temperatureSmootherFollowsRealLoadQuickly() {
    // 满载时 CPU 从 40°C 跳到 80°C：4 秒内要显示到 70°C 以上，旧参数要 10 秒以上。
    var smoother = TemperatureSmoother(initial: 40)
    var shown = 40.0
    for _ in 0..<4 {
        shown = smoother.update(with: 80) ?? 0
    }
    #expect(shown >= 70)
}

@Test func temperatureSmootherStillDampsSingleTickSpikes() {
    var smoother = TemperatureSmoother(initial: 60)

    #expect(abs((smoother.update(with: 90) ?? 0) - 69) < 0.001)
    // 回落仍按慢速：步长 4°C、系数 0.35。
    #expect(abs((smoother.update(with: 60) ?? 0) - 67.6) < 0.001)
}

@Test func temperatureSmootherCoolsDownGradually() {
    var smoother = TemperatureSmoother(initial: 70)

    #expect(abs((smoother.update(with: 40) ?? 0) - 68.6) < 0.001)
}

@Test func temperatureSmootherIgnoresMissingAndNonFiniteReadings() {
    var smoother = TemperatureSmoother(initial: 60)

    #expect(smoother.update(with: nil) == nil)
    #expect(smoother.update(with: .nan) == nil)
    #expect(smoother.update(with: .infinity) == nil)
    // Dropped samples must not disturb the smoothed state.
    #expect(smoother.update(with: 60) == 60)
}

@Test func temperatureSmootherResetRestartsFromNextReading() {
    var smoother = TemperatureSmoother(initial: 60)

    smoother.reset()
    #expect(smoother.update(with: 90) == 90)

    smoother.reset(to: 40)
    #expect(abs((smoother.update(with: 90) ?? 0) - 49) < 0.001)
}
