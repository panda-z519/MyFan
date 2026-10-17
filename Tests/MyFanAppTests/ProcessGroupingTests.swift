import XCTest

@testable import MyFanApp

final class ProcessGroupingTests: XCTestCase {
    private let chrome = "/Applications/Google Chrome.app"

    func testNestedHelperBundleResolvesToOutermostApp() {
        let helper =
            "\(chrome)/Contents/Frameworks/Google Chrome Framework.framework/Helpers/"
            + "Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        XCTAssertEqual(AppGrouping.outermostAppBundlePath(helper), chrome)
        XCTAssertNil(AppGrouping.outermostAppBundlePath("/usr/bin/swift-frontend"))
        // ".app" must be a whole path component's suffix, not a substring.
        XCTAssertNil(AppGrouping.outermostAppBundlePath("/opt/myapp/bin/tool"))
    }

    func testTopmostAppInLineageOwnsSpawnedTools() {
        // swift ← zsh ← claude CLI（自带 claude.app）← Claude 桌面版
        let lineage: [String?] = [
            "/usr/bin/swift",
            "/bin/zsh",
            "/Users/me/Library/Application Support/Claude/claude-code/claude.app/Contents/MacOS/claude",
            "/Applications/Claude.app/Contents/MacOS/Claude",
        ]
        XCTAssertEqual(
            AppGrouping.ownerAppPath(lineage: lineage, responsiblePath: nil),
            "/Applications/Claude.app"
        )
    }

    func testResponsibleProcessOwnsXPCServicesOutsideAnyApp() {
        let webContent: [String?] = [
            "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/x"
        ]
        XCTAssertEqual(
            AppGrouping.ownerAppPath(
                lineage: webContent,
                responsiblePath: "/Applications/Safari.app/Contents/MacOS/Safari"
            ),
            "/Applications/Safari.app"
        )
        XCTAssertNil(AppGrouping.ownerAppPath(lineage: ["/usr/sbin/cfprefsd", nil], responsiblePath: nil))
    }

    func testAggregateSumsAppProcessesAndKeepsLoneProcessesApart() {
        let members = [
            AppGrouping.Member(pid: 40, ownerAppPath: chrome, cpuPercent: 10, memoryBytes: 300),
            AppGrouping.Member(pid: 12, ownerAppPath: chrome, cpuPercent: 5, memoryBytes: 700),
            AppGrouping.Member(pid: 7, ownerAppPath: nil, cpuPercent: 1, memoryBytes: 50),
            AppGrouping.Member(pid: 8, ownerAppPath: nil, cpuPercent: 2, memoryBytes: 60),
        ]

        let groups = Dictionary(uniqueKeysWithValues: AppGrouping.aggregate(members).map { ($0.key, $0) })

        XCTAssertEqual(groups.count, 3)
        let app = groups[chrome]
        XCTAssertEqual(app?.memoryBytes, 1_000)
        XCTAssertEqual(app?.cpuPercent, 15)
        XCTAssertEqual(app?.processCount, 2)
        XCTAssertEqual(app?.firstPID, 12)
        XCTAssertEqual(groups["pid:7"]?.memoryBytes, 50)
        XCTAssertEqual(groups["pid:8"]?.memoryBytes, 60)
    }

    func testAggregateKeepsEveryMemberForTheBreakdown() {
        let members = (1...3).map {
            AppGrouping.Member(pid: pid_t($0), ownerAppPath: chrome, cpuPercent: 1, memoryBytes: 10)
        }

        let group = AppGrouping.aggregate(members).first

        XCTAssertEqual(group?.members.map { $0.pid }, [1, 2, 3])
    }

    func testBreakdownListsTheBusiestEightAndMergesTheRest() {
        // 12 个进程：CPU 依次为 1...12，内存反过来
        // 分步写并标明类型：较旧的编译器（Xcode 26）推断整条表达式会超时。
        let members: [AppGrouping.Member] = (1...12).map { (index: Int) -> AppGrouping.Member in
            let pid = pid_t(100 + index)
            let memory = UInt64(13 - index) * 1_000
            return AppGrouping.Member(
                pid: pid, ownerAppPath: chrome, cpuPercent: Double(index), memoryBytes: memory)
        }

        let byCPU = AppGrouping.breakdown(of: members, by: .cpu)
        XCTAssertEqual(byCPU.shown.map { $0.pid }, [112, 111, 110, 109, 108, 107, 106, 105])
        XCTAssertEqual(byCPU.others?.count, 4)
        XCTAssertEqual(byCPU.others?.cpuPercent, 1 + 2 + 3 + 4)
        XCTAssertEqual(byCPU.others?.memoryBytes, (12 + 11 + 10 + 9) * 1_000)

        let byMemory = AppGrouping.breakdown(of: members, by: .memory)
        XCTAssertEqual(byMemory.shown.first?.pid, 101)
        XCTAssertEqual(byMemory.others?.count, 4)
    }

    func testBreakdownWithinTheLimitHasNoMergedTailAndBreaksTiesByPID() {
        let members = [
            AppGrouping.Member(pid: 30, ownerAppPath: chrome, cpuPercent: 5, memoryBytes: 1),
            AppGrouping.Member(pid: 10, ownerAppPath: chrome, cpuPercent: 5, memoryBytes: 1),
            AppGrouping.Member(pid: 20, ownerAppPath: chrome, cpuPercent: 9, memoryBytes: 1),
        ]

        let result = AppGrouping.breakdown(of: members, by: .cpu)

        XCTAssertEqual(result.shown.map { $0.pid }, [20, 10, 30])
        XCTAssertNil(result.others)
    }

    func testMemoryIsAlwaysGigabytesWithOneDecimal() {
        let gib: UInt64 = 1_073_741_824
        XCTAssertEqual(AppFormatters.memoryGigabytes(12 * gib + gib / 5), "12.2 GB")
        XCTAssertEqual(AppFormatters.memoryGigabytes(327 * 1_048_576), "0.3 GB")
        XCTAssertEqual(AppFormatters.memoryGigabytes(gib / 10 + 1), "0.1 GB")
        XCTAssertEqual(AppFormatters.memoryGigabytes(gib / 10), "<0.1 GB")
        XCTAssertEqual(AppFormatters.memoryGigabytes(0), "<0.1 GB")
        XCTAssertEqual(AppFormatters.memoryGigabytes(nil), "--")
    }
}
