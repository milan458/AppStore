import AppKit
import SwiftUI

// MARK: - System stats

struct SystemStatsTile: View {
    let ctx: TileContext
    @ObservedObject private var stats = SystemStats.shared

    private var ramTint: Color { ctx.tint(HarborTheme.accentWarn) }
    private var diskTint: Color { ctx.tint(HarborTheme.Hue.violet) }
    private var netTint: Color { ctx.tint(HarborTheme.accentOK) }

    var body: some View {
        let style = ctx.resolvedStyle
        if ctx.size != .wide && style != "overview" {
            focused(style)
        } else {
            overview
        }
    }

    // v1.3: one metric per tile. Rings for CPU, RAM, storage and battery; sparklines for
    // CPU (medium) and network.
    @ViewBuilder
    private func focused(_ style: String) -> some View {
        switch style {
        case "ram":
            metric("RAM", stats.memoryFraction, ramTint, history: stats.memoryHistory, detail: nil)
        case "storage":
            metric("SSD", stats.diskUsedFraction, ctx.level(Int((1 - stats.diskUsedFraction) * 100)),
                   history: nil, detail: Format.bytes(stats.diskFree) + " free")
        case "battery":
            if let battery = stats.battery {
                metric(stats.charging ? "Charging" : "Battery", battery, ctx.level(Int(battery * 100)),
                       history: nil, detail: stats.charging ? "Charging" : "On battery")
            } else {
                VStack(spacing: 1) {
                    Image(systemName: "powerplug").font(ctx.symbol(0.24)).foregroundStyle(ctx.accent)
                    Text("No battery").font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                }
                .tileFill()
            }
        case "network":
            network
        case "columns":
            StatColumns(ctx: ctx, values: [("CPU", stats.cpu, ctx.accent), ("RAM", stats.memoryFraction, ramTint),
                                           ("SSD", stats.diskUsedFraction, diskTint)])
        default:
            metric("CPU", stats.cpu, ctx.accent, history: stats.cpuHistory, detail: nil)
        }
    }

