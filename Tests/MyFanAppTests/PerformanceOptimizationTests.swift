import AppKit
import Foundation
import Testing

@testable import MyFanApp

@Test func popoverMetricStripShowsWhenOnlyBatteryEnabled() {
    #expect(
        MenuBarPopoverView.shouldShowMetricStrip(
            showsCPU: false,
            showsMemory: false,
            showsNetwork: false,
            showsBattery: true,
            hasBattery: true
        )
    )
    #expect(
        !MenuBarPopoverView.shouldShowMetricStrip(
            showsCPU: false,
            showsMemory: false,
            showsNetwork: false,
            showsBattery: true,
            hasBattery: false
        )
    )
    #expect(
        !MenuBarPopoverView.shouldShowMetricStrip(
            showsCPU: false,
            showsMemory: false,
            showsNetwork: false,
            showsBattery: false,
            hasBattery: true
        )
    )
}

@MainActor
@Test func systemStatsMonitorPausesDuringDisplaySleep() {
    let monitor = SystemStatsMonitor(observeDisplaySleep: false)
    defer { monitor.stop() }

    monitor.update(metrics: [.cpu], refreshIntervalSeconds: 2)
    #expect(monitor.isPolling)

    monitor.setDisplayAsleep(true)
    #expect(!monitor.isPolling)

    monitor.setDisplayAsleep(false)
    #expect(monitor.isPolling)

    // 关闭所有模块后，亮屏也不应重新开始轮询。
    monitor.update(metrics: [], refreshIntervalSeconds: 2)
    #expect(!monitor.isPolling)
    monitor.setDisplayAsleep(true)
    monitor.setDisplayAsleep(false)
    #expect(!monitor.isPolling)
}

@MainActor
@Test func fanIconRendererFoldsFourFoldSymmetryDegrees() {
    #expect(FanIconRenderer.foldedRotationDegree(0) == 0)
    #expect(FanIconRenderer.foldedRotationDegree(90) == 0)
    #expect(FanIconRenderer.foldedRotationDegree(180) == 0)
    #expect(FanIconRenderer.foldedRotationDegree(270) == 0)
    #expect(FanIconRenderer.foldedRotationDegree(359.7) == 0)
    #expect(FanIconRenderer.foldedRotationDegree(135) == 45)
    #expect(FanIconRenderer.foldedRotationDegree(-1) == 89)
    #expect(FanIconRenderer.foldedRotationDegree(-90) == 0)
}

@MainActor
@Test func cachedSettingsCurveUpdatesWhenPointsChange() {
    let defaults = UserDefaults(suiteName: "cached-curve-\(UUID().uuidString)")!
    let settings = AppSettingsStore(defaults: defaults)

    #expect(settings.curve?.percent(for: 50) == 30)

    settings.curvePoints = [
        CurvePoint(temperatureCelsius: 40, percent: 25),
        CurvePoint(temperatureCelsius: 80, percent: 85),
    ]
    #expect(settings.curve?.percent(for: 40) == 25)
    #expect(settings.curve?.percent(for: 60) == 55)
    #expect(settings.curve?.percent(for: 80) == 85)
}

@MainActor
@Test func statusBarButtonBouncePreservesAnchorAndPosition() {
    let button = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 48, height: 22))
    button.wantsLayer = true
    let originalAnchor = button.layer?.anchorPoint
    let originalPosition = button.layer?.position

    button.bounce()

    #expect(button.layer?.anchorPoint == originalAnchor)
    #expect(button.layer?.position == originalPosition)
    #expect(button.layer?.animation(forKey: "bounce") != nil)
}

@MainActor
@Test func openingMemoryDetailSamplesSwapWithoutTouchingOtherHistories() async {
    let monitor = SystemStatsMonitor(observeDisplaySleep: false)
    defer { monitor.stop() }

    // 仅开启内存模块，关闭 CPU 与网络。
    monitor.update(metrics: [.memory], refreshIntervalSeconds: 5)
    monitor.setMemoryDetailOpen(true)
    defer { monitor.setMemoryDetailOpen(false) }

    // 给后台只读采样留出完成时间。
    for _ in 0..<20 {
        if monitor.snapshot.memoryBreakdown != nil { break }
        try? await Task.sleep(nanoseconds: 50_000_000)
    }

    #expect(monitor.snapshot.memoryBreakdown != nil)
    #expect(monitor.cpuHistory.isEmpty)
    #expect(monitor.downloadHistory.isEmpty)
    #expect(monitor.uploadHistory.isEmpty)
}
