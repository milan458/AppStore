import AppKit
import SwiftUI

struct BluetoothDevice: Identifiable, Equatable {
    var id: String { name }
    var name: String
    /// Labelled levels, e.g. [("", 80)] or [("Left", 90), ("Right", 85), ("Case", 40)].
    var levels: [BatteryLevel]
    var kind: String

    var lowest: Int { levels.map { $0.percent }.min() ?? 0 }

    var symbol: String {
        let lower = (name + " " + kind).lowercased()
        let candidates: [String]
        if lower.contains("airpods max") {
            candidates = ["airpodsmax", "headphones"]
        } else if lower.contains("airpods pro") {
            candidates = ["airpodspro", "airpods", "headphones"]
        } else if lower.contains("airpods") {
            candidates = ["airpods", "headphones"]
        } else if lower.contains("beats") || lower.contains("headphone") || lower.contains("headset") {
            candidates = ["headphones"]
        } else if lower.contains("trackpad") {
            candidates = ["rectangle.and.hand.point.up.left", "hand.point.up.left"]
        } else if lower.contains("mouse") {
            candidates = ["magicmouse", "computermouse", "cursorarrow"]
        } else if lower.contains("keyboard") {
            candidates = ["keyboard"]
        } else if lower.contains("controller") || lower.contains("gamepad") {
            candidates = ["gamecontroller"]
        } else {
            candidates = ["dot.radiowaves.left.and.right"]
        }
        return candidates.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? "battery.75"
    }
}

struct BatteryLevel: Equatable {
    var label: String
    var percent: Int
}

/// Best-effort battery levels for Bluetooth accessories, with no Bluetooth API and no permission prompt:
/// `ioreg` for Apple HID devices (Magic Mouse, Keyboard, Trackpad) and `system_profiler` for
/// AirPods/Beats (left, right, case). Devices that don't report a level simply don't appear.
@MainActor
final class BluetoothBatteryService: ObservableObject {
    static let shared = BluetoothBatteryService()

    @Published private(set) var devices: [BluetoothDevice] = []
    @Published private(set) var loading = false
    @Published private(set) var updatedAt: Date?
    private var timer: Timer?
    private var lastProfiler = Date.distantPast
    private var profilerDevices: [BluetoothDevice] = []

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 120, repeats: true) { _ in
            MainActor.assumeIsolated {
                if HarborStore.shared.hasWidget(.bluetooth) {
                    BluetoothBatteryService.shared.refresh(full: false)
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if HarborStore.shared.hasWidget(.bluetooth) { refresh(full: true) }
    }

    /// `full` also runs system_profiler (slow, ~1–3 s), otherwise at most every 10 minutes.
    func refresh(full: Bool) {
        guard !loading else { return }
        loading = true
        let runProfiler = full || Date().timeIntervalSince(lastProfiler) > 600
        let cachedProfiler = profilerDevices
        DispatchQueue.global(qos: .utility).async {
            let hid = BluetoothBatteryService.readIORegistry()
            let audio = runProfiler ? BluetoothBatteryService.readSystemProfiler() : cachedProfiler
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = BluetoothBatteryService.shared
                    service.loading = false
                    if runProfiler {
                        service.lastProfiler = Date()
                        service.profilerDevices = audio
                    }
                    var merged: [String: BluetoothDevice] = [:]
                    for d in audio + hid {
                        if let existing = merged[d.name], existing.levels.count >= d.levels.count { continue }
                        merged[d.name] = d
                    }
                    let list = merged.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    if service.devices != list { service.devices = list }
                    service.updatedAt = Date()
                }
            }
        }
    }

    nonisolated static func readIORegistry() -> [BluetoothDevice] {
        let result = Shell.run("/usr/sbin/ioreg", ["-r", "-a", "-k", "BatteryPercent"])
        guard result.status == 0, let data = result.output.data(using: .utf8),
              let list = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [[String: Any]] else {
            return []
        }
        var devices: [BluetoothDevice] = []
        for entry in list {
            guard let percent = (entry["BatteryPercent"] as? NSNumber)?.intValue,
                  let name = (entry["Product"] as? String) ?? (entry["DeviceName"] as? String), !name.isEmpty else { continue }
            if devices.contains(where: { $0.name == name }) { continue }
            devices.append(BluetoothDevice(name: name, levels: [BatteryLevel(label: "", percent: max(0, min(100, percent)))], kind: name))
        }
        return devices
    }

    nonisolated static func readSystemProfiler() -> [BluetoothDevice] {
        let result = Shell.run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"])
        guard result.status == 0, let data = result.output.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var devices: [BluetoothDevice] = []
        for section in sections {
            guard let connected = section["device_connected"] as? [[String: Any]] else { continue }
            for wrapper in connected {
                for (name, value) in wrapper {
                    guard let info = value as? [String: Any] else { continue }
                    var levels: [BatteryLevel] = []
                    let fields: [(String, String)] = [
                        ("device_batteryLevelMain", ""),
                        ("device_batteryLevel", ""),
                        ("device_batteryLevelLeft", "Left"),
                        ("device_batteryLevelRight", "Right"),
                        ("device_batteryLevelCase", "Case")
                    ]
                    for (key, label) in fields {
                        if let text = info[key] as? String, let p = Int(text.filter { $0.isNumber }) {
                            if label.isEmpty && levels.contains(where: { $0.label.isEmpty }) { continue }
                            levels.append(BatteryLevel(label: label, percent: max(0, min(100, p))))
                        }
                    }
                    guard !levels.isEmpty else { continue }
                    let kind = (info["device_minorType"] as? String) ?? ""
                    devices.append(BluetoothDevice(name: name, levels: levels, kind: kind))
                }
            }
        }
        return devices
    }

    static func batterySymbol(_ percent: Int) -> String {
        switch percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    static func color(_ percent: Int) -> Color {
        percent <= 20 ? .red : (percent <= 40 ? .orange : .green)
    }
}