    /// Small: a ring with the percentage. Medium: label + percentage with a sparkline when the
    /// metric has a history, otherwise the ring with a one-line detail.
    @ViewBuilder
    private func metric(_ label: String, _ value: Double, _ tint: Color, history: [Double]?, detail: String?) -> some View {
        if ctx.size == .small {
            SegmentGauge(ctx: ctx, value: value, label: label.count > 4 ? "BAT" : label.uppercased(), tint: tint)
        } else if let history = history {
            HStack(spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                    Text("\(Int(value * 100))%").font(ctx.number(0.3)).lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(width: ctx.tile * 0.78, alignment: .leading)
                Sparkline(values: history, tint: tint, lineWidth: 1.6, fill: true, showsBackground: false)
            }
        } else {
            HStack(spacing: ctx.pad) {
                RingGauge(value: value, tint: tint, lineWidth: max(2.5, ctx.tile * 0.07)) {
                    Text("\(Int(value * 100))").font(ctx.number(0.2))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(label).font(ctx.title).lineLimit(1)
                    Text(detail ?? "").font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var network: some View {
        if ctx.size == .small {
            VStack(spacing: 1) {
                Sparkline(values: stats.netInHistory, tint: netTint, lineWidth: 1.4, fill: true, autoscale: true, showsBackground: false)
                Text("↓ " + Format.rate(stats.netIn)).font(ctx.number(0.12, .medium)).lineLimit(1).minimumScaleFactor(0.6)
            }
        } else {
            HStack(spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("↓ " + Format.rate(stats.netIn)).foregroundStyle(ctx.ink.primary)
                    Text("↑ " + Format.rate(stats.netOut)).foregroundStyle(ctx.ink.secondary)
                }
                .font(ctx.number(0.15, .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: ctx.tile * 1.05, alignment: .leading)
                Sparkline(values: stats.netInHistory, tint: netTint, lineWidth: 1.6, fill: true, autoscale: true, showsBackground: false)
            }
        }
    }

    @ViewBuilder
    private var overview: some View {
        switch ctx.size {
        case .small:
            SegmentGauge(ctx: ctx, value: stats.cpu, label: "CPU", tint: ctx.accent)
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
                    miniRing(stats.charging ? "⚡︎" : "BAT", battery, ctx.level(Int(battery * 100)))
                }
                TileDivider()
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text("↓ " + Format.rate(stats.netIn)).foregroundStyle(netTint)
                        Spacer(minLength: 0)
                        Text("↑ " + Format.rate(stats.netOut)).foregroundStyle(ctx.ink.secondary)
                    }
                    .font(ctx.number(0.13, .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    ZStack {
                        Sparkline(values: stats.netOutHistory, tint: ctx.ink.secondary, lineWidth: 1, autoscale: true, showsBackground: false)
                        Sparkline(values: stats.netInHistory, tint: netTint, lineWidth: 1.4, fill: true, autoscale: true, showsBackground: false)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func chartRow(_ label: String, _ values: [Double], _ now: Double, _ tint: Color) -> some View {
        HStack(spacing: 4) {
            Text(label).font(ctx.text(0.12, .bold)).foregroundStyle(ctx.ink.secondary)
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: ctx.tile * 0.4, alignment: .leading)
            Sparkline(values: values, tint: tint, lineWidth: 1.3, fill: true, showsBackground: false)
            Text("\(Int(now * 100))%").font(ctx.number(0.14))
                .lineLimit(1).minimumScaleFactor(0.6).frame(width: ctx.tile * 0.46, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
    }

    private func miniRing(_ label: String, _ value: Double, _ tint: Color) -> some View {
        RingGauge(value: value, tint: tint, lineWidth: max(2, ctx.tile * 0.055)) {
            VStack(spacing: -2) {
                Text("\(Int(value * 100))").font(ctx.number(0.16))
                Text(label).font(ctx.text(0.09, .bold)).foregroundStyle(ctx.ink.secondary)
            }
        }
    }
}

// MARK: - Quick toggles

extension QuickToggle {
    var tileTint: Color {
        switch self {
        case .darkMode: return HarborTheme.Hue.indigo
        case .keepAwake: return HarborTheme.accentWarn
        case .hiddenFiles: return HarborTheme.Hue.teal
        case .desktopIcons: return HarborTheme.accentWater
        case .dockAutohide: return HarborTheme.Hue.slate
        case .mute: return HarborTheme.accentDanger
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
        IconToggleButton(symbol: t.symbol, isOn: service.isOn(t), tint: t.tileTint,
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
                Image(systemName: audio.symbol).font(ctx.symbol(0.17))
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
                                .background(Capsule().fill(ctx.ink.well))
                            }
                            .buttonStyle(TilePressStyle())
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
                Text("\(Int(level * 100))%").monospacedDigit().foregroundStyle(ctx.ink.secondary)
            }
            .font(ctx.caption)
            HStack(spacing: 4) {
                Button {
                    audio.toggleMute()
                } label: {
                    Image(systemName: audio.symbol)
                        .font(ctx.symbol(0.15))
                        .foregroundStyle(audio.muted ? ctx.ink.danger : ctx.ink.primary)
                        .frame(width: ctx.tile * 0.28)
                }
                .buttonStyle(TilePressStyle())
                .help(audio.muted ? "Unmute" : "Mute")
                if audio.hasVolume {
                    Slider(value: Binding(get: { Double(audio.volume) }, set: { audio.setVolume(Float($0)) }), in: 0...1)
                        .controlSize(.mini)
                        .tint(ctx.accent)
                        .labelsHidden()
                } else {
                    Text("Fixed volume").font(ctx.caption).foregroundStyle(ctx.ink.tertiary)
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
                    WidgetArt(kind: .bluetooth, side: ctx.tile * 0.48)
                    Text(service.loading ? "Looking…" : (ctx.size == .small ? "None" : "No devices")).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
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
        let tint = ctx.level(d.lowest)
        return HStack(spacing: 4) {
            RingGauge(value: Double(d.lowest) / 100, tint: tint, lineWidth: max(2.5, ctx.tile * 0.065)) {
                VStack(spacing: -2) {
                    Image(systemName: d.symbol).font(ctx.symbol(0.12))
                    Text("\(d.lowest)").font(ctx.number(0.14))
                }
            }
            if showName {
                VStack(alignment: .leading, spacing: 0) {
                    Text(d.name).font(ctx.caption).lineLimit(1)
                    Text(d.levels.map { $0.label.isEmpty ? "\($0.percent)%" : "\($0.label.prefix(1)) \($0.percent)" }.joined(separator: " "))
                        .font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Segmented gauge

/// A dial of short segments with the reading in the middle and its name below.
struct SegmentGauge: View {
    let ctx: TileContext
    let value: Double
    let label: String
    let tint: Color

    var body: some View {
        let track = ctx.ink.track
        let level = max(0, min(1, value))
        ZStack {
            Canvas { context, size in
                let side = min(size.width, size.height)
                let c = CGPoint(x: size.width / 2, y: size.height / 2 + side * 0.04)
                let r = side * 0.44
                let count = 13
                for i in 0..<count {
                    // From lower left, over the top, to lower right.
                    let from = 144 + Double(i) * 252 / Double(count) + 2.5
                    let to = 144 + Double(i + 1) * 252 / Double(count) - 2.5
                    var arc = Path()
                    arc.addArc(center: c, radius: r, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
                    let on = Double(i) + 0.5 <= level * Double(count) || (i == 0 && level > 0.005)
                    context.stroke(arc, with: .color(on ? tint : track), style: StrokeStyle(lineWidth: side * 0.12, lineCap: .butt))
                }
            }
            VStack(spacing: -1) {
                Text("\(Int((level * 100).rounded()))").font(ctx.number(0.24)).lineLimit(1)
                Text(label).font(ctx.text(0.115, .bold)).foregroundStyle(ctx.ink.secondary).lineLimit(1)
            }
            .offset(y: ctx.tile * 0.05)
        }
        .tileFill()
    }
}
