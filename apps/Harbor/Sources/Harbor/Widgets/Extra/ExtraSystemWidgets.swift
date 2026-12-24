import AppKit
import SwiftUI
import Darwin

// MARK: - CPU, memory, disk, network, battery (single-stat tiles on top of SystemStats)

struct SystemGaugeTile: View {
    let ctx: TileContext
    @ObservedObject private var stats = SystemStats.shared

    var body: some View {
        switch ctx.kind {
        case .memory:
            GaugeTile(ctx: ctx, label: "RAM", value: stats.memoryFraction,
                      text: "\(Int(stats.memoryFraction * 100))%", history: stats.memoryHistory,
                      detail: "\(Format.bytes(stats.memoryUsed)) used")
        case .disk:
            GaugeTile(ctx: ctx, label: "SSD", value: stats.diskUsedFraction,
                      text: "\(Int(stats.diskUsedFraction * 100))%",
                      detail: "\(Format.bytes(stats.diskFree)) free")
        case .battery:
            if let level = stats.battery, ctx.resolvedStyle == "cells" && ctx.size != .wide {
                BatteryCells(ctx: ctx, level: level, charging: stats.charging)
            } else if let level = stats.battery {
                GaugeTile(ctx: ctx, label: stats.charging ? "Charging" : "Battery", value: level,
                          text: "\(Int(level * 100))%", detail: stats.charging ? "Plugged in" : "On battery")
            } else {
                SimpleTile(ctx: ctx, value: "AC", label: "Power", detail: "This Mac has no battery", progress: ctx.resolvedStyle == "gauge" || ctx.size == .wide ? nil : 1)
            }
        case .network:
            networkTile
        default:
            GaugeTile(ctx: ctx, label: "CPU", value: stats.cpu, text: "\(Int(stats.cpu * 100))%",
                      history: stats.cpuHistory)
        }
    }

    @ViewBuilder
    private var networkTile: some View {
        switch ctx.size {
        case .small:
            VStack(alignment: .leading, spacing: 1) {
                rateRow("arrow.down", stats.netIn)
                rateRow("arrow.up", stats.netOut)
            }
            .tileFill()
        default:
            HStack(spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: 1) {
                    rateRow("arrow.down", stats.netIn)
                    rateRow("arrow.up", stats.netOut)
                }
                Sparkline(values: stats.netInHistory, tint: ctx.accent, fill: true, autoscale: true, showsBackground: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func rateRow(_ symbol: String, _ value: Double) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbol).font(ctx.text(0.13, .bold)).foregroundStyle(ctx.accent)
            Text(Format.rate(value)).font(ctx.number(0.15)).lineLimit(1).minimumScaleFactor(0.5)
        }
    }
}

struct BatteryDetail: View {
    @ObservedObject private var stats = SystemStats.shared

    var body: some View {
        VStack(spacing: 12) {
            WidgetHeader(kind: .battery)
            if let level = stats.battery {
                ZStack {
                    RingView(progress: level, lineWidth: 10, tint: level < 0.2 ? HarborTheme.accentDanger : HarborTheme.accentOK)
                    VStack(spacing: 0) {
                        Text("\(Int(level * 100))%").font(.system(size: 30, weight: .bold))
                        Text(stats.charging ? "Charging" : "On battery").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 120, height: 120)
            } else {
                Image(systemName: "powerplug").font(.system(size: 44)).foregroundStyle(.secondary)
                Text("This Mac runs on mains power.").foregroundStyle(.secondary)
            }
            Text(ProcessInfo.processInfo.isLowPowerModeEnabled ? "Low Power Mode is on" : "Low Power Mode is off")
                .font(.callout).foregroundStyle(.secondary)
            Button("Open Battery Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.battery") {
                    NSWorkspace.shared.open(url)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - IP address

struct LocalAddress: Identifiable {
    let name: String
    let ip: String
    var id: String { name + ip }
}

@MainActor
final class IPModel: ObservableObject {
    static let shared = IPModel()

    @Published private(set) var local: [LocalAddress] = []
    @Published var publicIP = ""
    @Published var loading = false

    private init() {
        refreshLocal()
    }

    var primary: String { local.first?.ip ?? "Offline" }

    func refreshLocal() {
        local = IPModel.addresses()
    }

    /// Asks api.ipify.org for the public address. Only runs when the user clicks the button.
    func fetchPublic() {
        guard !loading, let url = URL(string: "https://api.ipify.org") else { return }
        loading = true
        Task {
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            var text = ""
            let reply = try? await URLSession.shared.data(for: request)
            if let reply = reply {
                text = String(data: reply.0, encoding: .utf8) ?? ""
            }
            let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
            await MainActor.run {
                IPModel.shared.publicIP = result.isEmpty || result.count > 45 ? "Unavailable" : result
                IPModel.shared.loading = false
            }
        }
    }

    static func addresses() -> [LocalAddress] {
        var out: [LocalAddress] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let p = cursor {
            let ifa = p.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: ifa.ifa_name)
                if !name.hasPrefix("lo") {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let result = getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                                             nil, 0, NI_NUMERICHOST)
                    if result == 0 {
                        out.append(LocalAddress(name: name, ip: String(cString: host)))
                    }
                }
            }
            cursor = ifa.ifa_next
        }
        return out
    }
}

struct IPAddressTile: View {
    let ctx: TileContext
    @ObservedObject private var model = IPModel.shared

    var body: some View {
        let last = model.primary.split(separator: ".").last.map(String.init) ?? model.primary
        SimpleTile(ctx: ctx, value: ctx.size == .small ? ".\(last)" : model.primary,
                   label: ctx.size == .small ? "local IP" : "Local IP",
                   detail: model.publicIP.isEmpty ? "Open for the public IP" : "Public \(model.publicIP)")
    }
}

struct IPAddressDetail: View {
    @ObservedObject private var model = IPModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .ipAddress) {
                Button {
                    model.refreshLocal()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh")
            }
            if model.local.isEmpty {
                Text("No network connection.").foregroundStyle(.secondary)
            }
            ForEach(model.local) { address in
                CopyRow(label: "Local · \(address.name)", value: address.ip)
            }
            if model.publicIP.isEmpty {
                Button(model.loading ? "Looking up…" : "Show Public IP") { model.fetchPublic() }
                    .disabled(model.loading)
                Text("Asks api.ipify.org once. Nothing is sent until you click.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                CopyRow(label: "Public", value: model.publicIP)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .onAppear { model.refreshLocal() }
    }
}

// MARK: - Running apps

@MainActor
final class RunningAppsModel: ObservableObject {
    static let shared = RunningAppsModel()

    @Published private(set) var apps: [NSRunningApplication] = []

    private init() {
        reload()
        let center = NSWorkspace.shared.notificationCenter
        let names = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification]
        for name in names {
            _ = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { RunningAppsModel.shared.reload() }
            }
        }
    }

    func reload() {
        apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }
}

struct RunningAppsTile: View {
    let ctx: TileContext
    @ObservedObject private var model = RunningAppsModel.shared

