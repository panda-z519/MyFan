import XCTest

@testable import MyFanApp

final class ManualPresetTests: XCTestCase {
    func testPresetsSpanTheAllowedRangeInOrder() {
        let range = 28.0...90.0
        let values = ManualPreset.allCases.map { $0.percent(in: range) }
        XCTAssertEqual(values.first, 28)
        XCTAssertEqual(values.last, 90)
        XCTAssertEqual(values, values.sorted())
        XCTAssertEqual(Set(values).count, values.count)
    }

    /// 全速必须遵守安全锁：区间上限就是全速，绝不越过。
    func testFullSpeedNeverExceedsTheLockedCeiling() {
        XCTAssertEqual(ManualPreset.full.percent(in: 28...90), 90)
        XCTAssertEqual(ManualPreset.full.percent(in: 0...100), 100)
        for preset in ManualPreset.allCases {
            XCTAssertTrue((28.0...90.0).contains(preset.percent(in: 28...90)))
        }
    }

    func testMatchingRecognizesOnlyExactPresetPositions() {
        let range = 28.0...90.0
        for preset in ManualPreset.allCases {
            XCTAssertEqual(ManualPreset.matching(percent: preset.percent(in: range), in: range), preset)
        }
        XCTAssertNil(ManualPreset.matching(percent: 61, in: range))
    }
}

final class ManualPresetSafetyTests: XCTestCase {
    /// 解锁后区间下限可能是 0，静音档也不能一键停转。
    func testQuietNeverStopsTheFans() {
        XCTAssertEqual(ManualPreset.quiet.percent(in: 0...100), ManualPreset.minimumPresetPercent)
        XCTAssertEqual(ManualPreset.full.percent(in: 0...100), 100)
        XCTAssertEqual(ManualPreset.quiet.percent(in: 28...90), 28)
    }
}
