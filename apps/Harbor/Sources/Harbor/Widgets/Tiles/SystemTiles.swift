import AppKit
import SwiftUI

// MARK: - System stats

struct SystemStatsTile: View {
    let ctx: TileContext
    @ObservedObject private var stats = SystemStats.shared

    private var ramTint: Color { ctx.surface == .colorful ? .white : Color(red: 0.72, green: 0.52, blue: 1.0) }
    private var diskTint: Color { ctx.surface == .colorful ? .white : Color(red: 1.0, green: 0.62, blue: 0.25) }
    private var netTint: Color { ctx.surface == .colorful ? .white : Color(red: 0.35, green: 0.85, blue: 0.75) }

    var body: some View {
        switch ctx.size {
        case .small:
            RingGauge(value: stats.cpu, tint: ctx.accent, lineWidth: max(2.5, ctx.tile * 0.07)) {
                VStack(spacing: -2) {
                    Text("\(Int(stats.cpu * 100))").font(ctx.number(0.2))
                    Text("CPU").font(ctx.text(0.1, .bold)).foregroundStyle(Ink.secondary)
                }
            }
            .tileFill()
        case .medium:
            VStack(spacing: 2) {
                chartRow("CPU", stats.cpuHistory, stats.cpu, ctx.accent)
                chartRow("RAM", stats.memoryHistory, stats.memoryFraction, ramTint)
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                miniRing("CPU", stats.cpu, ctx.accent)
                miniRing("RAM", stats.memoryFraction, ramTint)
                miniRing("SSD", stats.diskUsedFraction, diskTint)
                if let battery = stats.battery {
                    miniRing(stats.charging ? "⚡︎" : "BAT", battery, BluetoothBatteryService.color(Int(battery * 100)))
                }
                TileDivider()
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text("↓ " + Format.rate(stats.netIn)).foregroundStyle(netTint)
                        Spacer(minLength: 0)
                        Text("↑ " + Format.rate(stats.netOut)).foregroundStyle(Ink.secondary)
                    }
                    .font(ctx.number(0.13, .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    ZStack {
                        Sparkline(values: stats.netOutHistory, tint: Ink.secondary, lineWidth: 1, autoscale: true, showsBackground: false)
                        Sparkline(values: stats.netInHistory, tint: netTint, lineWidth: 1.4, fill: true, autoscale: true, showsBackground: false)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func chartRow(_ label: String, _ values: [Double], _ now: Double, _ tint: Color) -> some View {
        HStack(spacing: 4) {
            Text(label).font(ctx.text(0.12, .bold)).foregroundStyle(Ink.secondary).frame(width: ctx.tile * 0.36, alignment: .leading)
            Sparkline(values: values, tint: tint, lineWidth: 1.3, fill: true, showsBackground: false)
            Text("\(Int(now * 100))%").font(ctx.number(0.14)).frame(width: ctx.tile * 0.46, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
    }

    private func miniRing(_ label: String, _ value: Double, _ tint: Color) -> some View {
        RingGauge(value: value, tint: tint, lineWidth: max(2, ctx.tile * 0.055)) {
            VStack(spacing: -2) {
                Text("\(Int(value * 100))").font(ctx.number(0.16))
                Text(label).font(ctx.text(0.09, .bold)).foregroundStyle(Ink.secondary)
            }
        }
    }
}

// MARK: - Quick toggles

extension QuickToggle {
    var tileTint: Color {
        switch self {
        case .darkMode: return Color(red: 0.45, green: 0.42, blue: 1.0)
        case .keepAwake: return Color(red: 1.0, green: 0.6, blue: 0.2)
        case .hiddenFiles: return Color(red: 0.25, green: 0.75, blue: 0.75)
        case .desktopIcons: return Color(red: 0.3, green: 0.55, blue: 1.0)
        case .dockAutohide: return Color(red: 0.55, green: 0.6, blue: 0.7)
        case .mute: return Color(red: 1.0, green: 0.3, blue: 0.3)
        }
    }
}

struct TogglesTile: View {
    let ctx: TileContext
    @ObservedObject private var service = TogglesService.shared

    var body: some View {
        Group {
            switch ctx.size {
            case .small:
                let d = ctx.inner * 0.46
                VStack(spacing: ctx.inner * 0.06) {
                    HStack(spacing: ctx.inner * 0.06) { button(.darkMode, d); button(.keepAwake, d) }
                    HStack(spacing: ctx.inner * 0.06) { button(.hiddenFiles, d); button(.mute, d) }
                }
                .tileFill()
            case .medium:
                HStack(spacing: 0) {
                    ForEach([QuickToggle.darkMode, .keepAwake, .mute], id: \.self) { t in
                        button(t, ctx.inner * 0.7).frame(maxWidth: .infinity)
                    }
                }
                .tileFill()
            case .wide:
                HStack(spacing: 0) {
                    ForEach(QuickToggle.allCases) { t in
                        button(t, ctx.inner * 0.7).frame(maxWidth: .infinity)
                    }
                }
                .tileFill()
            }
        }
        .onAppear { service.refresh() }
    }

    private func button(_ t: QuickToggle, _ d: CGFloat) -> some View {
        IconToggleButton(symbol: t.symbol, isOn: service.isOn(t), tint: ctx.surface == .colorful ? Color.white.opacity(0.35) : t.tileTint,
                         diameter: d, help: t.title) {
            service.toggle(t)
        }
    }
}

// MARK: - Sound

struct AudioTile: View {
    let ctx: TileContext
    @ObservedObject private var audio = AudioService.shared

    private var level: Double { audio.muted ? 0 : Double(audio.volume) }

    var body: some View {
        switch ctx.size {
        case .small:
            RingGauge(value: level, tint: ctx.accent, lineWidth: max(2.5, ctx.tile * 0.07)) {
                Image(systemName: audio.symbol).font(ctx.text(0.17, .semibold))
            }
            .tileFill()
        case .medium:
            volumeBlock
        case .wide:
            HStack(spacing: ctx.pad) {
                volumeBlock
                let others = audio.devices.filter { $0.id != audio.current }.prefix(2)
                if !others.isEmpty {
                    TileDivider()
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(others)) { device in
                            Button {
                                audio.select(device.id)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: AudioTile.icon(for: device.name)).foregroundStyle(ctx.accent)
                                    Text(device.name).lineLimit(1)
                                }
                                .font(ctx.caption)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Ink.well))
                            }
                            .buttonStyle(.plain)
                            .help("Switch output to \(device.name)")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var volumeBlock: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Image(systemName: AudioTile.icon(for: audio.currentName)).foregroundStyle(ctx.accent)
                Text(audio.currentName).lineLimit(1)
                Spacer(minLength: 2)
                Text("\(Int(level * 100))%").monospacedDigit().foregroundStyle(Ink.secondary)
            }
            .font(ctx.caption)
            HStack(spacing: 4) {
                Button {
                    audio.toggleMute()
                } label: {
                    Image(systemName: audio.symbol)
                        .font(ctx.text(0.15, .semibold))
                        .foregroundStyle(audio.muted ? Color.red : Ink.primary)
                        .frame(width: ctx.tile * 0.28)
                }
                .buttonStyle(.plain)
                .help(audio.muted ? "Unmute" : "Mute")
                if audio.hasVolume {
                    Slider(value: Binding(get: { Double(audio.volume) }, set: { audio.setVolume(Float($0)) }), in: 0...1)
                        .controlSize(.mini)
                        .tint(ctx.accent)
                        .labelsHidden()
                } else {
                    Text("Fixed volume").font(ctx.caption).foregroundStyle(Ink.tertiary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    static func icon(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods") || lower.contains("headphone") || lower.contains("beats") { return "headphones" }
        if lower.contains("display") || lower.contains("hdmi") || lower.contains("tv") { return "display" }
        if lower.contains("macbook") || lower.contains("built-in") || lower.contains("internal") { return "laptopcomputer" }
        return "hifispeaker.fill"
    }
}

// MARK: - Bluetooth battery

struct BluetoothTile: View {
    let ctx: TileContext
    @ObservedObject private var service = BluetoothBatteryService.shared

    var body: some View {
        let sorted = service.devices.sorted { $0.lowest < $1.lowest }
        Group {
            if sorted.isEmpty {
                VStack(spacing: 1) {
                    Image(systemName: "battery.75").font(ctx.text(0.24, .semibold)).foregroundStyle(ctx.accent)
                    Text(service.loading ? "Looking…" : "No devices").font(ctx.caption).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                .tileFill()
            } else {
                switch ctx.size {
                case .small:
                    ring(sorted[0], showName: false).tileFill()
                case .medium:
                    HStack(spacing: ctx.pad) {
                        ForEach(Array(sorted.prefix(2))) { d in ring(d, showName: false) }
                    }
                    .tileFill()
                case .wide:
                    HStack(spacing: ctx.pad) {
                        ForEach(Array(sorted.prefix(4))) { d in ring(d, showName: sorted.count <= 2) }
                    }
                    .tileFill()
                }
            }
        }
    }

    private func ring(_ d: BluetoothDevice, showName: Bool) -> some View {
        let tint = ctx.surface == .colorful ? Color.white : BluetoothBatteryService.color(d.lowest)
        return HStack(spacing: 4) {
            RingGauge(value: Double(d.lowest) / 100, tint: tint, lineWidth: max(2.5, ctx.tile * 0.065)) {
                VStack(spacing: -2) {
                    Image(systemName: d.symbol).font(ctx.text(0.12, .semibold))
                    Text("\(d.lowest)").font(ctx.number(0.14))
                }
            }
            if showName {
                VStack(alignment: .leading, spacing: 0) {
                    Text(d.name).font(ctx.caption).lineLimit(1)
                    Text(d.levels.map { $0.label.isEmpty ? "\($0.percent)%" : "\($0.label.prefix(1)) \($0.percent)" }.joined(separator: " "))
                        .font(ctx.caption).foregroundStyle(Ink.secondary).lineLimit(1).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