    var body: some View {
        switch ctx.size {
        case .small:
            CountGlyph(count: "\(model.apps.count)", label: "apps", ctx: ctx)
        default:
            HStack(spacing: ctx.pad * 0.6) {
                ForEach(Array(model.apps.prefix(ctx.size == .wide ? 6 : 3)), id: \.processIdentifier) { app in
                    Button {
                        _ = app.activate(options: [.activateAllWindows])
                    } label: {
                        Image(nsImage: app.icon ?? NSImage())
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                    }
                    .buttonStyle(TilePressStyle())
                    .help(app.localizedName ?? "App")
                }
                Spacer(minLength: 0)
                Text("\(model.apps.count)").font(ctx.number(0.2)).foregroundStyle(ctx.ink.secondary)
            }
        }
    }
}

struct RunningAppsDetail: View {
    @ObservedObject private var model = RunningAppsModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .runningApps)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.apps, id: \.processIdentifier) { app in
                        HStack(spacing: 8) {
                            Image(nsImage: app.icon ?? NSImage())
                                .resizable()
                                .frame(width: 22, height: 22)
                            Text(app.localizedName ?? "App").font(.system(size: 13)).lineLimit(1)
                            if app.isHidden {
                                Text("hidden").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Quit") {
                                _ = app.terminate()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                                    RunningAppsModel.shared.reload()
                                }
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            _ = app.activate(options: [.activateAllWindows])
                        }
                    }
                }
            }
            Text("Click an app to switch to it.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .onAppear { model.reload() }
    }
}

// MARK: - Keep awake

struct KeepAwakeTile: View {
    let ctx: TileContext
    @ObservedObject private var toggles = TogglesService.shared

    var body: some View {
        let on = toggles.isOn(.keepAwake)
        switch ctx.size {
        case .small:
            IconToggleButton(symbol: "cup.and.saucer.fill", icon: .keepAwake, isOn: on, tint: ctx.accent,
                             diameter: ctx.inner * 0.82, help: on ? "Let the display sleep" : "Keep the display awake") {
                toggles.setAwake(!on)
            }
            .tileFill()
        default:
            HStack(spacing: ctx.pad) {
                IconToggleButton(symbol: "cup.and.saucer.fill", icon: .keepAwake, isOn: on, tint: ctx.accent,
                                 diameter: ctx.inner * 0.72, help: on ? "Let the display sleep" : "Keep the display awake") {
                    toggles.setAwake(!on)
                }
                StatBlock(label: "Keep Awake", value: on ? "On" : "Off", ctx: ctx, tint: on ? ctx.accent : nil)
                Spacer(minLength: 0)
            }
        }
    }
}

struct KeepAwakeDetail: View {
    @ObservedObject private var toggles = TogglesService.shared

    var body: some View {
        let on = toggles.isOn(.keepAwake)
        VStack(spacing: 14) {
            WidgetHeader(kind: .keepAwake)
            HarborIcon(kind: .keepAwake, side: 52)
                .foregroundStyle(on ? Color.accentColor : Color.secondary)
            Toggle("Keep the display awake", isOn: Binding(get: { toggles.isOn(.keepAwake) }, set: { toggles.setAwake($0) }))
                .toggleStyle(.switch)
            Text("Stops the display and the Mac from idle sleeping while LagoonDock is running.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}
