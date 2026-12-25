import AppKit
import SwiftUI

struct BarEditorView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var state: EditorState
    let barID: UUID

    var bar: Binding<BarItem> { store.barBinding(barID) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            switch state.tab {
            case .menu:
                HStack(spacing: 0) {
                    MenuLevelView(store: store, state: state, barID: barID)
                        .frame(minWidth: 300, maxWidth: .infinity)
                    Divider()
                    NodeInspector(store: store, state: state, barID: barID)
                        .frame(width: 400)
                }
            case .item:
                BarSettingsForm(bar: bar)
            case .live:
                LiveSettingsForm(store: store, bar: bar)
            }
        }
    }

    var header: some View {
        HStack(spacing: 12) {
            BarIconView(bar: bar.wrappedValue, size: 18)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.12)))
            TextField("Name", text: bar.name)
                .textFieldStyle(.plain)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: 260)
            Spacer()
            Picker("", selection: $state.tab) {
                ForEach(BarTab.allCases) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 330)
            Toggle("Visible", isOn: bar.isVisible)
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

// MARK: - Menu level (list of nodes)

struct MenuLevelView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var state: EditorState
    let barID: UUID

    @State private var showingWorkMode = false
    @State private var showingDescribe = false

    var parentID: UUID? { state.path.last }
    var nodes: [MenuNode] { store.nodes(bar: barID, parent: parentID) }

    var body: some View {
        VStack(spacing: 0) {
            breadcrumb
            List(selection: $state.selectedNode) {
                ForEach(nodes) { node in
                    NodeRow(node: node, openSubmenu: { open(node) })
                        .tag(node.id)
                        .contextMenu { contextMenu(for: node) }
                }
                .onMove { from, to in
                    var list = nodes
                    list.move(fromOffsets: from, toOffset: to)
                    store.setNodes(bar: barID, parent: parentID, list)
                }
                .onDelete { offsets in
                    var list = nodes
                    list.remove(atOffsets: offsets)
                    store.setNodes(bar: barID, parent: parentID, list)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: false))
            .overlay {
                if nodes.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "list.bullet.rectangle").font(.largeTitle).foregroundStyle(.tertiary)
                        Text(parentID == nil ? "This menu is empty" : "This submenu is empty").foregroundStyle(.secondary)
                        Text("Add an action below.").font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
            Divider()
            bottomBar
        }
    }

    var breadcrumb: some View {
        HStack(spacing: 4) {
            Button {
                state.path = []
                state.selectedNode = nil
            } label: {
                Label(store.bar(barID)?.name ?? "Menu", systemImage: "menubar.rectangle")
            }
            .buttonStyle(.borderless)
            .disabled(state.path.isEmpty)
            ForEach(Array(state.path.enumerated()), id: \.element) { idx, id in
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                Button(store.node(id)?.title ?? "Submenu") {
                    state.path = Array(state.path.prefix(idx + 1))
                    state.selectedNode = nil
                }
                .buttonStyle(.borderless)
                .disabled(idx == state.path.count - 1)
            }
            Spacer()
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    var bottomBar: some View {
        HStack(spacing: 8) {
            Menu {
                Button("Action") { add(MenuNode(kind: .action, title: "New Action", symbol: "bolt", steps: [])) }
                Button("Submenu") { add(MenuNode(kind: .submenu, title: "New Submenu", symbol: "folder")) }
                Button("Section Header") { add(.header("Section")) }
                Button("Separator") { add(.separator()) }
                Divider()
                Menu("Deep Link") {
                    Button("From a Zoom, Figma or Notion Link…") { addFromLink() }
                    Divider()
                    ForEach(DeepLinkLibrary.apps, id: \.self) { app in
                        Menu(app) {
                            ForEach(DeepLinkLibrary.templates(for: app)) { t in
                                Button(t.name) { addDeepLink(t) }
                            }
                        }
                    }
                    Menu("System Settings") {
                        ForEach(SettingsPanes.all, id: \.id) { pane in
                            Button(pane.name) {
                                addDeepLink(DeepLinkTemplate("System Settings", pane.name, SettingsPanes.url(pane.id), symbol: pane.symbol))
                            }
                        }
                    }
                }
                if AITextService.isSupported { Button("Describe It…") { showingDescribe = true } }
                Button("Work Mode…") { showingWorkMode = true }
                Menu("App Command") {
                    ForEach(AppActionKind.allCases) { k in
                        Button(k.label) { addAppCommand(k) }
                    }
                }
                Menu("Quick Add") {
                    ForEach(StepCategory.allCases, id: \.self) { cat in
                        Section(cat.rawValue) {
                            ForEach(StepType.offered.filter { $0.category == cat }) { t in
                                Button(t.label) { quickAdd(t) }
                            }
                        }
                    }
                }
            } label: {
                Label("Add", systemImage: "plus")
            }
            .fixedSize()
            .sheet(isPresented: $showingWorkMode) { WorkModeSheet(store: store) { add($0) } }
            .background(EmptyView().sheet(isPresented: $showingDescribe) { DescribeSheet { add($0) } })
            Button {
                if let id = state.selectedNode, let newID = store.duplicateNode(id) { state.selectedNode = newID }
            } label: {
                Image(systemName: "plus.square.on.square")
            }
            .help("Duplicate")
            .disabled(state.selectedNode == nil)
            Button {
                if let id = state.selectedNode {
                    store.removeNode(id)
                    state.selectedNode = nil
                }
            } label: {
                Image(systemName: "trash")
            }
            .help("Delete")
            .disabled(state.selectedNode == nil)
            Spacer()
            if let id = state.selectedNode, let n = store.node(id), n.kind == .action {
                Button {
                    ActionRunner.shared.run(node: n)
                } label: {
                    Label("Run", systemImage: "play.fill")
                }
                .help("Run this action now")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(10)
    }

    @ViewBuilder
    func contextMenu(for node: MenuNode) -> some View {
        if node.kind == .action {
            Button("Run Now") { ActionRunner.shared.run(node: node) }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(URLRouter.link(for: node), forType: .string)
            }
            Divider()
        }
        if node.kind == .submenu {
            Button("Open Submenu") { open(node) }
            Divider()
        }
        Button("Duplicate") {
            if let newID = store.duplicateNode(node.id) { state.selectedNode = newID }
        }
        Menu("Move To") {
            moveTargets(for: node)
        }
        Button(node.isHidden ? "Show in Menu" : "Hide from Menu") {
            store.updateNode(node.id) { $0.isHidden.toggle() }
        }
        Divider()
        Button("Delete", role: .destructive) {
            store.removeNode(node.id)
            if state.selectedNode == node.id { state.selectedNode = nil }
        }
    }

    @ViewBuilder
    func moveTargets(for node: MenuNode) -> some View {
        let forbidden = Set([node.id] + node.children.allNodes().map { $0.id })
        ForEach(store.config.bars) { bar in
            Section(bar.name) {
                Button("Top Level") { move(node, toBar: bar.id, parent: nil) }
                    .disabled(bar.id == barID && parentID == nil)
                ForEach(bar.nodes.allNodes().filter { $0.kind == .submenu && !forbidden.contains($0.id) }) { sub in
                    Button("› " + sub.title) { move(node, toBar: bar.id, parent: sub.id) }
                        .disabled(bar.id == barID && parentID == sub.id)
                }
            }
        }
    }

    func move(_ node: MenuNode, toBar: UUID, parent: UUID?) {
        guard let current = store.node(node.id) else { return }
        store.removeNode(node.id)
        store.appendNode(bar: toBar, parent: parent, current)
        if state.selectedNode == node.id { state.selectedNode = nil }
    }

    func open(_ node: MenuNode) {
        guard node.kind == .submenu else { return }
        state.path.append(node.id)
        state.selectedNode = nil
    }

    func add(_ node: MenuNode) {
        store.appendNode(bar: barID, parent: parentID, node)
        state.selectedNode = node.id
    }

    func addDeepLink(_ t: DeepLinkTemplate) {
        var step = Step(type: .openURL)
        step.target = t.url
        step.appPath = t.installedAppPath
        let title = t.app == "System Settings" ? "Settings: \(t.name)" : "\(t.app): \(t.name)"
        add(MenuNode(kind: .action, title: title, symbol: t.symbol, steps: [step]))
    }

    func addFromLink() {
        let clip = NSPasteboard.general.string(forType: .string) ?? ""
        guard let link = Prompt.text(title: "Add a deep link", message: "Paste a Zoom meeting, Figma file or Notion page link. Other links are added as they are.", placeholder: "https://…", initial: clip.hasPrefix("http") ? clip : "") else { return }
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var step = Step(type: .openURL)
        if let d = DeepLinkLibrary.detect(trimmed) {
            step.target = d.url
            step.appPath = d.appPath
            add(MenuNode(kind: .action, title: d.title, symbol: d.symbol, steps: [step]))
        } else {
            step.target = trimmed
            add(MenuNode(kind: .action, title: URL(string: trimmed)?.host ?? "Open Link", symbol: "link", steps: [step]))
        }
    }

    func addAppCommand(_ k: AppActionKind) {
        var step = Step(type: .appAction)
        step.appAction = k
        if let bar = store.bar(barID), bar.isAppItem { step.appPath = bar.appPath }
        add(MenuNode(kind: .action, title: k.label, symbol: k.symbol, steps: [step]))
    }

    func quickAdd(_ type: StepType) {
        var step = Step(type: type)
        if type == .shellScript { step.text = "echo \"Hello from Switchboard\"" }
        let node = MenuNode(kind: .action, title: type.label, symbol: type.symbol, steps: [step])
        add(node)
    }
}

struct NodeRow: View {
    let node: MenuNode
    var openSubmenu: () -> Void

    var body: some View {
        switch node.kind {
        case .separator:
            HStack {
                Rectangle().fill(Color.secondary.opacity(0.35)).frame(height: 1)
                Text("Separator").font(.caption2).foregroundStyle(.tertiary)
                Rectangle().fill(Color.secondary.opacity(0.35)).frame(height: 1)
            }
            .padding(.vertical, 4)
            .opacity(node.isHidden ? 0.4 : 1)
        case .header:
            Text(node.title.isEmpty ? "Header" : node.title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
                .opacity(node.isHidden ? 0.4 : 1)
        case .submenu, .action:
            HStack(spacing: 10) {
                SymbolView(name: node.symbol.isEmpty ? (node.kind == .submenu ? "folder" : "circle.dashed") : node.symbol, tintHex: node.tintHex)
                    .frame(width: 20)
                    .opacity(node.symbol.isEmpty ? 0.4 : 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.title.isEmpty ? "Untitled" : node.title).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if node.confirm {
                    Image(systemName: "checkmark.shield").foregroundStyle(.secondary).help("Asks before running")
                }
                if let hk = node.hotkey {
                    Text(hk.displayString)
                        .font(.caption.monospaced())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.4)))
                }
                if node.kind == .submenu {
                    Button(action: openSubmenu) {
                        Image(systemName: "chevron.right.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .help("Open submenu")
                }
            }
            .padding(.vertical, 2)
            .opacity(node.isHidden ? 0.4 : 1)
        }
    }

    var subtitle: String {
        if node.kind == .submenu {
            let c = node.children.filter { $0.kind == .action || $0.kind == .submenu }.count
            return c == 1 ? "Submenu · 1 item" : "Submenu · \(c) items"
        }
        if node.steps.isEmpty { return "No steps — add one in the inspector" }
        if node.steps.count == 1 { return node.steps[0].type.label + " · " + node.steps[0].summary }
        return "\(node.steps.count) steps: " + node.steps.map { $0.type.label }.joined(separator: " → ")
    }
}

// MARK: - Bar settings

struct BarSettingsForm: View {
    @Binding var bar: BarItem

    var body: some View {
        Form {
            Section("Appearance") {
                LabeledContent("Icon") { SymbolPickerButton(symbol: $bar.symbol) }
                LabeledContent("Icon color") { TintPicker(hex: $bar.tintHex) }
                LabeledContent("Custom image") { IconImagePicker(name: $bar.iconImage) }
                if !bar.iconImage.isEmpty {
                    Toggle("Monochrome (adapts to light and dark menu bars)", isOn: $bar.iconTemplate)
                }
                TextField("Title", text: $bar.title, prompt: Text("Optional text next to the icon"))
                Toggle("Show title in the menu bar", isOn: $bar.showTitle)
                HelpText("Tip: hold ⌘ and drag the icon in the menu bar to change its position.")
            }
            Section("App") {
                AppPickerField(label: "App", path: $bar.appPath, emptyLabel: "None (regular item)")
                if bar.isAppItem {
                    HelpText("Shows the app's icon and puts its commands at the top of the menu. Your own actions follow below.")
                    ForEach(AppActionKind.allCases) { kind in
                        Toggle(isOn: Binding(
                            get: { bar.appActions.contains(kind) },
                            set: { on in
                                var set = Set(bar.appActions)
                                if on { set.insert(kind) } else { set.remove(kind) }
                                bar.appActions = AppActionKind.allCases.filter { set.contains($0) }
                            }
                        )) {
                            Label(kind.label, systemImage: kind.symbol)
                        }
                    }
                    if bar.appActions.contains(where: { $0.needsAccessibility }) {
                        AccessibilityHint()
                    }
                } else {
                    HelpText("Choose an app to turn this into an app item: its real icon in the menu bar, with Open, New Window, Close All Windows, Hide and Quit.")
                }
            }
            Section("Behavior") {
                Picker("When clicked", selection: $bar.mode) {
                    ForEach(BarMode.allCases) { m in Text(bar.isAppItem && m == .button ? "Open the app" : m.label).tag(m) }
                }
                if bar.mode == .button {
                    HelpText(bar.isAppItem ? "Clicking opens or shows the app. Right-click or ⌥-click opens the menu." : "Clicking runs the first action. Right-click or ⌥-click still opens the full menu.")
                }
                LabeledContent("Global shortcut") {
                    ShortcutField(combo: $bar.hotkey)
                }
                HelpText(bar.mode == .menu ? "Opens this menu from anywhere." : "Runs the first action from anywhere.")
                Toggle("Show “Edit…” and “Refresh” at the bottom of the menu", isOn: $bar.showFooter)
            }
        }
        .formStyle(.grouped)
    }
}

struct LiveSettingsForm: View {
    @ObservedObject var store: ConfigStore
    @Binding var bar: BarItem
    @State private var testOutput: String = ""
    @State private var testing = false
    /// The script is edited as a draft and applied explicitly, so half-typed scripts never run (v1.1).
    @State private var draft: String = ""
    @State private var loaded = false

    var dirty: Bool { loaded && draft != bar.live.script }
    var usesFile: Bool { !bar.live.scriptFile.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        Form {
            Section {
                Toggle("Show script output in the menu bar", isOn: $bar.live.enabled)
                HelpText("Runs a script on a timer. The first line(s) appear in the menu bar; lines after “---” become menu items. Compatible with the common SwiftBar/xbar line format: `Title | href=… bash=… param1=… terminal=false refresh=true color=… sfimage=…`, and `--` prefixes for submenus.")
            }
            Section("Script") {
                PathField(label: "Plugin file", path: $bar.live.scriptFile, directories: false, files: true, placeholder: "Optional — e.g. ~/plugins/cpu.10s.sh")
                if usesFile {
                    HelpText("Runs this file instead of an inline script. Executable files use their own #! line; others use the language below.")
                }
                Picker("Language", selection: $bar.live.interpreter) {
                    ForEach(ScriptInterpreter.allCases) { i in Text(i.label).tag(i) }
                }
                Picker("Environment", selection: $bar.live.shellEnvironment) {
                    ForEach(ShellEnvironment.allCases) { e in Text(e.label).tag(e) }
                }
                if !usesFile {
                    CodeEditor(text: $draft, language: CodeLanguage(interpreter: bar.live.interpreter))
                        .frame(minHeight: 180)
                    HStack {
                        if dirty {
                            Label("Edited — not applied yet", systemImage: "pencil.circle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else {
                            Text("Applied").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Revert") { draft = bar.live.script }
                            .disabled(!dirty)
                        Button("Apply & Run") { apply() }
                            .keyboardShortcut("s", modifiers: .command)
                            .disabled(!dirty)
                    }
                }
                HStack {
                    Stepper(value: $bar.live.intervalSeconds, in: 1...86_400, step: intervalStep) {
                        Text("Refresh every \(formatInterval(bar.live.intervalSeconds))")
                    }
                    Spacer()
                    Stepper(value: $bar.live.cycleSeconds, in: 1...60, step: 1) {
                        Text("Cycle lines every \(Int(bar.live.cycleSeconds)) s")
                    }
                }
            }
            Section("Test") {
                HStack {
                    Button(testing ? "Running…" : "Run Script Now") {
                        testing = true
                        var cfg = bar.live
                        if !usesFile { cfg.script = draft }
                        LiveScriptManager.test(cfg) { out in
                            testOutput = out
                            testing = false
                            LiveScriptManager.shared.refresh(bar.id)
                        }
                    }
                    .disabled(testing)
                    Spacer()
                }
                if !testOutput.isEmpty {
                    ScrollView {
                        Text(testOutput)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 80, maxHeight: 160)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            draft = bar.live.script
            loaded = true
        }
        .onDisappear {
            if dirty { bar.live.script = draft }
        }
    }

    func apply() {
        bar.live.script = draft
        // The manager restarts the item when its configuration changes; refresh in case it didn't.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            LiveScriptManager.shared.refresh(bar.id)
        }
    }

    var intervalStep: Double {
        let v = bar.live.intervalSeconds
        if v < 60 { return 5 }
        if v < 3600 { return 60 }
        return 3600
    }

    func formatInterval(_ s: Double) -> String {
        let v = Int(s)
        if v < 60 { return "\(v) s" }
        if v < 3600 { return "\(v / 60) min" }
        return "\(v / 3600) h"
    }
}
