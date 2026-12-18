import Foundation
import Darwin
import IOKit

public struct CPUSample: Hashable, Sendable {
    public var totalUsage: Double
    public var userUsage: Double
    public var systemUsage: Double
    public var niceUsage: Double
    public var perCore: [Double]

    public init(totalUsage: Double = 0, userUsage: Double = 0, systemUsage: Double = 0, niceUsage: Double = 0, perCore: [Double] = []) {
        self.totalUsage = totalUsage
        self.userUsage = userUsage
        self.systemUsage = systemUsage
        self.niceUsage = niceUsage
        self.perCore = perCore
    }
}

public struct MemorySample: Hashable, Sendable {
    public var totalBytes: UInt64
    public var usedBytes: UInt64
    public var availableBytes: UInt64
    public var cachedBytes: UInt64
    public var compressedBytes: UInt64
    public var wiredBytes: UInt64
    public var swapTotalBytes: UInt64
    public var swapUsedBytes: UInt64

    public var usageFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }
}

public struct GPUSample: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var deviceUtilization: Double?
    public var rendererUtilization: Double?
    public var tilerUtilization: Double?
    public var inUseMemoryBytes: Int64?
    public var allocatedMemoryBytes: Int64?
    public var rawStatistics: [String: String]

    public init(
        id: String,
        name: String,
        deviceUtilization: Double? = nil,
        rendererUtilization: Double? = nil,
        tilerUtilization: Double? = nil,
        inUseMemoryBytes: Int64? = nil,
        allocatedMemoryBytes: Int64? = nil,
        rawStatistics: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.deviceUtilization = deviceUtilization
        self.rendererUtilization = rendererUtilization
        self.tilerUtilization = tilerUtilization
        self.inUseMemoryBytes = inUseMemoryBytes
        self.allocatedMemoryBytes = allocatedMemoryBytes
        self.rawStatistics = rawStatistics
    }
}

public struct SystemSnapshot: Hashable, Sendable {
    public var timestamp: Date
    public var cpuModel: String
    public var hardwareModel: String
    public var coreCount: Int
    public var cpu: CPUSample
    public var memory: MemorySample
    public var gpus: [GPUSample]
    public var loadAverage: [Double]
    public var uptime: TimeInterval
    public var physicalMemoryBytes: UInt64

    public var primaryGPU: GPUSample? { gpus.first }
}

/// Samples CPU, memory and Apple GPU statistics using only public macOS APIs.
/// It keeps the previous CPU tick counters, so create one sampler and call
/// `sample()` repeatedly on the same instance (roughly once per second).
public final class SystemSampler {
    private struct CoreTicks {
        var user: UInt64
        var system: UInt64
        var idle: UInt64
        var nice: UInt64
    }

    private var previousTicks: [CoreTicks]?
    private var cachedCPUModel: String?
    private var cachedHardwareModel: String?

    public init() {}

    public func sample() -> SystemSnapshot {
        let timestamp = Date()
        let cpu = sampleCPU()
        let memory = sampleMemory()
        let gpus = Self.sampleGPUs()
        let load = Self.loadAverage()
        let boot = ProcessInfo.processInfo.systemUptime
        let cores = cpu.perCore.count
        return SystemSnapshot(
            timestamp: timestamp,
            cpuModel: cachedCPUModel ?? loadCPUModel(),
            hardwareModel: cachedHardwareModel ?? loadHardwareModel(),
            coreCount: cores,
            cpu: cpu,
            memory: memory,
            gpus: gpus,
            loadAverage: load,
            uptime: boot,
            physicalMemoryBytes: memory.totalBytes
        )
    }

    // MARK: - CPU

    private func sampleCPU() -> CPUSample {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info, cpuCount > 0 else {
            return CPUSample()
        }
        defer {
            let size = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let stride = Int(CPU_STATE_MAX)
        var ticks: [CoreTicks] = []
        ticks.reserveCapacity(Int(cpuCount))
        for core in 0..<Int(cpuCount) {
            let base = core * stride
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            ticks.append(CoreTicks(user: user, system: system, idle: idle, nice: nice))
        }

        defer { previousTicks = ticks }
        guard let previous = previousTicks, previous.count == ticks.count else {
            // First sample has no delta yet. UI primes the sampler before displaying.
            return CPUSample(totalUsage: 0, userUsage: 0, systemUsage: 0, niceUsage: 0, perCore: Array(repeating: 0, count: ticks.count))
        }

        var perCore: [Double] = []
        perCore.reserveCapacity(ticks.count)
        var totalUser = 0.0
        var totalSystem = 0.0
        var totalNice = 0.0
        var totalIdle = 0.0

        for index in ticks.indices {
            let current = ticks[index]
            let old = previous[index]
            func delta(_ a: UInt64, _ b: UInt64) -> UInt64 { a >= b ? a - b : 0 }
            let du = delta(current.user, old.user)
            let ds = delta(current.system, old.system)
            let di = delta(current.idle, old.idle)
            let dn = delta(current.nice, old.nice)
            let total = Double(du + ds + di + dn)
            let usage = total > 0 ? Double(du + ds + dn) / total : 0
            perCore.append(min(max(usage, 0), 1))
            totalUser += Double(du)
            totalSystem += Double(ds)
            totalNice += Double(dn)
            totalIdle += Double(di)
        }

        let grandTotal = totalUser + totalSystem + totalNice + totalIdle
        guard grandTotal > 0 else {
            return CPUSample(perCore: perCore)
        }
        return CPUSample(
            totalUsage: min(max((totalUser + totalSystem + totalNice) / grandTotal, 0), 1),
            userUsage: totalUser / grandTotal,
            systemUsage: totalSystem / grandTotal,
            niceUsage: totalNice / grandTotal,
            perCore: perCore
        )
    }

    // MARK: - Memory

    private func sampleMemory() -> MemorySample {
        let total = Self.sysctlUInt64("hw.memsize") ?? ProcessInfo.processInfo.physicalMemory
        var pageSizeValue: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSizeValue)
        let pageSize = UInt64(pageSizeValue == 0 ? 16384 : pageSizeValue)

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            return MemorySample(totalBytes: total, usedBytes: 0, availableBytes: total, cachedBytes: 0, compressedBytes: 0, wiredBytes: 0, swapTotalBytes: 0, swapUsedBytes: 0)
        }

