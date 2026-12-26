import Foundation
import Testing

@testable import MyFanApp

@MainActor
@Test func defaultCurveTargetsCoreTemperatures() {
    let defaults = UserDefaults(suiteName: "default-curve-\(UUID().uuidString)")!
    let settings = AppSettingsStore(defaults: defaults)

    let temperatures = settings.curvePoints.map(\.temperatureCelsius)
    let percents = settings.curvePoints.map(\.percent)
    #expect(temperatures == [50, 60, 70, 80, 90])
    #expect(percents == [30, 40, 55, 75, 90])
}

@MainActor
@Test func savedCurveSurvivesDefaultChangeUntilReset() throws {
    let suite = "saved-curve-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    let legacyPoints = [
        CurvePoint(temperatureCelsius: 45, percent: 30),
        CurvePoint(temperatureCelsius: 85, percent: 90),
    ]
    defaults.set(try JSONEncoder().encode(legacyPoints), forKey: "curvePoints")

    let settings = AppSettingsStore(defaults: defaults)
    #expect(settings.curvePoints.map(\.temperatureCelsius) == [45, 85])

    settings.resetCurveDefaults()
    #expect(settings.curvePoints.map(\.temperatureCelsius) == [50, 60, 70, 80, 90])
    #expect(settings.curvePoints.map(\.percent) == [30, 40, 55, 75, 90])
}
