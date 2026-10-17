import Foundation
import Testing

@testable import MyFanApp

@Test func autoDisplayStyleTurnsCompactAtThreeModules() {
    #expect(!ModuleDisplayStyle.auto.usesCompactLayout(enabledModuleCount: 0))
    #expect(!ModuleDisplayStyle.auto.usesCompactLayout(enabledModuleCount: 2))
    #expect(ModuleDisplayStyle.auto.usesCompactLayout(enabledModuleCount: 3))
    #expect(ModuleDisplayStyle.auto.usesCompactLayout(enabledModuleCount: 4))
}

@Test func explicitDisplayStylesIgnoreModuleCount() {
    #expect(!ModuleDisplayStyle.chart.usesCompactLayout(enabledModuleCount: 4))
    #expect(ModuleDisplayStyle.compact.usesCompactLayout(enabledModuleCount: 1))
}

@MainActor
@Test func newUsersGetAutoStyleAndCompactWithManyModules() {
    let defaults = UserDefaults(suiteName: "module-display-\(UUID().uuidString)")!
    let settings = AppSettingsStore(defaults: defaults)

    #expect(settings.moduleDisplayStyle == .auto)
    settings.showsCPUModule = true
    settings.showsMemoryModule = true
    #expect(!settings.usesCompactModules)
    settings.showsNetworkModule = true
    #expect(settings.usesCompactModules)

    settings.moduleDisplayStyle = .chart
    #expect(!settings.usesCompactModules)
    #expect(AppSettingsStore(defaults: defaults).moduleDisplayStyle == .chart)
}

@Test func tinyByteRateStaysWithinFourCharacters() {
    #expect(AppFormatters.byteRateTiny(nil) == "--")
    #expect(AppFormatters.byteRateTiny(0) == "0K")
    #expect(AppFormatters.byteRateTiny(12 * 1024) == "12K")
    #expect(AppFormatters.byteRateTiny(999 * 1024) == "999K")
    #expect(AppFormatters.byteRateTiny(1.25 * 1_048_576) == "1.2M")
    #expect(AppFormatters.byteRateTiny(42 * 1_048_576) == "42M")
    #expect(AppFormatters.byteRateTiny(3.4 * 1_073_741_824) == "3.4G")

    let samples: [Double] = [0, 512, 1023, 999_000, 1_023_000, 9_990_000, 10_400_000, 999_000_000, 5e9, 5e12]
    for rate in samples {
        #expect(AppFormatters.byteRateTiny(rate).count <= 4, "\(rate)")
    }
}
