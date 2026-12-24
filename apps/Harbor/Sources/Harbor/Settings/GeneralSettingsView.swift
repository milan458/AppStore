import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct GeneralSettingsView: View {
    @ObservedObject private var store = HarborStore.shared
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Open LagoonDock at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, value in
                        loginError = LoginItem.set(value)
                        launchAtLogin = LoginItem.isEnabled || (value && LoginItem.needsApproval)
                    }
                if LoginItem.needsApproval {
                    Text("Approve LagoonDock in System Settings › General › Login Items.")
                        .font(.caption).foregroundStyle(HarborTheme.accentWarn)
                }
                if let error = loginError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }

            if Updates.isAvailable {
                Section("Updates") {
                    Toggle("Check for updates automatically", isOn: Binding(get: { Updates.shared.automatic }, set: { Updates.shared.automatic = $0 }))
                    Button("Check for Updates…") { Updates.shared.check() }
                }
            }
            Section("Menu bar") {
                Picker("Icon", selection: $store.state.settings.menuBarIcon) {
                    ForEach(MenuBarIcon.allCases) { Text($0.title).tag($0) }
                }
                Text(store.state.settings.menuBarIcon.blurb).font(.caption).foregroundStyle(.secondary)
                if store.state.settings.menuBarIcon != .dock {
                    LabeledContent("Colour") { SpiderColors(ink: $store.state.settings.menuBarInk, hex: $store.state.settings.menuBarHex) }
                    SpiderPreview(look: SpiderLook(store.state.settings))
                }
            }
            Section("Docks") {
                Toggle("Hide all docks", isOn: $store.state.settings.docksHidden)
                Toggle("Keep docks out of screenshots and screen sharing", isOn: $store.state.settings.hiddenFromCapture)
                Toggle("Clicking the frontmost app's icon hides it", isOn: $store.state.settings.clickFrontmostAppHides)
                Toggle("Auto-hide the macOS Dock", isOn: Binding(
                    get: { SystemDock.autohide },
                    set: { SystemDock.setAutohide($0) }
                ))
                Text("Hiding the macOS Dock gives LagoonDock's docks the whole bottom edge, the way a dock replacement works.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Keyboard shortcuts") {
                Toggle("Enable global shortcuts", isOn: $store.state.settings.hotkeysEnabled)
                ForEach(0..<HotkeyCenter.descriptions.count, id: \.self) { i in
                    LabeledContent(HotkeyCenter.descriptions[i].1) {
                        Text(HotkeyCenter.descriptions[i].0).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Data") {
                HStack {
                    Button("Reveal Data Folder") { NSWorkspace.shared.open(Persistence.directory) }
                    Button("Show Welcome & Permissions") { AppDelegate.shared?.showOnboarding() }
                    Button("Export…") { exportConfig() }
                    Button("Import…") { importConfig() }
                    Spacer()
                    Button("Reset Docks…", role: .destructive) {
                        if Prompt.confirm(title: "Reset docks and settings?",
                                          message: "Docks, profiles and widget settings go back to defaults. Your macOS Dock presets, notes, clipboard and shelf are kept.",
                                          confirm: "Reset") {
                            let presets = store.state.presets
                            let rules = store.state.rules
                            var fresh = HarborStore.makeDefaultState()
                            fresh.presets = presets
                            fresh.rules = rules
                            fresh.settings.onboardingDone = true
                            store.state = fresh
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func exportConfig() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "LagoonDock Setup.json"
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(store.state) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func importConfig() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let imported = try? decoder.decode(HarborState.self, from: data) else {
            _ = Prompt.confirm(title: "Couldn't read that file", message: "It doesn't look like a LagoonDock export.", confirm: "OK")
            return
        }
        guard Prompt.confirm(title: "Import this LagoonDock setup?",
                             message: "Your docks and profiles are replaced. Presets and rules from the file are added to yours.",
                             confirm: "Import") else { return }
        var next = store.state
        next.docks = imported.docks
        next.profiles = imported.profiles
        next.activeProfileID = imported.activeProfileID
        for preset in imported.presets where !next.presets.contains(where: { $0.id == preset.id }) {
            next.presets.append(preset)
        }
        for rule in imported.rules where !next.rules.contains(where: { $0.id == rule.id }) {
            next.rules.append(rule)
        }
        next.widgets = imported.widgets
        store.state = next
    }
}

/// The spider's colours: black or white, one for each mood, or one you pick.
struct SpiderColors: View {
    @Binding var ink: SpiderInk
    @Binding var hex: String

    var body: some View {
        HStack(spacing: 8) {
            dot("Black or white", on: ink == .automatic, colors: [.black, .white]) { ink = .automatic }
            dot("Changes with its mood", on: ink == .mood, colors: [Color(hex: "#19B8B0"), Color(hex: "#FFA51F"), Color(hex: "#4DBB52")]) { ink = .mood }
            Divider().frame(height: 18)
            ForEach(SpiderLook.colors, id: \.1) { name, value in
                dot(name, on: ink == .picked && hex.caseInsensitiveCompare(value) == .orderedSame, colors: [Color(hex: value)]) {
                    hex = value
                    ink = .picked
                }
            }
            ColorPicker("Your own colour", selection: Binding(get: { Color(hex: hex) }, set: { hex = NSColor($0).hexString; ink = .picked }), supportsOpacity: false)
                .labelsHidden()
                .help("Your own colour")
        }
    }

    /// Several colours share the circle as equal stripes.
    private func dot(_ name: String, on: Bool, colors: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 0) { ForEach(colors.indices, id: \.self) { colors[$0] } }
                .frame(width: 18, height: 18)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 1))
                .padding(3)
                .overlay(Circle().strokeBorder(on ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The four moods in the chosen colour, on a light and a dark menu bar.
struct SpiderPreview: View {
    let look: SpiderLook
    private let moods: [(String, SpiderMood)] = [("Resting", .resting), ("Working", .working), ("Needs you", .asking), ("Done", .done)]

    var body: some View {
        HStack(spacing: 10) {
            strip(dark: false)
            strip(dark: true)
        }
    }

    private func strip(dark: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(moods, id: \.0) { name, mood in
                Image(nsImage: SpiderArt.image(mood, color: look.color(mood), dark: dark))
                    .foregroundStyle(dark ? Color.white : Color.black)
                    .accessibilityLabel(name)
                    .help(name)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(white: dark ? 0.13 : 0.95)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
    }
}

/// What opens when you point at something in a dock, and widgets left on the desktop.
struct PanelsSettingsView: View {
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        Form {
            Section("Widget panels") {
                Toggle("Open widgets when you point at them", isOn: $store.state.settings.widgetHoverPanels)
                if store.state.settings.widgetHoverPanels {
                    LabeledSlider(title: "Hover delay", value: $store.state.settings.widgetHoverDelay, range: 0.1...1.5, unit: "s")
                }
                Text(store.state.settings.widgetHoverPanels
                     ? "The panel flows out of the dock and closes when you move away. Click the widget to keep it open."
                     : "Click a widget to open it.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Widgets on the desktop") {
                Toggle("Water effect when a widget is pulled out", isOn: $store.state.settings.waterEffect)
                Text("Drag a widget away from the dock to keep a copy on the desktop. Drag it back to put it away. "
                     + (store.state.settings.waterEffect ? "It comes out of the dock like out of water." : "It moves without the water."))
                    .font(.caption).foregroundStyle(.secondary)
                if !store.state.floating.isEmpty {
                    Button("Put All Back (\(store.state.floating.count))") { store.state.floating = [] }
                }
            }

            Section("Window previews") {
                LabeledSlider(title: "Hover delay", value: $store.state.settings.previewHoverDelay, range: 0.1...1.5, unit: "s")
                Picker("Layout", selection: $store.state.settings.previewLayout) {
                    ForEach(PreviewLayout.allCases) { Text($0.title).tag($0) }
                }
                if store.state.settings.previewLayout == .auto {
                    Stepper("Use the compact list above \(store.state.settings.previewCompactThreshold) windows",
                            value: $store.state.settings.previewCompactThreshold, in: 1...20)
                }
                if store.state.settings.previewLayout != .list {
                    LabeledSlider(title: "Thumbnail width", value: $store.state.settings.previewSize, range: 120...360, unit: "pt", step: 10)
                }
                Picker("Order", selection: $store.state.settings.previewSort) {
                    ForEach(PreviewSort.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Only windows on the current Space", isOn: $store.state.settings.previewCurrentSpaceOnly)
                Toggle("Include minimized windows", isOn: $store.state.settings.previewShowMinimized)
                Toggle("Show previews for hidden apps", isOn: $store.state.settings.previewShowHiddenApps)
                PreviewExclusionsEditor()
            }
        }
        .formStyle(.grouped)
    }
}

/// Dock profiles, and the links the Shortcuts app can open. Shown under Automation.
struct ProfileSettingsSections: View {
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        Group {
            Section("Dock profiles") {
                Text("A profile remembers which docks are switched on, so you can flip between setups such as Work and Focus.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(store.state.profiles) { profile in
                    HStack {
                        Image(systemName: profile.symbol).frame(width: 20)
                        TextField("Name", text: profileName(profile.id)).textFieldStyle(.plain).labelsHidden()
                        Text(profile.enabledDockIDs.count == 1 ? "1 dock" : "\(profile.enabledDockIDs.count) docks").foregroundStyle(.secondary).font(.caption)
                        if store.state.activeProfileID == profile.id {
                            Text("Active").font(.caption).foregroundStyle(HarborTheme.accentOK)
                        }
                        Button("Apply") { store.applyProfile(profile.id) }.controlSize(.small)
                        Button("Update") { updateProfile(profile.id) }.controlSize(.small)
                            .help("Store the docks that are on right now")
                        Button {
                            store.state.profiles.removeAll { $0.id == profile.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Button("Save Current Docks as New Profile…") {
                    if let name = Prompt.text(title: "New Dock Profile", message: "Remembers which docks are on.", placeholder: "Profile name") {
                        store.saveCurrentAsProfile(named: name)
                    }
                }
            }

            Section("Shortcuts app & Focus") {
                Text("Use an “Open URL” action in the Shortcuts app (for example in a Focus automation) to drive LagoonDock:")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(["lagoondock://preset?name=Coding", "lagoondock://profile?name=Work", "lagoondock://toggle-docks", "lagoondock://show-docks", "lagoondock://hide-docks"], id: \.self) { url in
                    HStack {
                        Text(url).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        Spacer()
                        Button("Copy") { Clipboard.copy(url) }.controlSize(.small)
                    }
                }
            }
        }
    }

    private func profileName(_ id: UUID) -> Binding<String> {
        Binding(
            get: { HarborStore.shared.state.profiles.first { $0.id == id }?.name ?? "" },
            set: { value in
                if let i = HarborStore.shared.state.profiles.firstIndex(where: { $0.id == id }) {
                    HarborStore.shared.state.profiles[i].name = value
                }
            }
        )
    }

    private func updateProfile(_ id: UUID) {
        if let i = store.state.profiles.firstIndex(where: { $0.id == id }) {
            store.state.profiles[i].enabledDockIDs = store.state.docks.filter { $0.enabled }.map { $0.id }
            store.state.activeProfileID = id
        }
    }
}

/// Apps that never show window previews.
struct PreviewExclusionsEditor: View {
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var running = RunningAppsMonitor.shared

    var body: some View {
        LabeledContent("Never preview") {
            Menu("Add App") {
                ForEach(running.apps.filter { app in
                    guard let bid = app.bundleIdentifier else { return false }
                    return !store.state.settings.previewExcludedBundleIDs.contains(bid)
                }, id: \.processIdentifier) { app in
                    Button(app.localizedName ?? "App") {
                        if let bid = app.bundleIdentifier {
                            store.state.settings.previewExcludedBundleIDs.append(bid)
                        }
                    }
                }
                Divider()
                Button("Choose an App…") { chooseApp() }
            }
            .fixedSize()
        }
        ForEach(store.state.settings.previewExcludedBundleIDs, id: \.self) { bid in
            HStack(spacing: 8) {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                    Image(nsImage: IconCache.icon(forPath: url.path)).resizable().frame(width: 18, height: 18)
                    Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
                } else {
                    Image(systemName: "app.dashed").frame(width: 18, height: 18)
                    Text(bid)
                }
                Spacer()
                Button {
                    store.state.settings.previewExcludedBundleIDs.removeAll { $0 == bid }
                } label: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Exclude"
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url, let bid = Bundle(url: url)?.bundleIdentifier,
           !store.state.settings.previewExcludedBundleIDs.contains(bid) {
            store.state.settings.previewExcludedBundleIDs.append(bid)
        }
    }
}
