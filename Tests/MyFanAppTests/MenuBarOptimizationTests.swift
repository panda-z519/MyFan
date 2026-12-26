import AppKit
import Foundation
import MyFanCore
import SwiftUI
import Testing

@testable import MyFanApp

// MARK: - 纯 AppKit 菜单栏布局与局部脏区

@MainActor
@Test func menuBarLayoutComputesOrderedFramesAndCompactWidth() {
    let empty = MenuBarModulesView.computeLayout(
        config: MenuBarModulesLayoutConfig(
            modules: [],
            fused: true,
            compact: false,
            horizontalPadding: 2,
            cpuGraphWidth: 26,
            memoryGraphWidth: 26,
            cpuTitle: "CPU",
            memoryTitle: "RAM"
        )
    )
    #expect(empty == .empty)

    let allModules = SystemModuleKind.allCases
    let chartLayout = MenuBarModulesView.computeLayout(
        config: MenuBarModulesLayoutConfig(
            modules: allModules,
            fused: true,
            compact: false,
            horizontalPadding: 2,
            cpuGraphWidth: 26,
            memoryGraphWidth: 26,
            cpuTitle: "CPU",
            memoryTitle: "RAM"
        )
    )
    let compactLayout = MenuBarModulesView.computeLayout(
        config: MenuBarModulesLayoutConfig(
            modules: allModules,
            fused: true,
            compact: true,
            horizontalPadding: 2,
            cpuGraphWidth: 26,
            memoryGraphWidth: 26,
            cpuTitle: "CPU",
            memoryTitle: "RAM"
        )
    )

    #expect(chartLayout.segmentFrames.count == 4)
    #expect(compactLayout.segmentFrames.count == 4)
    #expect(compactLayout.totalWidth < chartLayout.totalWidth)

    for (layout, expectedGap) in [
        (chartLayout, ModuleSpacingLevel.fusedModuleGap),
        (compactLayout, ModuleDisplayStyle.compactFusedGap),
    ] {
        let frames = allModules.compactMap { layout.segmentFrames[$0] }
        #expect(frames.count == 4)
        #expect(frames[0].minX == 2)
        for index in 1..<frames.count {
            #expect(abs((frames[index].minX - frames[index - 1].maxX) - expectedGap) < 0.01)
            #expect(frames[index].height == MenuBarModulesLayout.barHeight)
        }
        #expect(layout.totalWidth == ceil(frames.last!.maxX + 2))
    }

    // 高速率宽字符（如 "888M"、"888G"、"88.8 GB/s"）必须完整落在网络段宽内，避免箭头越界与脏区残影。
    let rateFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
    let compactNetFrame = compactLayout.segmentFrames[.network]!
    let chartNetFrame = chartLayout.segmentFrames[.network]!
    for sample in ["888K", "888M", "888G"] {
        let textW = (sample as NSString).size(withAttributes: [.font: rateFont]).width
        #expect(6.5 + 1 + textW <= compactNetFrame.width)
    }
    for sample in ["888 KB/s", "888 MB/s", "88.8 GB/s"] {
        let textW = (sample as NSString).size(withAttributes: [.font: rateFont]).width
        #expect(6.5 + 2 + textW <= chartNetFrame.width)
    }
}

