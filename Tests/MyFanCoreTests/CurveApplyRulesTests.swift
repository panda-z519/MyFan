import Testing

@testable import MyFanCore

@Test func curveApplyFollowsRisesOfTwoPoints() {
    #expect(CurveApplyRules.shouldApply(lastApplied: 45, target: 47))
    #expect(CurveApplyRules.shouldApply(lastApplied: 45, target: 60))
    #expect(!CurveApplyRules.shouldApply(lastApplied: 45, target: 46.9))
}

@Test func curveApplyWaitsForLargerDrops() {
    // 降温要掉够 4 个百分点才降速，避免温度上下抖动时风扇来回变。
    #expect(!CurveApplyRules.shouldApply(lastApplied: 50, target: 47))
    #expect(!CurveApplyRules.shouldApply(lastApplied: 50, target: 46.1))
    #expect(CurveApplyRules.shouldApply(lastApplied: 50, target: 46))
    #expect(CurveApplyRules.shouldApply(lastApplied: 50, target: 30))
}

@Test func curveApplyIgnoresSecondToSecondJitter() {
    // 2026-12-26 M1 Max 实测：温度真实后，曲线目标每秒在 41%～52% 间小幅波动，
    // 旧阈值（0.25 个百分点）20 秒写了 26 次风扇。按新回差重放同一串目标值。
    let targets = [41.77, 47.68, 48.36, 51.52, 51.88, 50.96, 50.67, 48.87, 47.72, 47.34, 46.48, 45.97]
    var lastApplied: Double?
    var writes = 0
    for target in targets where CurveApplyRules.shouldApply(lastApplied: lastApplied, target: target) {
        lastApplied = target
        writes += 1
    }
    #expect(writes == 4)
    #expect(lastApplied == 47.34)
}

@Test func curveApplyHandlesMissingValues() {
    #expect(CurveApplyRules.shouldApply(lastApplied: nil, target: 40))
    #expect(!CurveApplyRules.shouldApply(lastApplied: 40, target: nil))
    #expect(!CurveApplyRules.shouldApply(lastApplied: nil, target: nil))
}
