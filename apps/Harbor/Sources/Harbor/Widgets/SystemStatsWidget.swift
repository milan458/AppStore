import AppKit
import SwiftUI
import Darwin
import IOKit.ps

/// Samples CPU, memory, disk, battery and network every two seconds.
@MainActor
final class SystemStats: ObservableObject {
    static let shared = SystemStats()

    @Published private(set) var cpu: Double = 0
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memoryUsed: Double = 0
    @Published private(set) var memoryTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    @Published private(set) var diskFree: Double = 0
    @Published private(set) var diskTotal: Double = 0
    @Published private(set) var battery: Double? = nil
    @Published private(set) var charging = false
    @Published private(set) var netIn: Double = 0
    @Published private(set) var netOut: Double = 0
    @Published private(set) var uptime: TimeInterval = 0
    /// v1.2 sparkline ring buffers (one sample every two seconds).
    @Published private(set) var memoryHistory: [Double] = []
    @Published private(set) var netInHistory: [Double] = []
    @Published private(set) var netOutHistory: [Double] = []
    static let historyLength = 40

    static func push(_ value: Double, into buffer: inout [Double]) {
        buffer.append(value)
        if buffer.count > historyLength { buffer.removeFirst(buffer.count - historyLength) }
    }

    private var timer: Timer?
    private var lastTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?
    private var lastNet: (inBytes: UInt64, outBytes: UInt64, time: Date)?

    private init() {
        sample()
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sample()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    var memoryFraction: Double { memoryTotal > 0 ? memoryUsed / memoryTotal : 0 }
    var diskUsedFraction: Double { diskTotal > 0 ? 1 - diskFree / diskTotal : 0 }

    func sample() {
        sampleCPU()
        sampleMemory()
        sampleDisk()
        sampleBattery()
        sampleNetwork()
        uptime = ProcessInfo.processInfo.systemUptime
    }

    private func sampleCPU() {
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info_data_t()
        let result = withUnsafeMutablePointer(to: &info) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &size)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let ticks = (user: info.cpu_ticks.0, system: info.cpu_ticks.1, idle: info.cpu_ticks.2, nice: info.cpu_ticks.3)
        if let last = lastTicks {
            let user = Double(ticks.user &- last.user)
            let system = Double(ticks.system &- last.system)
            let idle = Double(ticks.idle &- last.idle)
            let nice = Double(ticks.nice &- last.nice)
            let total = user + system + idle + nice
            if total > 0 {
                cpu = (user + system + nice) / total
                cpuHistory.append(cpu)
                if cpuHistory.count > 60 { cpuHistory.removeFirst(cpuHistory.count - 60) }
            }
        }
        lastTicks = ticks
    }

    private func sampleMemory() {
        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        var stats = vm_statistics64_data_t()
        let result = withUnsafeMutablePointer(to: &stats) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &size)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let page = Double(getpagesize())
        let active = Double(stats.active_count)
        let wired = Double(stats.wire_count)
        let compressed = Double(stats.compressor_page_count)
        let speculative = Double(stats.speculative_count)
        let purgeable = Double(stats.purgeable_count)
        let external = Double(stats.external_page_count)
        let appMemory = max(0, active + speculative - purgeable - external)
        memoryUsed = (appMemory + wired + compressed) * page
        SystemStats.push(memoryFraction, into: &memoryHistory)
    }

    private func sampleDisk() {
        let url = URL(fileURLWithPath: "/")
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            if let free = values.volumeAvailableCapacityForImportantUsage { diskFree = Double(free) }
            if let total = values.volumeTotalCapacity { diskTotal = Double(total) }
        }
    }

    private func sampleBattery() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            battery = nil
            return
        }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else { continue }
            let current = (desc["Current Capacity"] as? NSNumber)?.doubleValue ?? 0
            let maximum = (desc["Max Capacity"] as? NSNumber)?.doubleValue ?? 100
            if maximum > 0 {
                battery = current / maximum
                charging = (desc["Is Charging"] as? NSNumber)?.boolValue ?? false
                return
            }
        }
        battery = nil
    }

    private func sampleNetwork() {
        var inBytes: UInt64 = 0
        var outBytes: UInt64 = 0
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return }
        defer { freeifaddrs(ifaddr) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let p = cursor {
            let ifa = p.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = ifa.ifa_data {
                let name = String(cString: ifa.ifa_name)
                if !name.hasPrefix("lo") {
                    let d = data.assumingMemoryBound(to: if_data.self).pointee
                    inBytes += UInt64(d.ifi_ibytes)
                    outBytes += UInt64(d.ifi_obytes)
                }
            }
            cursor = ifa.ifa_next
        }
        let now = Date()
        if let last = lastNet {
            let dt = now.timeIntervalSince(last.time)
            if dt > 0 && inBytes >= last.inBytes && outBytes >= last.outBytes {
                netIn = Double(inBytes - last.inBytes) / dt
                netOut = Double(outBytes - last.outBytes) / dt
                SystemStats.push(netIn, into: &netInHistory)
                SystemStats.push(netOut, into: &netOutHistory)
            }
        }
        lastNet = (inBytes, outBytes, now)
    }
}

struct SystemStatsDetail: View {
    @ObservedObject private var stats = SystemStats.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .systemStats) {
                Button("Activity Monitor") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                    PopoverController.shared.close()
                }
                .controlSize(.small)
            }
            statRow("CPU", value: stats.cpu, detail: "\(Int(stats.cpu * 100))%")
            Sparkline(values: stats.cpuHistory)
                .frame(height: 40)
            statRow("Memory", value: stats.memoryFraction,
                    detail: "\(Format.bytes(stats.memoryUsed)) of \(Format.bytes(stats.memoryTotal))")
            statRow("Disk", value: stats.diskUsedFraction, detail: "\(Format.bytes(stats.diskFree)) free")
            if let battery = stats.battery {
                statRow(stats.charging ? "Battery (charging)" : "Battery", value: battery, detail: "\(Int(battery * 100))%")
            }
            HStack {
                Label(Format.rate(stats.netIn), systemImage: "arrow.down")
                Spacer()
                Label(Format.rate(stats.netOut), systemImage: "arrow.up")
            }
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            Text("Up \(uptimeText)").font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private var uptimeText: String {
        let total = Int(stats.uptime)
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        return days > 0 ? "\(days)d \(hours)h \(minutes)m" : "\(hours)h \(minutes)m"
    }

    private func statRow(_ label: String, value: Double, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.system(size: 13, weight: .medium))
                Spacer()
                Text(detail).foregroundStyle(.secondary).monospacedDigit().font(.system(size: 12))
            }
            MeterBar(value: value, tint: value > 0.85 ? .orange : .accentColor, height: 7)
        }
    }
}


