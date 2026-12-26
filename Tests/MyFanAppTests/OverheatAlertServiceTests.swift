import XCTest

@testable import MyFanApp

@MainActor
final class OverheatAlertServiceTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        suiteName = "OverheatAlertServiceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testDefaultsMatchProductSpec() {
        let settings = AppSettingsStore(defaults: defaults)
        XCTAssertTrue(settings.overheatAlertsEnabled)
        XCTAssertEqual(settings.overheatThresholdCelsius, 85)
        XCTAssertEqual(settings.overheatSustainSeconds, 30)
    }

    func testSettingsClampAndPersist() {
        let settings = AppSettingsStore(defaults: defaults)
        settings.overheatThresholdCelsius = 30
        XCTAssertEqual(settings.overheatThresholdCelsius, 50)
        settings.overheatThresholdCelsius = 140
        settings.overheatSustainSeconds = 1
        settings.overheatAlertsEnabled = false
        XCTAssertEqual(settings.overheatThresholdCelsius, 105)
        XCTAssertEqual(settings.overheatSustainSeconds, 5)

        let reloaded = AppSettingsStore(defaults: defaults)
        XCTAssertFalse(reloaded.overheatAlertsEnabled)
        XCTAssertEqual(reloaded.overheatThresholdCelsius, 105)
        XCTAssertEqual(reloaded.overheatSustainSeconds, 5)
    }

    func testBannerStateFollowsTrackerAndClearsWhenDisabled() {
        let settings = AppSettingsStore(defaults: defaults)
        let service = OverheatAlertService(settings: settings, monitor: FanMonitor())

        service.evaluate(temperatureCelsius: 99, now: 0)
        XCTAssertFalse(service.isOverheated)
        service.evaluate(temperatureCelsius: 99, now: 30)
        XCTAssertTrue(service.isOverheated)

        settings.overheatAlertsEnabled = false
        XCTAssertFalse(service.isOverheated)
        service.evaluate(temperatureCelsius: 99, now: 100)
        XCTAssertFalse(service.isOverheated, "关闭后不再判定")
    }
}
