import MyFanCore
import Testing

@testable import MyFanApp

private func stats(cpu: Double?, memory: Double?, up: Double?, down: Double?) -> SystemLoadSnapshot {
    var snapshot = SystemLoadSnapshot()
    snapshot.cpuPercent = cpu
    snapshot.memoryPercent = memory
    snapshot.uploadBytesPerSecond = up
    snapshot.downloadBytesPerSecond = down
    return snapshot
}

@Test func compactValuesIgnoreChartHistories() {
    let sample = stats(cpu: 12.2, memory: 64.4, up: 2_048, down: 300)
    let first = ModuleDisplayValues.make(
        stats: sample, cpuHistory: [1, 2, 3], memoryHistory: [4, 5], battery: nil, compact: true)
    let later = ModuleDisplayValues.make(
        stats: sample, cpuHistory: [2, 3, 4], memoryHistory: [5, 6], battery: nil, compact: true)

    // 精简样式不画走势图：历史每秒变化也不算“显示内容变化”。
    #expect(first == later)
    #expect(first.cpuHistory.isEmpty)
}

@Test func chartValuesCarryHistories() {
    let sample = stats(cpu: 12, memory: 64, up: nil, down: nil)
    let first = ModuleDisplayValues.make(
        stats: sample, cpuHistory: [1, 2, 3], memoryHistory: [4], battery: nil, compact: false)
    let later = ModuleDisplayValues.make(
        stats: sample, cpuHistory: [2, 3, 4], memoryHistory: [4], battery: nil, compact: false)

    #expect(first != later)
}

@Test func valuesOnlyChangeWhenShownTextChanges() {
    // 12.2% 与 11.6% 都显示为 12%，网络 2.0K 与 2.3K 都显示为 "2K"。
    let first = ModuleDisplayValues.make(
        stats: stats(cpu: 12.2, memory: 64.4, up: 2_048, down: 0),
        cpuHistory: [], memoryHistory: [], battery: nil, compact: true)
    let same = ModuleDisplayValues.make(
        stats: stats(cpu: 11.6, memory: 63.9, up: 2_300, down: 100),
        cpuHistory: [], memoryHistory: [], battery: nil, compact: true)
    let changed = ModuleDisplayValues.make(
        stats: stats(cpu: 13, memory: 64, up: 2_048, down: 0),
        cpuHistory: [], memoryHistory: [], battery: nil, compact: true)

    #expect(first == same)
    #expect(first != changed)
    #expect(first.uploadText == "2K")
    #expect(first.uploadActive)
    #expect(!first.downloadActive)
}

@Test func batteryValuesRoundAndTrackCharging() {
    let battery = BatterySnapshot(percent: 54.4, state: .charging)
    let values = ModuleDisplayValues.make(
        stats: SystemLoadSnapshot(), cpuHistory: [], memoryHistory: [], battery: battery, compact: true)

    #expect(values.batteryPercent == 54)
    #expect(values.batteryCharging)
    #expect(values.cpuPercent == nil)
}