        let active = UInt64(stats.active_count) * pageSize
        let inactive = UInt64(stats.inactive_count) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let purgeable = UInt64(stats.purgeable_count) * pageSize
        let external = UInt64(stats.external_page_count) * pageSize
        let speculative = UInt64(stats.speculative_count) * pageSize

        // Approximates Activity Monitor's "Memory Used": active + wired + compressed.
        var used = active + wired + compressed
        if used > total { used = total }
        let cached = min(external + purgeable + speculative + inactive, total)
        let available = total > used ? total - used : 0

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        var swapTotal: UInt64 = 0
        var swapUsed: UInt64 = 0
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            swapTotal = UInt64(swap.xsu_total)
            swapUsed = UInt64(swap.xsu_used)
        }

        return MemorySample(
            totalBytes: total,
            usedBytes: used,
            availableBytes: available,
            cachedBytes: cached,
            compressedBytes: compressed,
            wiredBytes: wired,
            swapTotalBytes: swapTotal,
            swapUsedBytes: swapUsed
        )
    }

    // MARK: - GPU (IOKit IOAccelerator performance statistics)

    public static func sampleGPUs() -> [GPUSample] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOAccelerator") else { return [] }
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var samples: [GPUSample] = []
        var index = 0
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }

            var propertiesRef: Unmanaged<CFMutableDictionary>?
            let status = IORegistryEntryCreateCFProperties(service, &propertiesRef, kCFAllocatorDefault, 0)
            guard status == KERN_SUCCESS, let properties = propertiesRef?.takeRetainedValue() as? [String: Any] else {
                index += 1
                continue
            }

            let name = (properties["model"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedName = (name?.isEmpty == false) ? name! : "Apple GPU"
            var sample = GPUSample(id: "\(index)-\(resolvedName)", name: resolvedName)
            if let stats = properties["PerformanceStatistics"] as? [String: Any] {
                let raw = Self.normalizedStatistics(stats)
                sample.rawStatistics = raw
                sample.deviceUtilization = Self.number(raw["Device Utilization %"])
                sample.rendererUtilization = Self.number(raw["Renderer Utilization %"])
                sample.tilerUtilization = Self.number(raw["Tiler Utilization %"])
                if let inUse = Self.number(raw["In use system memory"]) {
                    sample.inUseMemoryBytes = Int64(inUse)
                } else if let driverUse = Self.number(raw["In use system memory (driver)"]) {
                    sample.inUseMemoryBytes = Int64(driverUse)
                }
                if let allocated = Self.number(raw["Alloc system memory"]) {
                    sample.allocatedMemoryBytes = Int64(allocated)
                }
            }
            // Devices without PerformanceStatistics are display-only accelerators; keep them
            // only when no stats-bearing GPU was found.
            samples.append(sample)
            index += 1
        }

        let withStats = samples.filter { !$0.rawStatistics.isEmpty }
        if !withStats.isEmpty {
            // Prefer the real GPU (AGXAccelerator) over virtual/display accelerators.
            let sorted = withStats.sorted { lhs, rhs in
                (lhs.deviceUtilization != nil ? 0 : 1) < (rhs.deviceUtilization != nil ? 0 : 1)
            }
            return sorted
        }
        return samples
    }

    private static func normalizedStatistics(_ stats: [String: Any]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, value) in stats {
            if let number = value as? NSNumber {
                result[key] = number.stringValue
            } else if let string = value as? String {
                result[key] = string
            }
        }
        return result
    }

    private static func number(_ value: String?) -> Double? {
        guard let value else { return nil }
        return Double(value)
    }

    // MARK: - Misc

    private static func loadAverage() -> [Double] {
        var loads = [Double](repeating: 0, count: 3)
        let count = getloadavg(&loads, 3)
        return count > 0 ? Array(loads.prefix(Int(count))) : []
    }

    private func loadCPUModel() -> String {
        let value = Self.sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        cachedCPUModel = value
        return value
    }

    private func loadHardwareModel() -> String {
        let value = Self.sysctlString("hw.model") ?? "Mac"
        cachedHardwareModel = value
        return value
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func sysctlUInt64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }
}
