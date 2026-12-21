import SwiftUI
import UniformTypeIdentifiers

enum SettingsSection: String, CaseIterable, Identifiable, Hashable {
    case effects
    case perApp
    case general
    case apps
    case sound
    case permissions
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .effects: return "Effects"
        case .perApp: return "Per-App Effects"
        case .general: return "General"
        case .apps: return "Excluded Apps"
        case .sound: return "Sound"
        case .permissions: return "Permissions"
        case .about: return "About"
        }
    }

    var symbol: String {
        switch self {
        case .effects: return "sparkles"
        case .perApp: return "square.stack.3d.up"
        case .general: return "gearshape"
        case .apps: return "app.badge.checkmark"
        case .sound: return "speaker.wave.2"
        case .permissions: return "lock.shield"
        case .about: return "info.circle"
        }
    }
}

struct SettingsRootView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var permissions: PermissionsModel
    let actions: AppActions
    @State private var section: SettingsSection? = .effects

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                ForEach(SettingsSection.allCases) { item in
                    HStack {
                        Label(item.title, systemImage: item.symbol)
                        Spacer()
                        if item == .permissions && !permissions.allGranted {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        }
                    }
                    .tag(item)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 200, max: 240)
        } detail: {
            ScrollView {
                detail
                    .padding(28)
                    .frame(maxWidth: 760, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 760, minHeight: 520)
    }

    @ViewBuilder
    private var detail: some View {
        switch section ?? .effects {
        case .effects: EffectsPage(store: store, actions: actions)
        case .perApp: PerAppEffectsPage(store: store, actions: actions)
        case .general: GeneralPage(store: store)
        case .apps: ExcludedAppsPage(store: store)
        case .sound: SoundPage(store: store, actions: actions)
        case .permissions: PermissionsPage(permissions: permissions, actions: actions)
        case .about: AboutPage()
        }
    }
}

// MARK: - Effects

struct EffectsPage: View {
    @ObservedObject var store: SettingsStore
    let actions: AppActions
    @State private var editing: Trigger = .close

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Effects", subtitle: "Choose how windows leave the screen. Click a trigger, then pick an effect.")

            HStack(spacing: 12) {
                ForEach(Trigger.allCases) { trigger in
                    TriggerCard(trigger: trigger,
                                store: store,
                                selected: editing == trigger,
                                select: { editing = trigger })
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Effect for “\(editing.title)”")
                        .font(.headline)
                    Spacer()
                    Text("Tip: ▶ previews on a sample window")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 220), spacing: 12)], spacing: 12) {
                    ForEach(EffectChoice.allCases) { choice in
                        EffectTile(choice: choice,
                                   selected: store.settings.choice(for: editing) == choice,
                                   inRandomPool: choice.kind.map { store.settings.randomPool.contains($0) } ?? true,
                                   select: {
                                       store.settings.setChoice(choice, for: editing)
                                       store.settings.setEnabled(true, for: editing)
                                   },
                                   preview: {
                                       actions.preview(choice.resolve(pool: store.settings.randomPool))
                                   },
                                   toggleRandom: {
                                       guard let kind = choice.kind else { return }
                                       var pool = store.settings.randomPool
                                       if let index = pool.firstIndex(of: kind) {
                                           if pool.count > 1 { pool.remove(at: index) }
                                       } else {
                                           pool.append(kind)
                                       }
                                       store.settings.randomPool = pool
                                   })
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Timing").font(.headline)
                HStack(spacing: 14) {
                    Image(systemName: "hare").foregroundStyle(.secondary)
                    Slider(value: $store.settings.duration, in: 0.4...2.0, step: 0.05)
                    Image(systemName: "tortoise").foregroundStyle(.secondary)
                    Text(String(format: "%.2f s", store.settings.duration))
                        .monospacedDigit()
                        .frame(width: 56, alignment: .trailing)
                }
                .padding(14)
                .glassCard()
                Text("Some effects (Burn, Smoke) leave particles that linger slightly longer than this.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            OpenEffectsSection(store: store, actions: actions)
        }
    }
}

struct TriggerCard: View {
    let trigger: Trigger
    @ObservedObject var store: SettingsStore
    let selected: Bool
    let select: () -> Void

