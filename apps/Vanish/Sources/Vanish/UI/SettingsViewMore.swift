import SwiftUI
import UniformTypeIdentifiers

// MARK: - Open animations (Effects page)

struct OpenEffectsSection: View {
    @ObservedObject var store: SettingsStore
    let actions: AppActions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("When a window opens").font(.headline)
                Spacer()
                Toggle("Open effects", isOn: $store.settings.openEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            Text("Off by default. Vanish never hides or moves the new window: once its first picture is ready it briefly draws the effect on top, so the window can show for a split second before the effect starts.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 220), spacing: 12)], spacing: 12) {
                ForEach(OpenEffect.allCases) { effect in
                    OpenEffectTile(effect: effect,
                                   selected: store.settings.openEffect == effect,
                                   enabled: store.settings.openEnabled,
                                   select: {
                                       store.settings.openEffect = effect
                                       store.settings.openEnabled = true
                                   },
                                   preview: { actions.previewOpen(effect) })
                }
            }
        }
    }
}

struct OpenEffectTile: View {
    let effect: OpenEffect
    let selected: Bool
    let enabled: Bool
    let select: () -> Void
    let preview: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                SymbolBadge(symbol: effect.symbol,
                            colors: [Color(red: 0.2, green: 0.65, blue: 0.55), Color(red: 0.45, green: 0.9, blue: 0.75)],
                            size: 38)
                Spacer()
                Button(action: preview) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(hovering ? 0.14 : 0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Preview \(effect.title)")
            }
            HStack(spacing: 4) {
                Text(effect.title).font(.system(size: 13, weight: .semibold))
                if selected && enabled {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                }
            }
            Text(effect.blurb)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .glassCard(cornerRadius: 12)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected && enabled ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .opacity(enabled ? 1 : 0.75)
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
    }
}

// MARK: - Per-app effects

struct PerAppEffectsPage: View {
    @ObservedObject var store: SettingsStore
    let actions: AppActions

    private var runningApps: [NSRunningApplication] {
        let own = Bundle.main.bundleIdentifier
        let taken = Set(store.settings.appOverrides.map { $0.bundleID })
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != own
                && !taken.contains($0.bundleIdentifier ?? "")
        }
        return apps.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Per-App Effects",
                       subtitle: "Give an app its own effects, e.g. Safari always burns. “Default” uses the effect from the Effects page. Turning a trigger off on the Effects page turns it off everywhere.")

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("App").frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(Trigger.allCases) { trigger in
                        Label(trigger.title, systemImage: trigger.symbol)
                            .frame(width: 150, alignment: .leading)
                    }
                    Color.clear.frame(width: 24)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                Divider()

                if store.settings.appOverrides.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("No per-app effects yet").font(.headline)
                        Text("Add an app below, then pick its effects.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    ForEach(store.settings.appOverrides) { entry in
                        OverrideRow(store: store, bundleID: entry.bundleID, actions: actions)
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
                    Spacer()
                }
                .padding(10)
            }
            .glassCard()
        }
    }

    private func add(_ bundleID: String?) {
        guard let id = bundleID, !store.settings.appOverrides.contains(where: { $0.bundleID == id }) else { return }
        store.settings.appOverrides.append(AppEffectOverride(bundleID: id))
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        if panel.runModal() == .OK {
            for url in panel.urls {
                add(Bundle(url: url)?.bundleIdentifier)
            }
        }
    }
}

struct OverrideRow: View {
    @ObservedObject var store: SettingsStore
    let bundleID: String
    let actions: AppActions

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleID
        return HStack(spacing: 10) {
            HStack(spacing: 8) {
                if let url = url {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "app.dashed").frame(width: 24, height: 24)
                }
                Text(name.replacingOccurrences(of: ".app", with: ""))
                    .lineLimit(1)
                    .help(bundleID)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Trigger.allCases) { trigger in
                Picker("", selection: binding(for: trigger)) {
                    Text("Default (\(store.settings.choice(for: trigger).title))").tag("")
                    Divider()
                    ForEach(EffectChoice.allCases) { choice in
                        Text(choice.title).tag(choice.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }
            Button {
                store.settings.appOverrides.removeAll { $0.bundleID == bundleID }
            } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove \(name)")
            .frame(width: 24)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// "" = Default, otherwise an EffectChoice raw value.
    private func binding(for trigger: Trigger) -> Binding<String> {
        Binding<String>(
            get: {
                store.settings.appOverrides.first(where: { $0.bundleID == bundleID })?
                    .choice(for: trigger)?.rawValue ?? ""
            },
            set: { raw in
                guard let index = store.settings.appOverrides.firstIndex(where: { $0.bundleID == bundleID }) else { return }
                let choice = raw.isEmpty ? nil : EffectChoice(rawValue: raw)
                store.settings.appOverrides[index].setChoice(choice, for: trigger)
                if let kind = choice?.kind {
                    actions.preview(kind)
                }
            }
        )
    }
}

// MARK: - Precise ⌘W capture (General page)

struct PreciseCaptureSection: View {
    @ObservedObject var store: SettingsStore

    var body: some View {
        Section("Precise ⌘W snapshots (experimental)") {
            Toggle("Hold ⌘W briefly so the effect shows the window’s very latest contents",
                   isOn: $store.settings.preciseCloseCapture)
            Text("When on, Vanish holds each ⌘W key press for at most 80 ms while it takes a fresh picture, then passes it on. A watchdog lets the key through if the picture is late, and the feature switches itself off until the next launch if macOS reports a timeout or pictures are late three times in a row. The risk: while a press is held, a bug in Vanish could delay ⌘W and the keys typed right after it by a fraction of a second. Excluded apps are never held.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if store.settings.preciseCloseCapture, let reason = AppController.shared.preciseCaptureDisabledReason {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Switched off for now: \(reason)")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Turn Back On") { AppController.shared.resetPreciseCapture() }
                        .controlSize(.small)
                }
            }
        }
    }
}
