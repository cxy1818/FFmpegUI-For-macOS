import XCTest
@testable import FFmpegFreeUICore

final class SystemSamplerTests: XCTestCase {
    func testSamplerReturnsPlausibleCPUAndMemoryValues() async throws {
        let sampler = SystemSampler()
        let first = sampler.sample()
        XCTAssertGreaterThanOrEqual(first.coreCount, 1)
        XCTAssertEqual(first.memory.totalBytes, ProcessInfo.processInfo.physicalMemory)
        XCTAssertGreaterThan(first.memory.totalBytes, 0)
        XCTAssertLessThanOrEqual(first.memory.usedBytes, first.memory.totalBytes)
        XCTAssertFalse(first.cpuModel.isEmpty)
        XCTAssertFalse(first.hardwareModel.isEmpty)

        // Burn a little CPU so the second delta sample has activity to measure.
        var accumulator = 0
        for index in 0..<300_000 { accumulator &+= index &* 31 }
        XCTAssertNotEqual(accumulator, Int.min)
        try await Task.sleep(for: .milliseconds(250))
        let second = sampler.sample()
        XCTAssertEqual(second.cpu.perCore.count, second.coreCount)
        XCTAssertGreaterThanOrEqual(second.cpu.totalUsage, 0)
        XCTAssertLessThanOrEqual(second.cpu.totalUsage, 1)
        XCTAssertTrue(second.cpu.perCore.allSatisfy { $0 >= 0 && $0 <= 1 })
        XCTAssertGreaterThan(second.cpu.userUsage + second.cpu.systemUsage + second.cpu.idleUsage, 0)
        XCTAssertGreaterThan(second.memory.availableBytes + second.memory.usedBytes, 0)
        XCTAssertEqual(second.loadAverage.count, 3)
        XCTAssertGreaterThan(second.uptime, 0)
    }

    func testGPUSamplerFindsAppleAccelerator() throws {
        let gpus = SystemSampler.sampleGPUs()
        XCTAssertFalse(gpus.isEmpty, "IOAccelerator should expose at least one GPU on Apple Silicon")
        let gpu = try XCTUnwrap(gpus.first)
        XCTAssertFalse(gpu.name.isEmpty)
        if let utilization = gpu.deviceUtilization {
            XCTAssertGreaterThanOrEqual(utilization, 0)
            XCTAssertLessThanOrEqual(utilization, 100)
        }
        if let memory = gpu.inUseMemoryBytes {
            XCTAssertGreaterThanOrEqual(memory, 0)
        }
    }
}

extension CPUSample {
    var idleUsage: Double {
        max(0, 1 - userUsage - systemUsage - niceUsage)
    }
}
