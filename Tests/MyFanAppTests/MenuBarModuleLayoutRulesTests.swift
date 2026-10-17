import CoreGraphics
import Testing

@testable import MyFanApp

// MARK: - 独立状态项的初始位置

@Test func seededModulesSitRightOfFanInModuleOrder() {
    // Preferred Position 越大越靠左：风扇最大，网络、CPU、内存、电池依次变小（往右）。
    let fan = 300.0
    let positions = SystemModuleKind.allCases.map {
        MenuBarModuleLayoutRules.seededPosition(fanPosition: fan, module: $0)
    }

    #expect(positions.allSatisfy { $0 < fan })
    #expect(positions == positions.sorted(by: >))
    #expect(MenuBarModuleLayoutRules.seededPosition(fanPosition: fan, module: .network) == 299)
    #expect(MenuBarModuleLayoutRules.seededPosition(fanPosition: fan, module: .battery) == 296)
}

@Test func seededPositionNeverGoesBelowOne() {
    #expect(MenuBarModuleLayoutRules.seededPosition(fanPosition: 2, module: .battery) == 1)
}

// MARK: - 合并状态项的点击命中

private let frames: [SystemModuleKind: CGRect] = [
    .network: CGRect(x: 2, y: 0, width: 30, height: 22),
    .cpu: CGRect(x: 36, y: 0, width: 28, height: 22),
    .battery: CGRect(x: 68, y: 0, width: 28, height: 22),
]

private func target(_ x: CGFloat) -> FusedClickTarget? {
    MenuBarModuleLayoutRules.clickTarget(atX: x, fanGap: 6, segmentFrames: frames, fallback: .network)
}

@Test func clicksLeftOfStripGoToFan() {
    #expect(target(-40) == .fan)
    #expect(target(-3.5) == .fan)
}

@Test func clicksInFanGapRightHalfGoToFirstModule() {
    #expect(target(-3) == .module(.network))
    #expect(target(0) == .module(.network))
}

@Test func clicksResolveToNearestSegment() {
    #expect(target(15) == .module(.network))
    #expect(target(50) == .module(.cpu))
    // 网络与 CPU 之间的间隙：离 CPU 更近。
    #expect(target(35) == .module(.cpu))
    #expect(target(80) == .module(.battery))
    // 模块条右端以外仍归最后一个模块。
    #expect(target(120) == .module(.battery))
}

@Test func clicksBeforeLayoutUseFallbackModule() {
    let result = MenuBarModuleLayoutRules.clickTarget(atX: 10, fanGap: 6, segmentFrames: [:], fallback: .cpu)
    #expect(result == .module(.cpu))
    #expect(MenuBarModuleLayoutRules.clickTarget(atX: 10, fanGap: 6, segmentFrames: [:], fallback: nil) == nil)
}
