import Foundation
import Testing

@testable import MyFanCore

private let policy = OverheatPolicy(thresholdCelsius: 95, sustainSeconds: 30)

/// 按 1 秒一次的节奏喂同一个温度，返回期间发出通知的时刻。
@discardableResult
private func feed(
    _ tracker: inout OverheatTracker,
    temperature: Double?,
    from start: TimeInterval,
    through end: TimeInterval,
    policy: OverheatPolicy = policy
) -> [TimeInterval] {
    var notifiedAt: [TimeInterval] = []
    var now = start
    while now <= end {
        if tracker.record(temperatureCelsius: temperature, now: now, policy: policy) {
            notifiedAt.append(now)
        }
        now += 1
    }
    return notifiedAt
}

@Test func defaultPolicyMatchesProductDefaults() {
    let defaults = OverheatPolicy()
    #expect(defaults.thresholdCelsius == 85)
    #expect(OverheatPolicy.thresholdRange == 50...105)
    #expect(defaults.sustainSeconds == 30)
    #expect(defaults.recoveryCelsius == 80)
    #expect(defaults.renotifyIntervalSeconds == 600)
}

@Test func staysQuietBeforeSustainWindowElapses() {
    var tracker = OverheatTracker()
    let notified = feed(&tracker, temperature: 99, from: 0, through: 29)
    #expect(notified.isEmpty)
    #expect(!tracker.isOverheated)
}

@Test func alertsOnceWhenSustainWindowElapses() {
    var tracker = OverheatTracker()
    let notified = feed(&tracker, temperature: 99, from: 0, through: 120)
    #expect(notified == [30])
    #expect(tracker.isOverheated)
}

@Test func thresholdItselfCountsAsHot() {
    var tracker = OverheatTracker()
    #expect(feed(&tracker, temperature: 95, from: 0, through: 30) == [30])
}

@Test func dipBelowThresholdRestartsTheSustainTimer() {
    var tracker = OverheatTracker()
    feed(&tracker, temperature: 99, from: 0, through: 20)
    let fired = tracker.record(temperatureCelsius: 94.9, now: 21, policy: policy)
    #expect(!fired)
    let notified = feed(&tracker, temperature: 99, from: 22, through: 60)
    #expect(notified == [52])
}

@Test func hysteresisKeepsAlertUntilFiveDegreesBelowThreshold() {
    var tracker = OverheatTracker()
    feed(&tracker, temperature: 99, from: 0, through: 30)
    #expect(tracker.isOverheated)

    feed(&tracker, temperature: 92, from: 31, through: 40)
    #expect(tracker.isOverheated, "92°C 仍在滞回带内，不算恢复")

    let fired = tracker.record(temperatureCelsius: 90, now: 41, policy: policy)
    #expect(!fired)
    #expect(!tracker.isOverheated, "回落到 90°C（阈值 - 5）算恢复")
}

@Test func bouncingInsideHysteresisBandNeverRenotifies() {
    var tracker = OverheatTracker()
    var notified = feed(&tracker, temperature: 99, from: 0, through: 30)
    for cycle in 0..<20 {
        let base = 31 + TimeInterval(cycle * 80)
        notified += feed(&tracker, temperature: 93, from: base, through: base + 39)
        notified += feed(&tracker, temperature: 97, from: base + 40, through: base + 79)
    }
    #expect(notified == [30])
    #expect(tracker.isOverheated)
}

@Test func cooldownDefersSecondAlertUntilTenMinutesPass() {
    var tracker = OverheatTracker()
    #expect(feed(&tracker, temperature: 99, from: 0, through: 30) == [30])

    // 恢复后很快再次过热：横幅照常出现，但通知要等到上次通知满 600 秒。
    feed(&tracker, temperature: 80, from: 31, through: 40)
    #expect(!tracker.isOverheated)
    let notified = feed(&tracker, temperature: 99, from: 41, through: 700)
    #expect(tracker.isOverheated)
    #expect(notified == [630])
}

@Test func newEpisodeAfterCooldownAlertsImmediately() {
    var tracker = OverheatTracker()
    feed(&tracker, temperature: 99, from: 0, through: 30)
    feed(&tracker, temperature: 70, from: 31, through: 900)
    #expect(!tracker.isOverheated)
    #expect(feed(&tracker, temperature: 99, from: 901, through: 1000) == [931])
}

@Test func episodeThatEndsInsideCooldownIsNeverNotified() {
    var tracker = OverheatTracker()
    feed(&tracker, temperature: 99, from: 0, through: 30)
    feed(&tracker, temperature: 80, from: 31, through: 40)
    var notified = feed(&tracker, temperature: 99, from: 41, through: 100)
    notified += feed(&tracker, temperature: 80, from: 101, through: 700)
    #expect(notified.isEmpty)
    #expect(!tracker.isOverheated)
}

@Test func missingReadingsNeverStartAnAlert() {
    var tracker = OverheatTracker()
    #expect(feed(&tracker, temperature: nil, from: 0, through: 300).isEmpty)
    #expect(!tracker.isOverheated)
    let fired = tracker.record(temperatureCelsius: .nan, now: 301, policy: policy)
    #expect(!fired)
    #expect(!tracker.isOverheated)
}

@Test func missingReadingRestartsSustainTimer() {
    var tracker = OverheatTracker()
    feed(&tracker, temperature: 99, from: 0, through: 20)
    let fired = tracker.record(temperatureCelsius: nil, now: 21, policy: policy)
    #expect(!fired)
    #expect(feed(&tracker, temperature: 99, from: 22, through: 60) == [52])
}

@Test func missingReadingKeepsActiveAlertUntilAValidRecovery() {
    var tracker = OverheatTracker()
    feed(&tracker, temperature: 99, from: 0, through: 30)
    feed(&tracker, temperature: nil, from: 31, through: 60)
    #expect(tracker.isOverheated)
    feed(&tracker, temperature: 85, from: 61, through: 61)
    #expect(!tracker.isOverheated)
}

@Test func resetClearsAlertButKeepsCooldown() {
    var tracker = OverheatTracker()
    feed(&tracker, temperature: 99, from: 0, through: 30)
    tracker.reset()
    #expect(!tracker.isOverheated)
    // 关掉再打开不能绕过 10 分钟间隔。
    #expect(feed(&tracker, temperature: 99, from: 31, through: 100).isEmpty)
    #expect(tracker.isOverheated)
}

@Test func customPolicyIsRespected() {
    let custom = OverheatPolicy(thresholdCelsius: 85, sustainSeconds: 10, renotifyIntervalSeconds: 60)
    var tracker = OverheatTracker()
    #expect(feed(&tracker, temperature: 86, from: 0, through: 20, policy: custom) == [10])
    feed(&tracker, temperature: 80, from: 21, through: 21, policy: custom)
    #expect(!tracker.isOverheated)
    #expect(feed(&tracker, temperature: 86, from: 22, through: 100, policy: custom) == [70])
}
