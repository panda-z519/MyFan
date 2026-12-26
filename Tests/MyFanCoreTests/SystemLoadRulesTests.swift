import Testing

@testable import MyFanCore

@Test func cpuUsagePercentFromTickDeltas() {
    let previous = CPULoadTicks(user: 100, system: 50, idle: 850, nice: 0)
    let current = CPULoadTicks(user: 130, system: 60, idle: 910, nice: 0)

    let percent = SystemLoadRules.cpuUsagePercent(previous: previous, current: current)

    #expect(abs((percent ?? -1) - 40) < 0.001)
}

@Test func cpuUsagePercentIsNilWithoutElapsedTicks() {
    let sample = CPULoadTicks(user: 100, system: 50, idle: 850, nice: 0)

    #expect(SystemLoadRules.cpuUsagePercent(previous: sample, current: sample) == nil)
}

@Test func cpuUsagePercentIsNilAfterCounterReset() {
    let previous = CPULoadTicks(user: 100, system: 50, idle: 850, nice: 0)
    let current = CPULoadTicks(user: 10, system: 5, idle: 85, nice: 0)

    #expect(SystemLoadRules.cpuUsagePercent(previous: previous, current: current) == nil)
}

@Test func memoryUsedPercentFromBytes() {
    let percent = SystemLoadRules.memoryUsedPercent(usedBytes: 12_000, totalBytes: 16_000)

    #expect(abs((percent ?? -1) - 75) < 0.001)
}

@Test func memoryUsedPercentClampsAndRejectsZeroTotal() {
    #expect(SystemLoadRules.memoryUsedPercent(usedBytes: 1, totalBytes: 0) == nil)
    #expect(SystemLoadRules.memoryUsedPercent(usedBytes: 20, totalBytes: 10) == 100)
}

@Test func byteRateFromCounterDeltas() {
    let rate = SystemLoadRules.byteRate(previousBytes: 1_000, currentBytes: 3_000, elapsedSeconds: 2)

    #expect(abs((rate ?? -1) - 1_000) < 0.001)
}

@Test func byteRateIsNilOnResetOrZeroElapsed() {
    #expect(SystemLoadRules.byteRate(previousBytes: 3_000, currentBytes: 1_000, elapsedSeconds: 2) == nil)
    #expect(SystemLoadRules.byteRate(previousBytes: 1_000, currentBytes: 3_000, elapsedSeconds: 0) == nil)
}

@Test func memoryPressurePrefersKernelLevelOverPercent() {
    #expect(SystemLoadRules.memoryPressureLevel(sysctlLevel: 1, usedPercent: 95) == .normal)
    #expect(SystemLoadRules.memoryPressureLevel(sysctlLevel: 2, usedPercent: 10) == .elevated)
    #expect(SystemLoadRules.memoryPressureLevel(sysctlLevel: 4, usedPercent: 10) == .high)
}

@Test func memoryPressureFallsBackToPercentWithoutKernelLevel() {
    #expect(SystemLoadRules.memoryPressureLevel(sysctlLevel: nil, usedPercent: 50) == .normal)
    #expect(SystemLoadRules.memoryPressureLevel(sysctlLevel: 0, usedPercent: 80) == .elevated)
    #expect(SystemLoadRules.memoryPressureLevel(sysctlLevel: nil, usedPercent: 95) == .high)
    #expect(SystemLoadRules.memoryPressureLevel(sysctlLevel: nil, usedPercent: nil) == .normal)
}

@Test func customLoadBandUsesConfiguredThresholds() {
    #expect(SystemLoadRules.loadBand(forPercent: nil, normalUpperPercent: 10, hotLowerPercent: 60) == .normal)
    #expect(SystemLoadRules.loadBand(forPercent: 9.9, normalUpperPercent: 10, hotLowerPercent: 60) == .normal)
    #expect(SystemLoadRules.loadBand(forPercent: 10, normalUpperPercent: 10, hotLowerPercent: 60) == .elevated)
    #expect(SystemLoadRules.loadBand(forPercent: 59.9, normalUpperPercent: 10, hotLowerPercent: 60) == .elevated)
    #expect(SystemLoadRules.loadBand(forPercent: 60, normalUpperPercent: 10, hotLowerPercent: 60) == .high)
}

