import Foundation
import Testing

@testable import MyFanApp

/// start()/stop() 的生命周期：通知源创建失败也不能让重复 start() 叠加兜底定时器。
@MainActor
@Test func batteryMonitorStartIsIdempotentWhenNotificationSourceFails() {
    var sourceRequests = 0
    let monitor = BatteryMonitor(hasBattery: true) { _ in
        sourceRequests += 1
        return nil
    }

    monitor.start()
    monitor.start()
    monitor.start()

    #expect(monitor.isRunning)
    #expect(monitor.hasFallbackTimer)
    #expect(!monitor.hasNotificationSource)
    #expect(sourceRequests == 1)

    monitor.stop()

    #expect(!monitor.isRunning)
    #expect(!monitor.hasFallbackTimer)
    #expect(!monitor.hasNotificationSource)
}

@MainActor
@Test func batteryMonitorCanRestartAfterStop() {
    var sourceRequests = 0
    let monitor = BatteryMonitor(hasBattery: true) { _ in
        sourceRequests += 1
        return nil
    }

    monitor.start()
    monitor.stop()
    monitor.stop()
    monitor.start()

    #expect(monitor.isRunning)
    #expect(monitor.hasFallbackTimer)
    #expect(sourceRequests == 2)

    monitor.stop()
    #expect(!monitor.hasFallbackTimer)
}

@MainActor
@Test func batteryMonitorNeverStartsWithoutBattery() {
    var sourceRequests = 0
    let monitor = BatteryMonitor(hasBattery: false) { _ in
        sourceRequests += 1
        return nil
    }

    monitor.start()

    #expect(!monitor.isRunning)
    #expect(!monitor.hasFallbackTimer)
    #expect(sourceRequests == 0)
}