struct BluetoothTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var service = BluetoothBatteryService.shared

    var body: some View {
        let lowest = service.devices.min { $0.lowest < $1.lowest }
        HStack(spacing: 6) {
            VStack(spacing: 1) {
                Image(systemName: lowest?.symbol ?? "battery.75")
                    .font(.system(size: tile * 0.28, weight: .semibold))
                if let d = lowest {
                    Text("\(d.lowest)%").font(.system(size: tile * 0.15, weight: .bold, design: .rounded)).monospacedDigit()
                }
            }
            .frame(width: tile * 0.8)
            if wide {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(service.devices.prefix(2)) { d in
                        HStack(spacing: 3) {
                            Image(systemName: d.symbol).font(.system(size: tile * 0.12))
                            Text("\(d.lowest)%").font(.system(size: tile * 0.13, weight: .semibold)).monospacedDigit()
                        }
                    }
                    if service.devices.isEmpty {
                        Text("No devices").font(.system(size: tile * 0.13)).opacity(0.85)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct BluetoothDetail: View {
    @ObservedObject private var service = BluetoothBatteryService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .bluetooth) {
                Button {
                    service.refresh(full: true)
                } label: {
                    if service.loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.borderless)
                .help("Refresh")
            }
            if service.devices.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 28)).foregroundStyle(.secondary)
                    Text(service.loading ? "Looking for devices…" : "No connected device reports its battery")
                        .foregroundStyle(.secondary)
                    Text("AirPods, Beats, Magic Mouse, Magic Keyboard and Magic Trackpad show up here while connected.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(service.devices) { device in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Image(systemName: device.symbol).font(.system(size: 16)).frame(width: 24)
                                    Text(device.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                    Spacer()
                                }
                                ForEach(device.levels, id: \.label) { level in
                                    HStack(spacing: 8) {
                                        Text(level.label.isEmpty ? "Battery" : level.label)
                                            .font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
                                        MeterBar(value: Double(level.percent) / 100, tint: BluetoothBatteryService.color(level.percent))
                                        Text("\(level.percent)%").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                                            .frame(width: 36, alignment: .trailing)
                                    }
                                }
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
                        }
                    }
                }
            }
            if let updated = service.updatedAt {
                Text("Updated \(updated.formatted(date: .omitted, time: .shortened)) · refreshes every 2 minutes")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .onAppear { service.refresh(full: true) }
    }
}