@Test func customLoadBandClampsAndOrdersThresholds() {
    // Inverted pair: hot floor is lifted to the normal ceiling, never below.
    #expect(SystemLoadRules.loadBand(forPercent: 50, normalUpperPercent: 80, hotLowerPercent: 20) == .normal)
    #expect(SystemLoadRules.loadBand(forPercent: 90, normalUpperPercent: 80, hotLowerPercent: 20) == .high)
    // Out-of-range thresholds clamp to 0...100.
    #expect(SystemLoadRules.loadBand(forPercent: 5, normalUpperPercent: -10, hotLowerPercent: 150) == .elevated)
    #expect(SystemLoadRules.loadBand(forPercent: 100, normalUpperPercent: 120, hotLowerPercent: 150) == .high)
}

@Test func memoryUsedBytesFollowsActivityMonitor() {
    // 本机实测的一组 vm_statistics64 页数（16 KB 页）：App 内存 + 联动 + 压缩，
    // 不含文件缓存、inactive、speculative。
    let used = SystemLoadRules.memoryUsedBytes(
        internalPages: 729_843,
        purgeablePages: 13_059,
        wiredPages: 251_596,
        compressorPages: 675_466,
        pageSize: 16_384
    )

    #expect(used == (729_843 - 13_059 + 251_596 + 675_466) * 16_384)
    let percent = SystemLoadRules.memoryUsedPercent(usedBytes: used, totalBytes: 32 * 1_073_741_824) ?? 0
    #expect(abs(percent - 78.4) < 0.1)
}

@Test func memoryBreakdownSplitsActivityMonitorCategories() {
    // 2026-12-26 本机实测（16 KB 页）：Anonymous 14.67 GB、purgeable 0.21 GB、
    // wired 3.27 GB、compressor 2.80 GB、file-backed 10.29 GB。
    let page: UInt64 = 16_384
    let breakdown = SystemLoadRules.memoryBreakdown(
        internalPages: 961_495,
        purgeablePages: 13_763,
        externalPages: 674_365,
        wiredPages: 214_302,
        compressorPages: 183_501,
        pageSize: page
    )

    #expect(breakdown.appBytes == (961_495 - 13_763) * page)
    #expect(breakdown.wiredBytes == 214_302 * page)
    #expect(breakdown.compressedBytes == 183_501 * page)
    // 缓存文件 = 文件映射页 + 可清除页，与活动监视器“缓存的文件”一致。
    #expect(breakdown.cachedFilesBytes == (674_365 + 13_763) * page)
    // 三项相加必须与“已使用内存”完全一致，界面上的分项才能对得上总数。
    let used = SystemLoadRules.memoryUsedBytes(
        internalPages: 961_495,
        purgeablePages: 13_763,
        wiredPages: 214_302,
        compressorPages: 183_501,
        pageSize: page
    )
    #expect(breakdown.usedBytes == used)
}

@Test func memoryBreakdownNeverUnderflows() {
    let breakdown = SystemLoadRules.memoryBreakdown(
        internalPages: 10,
        purgeablePages: 50,
        externalPages: 0,
        wiredPages: 3,
        compressorPages: 2,
        pageSize: 4_096
    )

    #expect(breakdown.appBytes == 0)
    #expect(breakdown.usedBytes == 5 * 4_096)
    #expect(breakdown.cachedFilesBytes == 50 * 4_096)
}

@Test func memoryUsedBytesNeverUnderflowsWhenPurgeableExceedsInternal() {
    let used = SystemLoadRules.memoryUsedBytes(
        internalPages: 10,
        purgeablePages: 50,
        wiredPages: 3,
        compressorPages: 2,
        pageSize: 4_096
    )

    #expect(used == 5 * 4_096)
}