@MainActor
@Test func menuBarStandalonePaddingAndGraphWidthAffectLayout() {
    func cpuWidth(padding: CGFloat, graphWidth: CGFloat, compact: Bool) -> CGFloat {
        MenuBarModulesView.computeLayout(
            config: MenuBarModulesLayoutConfig(
                modules: [.cpu],
                fused: false,
                compact: compact,
                horizontalPadding: padding,
                cpuGraphWidth: graphWidth,
                memoryGraphWidth: 26,
                cpuTitle: "CPU",
                memoryTitle: "RAM"
            )
        ).totalWidth
    }

    let tight = cpuWidth(padding: ModuleSpacingLevel.tight.padding, graphWidth: 26, compact: false)
    let regular = cpuWidth(padding: ModuleSpacingLevel.regular.padding, graphWidth: 26, compact: false)
    let roomy = cpuWidth(padding: ModuleSpacingLevel.roomy.padding, graphWidth: 26, compact: false)
    #expect(regular - tight == 4)
    #expect(roomy - regular == 4)

    let narrowGraph = cpuWidth(padding: 0, graphWidth: ModuleGraphWidth.compact.width, compact: false)
    let wideGraph = cpuWidth(padding: 0, graphWidth: ModuleGraphWidth.wide.width, compact: false)
    #expect(wideGraph > narrowGraph)

    // 精简样式不画走势图，图表长度变化不影响宽度。
    #expect(
        cpuWidth(padding: 0, graphWidth: ModuleGraphWidth.compact.width, compact: true)
            == cpuWidth(padding: 0, graphWidth: ModuleGraphWidth.wide.width, compact: true)
    )
}

@MainActor
@Test func renderSnapshotMarksOnlyChangedModulesDirty() {
    let base = MenuBarModulesRenderSnapshot(
        network: NetworkSegmentRenderState(
            uploadText: "12K",
            downloadText: "45K",
            uploadActive: true,
            downloadActive: true,
            upColor: .orange,
            downColor: .blue,
            compact: true,
            isDarkBar: true
        ),
        cpu: PercentSegmentRenderState(
            title: "CPU",
            percent: 25,
            history: [],
            color: .cyan,
            compact: true,
            graphWidth: 26,
            isDarkBar: true
        ),
        memory: PercentSegmentRenderState(
            title: "RAM",
            percent: 62,
            history: [],
            color: .purple,
            compact: true,
            graphWidth: 26,
            isDarkBar: true
        ),
        battery: BatterySegmentRenderState(
            percent: 88,
            isCharging: false,
            fillColor: .cyan,
            outlineColor: .white,
            compact: true,
            isDarkBar: true
        )
    )

    #expect(base.dirtyModules(comparedTo: nil) == SystemModuleKind.allCases)
    #expect(base.dirtyModules(comparedTo: base).isEmpty)

    var netOnly = base
    netOnly.network = NetworkSegmentRenderState(
        uploadText: "18K",
        downloadText: "45K",
        uploadActive: true,
        downloadActive: true,
        upColor: .orange,
        downColor: .blue,
        compact: true,
        isDarkBar: true
    )
    #expect(netOnly.dirtyModules(comparedTo: base) == [.network])

    var cpuOnly = base
    cpuOnly.cpu = PercentSegmentRenderState(
        title: "CPU",
        percent: 26,
        history: [],
        color: .cyan,
        compact: true,
        graphWidth: 26,
        isDarkBar: true
    )
    #expect(cpuOnly.dirtyModules(comparedTo: base) == [.cpu])
}

