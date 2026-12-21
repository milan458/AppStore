import AppKit
import SwiftUI

struct GeneralSettingsView: View {
    @ObservedObject private var store = HarborStore.shared
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Open Harbor at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, value in
                        loginError = LoginItem.set(value)
                        launchAtLogin = LoginItem.isEnabled || (value && LoginItem.needsApproval)
                    }
                if LoginItem.needsApproval {
                    Text("Approve Harbor in System Settings › General › Login Items.")
                        .font(.caption).foregroundStyle(.orange)
                }
                if let error = loginError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }

            Section("Docks") {
                Toggle("Hide all Harbor docks", isOn: $store.state.settings.docksHidden)
                Toggle("Clicking the frontmost app's icon hides it", isOn: $store.state.settings.clickFrontmostAppHides)
                Toggle("Auto-hide the macOS Dock", isOn: Binding(
                    get: { SystemDock.autohide },
                    set: { SystemDock.setAutohide($0) }
                ))
                Text("Hiding the macOS Dock gives Harbor's docks the whole bottom edge, the way a dock replacement works.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Window previews") {
                LabeledSlider(title: "Hover delay", value: $store.state.settings.previewHoverDelay, range: 0.1...1.5, unit: "s")
                LabeledSlider(title: "Thumbnail width", value: $store.state.settings.previewSize, range: 120...360, unit: "pt", step: 10)
                Toggle("Only windows on the current Space", isOn: $store.state.settings.previewCurrentSpaceOnly)
            }

            Section("Harbor profiles") {
                Text("A profile remembers which Harbor docks are switched on, so you can flip between setups such as Work and Focus.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(store.state.profiles) { profile in
                    HStack {
                        Image(systemName: profile.symbol).frame(width: 20)
                        TextField("Name", text: profileName(profile.id)).textFieldStyle(.plain)
                        Text("\(profile.enabledDockIDs.count) docks").foregroundStyle(.secondary).font(.caption)
                        if store.state.activeProfileID == profile.id {
                            Text("Active").font(.caption).foregroundStyle(.green)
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
                    if let name = Prompt.text(title: "New Harbor Profile", message: "Remembers which docks are on.", placeholder: "Profile name") {
                        store.saveCurrentAsProfile(named: name)
                    }
                }
            }

            Section("Keyboard shortcuts") {
                Toggle("Enable global shortcuts", isOn: $store.state.settings.hotkeysEnabled)
                ForEach(0..<HotkeyCenter.descriptions.count, id: \.self) { i in
                    LabeledContent(HotkeyCenter.descriptions[i].1) {
                        Text(HotkeyCenter.descriptions[i].0).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Shortcuts app & Focus") {
                Text("Use an “Open URL” action in the Shortcuts app (for example in a Focus automation) to drive Harbor:")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(["harbor://preset?name=Coding", "harbor://profile?name=Work", "harbor://toggle-docks", "harbor://show-docks", "harbor://hide-docks"], id: \.self) { url in
                    HStack {
                        Text(url).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        Spacer()
                        Button("Copy") { Clipboard.copy(url) }.controlSize(.small)
                    }
                }
            }

            Section("Data") {
                HStack {
                    Button("Reveal Data Folder") { NSWorkspace.shared.open(Persistence.directory) }
                    Button("Show Welcome & Permissions") { AppDelegate.shared?.showOnboarding() }
                    Spacer()
                    Button("Reset Harbor Docks…", role: .destructive) {
                        if Prompt.confirm(title: "Reset Harbor docks and settings?",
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
