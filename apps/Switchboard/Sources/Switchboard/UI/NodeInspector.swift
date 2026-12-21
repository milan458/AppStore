import AppKit
import SwiftUI

struct NodeInspector: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var state: EditorState
    let barID: UUID

    var body: some View {
        if let id = state.selectedNode, let node = store.node(id) {
            NodeInspectorContent(store: store, state: state, nodeID: id, kind: node.kind)
                .id(id)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "sidebar.right").font(.largeTitle).foregroundStyle(.tertiary)
                Text("Select an item to edit it").foregroundStyle(.secondary)
                PlaceholderCheatSheet()
                    .padding(.top, 20)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct NodeInspectorContent: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var state: EditorState
    let nodeID: UUID
    let kind: NodeKind

    var node: Binding<MenuNode> { store.nodeBinding(nodeID) }

    var body: some View {
        Form {
            switch kind {
            case .separator:
                Section {
                    Text("A separator draws a line between groups of items.").foregroundStyle(.secondary)
                    Toggle("Hidden", isOn: node.isHidden)
                }
            case .header:
                Section("Section Header") {
                    TextField("Title", text: node.title)
                    Toggle("Hidden", isOn: node.isHidden)
                }
            case .submenu:
                Section("Submenu") {
                    TextField("Title", text: node.title)
                    LabeledContent("Icon") { SymbolPickerButton(symbol: node.symbol) }
                    LabeledContent("Icon color") { TintPicker(hex: node.tintHex) }
                    LabeledContent("Custom image") { IconImagePicker(name: node.iconImage) }
                    Toggle("Hidden", isOn: node.isHidden)
                    Button("Open Submenu") {
                        state.path.append(nodeID)
                        state.selectedNode = nil
                    }
                }
            case .action:
                actionSections
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    var actionSections: some View {
        Section("Action") {
            TextField("Title", text: node.title)
            LabeledContent("Icon") { SymbolPickerButton(symbol: node.symbol) }
            LabeledContent("Icon color") { TintPicker(hex: node.tintHex) }
            LabeledContent("Custom image") { IconImagePicker(name: node.iconImage) }
            LabeledContent("Global shortcut") { ShortcutField(combo: node.hotkey) }
            Toggle("Ask before running", isOn: node.confirm)
            Toggle("Hidden from menu (still runs by shortcut, link or search)", isOn: node.isHidden)
        }
        Section("Triggers") {
            TriggersEditor(triggers: node.triggers)
        }
        let steps = node.wrappedValue.steps
        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
            Section {
                StepEditor(step: stepBinding(step.id))
            } header: {
                StepHeader(index: index, count: steps.count, step: step,
                           moveUp: { moveStep(step.id, by: -1) },
                           moveDown: { moveStep(step.id, by: 1) },
                           remove: { removeStep(step.id) },
                           changeType: { t in changeType(step.id, to: t) })
            }
        }
        Section {
            HStack {
                Menu {
                    ForEach(StepCategory.allCases, id: \.self) { cat in
                        Section(cat.rawValue) {
                            ForEach(StepType.allCases.filter { $0.category == cat }) { t in
                                Button {
                                    addStep(t)
                                } label: {
                                    Label(t.label, systemImage: t.symbol)
                                }
                            }
                        }
                    }
                } label: {
                    Label(steps.isEmpty ? "Add First Step" : "Add Step", systemImage: "plus")
                }
                .fixedSize()
                Spacer()
                Button {
                    ActionRunner.shared.run(node: node.wrappedValue)
                } label: {
                    Label("Run", systemImage: "play.fill")
                }
                .disabled(steps.isEmpty)
            }
            if steps.count > 1 {
                HelpText("Steps run in order and stop at the first failure. A step's output is available to later steps as {output}.")
            }
            HStack {
                Text(URLRouter.link(for: node.wrappedValue))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer()
                Button("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(URLRouter.link(for: node.wrappedValue), forType: .string)
                }
                .buttonStyle(.link)
            }
            HelpText("Trigger this action from Raycast, Alfred, Shortcuts, Stream Deck or a terminal (`open \"switchboard://run/…\"`).")
        }
    }

    func stepBinding(_ stepID: UUID) -> Binding<Step> {
        Binding<Step>(
            get: { store.node(nodeID)?.steps.first(where: { $0.id == stepID }) ?? Step(type: .notify) },
            set: { newValue in
                store.updateNode(nodeID) { n in
                    if let i = n.steps.firstIndex(where: { $0.id == stepID }) { n.steps[i] = newValue }
                }
            }
        )
    }

    func addStep(_ t: StepType) {
        store.updateNode(nodeID) { n in
            var s = Step(type: t)
            if t == .shellScript && n.steps.isEmpty { s.text = "echo \"Hello from Switchboard\"" }
            n.steps.append(s)
            if n.symbol.isEmpty { n.symbol = t.symbol }
        }
    }

    func removeStep(_ id: UUID) {
        store.updateNode(nodeID) { n in n.steps.removeAll(where: { $0.id == id }) }
    }

    func moveStep(_ id: UUID, by delta: Int) {
        store.updateNode(nodeID) { n in
            guard let i = n.steps.firstIndex(where: { $0.id == id }) else { return }
            let j = i + delta
            guard j >= 0 && j < n.steps.count else { return }
            n.steps.swapAt(i, j)
        }
    }

    func changeType(_ id: UUID, to t: StepType) {
        store.updateNode(nodeID) { n in
            guard let i = n.steps.firstIndex(where: { $0.id == id }) else { return }
            var s = n.steps[i]
            s.type = t
            if t.producesOutput && s.output == .none && (t == .shellScript || t == .httpRequest) { s.output = .window }
            n.steps[i] = s
        }
    }
}

struct StepHeader: View {
    let index: Int
    let count: Int
    let step: Step
    var moveUp: () -> Void
    var moveDown: () -> Void
    var remove: () -> Void
    var changeType: (StepType) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text("\(index + 1)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.accentColor))
            Menu {
                ForEach(StepCategory.allCases, id: \.self) { cat in
                    Section(cat.rawValue) {
                        ForEach(StepType.allCases.filter { $0.category == cat }) { t in
                            Button(t.label) { changeType(t) }
                        }
                    }
                }
            } label: {
                Label(step.type.label, systemImage: step.type.symbol)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer()
            Button(action: moveUp) { Image(systemName: "arrow.up") }
                .buttonStyle(.borderless)
                .disabled(index == 0)
                .help("Move up")
            Button(action: moveDown) { Image(systemName: "arrow.down") }
                .buttonStyle(.borderless)
                .disabled(index >= count - 1)
                .help("Move down")
            Button(action: remove) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Remove step")
        }
    }
}

struct PlaceholderCheatSheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Placeholders").font(.caption.weight(.semibold))
            Group {
                Text("{clipboard} {date} {time} {datetime} {uuid}")
                Text("{output} — output of the previous step")
                Text("{app} — name of the frontmost app")
                Text("{anything} — asks you when the action runs")
                Text("{name=default} — asks, pre-filled")
            }
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            Text("Work in URLs, paths, text snippets, notifications, HTTP requests and Shortcut input. Scripts get $SB_OUTPUT, $SB_APP and $SB_APP_BUNDLE_ID instead.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 320, alignment: .leading)
    }
}
