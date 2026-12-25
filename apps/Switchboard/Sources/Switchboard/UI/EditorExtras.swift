import AppKit
import SwiftUI

// MARK: - Deep-link library

/// A menu of ready-made deep links, grouped by app.
struct DeepLinkLibraryMenu: View {
    var title: String = "Library"
    var onPick: (DeepLinkTemplate) -> Void

    var body: some View {
        Menu {
            ForEach(DeepLinkLibrary.apps, id: \.self) { app in
                Menu(app) {
                    ForEach(DeepLinkLibrary.templates(for: app)) { t in
                        Button {
                            onPick(t)
                        } label: {
                            Label(t.name, systemImage: t.symbol)
                        }
                    }
                }
            }
            Divider()
            Menu("System Settings") {
                ForEach(SettingsPanes.all, id: \.id) { pane in
                    Button {
                        onPick(DeepLinkTemplate("System Settings", pane.name, SettingsPanes.url(pane.id), symbol: pane.symbol))
                    } label: {
                        Label(pane.name, systemImage: pane.symbol)
                    }
                }
            }
        } label: {
            Label(title, systemImage: "books.vertical")
        }
        .fixedSize()
    }
}

/// "Paste a link → detect parameters" for Zoom, Figma and Notion share links; any other link
/// can have its query values turned into {placeholders}.
struct PasteLinkButton: View {
    @Binding var step: Step
    @State private var showing = false
    @State private var link = ""

    var detected: DeepLinkLibrary.Detected? { DeepLinkLibrary.detect(link) }
    var parameterized: String? { DeepLinkLibrary.parameterize(link) }

    var body: some View {
        Button("Paste Link…") {
            link = NSPasteboard.general.string(forType: .string) ?? ""
            showing = true
        }
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Paste a Zoom, Figma or Notion link").font(.headline)
                TextField("https://…", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 380)
                if let d = detected {
                    Label(d.explanation, systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .font(.callout)
                    Text(d.url).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(2)
                    HStack {
                        Spacer()
                        Button("Use This Link") {
                            step.target = d.url
                            if !d.appPath.isEmpty { step.appPath = d.appPath }
                            showing = false
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                } else if let p = parameterized {
                    Text("Not a Zoom, Figma or Notion link. Its query values can become questions asked at run time:")
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(p).font(.caption.monospaced()).lineLimit(3)
                    HStack {
                        Button("Use As Is") { step.target = link.trimmingCharacters(in: .whitespacesAndNewlines); showing = false }
                        Spacer()
                        Button("Use With Parameters") { step.target = p; showing = false }
                            .keyboardShortcut(.defaultAction)
                    }
                } else if !link.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("No parameters found.").font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Spacer()
                        Button("Use As Is") { step.target = link.trimmingCharacters(in: .whitespacesAndNewlines); showing = false }
                    }
                }
            }
            .padding(14)
        }
    }
}

enum Prompt {
    /// A one-field text prompt. Returns nil when cancelled.
    static func text(title: String, message: String, placeholder: String = "", initial: String = "") -> String? {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 22))
        field.placeholderString = placeholder
        field.stringValue = initial
        a.accessoryView = field
        a.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }
}

// MARK: - Custom image icons

struct IconImagePicker: View {
    @Binding var name: String
    @State private var downloading = false
    @State private var error: String?

    var body: some View {
        HStack(spacing: 8) {
            if !name.isEmpty, let img = IconStore.image(named: name, size: 20, template: false) {
                Image(nsImage: img)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12)))
            } else if !name.isEmpty {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).help("The image file is missing")
            }
            if downloading { ProgressView().controlSize(.small) }
            Menu {
                Button("Choose Image File…") {
                    if let stored = IconStore.chooseFile() { name = stored; error = nil }
                }
                Button("From a Link…") {
                    guard let link = Prompt.text(title: "Image from a link", message: "Paste the address of a PNG, JPEG, PDF or ICNS image (up to 5 MB).", placeholder: "https://…/icon.png") else { return }
                    downloading = true
                    IconStore.download(link) { stored, message in
                        downloading = false
                        if let s = stored { name = s; error = nil } else { error = message }
                    }
                }
                if !name.isEmpty {
                    Divider()
                    Button("Remove Image") { name = "" }
                }
            } label: {
                Text(name.isEmpty ? "None" : "Change")
            }
            .fixedSize()
            if let e = error {
                Text(e).font(.caption).foregroundStyle(.red).lineLimit(2)
            }
        }
    }
}

// MARK: - Triggers

struct TriggersEditor: View {
    @Binding var triggers: [Trigger]

    var body: some View {
        ForEach(triggers) { t in
            TriggerRow(trigger: binding(t.id), remove: {
                triggers.removeAll { $0.id == t.id }
            })
        }
        HStack {
            Menu {
                ForEach(TriggerKind.allCases) { k in
                    Button {
                        triggers.append(Trigger(kind: k))
                    } label: {
                        Label(k.label, systemImage: k.symbol)
                    }
                }
            } label: {
                Label(triggers.isEmpty ? "Add Trigger" : "Add Another Trigger", systemImage: "plus")
            }
            .fixedSize()
            Spacer()
        }
        HelpText("Leader keys and double-taps follow the active profile like shortcuts do. All other triggers always run.")
    }

