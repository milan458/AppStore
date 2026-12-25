import AppKit
import SwiftUI

// Settings pages for the v1.2 features.

// MARK: - Meetings

struct MeetingsPage: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var service = MeetingService.shared
    @State private var granted = MeetingService.hasAccess

    var body: some View {
        let s = store.settingsBinding.meetings
        Form {
            Section("Next Meeting") {
                Toggle("Show the next meeting in the menu bar", isOn: Binding(get: { s.wrappedValue.enabled }, set: { on in
                    s.wrappedValue.enabled = on
                    if on && !MeetingService.hasAccess && !MeetingService.isDenied { service.requestAccess { granted = $0 } }
                }))
                HelpText("A countdown to your next calendar event, with one-click join for Zoom, Google Meet, Microsoft Teams, Webex and other calls. Works with every account in the Calendar app. Events stay on this Mac.")
                if s.wrappedValue.enabled && !granted {
                    HStack {
                        Label("Switchboard can’t read your calendars yet.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Spacer()
                        Button(MeetingService.isDenied ? "Open System Settings" : "Allow…") {
                            if MeetingService.isDenied { MeetingService.openPrivacySettings() } else { service.requestAccess { granted = $0 } }
                        }
                    }
                }
                if s.wrappedValue.enabled && granted {
                    if let m = service.featured {
                        LabeledContent("Now showing", value: MeetingLogic.barTitle(m, now: Date(), maxLength: 60))
                    } else {
                        HelpText("No meeting in this time span: the item appears when there is one.")
                    }
                }
            }
            if s.wrappedValue.enabled {
                Section("Behavior") {
                    Stepper("Look ahead \(Int(s.wrappedValue.lookAheadHours)) hours", value: s.lookAheadHours, in: 1...24, step: 1)
                    Stepper("Show up to \(s.wrappedValue.maxTitleLength) characters of the title", value: s.maxTitleLength, in: 8...60, step: 4)
                    Toggle("Click joins the call", isOn: s.clickJoins)
                    HelpText("From 10 minutes before the start. Before that, or with a right-click, the menu opens. Add “Join Next Meeting” to an action to join with a shortcut.")
                }
                if !service.calendars.isEmpty {
                    Section("Calendars") {
                        ForEach(service.calendars, id: \.id) { c in
                            Toggle(c.title, isOn: Binding(
                                get: { !s.wrappedValue.hiddenCalendarIDs.contains(c.id) },
                                set: { on in
                                    var ids = s.wrappedValue.hiddenCalendarIDs.filter { $0 != c.id }
                                    if !on { ids.append(c.id) }
                                    s.wrappedValue.hiddenCalendarIDs = ids
                                }))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            let now = MeetingService.hasAccess
            if now != granted { granted = now; service.fetch() }
        }
    }
}

// MARK: - Clipboard

struct ClipboardPage: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var history = ClipboardHistory.shared

    var body: some View {
        let s = store.settingsBinding.clipboard
        Form {
            Section("Clipboard History") {
                Toggle("Remember text I copy", isOn: Binding(get: { s.wrappedValue.enabled }, set: { on in
                    if !on { offerToErase() }
                    s.wrappedValue.enabled = on
                }))
                HelpText("Search what you copied in the search panel. Text only. It is kept in a file on this Mac that only your user account can read (not encrypted), and is never synced, exported or shown to AI assistants. Copies marked private by password managers are skipped.")
                if s.wrappedValue.enabled && ClipboardHistory.isBlockedBySystem {
                    Label("macOS doesn’t let Switchboard read the clipboard. Allow it in System Settings › Privacy & Security › Paste from Other Apps.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            if s.wrappedValue.enabled {
                Section("Limits") {
                    Stepper("Keep \(s.wrappedValue.maxItems) entries", value: s.maxItems, in: 20...1000, step: 20)
                    Stepper("Forget after \(Int(s.wrappedValue.maxAgeDays)) \(s.wrappedValue.maxAgeDays == 1 ? "day" : "days")", value: s.maxAgeDays, in: 1...90, step: 1)
                    Toggle("Paste the chosen entry right away", isOn: s.pasteOnSelect)
                    if s.wrappedValue.pasteOnSelect { AccessibilityHint() }
                }
                Section("Never remember copies from") {
                    ForEach(s.wrappedValue.excludedApps, id: \.self) { id in
                        HStack {
                            let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil
                            Text(found ? ProfileEditor.appName(for: id) : (ClipboardRules.passwordManagers.first(where: { $0.id == id })?.name ?? id))
                            if !found { Text("not installed").font(.caption).foregroundStyle(.tertiary) }
                            Spacer()
                            Button { s.wrappedValue.excludedApps.removeAll { $0 == id } } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .help("Remove")
                        }
                    }
                    Button("Add App…") {
                        if let p = Panels.chooseApp(), let id = AppInfo.bundleID(forPath: p), !s.wrappedValue.excludedApps.contains(id) { s.wrappedValue.excludedApps.append(id) }
                    }
                }
                Section {
                    HStack {
                        Text("\(history.entries.count) entries").foregroundStyle(.secondary)
                        Spacer()
                        Button("Open History") { LauncherController.shared.show(scope: .clipboard) }
                        Button("Clear All…", role: .destructive) {
                            if Self.ask("Erase the clipboard history?", "All \(history.entries.count) entries are deleted. This can’t be undone.", "Erase") { history.clearAll() }
                        }
                        .disabled(history.entries.isEmpty)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func offerToErase() {
        guard !history.entries.isEmpty else { return }
        if Self.ask("Also erase what was remembered?", "Recording stops now. The \(history.entries.count) remembered entries can be erased, or kept on this Mac for when you turn it on again.", "Erase", cancel: "Keep") { history.clearAll() } else { history.saveNow() }
    }

    static func ask(_ title: String, _ text: String, _ yes: String, cancel: String = "Cancel") -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.addButton(withTitle: yes)
        a.addButton(withTitle: cancel)
        return a.runModal() == .alertFirstButtonReturn
    }
}

// MARK: - Window layouts

struct LayoutsPage: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var layouts = WindowLayouts.shared
    @State private var message = ""

    var body: some View {
        Form {
            Section("Window Layouts") {
                HelpText("Arrange your windows, save the arrangement, and bring it back with one action. If a display is missing, its windows go to the main display in the same proportions. Only windows on the current desktop (Space) are included; full-screen windows are left alone.")
                AccessibilityHint()
                Button("Save Current Windows…") { save() }
                if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.red) }
            }
            ForEach(layouts.layouts) { l in
                Section {
                    LabeledContent("Windows") {
                        Text(summary(l)).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Displays", value: l.displays.map { $0.name }.joined(separator: ", "))
                    HStack {
                        Button("Restore") { run { WindowLayouts.shared.restore(name: l.name, opensApps: false) } }
                        Button("Update") { run { WindowLayouts.shared.save(name: l.name) } }
                            .help("Replace it with the windows as they are now")
                        Menu("Add as Action to…") {
                            ForEach(store.config.bars) { b in
                                Button(b.name) { add(l, to: b) }
                            }
                        }
                        .fixedSize()
                        Spacer()
                        Button("Rename…") {
                            if let n = Prompt.text(title: "Rename layout", message: "Actions that use the old name need to be changed too.", initial: l.name) { layouts.rename(l.id, to: n.trimmingCharacters(in: .whitespaces)) }
                        }
                        Button("Delete", role: .destructive) {
                            if ClipboardPage.ask("Delete “\(l.name)”?", "Your windows stay where they are.", "Delete") { layouts.delete(l.id) }
                        }
                    }
                } header: { Text(l.name) }
            }
        }
        .formStyle(.grouped)
    }

    private func summary(_ l: WindowLayout) -> String {
        Dictionary(grouping: l.windows, by: { $0.appName }).sorted { $0.key < $1.key }.map { $0.value.count > 1 ? "\($0.key) ×\($0.value.count)" : $0.key }.joined(separator: ", ")
    }

    private func save() {
        guard let name = Prompt.text(title: "Save window layout", message: "Saves the position of every window on this desktop.", placeholder: "Work", initial: layouts.layouts.isEmpty ? "Work" : "") else { return }
        if layouts.layout(named: name) != nil, !ClipboardPage.ask("Replace “\(name)”?", "There is already a layout with this name.", "Replace") { return }
        run { WindowLayouts.shared.save(name: name) }
    }

    private func run(_ work: @escaping () -> String?) {
        DispatchQueue.global(qos: .userInitiated).async {
            let e = work()
            DispatchQueue.main.async { message = e ?? "" }
        }
    }

    private func add(_ l: WindowLayout, to b: BarItem) {
        var s = Step(type: .restoreLayout)
        s.target = l.name
        store.appendNode(bar: b.id, parent: nil, MenuNode(kind: .action, title: "Arrange Windows: \(l.name)", symbol: "rectangle.3.group", steps: [s]))
        HUD.shared.show(symbol: "checkmark", text: "Added to \(b.name)")
    }
}

// MARK: - AI assistants

struct AssistantPage: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var server = AssistantServer.shared
    @State private var portText = ""

    private var appBinary: String { Bundle.main.executablePath ?? "/Applications/Switchboard.app/Contents/MacOS/Switchboard" }

    var body: some View {
        let s = store.settingsBinding.assistant
        Form {
            Section("AI Assistants") {
                Toggle("Let AI assistants on this Mac use Switchboard", isOn: s.enabled)
                HelpText("Runs a small MCP server that only this Mac can reach, protected by an access key. A connected assistant can read your actions, including script text, and run them. It sees HTTP headers as “(hidden)”.")
                HelpText("Adding, changing or deleting an action always asks you first, and so does running one with “Ask before running”. Other actions run without a question, so turn that on for anything you want to decide yourself.")
                LabeledContent("Status") {
                    HStack(spacing: 6) {
                        Circle().fill(server.isRunning ? Color.green : Color.secondary.opacity(0.4)).frame(width: 8, height: 8)
                        Text(server.status)
                    }
                }
            }
            if s.wrappedValue.enabled {
                Section("Connect") {
                    copyRow("Claude Code", "claude mcp add switchboard -- \"\(appBinary)\" --mcp-stdio")
                    copyRow("Other assistants (JSON)", config)
                    HelpText("These start Switchboard’s connector, which reads the key by itself. An assistant that connects over HTTP needs the address and key instead:")
                    copyRow("Address", "http://127.0.0.1:\(s.wrappedValue.port)/mcp", show: true)
                    HStack {
                        Button("Copy Key") { KeySender.copy(AssistantServer.token()) }
                        Button("Make a New Key…") {
                            if ClipboardPage.ask("Make a new access key?", "Assistants that were given the old key over HTTP lose access.", "Make New Key") { server.replaceToken() }
                        }
                    }
                }
                Section("Port") {
                    HStack {
                        TextField("Port", text: $portText)
                            .onSubmit { apply(s) }
                        Button("Apply") { apply(s) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { portText = String(s.wrappedValue.port) }
    }

    private var config: String {
        let o: [String: Any] = ["mcpServers": ["switchboard": ["command": appBinary, "args": ["--mcp-stdio"]] as [String: Any]]]
        let d = (try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: d, as: UTF8.self)
    }

    private func apply(_ s: Binding<AssistantSettings>) {
        if let p = Int(portText), (1024...65535).contains(p) { s.wrappedValue.port = p } else { portText = String(s.wrappedValue.port) }
    }

    private func copyRow(_ title: String, _ text: String, show: Bool = false) -> some View {
        LabeledContent(title) {
            HStack {
                if show { Text(text).font(.caption.monospaced()).textSelection(.enabled) }
                Button("Copy") { KeySender.copy(text) }
            }
        }
    }
}

// MARK: - Sync

struct SyncPage: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var engine = SyncEngine.shared

    var body: some View {
        let s = store.settingsBinding.sync
        Form {
            Section("Sync Between Macs") {
                Toggle("Sync menus and profiles through a folder", isOn: Binding(get: { s.wrappedValue.enabled }, set: { on in
                    if !on || confirm(s.wrappedValue) { s.wrappedValue.enabled = on }
                }))
                LabeledContent("Folder") {
                    HStack {
                        Text(SyncEngine.folderName(s.wrappedValue)).foregroundStyle(.secondary)
                        Button("Choose…") {
                            if let p = Panels.choosePath(directories: true, files: false) { s.wrappedValue.folder = Panels.abbreviate(p) }
                        }
                        if !s.wrappedValue.folder.isEmpty { Button("Use iCloud Drive") { s.wrappedValue.folder = "" } }
                    }
                }
                HelpText("Not synced: clipboard history, settings, window layouts, custom images, calendars and the assistant key.")
                LabeledContent("Status", value: engine.status)
                if let p = engine.problem { Label(p, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                if s.wrappedValue.enabled { Button("Sync Now") { engine.syncNow() } }
            }
            if !engine.peers.isEmpty {
                Section("Other Macs") {
                    ForEach(engine.peers) { p in
                        LabeledContent(p.name, value: "changed " + p.writtenAt.formatted(date: .abbreviated, time: .shortened))
                    }
                }
            }
            Section("Automations from Other Macs") {
                Toggle("Run them without asking on this Mac", isOn: Binding(get: { s.wrappedValue.trustAutomations }, set: { on in
                    if !on || ClipboardPage.ask("Trust automations from your other Macs?", "Live scripts and scheduled or triggered actions made or changed on another Mac will run here by themselves, including \(engine.held.count) waiting now. Anyone who can write to the sync folder could use this to run scripts on this Mac.", "Trust Them") {
                        s.wrappedValue.trustAutomations = on
                    }
                }))
                HelpText("When off, live scripts and actions with a schedule or another automatic trigger wait here until you allow them. You can still run them yourself.")
                ForEach(waiting, id: \.id) { w in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.title).font(.callout.weight(.medium))
                            Text(w.why).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Review…") { review(w) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private struct Waiting { var id: UUID; var title: String; var why: String; var detail: String }

    private var waiting: [Waiting] {
        store.config.bars.flatMap { b -> [Waiting] in
            var out: [Waiting] = []
            if b.isAutomatic && engine.isHeld(b.id) {
                out.append(Waiting(id: b.id, title: b.name, why: "Live script, every \(Int(b.live.intervalSeconds)) s", detail: b.live.scriptFile.isEmpty ? b.live.script : "Runs the file \(b.live.scriptFile)"))
            }
            for n in b.nodes.allNodes() where n.isAutomatic && engine.isHeld(n.id) {
                out.append(Waiting(id: n.id, title: "\(b.name) › \(n.title)", why: n.triggers.filter { !$0.kind.isKeyboard }.map { $0.summary }.joined(separator: "; "), detail: ActionDescription.text(n)))
            }
            return out
        }
    }

    private func review(_ w: Waiting) {
        let a = NSAlert()
        a.messageText = "Let “\(w.title)” run by itself on this Mac?"
        a.informativeText = w.why
        a.addButton(withTitle: "Allow")
        a.addButton(withTitle: "Not Now")
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 480, height: 220)
        if let t = scroll.documentView as? NSTextView {
            t.isEditable = false
            t.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
            t.string = ActionDescription.visible(w.detail)
        }
        a.accessoryView = scroll
        if a.runModal() == .alertFirstButtonReturn { engine.allow([w.id]) }
    }

    private func confirm(_ s: SyncSettings) -> Bool {
        guard SyncEngine.folder(for: s) != nil else {
            ImportExport.showError("Choose a folder first", "iCloud Drive isn’t turned on for this Mac. Pick any folder that all your Macs share.")
            return false
        }
        return ClipboardPage.ask("Turn on sync?", """
        Your menus and profiles, including scripts and anything written in them such as API keys in HTTP headers, are stored in \(SyncEngine.folderName(s)) and shared with every Mac that syncs with it.

        This Mac’s menus are combined with those already there. A copy of your current configuration is kept first.

        Scripts and triggers from other Macs that would run by themselves wait for your OK on this Mac.
        """, "Turn On Sync")
    }
}

// MARK: - Dogear and work mode

struct DogearCollectionPicker: View {
    @Binding var collectionID: String

    var body: some View {
        if let lib = DogearBridge.shared.library {
            Picker("Collection", selection: $collectionID) {
                Text("Choose…").tag("")
                ForEach(lib.collections.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }) { c in
                    Text(c.name).tag(c.id.uuidString)
                }
                if !collectionID.isEmpty && !lib.collections.contains(where: { $0.id.uuidString == collectionID }) {
                    Text("Missing collection").tag(collectionID)
                }
            }
        } else {
            HelpText("Dogear isn’t installed on this Mac, or has no bookmarks yet.")
        }
    }
}

/// Builds one action that opens a Dogear collection and switches the profile.
struct WorkModeSheet: View {
    @ObservedObject var store: ConfigStore
    var add: (MenuNode) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Work Mode"
    @State private var collection = ""
    @State private var openAll = true
    @State private var profile = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Work Mode").font(.title3.weight(.semibold))
            Text("One action that opens a Dogear collection and switches your menu bar profile.").foregroundStyle(.secondary)
            Form {
                TextField("Name", text: $name)
                DogearCollectionPicker(collectionID: $collection)
                Toggle("Open all its bookmarks", isOn: $openAll)
                Picker("Profile", selection: $profile) {
                    Text("Don’t switch").tag("")
                    ForEach(store.config.profiles) { p in Text(p.name).tag(p.id.uuidString) }
                }
                if store.config.profiles.isEmpty { HelpText("Make a profile first (Profiles in the sidebar) to switch menu bar items too.") }
                HelpText("Opening collections needs Dogear 1.2 or later.")
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") {
                    add(WorkModeSheet.action(name: name, collection: collection, openAll: openAll, profile: profile))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(collection.isEmpty && profile.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    static func action(name: String, collection: String, openAll: Bool, profile: String) -> MenuNode {
        var steps: [Step] = []
        if !profile.isEmpty {
            var s = Step(type: .switchProfile)
            s.target = profile
            steps.append(s)
        }
        if !collection.isEmpty {
            var s = Step(type: .dogearCollection)
            s.target = collection
            s.openAll = openAll
            steps.append(s)
        }
        return MenuNode(kind: .action, title: name.isEmpty ? "Work Mode" : name, symbol: "briefcase", steps: steps)
    }
}

// MARK: - Packs

struct PackCard: View {
    let pack: ActionPack
    let installed: Bool
    var add: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: pack.symbol).font(.title2).foregroundStyle(Color.accentColor)
                Text(pack.name).font(.headline)
                Spacer()
                if installed {
                    Label("Added", systemImage: "checkmark").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button("Add Pack", action: add).buttonStyle(.borderedProminent).controlSize(.small)
                }
            }
            Text(pack.summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Menus: " + pack.contents.joined(separator: ", ")).font(.caption).foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(minHeight: 120, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.accentColor.opacity(0.35)))
    }
}
