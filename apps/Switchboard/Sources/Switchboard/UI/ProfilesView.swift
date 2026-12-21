import AppKit
import SwiftUI

/// Profiles: named sets of menu bar items, each with an optional hotkey and apps that switch to it.
struct ProfilesView: View {
    @ObservedObject var store: ConfigStore

    var body: some View {
        Form {
            Section {
                Picker("Active profile", selection: Binding<UUID?>(
                    get: { store.config.activeProfileID },
                    set: { ProfileManager.shared.activate($0) }
                )) {
                    Text("All Items").tag(UUID?.none)
                    ForEach(store.config.profiles) { p in
                        Text(p.name).tag(UUID?.some(p.id))
                    }
                }
                Toggle("Switch automatically when an app comes to the front", isOn: Binding(
                    get: { store.config.settings.autoSwitchProfiles },
                    set: { v in
                        store.config.settings.autoSwitchProfiles = v
                        DispatchQueue.main.async { ProfileManager.shared.recheckFrontmost() }
                    }
                ))
                HelpText("A profile shows only its menu bar items (and only their shortcuts are active). With automatic switching on, a profile listed for the frontmost app takes over; other apps go back to the active profile above. Switch from the Switchboard menu or a profile's shortcut.")
            } header: {
                Text("Profiles")
            }

            ForEach(store.config.profiles) { p in
                Section {
                    ProfileEditor(store: store, profileID: p.id)
                } header: {
                    HStack {
                        Image(systemName: p.symbol)
                        Text(p.name)
                        if ProfileManager.shared.effectiveProfileID(store.config) == p.id {
                            Text("ACTIVE").font(.caption2.weight(.bold)).foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }

            Section {
                HStack {
                    Button {
                        addProfile()
                    } label: {
                        Label("New Profile", systemImage: "plus")
                    }
                    Spacer()
                }
                if store.config.profiles.isEmpty {
                    HelpText("Example: a “Work” profile with Slack, Linear and your dev menus, and a “Design” profile with Figma links, switched automatically when Figma is frontmost.")
                }
            }
        }
        .formStyle(.grouped)
    }

    func addProfile() {
        let visible = store.config.bars.filter { $0.isVisible }.map { $0.id }
        let n = store.config.profiles.count + 1
        let p = Profile(name: n == 1 ? "Work" : "Profile \(n)", barIDs: visible)
        store.config.profiles.append(p)
    }
}

struct ProfileEditor: View {
    @ObservedObject var store: ConfigStore
    let profileID: UUID

    var profile: Binding<Profile> {
        Binding<Profile>(
            get: { store.config.profiles.first(where: { $0.id == profileID }) ?? Profile(name: "Missing") },
            set: { v in
                if let i = store.config.profiles.firstIndex(where: { $0.id == profileID }) { store.config.profiles[i] = v }
            }
        )
    }

    var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    var body: some View {
        TextField("Name", text: profile.name)
        LabeledContent("Icon") { SymbolPickerButton(symbol: profile.symbol, allowNone: false) }
        LabeledContent("Switch shortcut") { ShortcutField(combo: profile.hotkey) }

        VStack(alignment: .leading, spacing: 4) {
            Text("Menu bar items in this profile").font(.caption).foregroundStyle(.secondary)
            ForEach(store.config.bars) { bar in
                Toggle(isOn: Binding(
                    get: { profile.wrappedValue.barIDs.contains(bar.id) },
                    set: { on in
                        var ids = profile.wrappedValue.barIDs
                        if on { if !ids.contains(bar.id) { ids.append(bar.id) } } else { ids.removeAll { $0 == bar.id } }
                        profile.wrappedValue.barIDs = ids
                    }
                )) {
                    HStack(spacing: 6) {
                        BarIconView(bar: bar, size: 13).frame(width: 16)
                        Text(bar.name)
                        if !bar.isVisible { Text("(hidden everywhere)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }

        VStack(alignment: .leading, spacing: 4) {
            Text("Switch to this profile automatically when these apps are frontmost").font(.caption).foregroundStyle(.secondary)
            ForEach(profile.wrappedValue.autoBundleIDs, id: \.self) { bid in
                HStack {
                    Text(Self.appName(for: bid))
                    Text(bid).font(.caption).foregroundStyle(.tertiary)
                    Spacer()
                    Button {
                        profile.wrappedValue.autoBundleIDs.removeAll { $0 == bid }
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                }
            }
            Menu {
                Button("Choose from Applications…") {
                    if let p = Panels.chooseApp(), let bid = AppInfo.bundleID(forPath: p) { addApp(bid) }
                }
                Divider()
                ForEach(runningApps, id: \.processIdentifier) { app in
                    Button(app.localizedName ?? "App") { addApp(app.bundleIdentifier ?? "") }
                }
            } label: {
                Label("Add App", systemImage: "plus")
            }
            .fixedSize()
            if !store.config.settings.autoSwitchProfiles && !profile.wrappedValue.autoBundleIDs.isEmpty {
                HelpText("Turn on automatic switching above for this to take effect.")
            }
        }

        HStack {
            Button("Make Active") { ProfileManager.shared.activate(profileID) }
            Spacer()
            Button("Delete Profile", role: .destructive) {
                store.config.profiles.removeAll { $0.id == profileID }
                if store.config.activeProfileID == profileID { store.config.activeProfileID = nil }
            }
        }
    }

    func addApp(_ bid: String) {
        guard !bid.isEmpty else { return }
        // An app belongs to one profile at a time.
        for i in store.config.profiles.indices where store.config.profiles[i].id != profileID {
            store.config.profiles[i].autoBundleIDs.removeAll { $0 == bid }
        }
        if !profile.wrappedValue.autoBundleIDs.contains(bid) { profile.wrappedValue.autoBundleIDs.append(bid) }
    }

    static func appName(for bid: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            return AppInfo.displayName(forPath: url.path)
        }
        return bid
    }
}