@MainActor
@Test func menuBarModulesViewRendersAndReportsWidthChanges() {
    let defaults = UserDefaults(suiteName: "menubar-view-\(UUID().uuidString)")!
    let settings = AppSettingsStore(defaults: defaults)
    let view = MenuBarModulesView(modules: SystemModuleKind.allCases, fused: true)

    #expect(view.isFlipped)
    #expect(view.hitTest(NSPoint(x: 5, y: 5)) == nil)

    var reportedWidths: [CGFloat] = []
    view.onWidthChange = { reportedWidths.append($0) }

    var values = ModuleDisplayValues(
        compact: false,
        cpuPercent: 42,
        memoryPercent: 68,
        cpuHistory: [10, 22, 35, 42],
        memoryHistory: [55, 60, 64, 68],
        uploadText: "12 KB/s",
        downloadText: "1.4 MB/s",
        uploadActive: true,
        downloadActive: true,
        batteryPercent: 76,
        batteryCharging: true
    )
    view.apply(values: values, settings: settings)
    let chartWidth = view.totalWidth
    #expect(chartWidth > 0)
    #expect(view.segmentFrames.count == 4)
    #expect(reportedWidths.last == chartWidth)

    // 切到精简样式应立刻缩小宽度并通知宿主。
    values.compact = true
    values.uploadText = "12K"
    values.downloadText = "1.4M"
    values.cpuHistory = []
    values.memoryHistory = []
    view.apply(values: values, settings: settings)
    #expect(view.totalWidth < chartWidth)
    #expect(reportedWidths.last == view.totalWidth)

    // 浅深外观实际离屏更新图层后均产出有效缓存位图。
    for appearanceName in [NSAppearance.Name.darkAqua, .aqua] {
        view.appearance = NSAppearance(named: appearanceName)
        view.frame = NSRect(x: 0, y: 0, width: view.totalWidth, height: MenuBarModulesLayout.barHeight)
        view.apply(values: values, settings: settings)
        view.displayIfNeeded()
        #expect(view.wantsUpdateLayer)
        #expect(view.layer?.contents != nil)
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        #expect(rep != nil)
        if let rep {
            view.cacheDisplay(in: view.bounds, to: rep)
            #expect(rep.pixelsWide > 0)
            #expect(rep.pixelsHigh > 0)
        }
    }
}

// MARK: - FanSegmentView 缓存尺寸

@MainActor
@Test func fanSegmentViewCachesTitleSize() {
    let segment = FanSegmentView()
    #expect(segment.intrinsicContentSize.width == FanSegmentView.iconSize.width)

    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
    ]
    let shortTitle = NSAttributedString(string: " 42°C", attributes: attrs)
    segment.title = shortTitle
    #expect(segment.intrinsicContentSize.width == FanSegmentView.iconSize.width + ceil(shortTitle.size().width))

    let longerTitle = NSAttributedString(string: " 105°F", attributes: attrs)
    segment.title = longerTitle
    #expect(segment.intrinsicContentSize.width == FanSegmentView.iconSize.width + ceil(longerTitle.size().width))
    #expect(segment.hitTest(NSPoint(x: 4, y: 4)) == nil)
}

// MARK: - Sparkline 静态与动画路径等价性

@Test func staticSparklinePathMatchesAnimatedPathGeometry() {
    let rect = CGRect(x: 0, y: 0, width: 40, height: 15)
    let samples = [12.0, 28.0, 45.0, 38.0, 74.0, 61.0, 90.0]

    for closes in [false, true] {
        let staticPath = SparklinePathBuilder.path(
            valuesOldestFirst: samples,
            peak: 100,
            capacity: 30,
            closesToBaseline: closes,
            in: rect
        )
        let animatedPath = SparklinePathBuilder.path(
            valuesNewestFirst: Array(samples.reversed()),
            peak: 100,
            capacity: 30,
            closesToBaseline: closes,
            in: rect
        )
        #expect(staticPath.boundingRect == animatedPath.boundingRect)
        #expect(staticPath.description == animatedPath.description)
    }

    // 单样本或空样本不产出路径。
    let emptyPath = SparklinePathBuilder.path(
        valuesOldestFirst: [50],
        peak: 100,
        capacity: 30,
        closesToBaseline: false,
        in: rect
    )
    #expect(emptyPath.isEmpty)
}

// MARK: - 矢量图标路径静态缓存

@Test func allMyFanGlyphsProduceNonEmptyCachedDrawings() {
    #expect(MyFanGlyph.allCases.count >= 50)
    for glyph in MyFanGlyph.allCases {
        let first = glyph.drawing
        let second = glyph.drawing
        #expect(!first.stroke.isEmpty || !first.fill.isEmpty)
        #expect(first.stroke.description == second.stroke.description)
        #expect(first.fill.description == second.fill.description)
    }
}

// MARK: - 进程子明细按需延迟计算