    func binding(_ id: UUID) -> Binding<Trigger> {
        Binding<Trigger>(
            get: { triggers.first(where: { $0.id == id }) ?? Trigger(kind: .wake) },
            set: { v in
                if let i = triggers.firstIndex(where: { $0.id == id }) { triggers[i] = v }
            }
        )
    }
}

struct TriggerRow: View {
    @Binding var trigger: Trigger
    var remove: () -> Void
    @ObservedObject var store = ConfigStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: trigger.kind.symbol).foregroundStyle(Color.accentColor).frame(width: 18)
                Text(trigger.kind.label).font(.callout.weight(.medium))
                Spacer()
                Toggle("", isOn: $trigger.enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help("Enabled")
                Button(action: remove) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("Remove trigger")
            }
            detail
        }
        .padding(.vertical, 2)
        .opacity(trigger.enabled ? 1 : 0.55)
    }

    @ViewBuilder
    var detail: some View {
        switch trigger.kind {
        case .leader:
            HStack {
                Text(store.config.settings.leaderKey?.displayString ?? "Leader key not set")
                    .font(.caption.monospaced())
                    .foregroundStyle(store.config.settings.leaderKey == nil ? Color.orange : Color.secondary)
                Text("then").font(.caption).foregroundStyle(.secondary)
                ShortcutField(combo: Binding<KeyCombo?>(
                    get: { KeyCombo(keyCode: trigger.leaderKeyCode, modifiers: 0) },
                    set: { trigger.leaderKeyCode = $0?.keyCode ?? 0 }
                ), requireModifier: false, placeholder: "Key")
            }
            if store.config.settings.leaderKey == nil {
                HelpText("Set the leader key in Settings → Keyboard Triggers.")
            }
        case .doubleTap:
            Picker("Modifier", selection: $trigger.modifier) {
                ForEach(ModifierKey.allCases) { m in Text(m.label).tag(m) }
            }
            HelpText("Needs Accessibility. Press and release the key twice quickly without other keys.")
        case .schedule:
            DatePicker("Time", selection: Binding<Date>(
                get: { Calendar.current.date(bySettingHour: trigger.hour, minute: trigger.minute, second: 0, of: Date()) ?? Date() },
                set: { d in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                    trigger.hour = c.hour ?? 9
                    trigger.minute = c.minute ?? 0
                }
            ), displayedComponents: .hourAndMinute)
            HStack(spacing: 4) {
                ForEach(1...7, id: \.self) { day in
                    let on = trigger.weekdays.contains(day)
                    Text(Calendar.current.veryShortWeekdaySymbols[day - 1])
                        .font(.caption.weight(.semibold))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(on ? Color.accentColor : Color.secondary.opacity(0.15)))
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .contentShape(Circle())
                        .onTapGesture {
                            if on { trigger.weekdays.removeAll { $0 == day } } else { trigger.weekdays.append(day) }
                        }
                }
            }
        case .interval:
            Stepper(value: $trigger.intervalMinutes, in: 1...1440, step: trigger.intervalMinutes < 15 ? 1 : 5) {
                Text("Every \(Int(trigger.intervalMinutes)) min")
            }
            HelpText("Counts from when Switchboard starts.")
        case .wake:
            HelpText("Runs a few seconds after the Mac wakes from sleep.")
        case .appLaunch, .appQuit:
            AppBundlePicker(bundleID: $trigger.bundleID, appName: $trigger.appName)
        case .wifiJoined, .wifiLeft:
            WiFiTriggerFields(name: $trigger.value)
        case .displayConnected, .displayDisconnected:
            HStack {
                TextField("Display", text: $trigger.value, prompt: Text("Any display"))
                Menu("Connected") {
                    ForEach(NSScreen.screens.map { $0.localizedName }, id: \.self) { n in Button(n) { trigger.value = n } }
                }
                .fixedSize()
            }
        case .fileChanged:
            PathField(label: "Watch", path: $trigger.value, placeholder: "~/Downloads")
            HelpText("Runs about a second after changes stop, including changes in subfolders. Changes made while the action itself runs are ignored. Scripts get the path in $SB_TRIGGER_VALUE.")
        }
    }
}

struct WiFiTriggerFields: View {
    @Binding var name: String
    @ObservedObject private var access = WiFiNameAccess.shared

    var body: some View {
        HStack {
            TextField("Network", text: $name, prompt: Text("Any network"))
            Button("Use Current") {
                DispatchQueue.global(qos: .userInitiated).async {
                    let n = WiFiWatcher.current().name
                    DispatchQueue.main.async { if let n = n { name = n } }
                }
            }
            .disabled(!access.granted)
        }
        if !access.granted {
            HStack(alignment: .top) {
                HelpText("To tell networks apart, macOS wants Switchboard to have Location permission. Without it, only “any network” works. Switchboard never reads your location.")
                Spacer()
                Button("Allow…") { access.request() }.controlSize(.small)
            }
        }
    }
}

