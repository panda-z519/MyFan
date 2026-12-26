import Darwin
import Foundation
import Testing

@testable import MyFanCore

@Test func processUsageCommandAndResponseRoundTrip() throws {
    let command = HelperCommand(action: .processUsage)
    let decodedCommand = try JSONDecoder().decode(HelperCommand.self, from: JSONEncoder().encode(command))
    #expect(decodedCommand.action == .processUsage)
    #expect(decodedCommand.percent == nil)

    let usage = [
        HelperProcessUsage(pid: 419, cpuNanoseconds: 9_000_000_000, memoryBytes: 512 * 1_048_576),
        HelperProcessUsage(pid: 0, cpuNanoseconds: 70_000_000_000, memoryBytes: 1_073_741_824),
    ]
    let response = HelperResponse(id: "p", ok: true, message: "ok", processes: usage)
    let data = try JSONEncoder().encode(response)
    let decoded = try JSONDecoder().decode(HelperResponse.self, from: data)
    #expect(decoded.processes == usage)
    // 几百个进程一次往返：用短键名控制 XPC 负载大小。
    let json = String(decoding: data, as: UTF8.self)
    #expect(json.contains(#""p":419"#))
    #expect(!json.contains("cpuNanoseconds"))
}

@Test func legacyResponseHasNoProcesses() throws {
    let json = #"{"id":"a","ok":true,"message":"ok","completedAt":0,"protocolVersion":9}"#.data(using: .utf8)!
    let response = try JSONDecoder().decode(HelperResponse.self, from: json)
    #expect(response.processes == nil)
}

@Test func protocolVersionBumpedForProcessUsage() {
    // 应用要求新助手：旧助手（9）会被判定为过旧并重新载入。
    #expect(HelperResponse.currentProtocolVersion >= 10)
}

@Test func mergePrefersPrivilegedReadingAndFallsBackToLocal() {
    let privileged = ProcessUsageMerge.index([
        HelperProcessUsage(pid: 419, cpuNanoseconds: 100, memoryBytes: 10),
        HelperProcessUsage(pid: 500, cpuNanoseconds: 200, memoryBytes: 20),
    ])
    var localReads: [Int32] = []
    let local: (Int32) -> ProcessUsageMerge.Reading? = { pid in
        localReads.append(pid)
        return pid == 500 || pid == 600 ? ProcessUsageMerge.Reading(cpuNanoseconds: 999, memoryBytes: 99) : nil
    }

    // 系统进程只有助手读得到。
    #expect(
        ProcessUsageMerge.reading(for: 419, privileged: privileged, localRead: local)
            == ProcessUsageMerge.Reading(cpuNanoseconds: 100, memoryBytes: 10))
    // 两边都有时用助手的同一份快照，不再多发一次系统调用。
    #expect(
        ProcessUsageMerge.reading(for: 500, privileged: privileged, localRead: local)
            == ProcessUsageMerge.Reading(cpuNanoseconds: 200, memoryBytes: 20))
    // 助手快照之后才启动的进程，退回本地读取。
    #expect(
        ProcessUsageMerge.reading(for: 600, privileged: privileged, localRead: local)
            == ProcessUsageMerge.Reading(cpuNanoseconds: 999, memoryBytes: 99))
    #expect(ProcessUsageMerge.reading(for: 700, privileged: privileged, localRead: local) == nil)
    #expect(localReads == [600, 700])
}

@Test func mergeWithoutHelperUsesLocalOnly() {
    let local: (Int32) -> ProcessUsageMerge.Reading? = { _ in ProcessUsageMerge.Reading(cpuNanoseconds: 1, memoryBytes: 2) }
    #expect(
        ProcessUsageMerge.reading(for: 42, privileged: [:], localRead: local)
            == ProcessUsageMerge.Reading(cpuNanoseconds: 1, memoryBytes: 2))
}

@Test func mergeListsPIDsFromBothSources() {
    let privileged = ProcessUsageMerge.index([
        HelperProcessUsage(pid: 0, cpuNanoseconds: 1, memoryBytes: 1),
        HelperProcessUsage(pid: 419, cpuNanoseconds: 1, memoryBytes: 1),
    ])
    #expect(ProcessUsageMerge.pids(local: [419, 900], privileged: privileged) == [0, 419, 900])
}

@Test func processUsageReaderSeesCurrentProcess() {
    // 真实系统调用：普通权限下至少能读到自己，且数值有效。
    let snapshot = ProcessUsageReader.snapshot()
    let me = snapshot.first { $0.pid == getpid() }
    #expect(me != nil)
    #expect((me?.memoryBytes ?? 0) > 0)
    #expect((me?.cpuNanoseconds ?? 0) > 0)
    #expect(snapshot.count <= ProcessUsageReader.maxProcesses)
}
