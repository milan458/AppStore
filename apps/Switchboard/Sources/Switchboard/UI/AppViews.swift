import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers

// MARK: - Import / export

enum ImportExport {
    static func exportBars(_ bars: [BarItem]?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.json]
        if let b = bars, b.count == 1 {
            panel.nameFieldStringValue = "\(b[0].name).switchboard.json"
        } else {
            panel.nameFieldStringValue = "Switchboard Configuration.json"
        }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = ConfigStore.shared.exportData(bars: bars) else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            showError("Couldn't export", error.localizedDescription)
        }
    }

    static func importConfig(mode: ConfigStore.ImportMode) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.json]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if mode == .replace {
            let a = NSAlert()
            a.messageText = "Replace all menu bar items?"
            a.informativeText = "Your current items will be replaced by the ones in “\(url.lastPathComponent)”. Export first if you want a backup."
            a.addButton(withTitle: "Replace")
            a.addButton(withTitle: "Cancel")
            if a.runModal() != .alertFirstButtonReturn { return }
        }
        do {
            let data = try Data(contentsOf: url)
            let n = try ConfigStore.shared.importData(data, mode: mode)
            let a = NSAlert()
            a.messageText = n == 1 ? "Imported 1 menu bar item" : "Imported \(n) menu bar items"
            a.runModal()
        } catch {
            showError("Couldn't import", error.localizedDescription)
        }
    }

    static func showError(_ title: String, _ message: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.alertStyle = .warning
        a.runModal()
    }
}

// MARK: - Templates

struct TemplatesView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var state: EditorState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Packs & Templates").font(.largeTitle.weight(.bold))
                    Text("Start from something ready-made, then make it yours. A pack adds everything for one kind of work; a template adds one menu bar item.")
                        .foregroundStyle(.secondary)
                }
                Text("Packs").font(.title2.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14)], spacing: 14) {
                    ForEach(ActionPacks.all) { p in
                        PackCard(pack: p, installed: p.isInstalled(in: store.config)) {
                            if let first = p.install(into: store).first {
                                state.selection = .bar(first.id)
                                state.tab = .menu
                            }
                        }
                    }
                }
                Text("Templates").font(.title2.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 14)], spacing: 14) {
                    ForEach(Templates.all) { t in
                        TemplateCard(template: t) {
                            let bar = t.make()
                            store.addBar(bar)
                            state.selection = .bar(bar.id)
                            state.tab = bar.live.enabled ? .live : .menu
                        }
                    }
                }
            }
            .padding(24)
        }
    }
}

struct TemplateCard: View {
    let template: Template
    var add: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: template.symbol)
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.12)))
                Spacer()
                Button("Add", action: add)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            Text(template.name).font(.headline)
            Text(template.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(minHeight: 150, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.18)))
    }
}

// MARK: - Settings

struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    @State private var loginEnabled = LoginItem.isEnabled
    @State private var loginError: String?

    var settings: Binding<AppSettings> { store.settingsBinding }

    var body: some View {
        Form {
            Section("General") {
                Toggle("Launch Switchboard at login", isOn: Binding(get: { loginEnabled }, set: { v in
                    loginError = LoginItem.set(v)
                    loginEnabled = LoginItem.isEnabled
                }))
                if let e = loginError {
                    Text(e).font(.caption).foregroundStyle(.red)
                }
                if LoginItem.needsApproval {
                    HelpText("macOS needs you to approve Switchboard in System Settings → General → Login Items.")
                }
                Toggle("Show the Switchboard icon in the menu bar", isOn: settings.showControlItem)
                HelpText("When hidden, open the editor from any item's “Edit…” menu entry, or by launching Switchboard again.")
                Toggle("Notify me when an action fails", isOn: settings.notifyOnFailure)
            }
            Section("Search Actions") {
                LabeledContent("Global shortcut") {
                    ShortcutField(combo: settings.launcherHotkey)
                }
                HelpText("Opens a search panel for every action in every menu. Default ⌃⌥Space.")
                Toggle("Also find apps", isOn: settings.launcherApps)
                Toggle("Also find System Settings panes", isOn: settings.launcherSettingsPanes)
                if DogearBridge.appURL != nil {
                    Toggle("Also find Dogear bookmarks", isOn: settings.launcherBookmarks)
                }
                Toggle("Calculator (type a sum such as 12*(3+4))", isOn: settings.launcherCalculator)
            }
            Section("Display") {
                Picker("Show items in", selection: Binding(
                    get: { settings.wrappedValue.displayMode },
                    set: { DisplayModes.set($0) }
                )) {
                    ForEach(DisplayMode.allCases) { m in Text(m.label).tag(m) }
                }
                if settings.wrappedValue.displayMode == .floating {
                    Picker("Floating bar size", selection: settings.floatingSize) {
                        ForEach(FloatingSize.allCases) { s in Text(s.label).tag(s) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Show item names on the floating bar", isOn: settings.floatingShowTitles)
                    HelpText("Drag the bar by its handle. Its position is remembered for each display.")
                }
                if settings.wrappedValue.displayMode == .notch {
                    HelpText("Point at the notch to open your items around it. " + (NotchBarController.notchedScreen == nil ? "No display with a notch is in use right now, so the floating bar is shown instead." : "With the lid closed or on a Mac without a notch, the floating bar is shown instead."))
                }
                if settings.wrappedValue.displayMode == .collapsed {
                    HelpText("All items live in the Switchboard icon's menu — handy on crowded or notched menu bars.")
                }
                LabeledContent("Toggle floating bar") { ShortcutField(combo: settings.displayModeHotkey) }
                LabeledContent("Toggle collapsed") { ShortcutField(combo: settings.collapseHotkey) }
                LabeledContent("Navigate items with keyboard") {
                    ShortcutField(combo: Binding<KeyCombo?>(
                        get: { settings.wrappedValue.focusBarHotkey },
                        set: { v in
                            var s = settings.wrappedValue
                            s.focusBarHotkey = v
                            s.focusBarHotkeyUserSet = true
                            settings.wrappedValue = s
                        }
                    ))
                }
                HelpText("Keyboard navigation shows a number or letter under each item: type it, or use ← → and Return. Esc cancels. Default ⌃⌥K.")
            }
            Section("Keyboard Triggers") {
                LabeledContent("Leader key") { ShortcutField(combo: settings.leaderKey) }
                Stepper(value: settings.leaderTimeout, in: 0.5...10, step: 0.5) {
                    Text("Wait \(String(format: "%.1f", settings.wrappedValue.leaderTimeout)) s for the next key")
                }
                HelpText("Press the leader key, then a letter you assigned to an action (Triggers section of the action). No permission needed.")
                LabeledContent("Double-tap monitor") {
                    Text(ModifierTapMonitor.shared.status).font(.caption).foregroundStyle(.secondary)
                }
                HelpText("Double-tapping a modifier uses a listen-only keyboard monitor that needs Accessibility. It never blocks or changes your typing and turns itself off if macOS keeps pausing it.")
            }
            Section("Script Output") {
                Stepper(value: settings.outputAutoCloseSeconds, in: 0...120, step: 5) {
                    Text(settings.wrappedValue.outputAutoCloseSeconds == 0 ? "Keep the output window open" : "Close the output window \(Int(settings.wrappedValue.outputAutoCloseSeconds)) s after a script finishes")
                }
            }
            Section("Configuration") {
                LabeledContent("Saved at") {
                    Text(Panels.abbreviate(ConfigStore.configURL.path)).font(.caption.monospaced()).textSelection(.enabled)
                }
                HStack {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([ConfigStore.configURL])
                    }
                    Button("Export All…") { ImportExport.exportBars(nil) }
                    Button("Import…") { ImportExport.importConfig(mode: .merge) }
                }
                Button("Show Welcome Guide Again") {
                    OnboardingWindowController.shared.show()
                }
            }
            Section("About") {
                LabeledContent("Version") {
                    Text((Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev")
                }
                HelpText("Switchboard by Inertia Projects. Your data stays on this Mac unless you turn on Sync, which uses a folder you choose. No analytics, no servers; the only network requests are the ones in your own actions and icon links.")
            }
        }
        .formStyle(.grouped)
        .onAppear { loginEnabled = LoginItem.isEnabled }
    }
}

// MARK: - Permissions

struct PermissionsView: View {
    @State private var axGranted = Permissions.accessibilityGranted
    @State private var loginEnabled = LoginItem.isEnabled
    @State private var listenGranted = CGPreflightListenEventAccess()
    @State private var calendarGranted = MeetingService.hasAccess
    @ObservedObject private var wifi = WiFiNameAccess.shared

    var body: some View {
        Form {
            Section {
                PermissionRow(title: "Accessibility", symbol: "accessibility",
                              detail: "Needed to send keyboard shortcuts, type text snippets, lock the screen, New Window / Close All Windows, window layouts, AI text actions and double-tap triggers. Everything else works without it.",
                              granted: axGranted,
                              actionTitle: "Grant Access…") {
                    Permissions.promptAccessibility()
                    Permissions.openAccessibilitySettings()
                }
                PermissionRow(title: "Input Monitoring", symbol: "keyboard",
                              detail: "Only for double-tap modifier triggers, if macOS asks for it in addition to Accessibility.",
                              granted: listenGranted,
                              actionTitle: "Allow…") {
                    _ = CGRequestListenEventAccess()
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                        NSWorkspace.shared.open(url)
                    }
                }
                PermissionRow(title: "Calendars", symbol: "calendar",
                              detail: "Only for the next meeting in the menu bar.",
                              granted: calendarGranted, actionTitle: MeetingService.isDenied ? "Open Settings…" : "Allow…") {
                    if MeetingService.isDenied { MeetingService.openPrivacySettings() } else { MeetingService.shared.requestAccess() }
                }
                PermissionRow(title: "Location", symbol: "wifi",
                              detail: "Only for triggers that name a Wi-Fi network: macOS shares the network’s name only with apps allowed to use your location. Switchboard never reads the location.",
                              granted: wifi.granted, actionTitle: "Allow…") {
                    wifi.request()
                }
                PermissionRow(title: "Automation", symbol: "applescript",
                              detail: "macOS asks the first time an AppleScript or a Dark Mode/Dock toggle controls another app. Review choices in System Settings.",
                              granted: nil,
                              actionTitle: "Open Settings…") {
                    Permissions.openAutomationSettings()
                }
                PermissionRow(title: "Notifications", symbol: "bell.badge",
                              detail: "Used for “Show Notification” steps, script results and failure alerts.",
                              granted: nil,
                              actionTitle: "Allow…") {
                    Notifier.shared.requestAuthorization()
                    Permissions.openNotificationSettings()
                }
                PermissionRow(title: "Launch at Login", symbol: "power",
                              detail: "Start Switchboard automatically so your menus and hotkeys are always there.",
                              granted: loginEnabled,
                              actionTitle: loginEnabled ? "Turn Off" : "Turn On") {
                    LoginItem.set(!loginEnabled)
                    loginEnabled = LoginItem.isEnabled
                }
            } header: {
                Text("Permissions")
            } footer: {
                HelpText("Global shortcuts use the system hotkey API and need no permission.")
            }
            if !HotkeyCenter.shared.failed.isEmpty {
                Section("Shortcuts that couldn't be registered") {
                    ForEach(HotkeyCenter.shared.failed, id: \.self) { f in
                        Text(f)
                    }
                    HelpText("Another app or macOS already uses these. Pick different keys.")
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            axGranted = Permissions.accessibilityGranted
            loginEnabled = LoginItem.isEnabled
            listenGranted = CGPreflightListenEventAccess()
            calendarGranted = MeetingService.hasAccess
        }
    }
}

struct PermissionRow: View {
    let title: String
    let symbol: String
    let detail: String
    let granted: Bool?
    let actionTitle: String
    var action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 28)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title).font(.headline)
                    if let g = granted {
                        Image(systemName: g ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(g ? Color.green : Color.secondary)
                    }
                }
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if granted != true || title == "Launch at Login" {
                Button(actionTitle, action: action)
            }
        }
        .padding(.vertical, 4)
    }
}