/// Picks an app and stores its bundle identifier.
struct AppBundlePicker: View {
    @Binding var bundleID: String
    @Binding var appName: String

    var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    var body: some View {
        HStack {
            Text(bundleID.isEmpty ? "No app chosen" : (appName.isEmpty ? bundleID : appName))
                .foregroundStyle(bundleID.isEmpty ? Color.secondary : Color.primary)
            Spacer()
            Menu {
                Button("Choose from Applications…") {
                    if let p = Panels.chooseApp(), let bid = AppInfo.bundleID(forPath: p) {
                        bundleID = bid
                        appName = AppInfo.displayName(forPath: p)
                    }
                }
                Divider()
                ForEach(runningApps, id: \.processIdentifier) { app in
                    Button(app.localizedName ?? "App") {
                        bundleID = app.bundleIdentifier ?? ""
                        appName = app.localizedName ?? ""
                    }
                }
            } label: {
                Text("Choose")
            }
            .fixedSize()
        }
    }
}

// MARK: - SwiftBar plugin folder import

enum PluginImport {
    /// Parses `name.5m.sh` style intervals (s, m, h, d).
    static func interval(fromFileName name: String) -> Double? {
        let parts = name.split(separator: ".").map(String.init)
        guard parts.count >= 3 else { return nil }
        let token = parts[parts.count - 2].lowercased()
        guard let unit = token.last, "smhd".contains(unit), let n = Double(token.dropLast()) else { return nil }
        switch unit {
        case "s": return n
        case "m": return n * 60
        case "h": return n * 3600
        default: return n * 86_400
        }
    }

    static func interpreter(forExtension ext: String) -> ScriptInterpreter {
        switch ext.lowercased() {
        case "py": return .python3
        case "js": return .node
        case "rb": return .ruby
        case "pl": return .perl
        case "bash": return .bash
        case "sh": return .bash
        default: return .zsh
        }
    }

    static func title(for url: URL) -> String {
        if let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
            let head = String(decoding: data.prefix(4096), as: UTF8.self)
            for tag in ["<swiftbar.title>", "<xbar.title>", "<bitbar.title>"] {
                if let r = head.range(of: tag) {
                    let rest = head[r.upperBound...]
                    if let end = rest.range(of: "</") {
                        let t = rest[rest.startIndex..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                        if !t.isEmpty { return t }
                    }
                }
            }
        }
        let base = url.lastPathComponent.split(separator: ".").first.map(String.init) ?? url.lastPathComponent
        return base.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// Asks for a folder and adds each plugin file as a live item that runs the file in place.
    static func importFolder(into store: ConfigStore) -> [BarItem] {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a SwiftBar or xbar plugin folder"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let dir = panel.url else { return [] }
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { url in
                let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
                let ext = url.pathExtension.lowercased()
                return isFile && !["md", "txt", "json", "png", "jpg", "plist"].contains(ext)
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else {
            ImportExport.showError("No plugins found", "“\(dir.lastPathComponent)” has no plugin files.")
            return []
        }
        let a = NSAlert()
        a.messageText = files.count == 1 ? "Add 1 plugin as a live item?" : "Add \(files.count) plugins as live items?"
        a.informativeText = "Each plugin runs from its file in “\(dir.lastPathComponent)”, so edits to the files show up automatically. Plugins are scripts: only add ones you trust.\n\n" + files.prefix(12).map { "• " + $0.lastPathComponent }.joined(separator: "\n")
        a.addButton(withTitle: "Add")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return [] }
        var added: [BarItem] = []
        for url in files {
            var bar = BarItem(name: title(for: url), symbol: "")
            bar.live.enabled = true
            bar.live.scriptFile = Panels.abbreviate(url.path)
            bar.live.interpreter = interpreter(forExtension: url.pathExtension)
            bar.live.intervalSeconds = interval(fromFileName: url.lastPathComponent) ?? 60
            bar.live.script = ""
            added.append(bar)
        }
        for b in added { store.addBar(b) }
        return added
    }
}

// MARK: - Bar icon (custom image, app icon or symbol)

struct BarIconView: View {
    let bar: BarItem
    var size: CGFloat = 16

    var body: some View {
        if !bar.iconImage.isEmpty, let img = IconStore.image(named: bar.iconImage, size: size, template: bar.iconTemplate) {
            Image(nsImage: img).renderingMode(bar.iconTemplate ? .template : .original)
        } else if bar.isAppItem {
            Image(nsImage: AppInfo.icon(forPath: ScriptRunner.expandPath(bar.appPath)))
                .resizable()
                .frame(width: size + 2, height: size + 2)
        } else {
            SymbolView(name: bar.symbol.isEmpty ? (bar.live.enabled ? "text.alignleft" : "bolt.fill") : bar.symbol, tintHex: bar.tintHex, size: size)
        }
    }
}
