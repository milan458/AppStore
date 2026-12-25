import AppKit
import SwiftUI

/// "Describe it": plain words in, a reviewed action out. Nothing is saved or run until the user adds it.
enum Describer {
    /// Background queue: asks for the Shortcuts list.
    static func catalog() -> DescribeCatalog {
        var c = DescribeCatalog()
        c.apps = AppIndex.scan().map { ($0.name, $0.path) }
        c.shortcuts = ScriptRunner.listShortcuts()
        DispatchQueue.main.sync {
            c.layouts = WindowLayouts.shared.layouts.map { $0.name }
            c.profiles = ConfigStore.shared.config.profiles.map { ($0.name, $0.id.uuidString) } + [("All Items", "")]
        }
        c.settings = SystemToggle.allCases.map { ($0.label, $0.rawValue) }
        c.schemes = Set(DeepLinkLibrary.apps.flatMap { DeepLinkLibrary.templates(for: $0) }.compactMap { $0.url.components(separatedBy: ":").first?.lowercased() })
            .subtracting(["file", "javascript"])
        return c
    }

    /// Background queue.
    static func make(_ request: String) -> Result<DescribedAction, Error> {
        let c = catalog()
        // Only Shortcuts that share a word with the request are worth the model's small memory.
        var brief = c
        brief.shortcuts = c.shortcuts.filter { s in s.split(separator: " ").contains { $0.count > 2 && DescribeLogic.mentions(String($0), in: request) } }
        switch AITextService.generateSteps(request, instructions: DescribeLogic.instructions(brief), kinds: DescribeKind.allCases.map { $0.rawValue }) {
        case .failure(let e): return .failure(e)
        case .success(let json):
            guard let a = DescribeLogic.validate(json, request: request, catalog: c) else { return .failure(AITextService.problem("The on-device model gave no usable answer. Try saying it differently.")) }
            return .success(a)
        }
    }

    static func step(_ d: DescribedStep) -> Step? {
        let types: [DescribeKind: StepType] = [
            .openApp: .openApp, .quitApp: .quitApp, .hideApp: .hideApp, .hideOthers: .hideOthers, .openURL: .openURL, .openPath: .openFile, .setting: .systemToggle,
            .keys: .keystroke, .typeText: .typeText, .copyText: .copyText, .notify: .notify, .wait: .delay, .shortcut: .shortcut, .joinMeeting: .joinMeeting,
            .layout: .restoreLayout, .profile: .switchProfile, .shell: .shellScript, .appleScript: .appleScript
        ]
        guard let t = types[d.kind] else { return nil }
        var s = Step(type: t)
        s.appPath = d.appPath
        switch d.kind {
        case .openURL, .openPath, .shortcut, .layout, .profile: s.target = d.value
        case .typeText, .copyText, .notify, .shell, .appleScript: s.text = d.value
        case .wait: s.delaySeconds = d.seconds
        case .setting:
            guard let toggle = SystemToggle(rawValue: d.value) else { return nil }
            s.toggle = toggle
            s.toggleMode = ToggleMode(rawValue: d.mode) ?? .toggle
        case .keys:
            guard let code = KeyNames.table.first(where: { $0.value == d.keyName })?.key else { return nil }
            var flags: NSEvent.ModifierFlags = []
            if d.modifiers.contains("command") { flags.insert(.command) }
            if d.modifiers.contains("option") { flags.insert(.option) }
            if d.modifiers.contains("control") { flags.insert(.control) }
            if d.modifiers.contains("shift") { flags.insert(.shift) }
            s.keyCombo = KeyCombo(keyCode: code, modifiers: flags.rawValue)
        default: break
        }
        return s
    }

    static func node(_ a: DescribedAction) -> MenuNode {
        let steps = a.steps.compactMap { step($0) }
        var n = MenuNode(kind: .action, title: a.title, symbol: steps.first?.type.symbol ?? "bolt", steps: steps)
        // A script nobody has tried yet, or an emptied Trash, should ask before every run.
        n.confirm = a.hasScript || steps.contains { ($0.type == .systemToggle && $0.toggle == .emptyTrash) }
        return n
    }
}

struct DescribeSheet: View {
    var add: (MenuNode) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var request = ""
    @State private var working = false
    @State private var problem = ""
    @State var draft: MenuNode?
    @State var problems: [String] = []
    @State private var readScripts = false

    private var hasScript: Bool { draft?.steps.contains { [.shellScript, .appleScript, .jxa].contains($0.type) } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Describe an Action").font(.title3.weight(.semibold))
            TextField("What should it do?", text: $request, prompt: Text("Open Zoom, hide everything else and remind me in 5 minutes"), axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .disabled(working)
            HStack {
                Text("Worked out on this Mac by Apple’s on-device model. It can be wrong, so check every step.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button(draft == nil ? "Build Steps" : "Try Again") { build() }
                    .disabled(working || request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            if let d = draft { review(d) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add to Menu") {
                    if let d = draft { add(d) }
                    dismiss()
                }
                .disabled(working || draft?.steps.isEmpty != false || (hasScript && !readScripts))
            }
        }
        .padding(20)
        .frame(width: 560)
        .frame(minHeight: 200, maxHeight: 680)
    }

    @ViewBuilder
    private func review(_ d: MenuNode) -> some View {
        if !problems.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Not included").font(.callout.weight(.semibold))
                ForEach(problems, id: \.self) { p in
                    Label(p, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if d.steps.isEmpty {
            Text("None of this can be done with Switchboard’s steps.").foregroundStyle(.secondary)
        } else {
            Form {
                Section("Action") {
                    TextField("Title", text: binding(\.title, ""))
                    Toggle("Ask before running", isOn: binding(\.confirm, true))
                }
                ForEach(Array(d.steps.enumerated()), id: \.element.id) { i, s in
                    Section {
                        if let script = scriptText(s) {
                            Text("Complete script").font(.caption).foregroundStyle(.secondary)
                            Text(ActionDescription.visible(script)).font(.caption.monospaced()).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        StepEditor(step: Binding(get: { draft?.steps.first { $0.id == s.id } ?? s }, set: { v in
                            guard let k = draft?.steps.firstIndex(where: { $0.id == s.id }) else { return }
                            if draft?.steps[k] != v { draft?.steps[k] = v; if scriptText(s) != nil { readScripts = false } }
                        }))
                    } header: {
                        HStack {
                            Label("\(i + 1). \(s.type.label)", systemImage: s.type.symbol)
                            Spacer()
                            Button { draft?.steps.removeAll { $0.id == s.id } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Remove step")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            if hasScript { Toggle("I have read the script. It runs with my rights and nobody has tested it.", isOn: $readScripts) }
        }
    }

    private func scriptText(_ s: Step) -> String? { [.shellScript, .appleScript, .jxa].contains(s.type) ? s.text : nil }

    private func binding<T>(_ path: WritableKeyPath<MenuNode, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { draft?[keyPath: path] ?? fallback }, set: { draft?[keyPath: path] = $0 })
    }

    private func build() {
        let text = String(request.trimmingCharacters(in: .whitespacesAndNewlines).prefix(DescribeLogic.maxRequest))
        working = true
        problem = ""
        draft = nil
        readScripts = false
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Describer.make(text)
            DispatchQueue.main.async {
                working = false
                switch r {
                case .failure(let e): problem = e.localizedDescription
                case .success(let a):
                    problems = a.problems
                    draft = Describer.node(a)
                }
            }
        }
    }
}
