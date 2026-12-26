import XCTest

@testable import MyFanApp

@MainActor
final class WelcomePresentationTests: XCTestCase {
    func testFreshInstallShowsWelcome() {
        XCTAssertTrue(WelcomeWindowController.needsFirstWelcome(persisted: nil))
        XCTAssertTrue(WelcomeWindowController.needsFirstWelcome(persisted: [:]))
    }

    func testConfiguredInstallKeepsExistingExperience() {
        XCTAssertFalse(WelcomeWindowController.needsFirstWelcome(persisted: ["controlMode": "automatic"]))
        XCTAssertFalse(WelcomeWindowController.needsFirstWelcome(persisted: ["performanceMode": "efficient"]))
        XCTAssertFalse(WelcomeWindowController.needsFirstWelcome(persisted: ["helperEverReady": true]))
        // 过热提醒、电池模块与菜单栏显示样式等新增键同样应识别为老用户。
        for key in [
            "overheatAlertsEnabled",
            "overheatThresholdCelsius",
            "overheatSustainSeconds",
            "showsBatteryModule",
            "batteryModuleColorMode",
            "menuBarModulesDisplayStyle",
        ] {
            XCTAssertFalse(
                WelcomeWindowController.needsFirstWelcome(persisted: [key: true]),
                "期望 \(key) 能识别为已配置过的老用户"
            )
        }
    }

    func testInterruptedWelcomeResumesAfterSettingsAreWritten() {
        XCTAssertTrue(
            WelcomeWindowController.needsFirstWelcome(persisted: [
                "hasStartedWelcome": true, "performanceMode": "efficient",
            ]))
    }

    func testExplicitCompletionWinsOverInterruptedMarker() {
        XCTAssertFalse(
            WelcomeWindowController.needsFirstWelcome(persisted: [
                "hasCompletedWelcome": true, "hasStartedWelcome": true,
            ]))
    }
}