    var body: some View {
        let enabled = Binding<Bool>(
            get: { store.settings.isEnabled(trigger) },
            set: { store.settings.setEnabled($0, for: trigger) }
        )
        let choice = store.settings.choice(for: trigger)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: trigger.symbol)
                    .font(.title2)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                Spacer()
                Toggle("", isOn: enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            Text(trigger.title).font(.headline)
            HStack(spacing: 6) {
                Image(systemName: choice.symbol)
                Text(enabled.wrappedValue ? choice.title : "Off")
            }
            .font(.subheadline)
            .foregroundStyle(enabled.wrappedValue ? .primary : .secondary)
            Text(trigger.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .glassCard()
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
    }
}

struct EffectTile: View {
    let choice: EffectChoice
    let selected: Bool
    let inRandomPool: Bool
    let select: () -> Void
    let preview: () -> Void
    let toggleRandom: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                SymbolBadge(symbol: choice.symbol, colors: EffectPalette.colors(choice.kind), size: 38)
                Spacer()
                Button(action: preview) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(hovering ? 0.14 : 0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Preview \(choice.title)")
            }
            HStack(spacing: 4) {
                Text(choice.title).font(.system(size: 13, weight: .semibold))
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                }
            }
            Text(choice.kind?.blurb ?? "A different effect every time, from the ones you tick.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            if choice.kind != nil {
                Button(action: toggleRandom) {
                    Label(inRandomPool ? "In Random mix" : "Not in Random",
                          systemImage: inRandomPool ? "shuffle.circle.fill" : "shuffle.circle")
                        .font(.caption2)
                        .foregroundStyle(inRandomPool ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .glassCard(cornerRadius: 12)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .scaleEffect(hovering ? 1.015 : 1)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
    }
}

// MARK: - General

struct GeneralPage: View {
    @ObservedObject var store: SettingsStore
    @State private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "General", subtitle: "Startup, menu bar and motion preferences.")
            Form {
                Section {
                    Toggle("Enable Vanish", isOn: $store.settings.enabled)
                    Toggle("Launch at login", isOn: Binding(
                        get: { launchAtLogin },
                        set: { value in
                            LoginItem.set(value)
                            launchAtLogin = LoginItem.isEnabled
                        }
                    ))
                    Toggle("Show icon in menu bar", isOn: $store.settings.showMenuBarIcon)
                    if !store.settings.showMenuBarIcon {
                        Text("Open Vanish again from Finder or Spotlight to get back to Settings.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Accessibility") {
                    Picker("When Reduce Motion is on", selection: $store.settings.reduceMotion) {
                        ForEach(ReduceMotionBehavior.allCases) { behavior in
                            Text(behavior.title).tag(behavior)
                        }
                    }
                    Text(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                         ? "Reduce Motion is currently ON in System Settings."
                         : "Reduce Motion is currently off in System Settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Snapshots") {
                    Picker("Refresh the focused window’s snapshot", selection: $store.settings.snapshotRefresh) {
                        ForEach(SnapshotRefresh.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    Text("Vanish keeps an in-memory picture of the window you are using so it can animate it after it closes. Less frequent refreshes save a little energy; the effect may then show slightly older contents.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Rendering") {
                    Toggle("Use the GPU (Metal) for per-pixel effects", isOn: $store.settings.useMetal)
                    Text("Disintegrate and Melt break the window into up to 100,000 pixel particles on the GPU. Turn this off to use the lighter Core Animation versions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    LabeledContent("Metal renderer") {
                        Text(MetalRenderer.shared.statusText)
                            .font(.caption)
                            .foregroundStyle(MetalRenderer.shared.isReady ? Color.secondary : Color.orange)
                            .textSelection(.enabled)
                    }
                }
                Section("Windows") {
                    Toggle("Also animate dialogs, sheets and floating panels", isOn: $store.settings.animateDialogs)
                    Text("Off by default: only standard document windows vanish with style.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                PreciseCaptureSection(store: store)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(minHeight: 1020)
        }
        .onAppear { launchAtLogin = LoginItem.isEnabled }
    }
}

// MARK: - Excluded apps

struct ExcludedAppsPage: View {
    @ObservedObject var store: SettingsStore
    @State private var selection: String?

    private var runningApps: [NSRunningApplication] {
        let own = Bundle.main.bundleIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != own
                && !store.settings.excludedBundleIDs.contains($0.bundleIdentifier ?? "")
        }
        return apps.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Excluded Apps", subtitle: "Windows from these apps close normally, without effects. Vanish also stops snapshotting them.")

            VStack(spacing: 0) {
                if store.settings.excludedBundleIDs.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.seal")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("No excluded apps").font(.headline)
                        Text("Every app gets effects. Add apps such as games, video calls or password managers here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .padding()
                } else {
                    ForEach(store.settings.excludedBundleIDs, id: \.self) { id in
                        AppRow(bundleID: id, selected: selection == id)
                            .contentShape(Rectangle())
                            .onTapGesture { selection = id }
                        Divider()
                    }
                }
                HStack(spacing: 8) {
                    Menu {
                        ForEach(runningApps, id: \.processIdentifier) { app in
                            Button(app.localizedName ?? (app.bundleIdentifier ?? "App")) {
                                add(app.bundleIdentifier)
                            }
                        }
                        Divider()
                        Button("Choose from Applications…") { choose() }
                    } label: {
                        Label("Add App", systemImage: "plus")
                    }
                    .fixedSize()
                    Button {
                        if let id = selection {
                            store.settings.excludedBundleIDs.removeAll { $0 == id }
                            selection = nil
                        }
                    } label: {
                        Label("Remove", systemImage: "minus")
                    }
                    .disabled(selection == nil)
                    Spacer()
                }
                .padding(10)
            }
            .glassCard()
        }
    }

    private func add(_ bundleID: String?) {
        guard let id = bundleID, !store.settings.excludedBundleIDs.contains(id) else { return }
        store.settings.excludedBundleIDs.append(id)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Exclude"
        if panel.runModal() == .OK {
            for url in panel.urls {
                add(Bundle(url: url)?.bundleIdentifier)
            }
        }
    }
}

struct AppRow: View {
    let bundleID: String
    let selected: Bool

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleID
        return HStack(spacing: 10) {
            if let url = url {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 28, height: 28)
            } else {
                Image(systemName: "app.dashed").font(.title2).frame(width: 28, height: 28)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(name.replacingOccurrences(of: ".app", with: ""))
                Text(bundleID).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(selected ? Color.accentColor.opacity(0.18) : Color.clear)
    }
}

// MARK: - Sound

struct SoundPage: View {
    @ObservedObject var store: SettingsStore
    let actions: AppActions

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Sound", subtitle: "Every sound is synthesised on your Mac when it plays: no recordings, no downloads.")
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Play sound effects", isOn: $store.settings.soundEnabled)
                    .toggleStyle(.switch)
                HStack {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                    Slider(value: $store.settings.volume, in: 0...1)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                }
                .disabled(!store.settings.soundEnabled)
            }
            .padding(16)
            .glassCard()

            Text("Try them").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(EffectKind.allCases) { kind in
                    Button {
                        SoundEngine.shared.play(kind, duration: store.settings.duration, volume: max(store.settings.volume, 0.3))
                    } label: {
                        Label(kind.title, systemImage: "speaker.wave.2")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .controlSize(.large)
                }
            }
        }
    }
}

// MARK: - Permissions

struct PermissionsPage: View {
    @ObservedObject var permissions: PermissionsModel
    let actions: AppActions

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Permissions", subtitle: "Vanish needs two macOS permissions to animate other apps’ windows.")
            PermissionRow(symbol: "accessibility",
                          title: "Accessibility",
                          detail: "Lets Vanish notice when a window closes, minimises or its app quits, and where it was.",
                          granted: permissions.accessibility,
                          request: {
                              permissions.requestAccessibility()
                              PermissionsModel.openAccessibilityPane()
                          })
            PermissionRow(symbol: "rectangle.dashed.badge.record",
                          title: "Screen Recording",
                          detail: "Lets Vanish take an in-memory picture of the focused window so the effect shows its real contents. Without it you get a generic window silhouette. Nothing is saved or sent anywhere.",
                          granted: permissions.screenRecording,
                          request: { permissions.requestScreenRecording() })
            HStack {
                Button("Relaunch Vanish") { PermissionsModel.relaunch() }
                Text("macOS sometimes applies Screen Recording only after a relaunch.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Updating Vanish to a new test build can reset these grants (each build has a new signature). If effects stop, remove Vanish from both lists in System Settings and grant again.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Show Welcome Guide Again") { actions.showOnboarding() }
        }
    }
}

struct PermissionRow: View {
    let symbol: String
    let title: String
    let detail: String
    let granted: Bool
    let request: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SymbolBadge(symbol: symbol,
                        colors: granted ? [Color.green, Color(red: 0.3, green: 0.8, blue: 0.6)]
                                        : [Color.orange, Color(red: 1, green: 0.75, blue: 0.3)],
                        size: 40)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title).font(.headline)
                    StatusPill(ok: granted, okText: "Granted", badText: "Needed")
                }
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !granted {
                Button("Grant…", action: request)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .glassCard()
    }
}

// MARK: - About

struct AboutPage: View {
    var body: some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                SymbolBadge(symbol: "sparkles", size: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Vanish").font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("Version \(version) · by Inertia Projects").foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Label("Snapshots stay in memory only and are dropped as soon as they are not needed.", systemImage: "lock")
                Label("No network access, no analytics, no accounts.", systemImage: "wifi.slash")
                Label("Works on macOS 14 Sonoma and later, with Liquid Glass on macOS 26.", systemImage: "macwindow")
            }
            .font(.callout)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
        }
    }
}