@MainActor
@Test func processBreakdownComputesLazilyOnDemandAndClearsOnStop() {
    let monitor = ProcessStatsMonitor()
    let appPath = "/Applications/Demo.app"
    // 使用超过 macOS PID_MAX (99999) 的虚拟 PID，避免与本机正在运行的真实进程冲突。
    let basePID: pid_t = 900_000
    let members: [AppGrouping.Member] = (1...10).map { (index: Int) -> AppGrouping.Member in
        let pid = basePID + pid_t(index)
        let cpu = Double(index * 3)
        let memory = UInt64(11 - index) * 10_000_000
        return AppGrouping.Member(
            pid: pid,
            ownerAppPath: appPath,
            cpuPercent: cpu,
            memoryBytes: memory
        )
    }
    let multiGroup = AppGrouping.aggregate(members).first!
    let soloPID: pid_t = 910_001
    let singleGroup = AppGrouping.aggregate([
        AppGrouping.Member(pid: soloPID, ownerAppPath: nil, cpuPercent: 5, memoryBytes: 1_000_000)
    ]).first!

    var names: [pid_t: String] = [soloPID: "solo-daemon"]
    for member in members {
        names[member.pid] = "Worker-\(member.pid)"
    }

    monitor.applyGroupsForTesting(cpu: [multiGroup, singleGroup], memory: [multiGroup, singleGroup], names: names)

    // 折叠态主列表只标出能否展开，不预填充子进程数组。
    let multiRow = monitor.topCPUApps.first { $0.id == appPath }
    let singleRow = monitor.topCPUApps.first { $0.id == "pid:\(soloPID)" }
    #expect(multiRow?.canExpand == true)
    #expect(multiRow?.processes.isEmpty == true)
    #expect(singleRow?.canExpand == false)

    // 展开时按 CPU 与内存各自正确排序，超 8 个合并为 others 尾项。
    let cpuBreakdown = monitor.breakdown(for: appPath, metric: .cpu)
    #expect(cpuBreakdown.count == AppGrouping.breakdownLimit + 1)
    #expect(cpuBreakdown.first?.pid == basePID + 10)
    #expect(cpuBreakdown.first?.name == "Worker-\(basePID + 10)")
    #expect(cpuBreakdown.last?.isOthers == true)
    #expect(cpuBreakdown.last?.processCount == 2)

    let memBreakdown = monitor.breakdown(for: appPath, metric: .memory)
    #expect(memBreakdown.first?.pid == basePID + 1)
    #expect(memBreakdown.last?.isOthers == true)

    // 单进程组无子明细；停止监控后同步清空缓存分组与列表。
    #expect(monitor.breakdown(for: "pid:\(soloPID)", metric: .cpu).isEmpty)
    monitor.stop()
    #expect(monitor.breakdown(for: appPath, metric: .cpu).isEmpty)
    #expect(monitor.topCPUApps.isEmpty)
    #expect(monitor.topMemoryApps.isEmpty)
}

// MARK: - SMCPool 并发串行安全

@Test func smcPoolSerializesConcurrentAccessAndReusesConnection() throws {
    guard (try? SMCClient()) != nil else { return }

    let pool = SMCPool()
    let counterLock = NSLock()
    var active = 0
    var maxActive = 0
    var clientIDs: Set<ObjectIdentifier> = []
    var errors: [Error] = []

    DispatchQueue.concurrentPerform(iterations: 16) { _ in
        do {
            try pool.withClient { smc, _ in
                counterLock.lock()
                active += 1
                maxActive = max(maxActive, active)
                clientIDs.insert(ObjectIdentifier(smc))
                counterLock.unlock()

                Thread.sleep(forTimeInterval: 0.002)

                counterLock.lock()
                active -= 1
                counterLock.unlock()
            }
        } catch {
            counterLock.lock()
            errors.append(error)
            counterLock.unlock()
        }
    }

    #expect(errors.isEmpty)
    #expect(maxActive == 1)
    #expect(clientIDs.count == 1)
}
