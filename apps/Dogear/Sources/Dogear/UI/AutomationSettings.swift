import SwiftUI

/// v1.2 Settings › Automation: filing rules, Rediscover and page change alerts.
struct AutomationSettings: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @ObservedObject private var watcher = PageWatcher.shared
    @AppStorage(Prefs.rediscoverNotify) private var rediscoverNotify = false
    @AppStorage(Prefs.watchNotify) private var watchNotify = true
    @State private var editing: FilingRule?
    @State private var showRun = false
    @State private var denied = false

    var body: some View {
        Form {
            Section {
                if store.rules.isEmpty {
                    Text("No rules yet. For example: when the website is github.com, put the link in Code and tag it #dev.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.rules) { r in row(r) }
                HStack {
                    Button("Add Rule…") { editing = FilingRule() }
                    Button("Run on Existing Bookmarks…") { showRun = true }
                        .disabled(!store.rules.contains { $0.isEnabled })
                }
            } header: {
                Text("Filing rules")
            } footer: {
                Text("Rules run when you save a link, from top to bottom. The first one with a collection decides where it goes; tags add up. A collection you choose yourself always wins. Rules sync to your other Macs.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Rediscover") {
                Toggle("Notify me when this week’s unopened links are picked", isOn: $rediscoverNotify)
                    .onChange(of: rediscoverNotify) { _, on in if on { ask() } }
            }
            Section {
                Toggle("Notify me when a watched page changes", isOn: $watchNotify)
                    .onChange(of: watchNotify) { _, on in if on { ask() } }
                LabeledContent("Watched pages") {
                    Button("\(watcher.states.count)…") {
                        app.ui.searchText = ""
                        app.ui.sidebar = .changes
                        app.showMain()
                    }
                }
                if denied {
                    HStack {
                        Text("Notifications for Savelark are turned off in macOS.").foregroundStyle(.orange)
                        Button("Open Settings") { Notifier.openSystemSettings() }
                    }
                }
            } header: {
                Text("Page changes")
            } footer: {
                Text("Right-click a bookmark to watch it. Savelark visits a page at most once a day, one page at a time, and waits longer when a site has problems. Pages are watched on this Mac only.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { r in RuleEditorSheet(rule: r).environmentObject(store) }
        .sheet(isPresented: $showRun) { RunRulesSheet().environmentObject(store) }
    }

    private func ask() { Notifier.shared.requestPermission { ok in denied = !ok } }

    private func row(_ r: FilingRule) -> some View {
        let index = store.rules.firstIndex { $0.id == r.id } ?? 0
        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { r.isEnabled }, set: { v in var x = r; x.isEnabled = v; store.saveRule(x) }))
                .labelsHidden().controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.displayName).lineLimit(1)
                Text(RuleText.actions(r, store: store)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button { store.moveRules(from: [index], to: index - 1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0).help("Run earlier")
            Button { store.moveRules(from: [index], to: index + 2) } label: { Image(systemName: "chevron.down") }
                .disabled(index >= store.rules.count - 1).help("Run later")
            Button("Edit…") { editing = r }
            Button(role: .destructive) { store.deleteRule(r.id) } label: { Image(systemName: "trash") }.help("Delete rule")
        }
        .buttonStyle(.borderless)
    }
}

@MainActor
enum RuleText {
    static func actions(_ r: FilingRule, store: LibraryStore) -> String {
        var parts: [String] = []
        if let c = r.collectionID { parts.append(store.collection(c).map { "→ \($0.name)" } ?? "→ deleted collection") }
        if !r.tags.isEmpty { parts.append(r.tags.map { "#" + $0 }.joined(separator: " ")) }
        if r.markReadLater { parts.append("Read Later") }
        return parts.isEmpty ? "Does nothing yet" : parts.joined(separator: " · ")
    }

    static func change(_ c: RuleChange, store: LibraryStore) -> String {
        var parts: [String] = []
        if let m = c.moveTo { parts.append("→ " + store.collectionPath(m)) }
        if !c.addTags.isEmpty { parts.append("+ " + c.addTags.map { "#" + $0 }.joined(separator: " ")) }
        if c.readLater { parts.append("Read Later") }
        return parts.joined(separator: " · ")
    }
}

struct RuleEditorSheet: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State var rule: FilingRule

    private var matching: Int { rule.isComplete || rule.conditions.contains { !$0.value.isEmpty } ? store.live.filter { rule.matches($0) }.count : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(store.rules.contains { $0.id == rule.id } ? "Edit Rule" : "New Rule").font(.title2.weight(.semibold))
            Form {
                TextField("Name", text: $rule.name, prompt: Text("Optional"))
                Section {
                    Picker("When a link matches", selection: $rule.matchAll) {
                        Text("all conditions").tag(true)
                        Text("any condition").tag(false)
                    }
                    ForEach($rule.conditions) { $c in
                        HStack {
                            Picker("", selection: $c.field) { ForEach(RuleField.allCases) { f in Text(f.title).tag(f) } }
                                .labelsHidden().fixedSize()
                            Picker("", selection: $c.op) { ForEach(RuleOperator.allCases) { o in Text(o.title).tag(o) } }
                                .labelsHidden().fixedSize()
                            TextField("", text: $c.value, prompt: Text(c.field == .site ? "github.com" : "text")).labelsHidden()
                            Button { rule.conditions.removeAll { $0.id == c.id } } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .disabled(rule.conditions.count < 2)
                                .help("Remove condition")
                        }
                    }
                    Button("Add Condition") { rule.conditions.append(RuleCondition(field: .title, op: .contains)) }
                }
                Section("Then") {
                    Picker("Put it in", selection: $rule.collectionID) {
                        Text("Don’t change").tag(UUID?.none)
                        Divider()
                        ForEach(store.flatCollections, id: \.collection.id) { e in
                            Text(String(repeating: "    ", count: e.depth) + e.collection.name).tag(UUID?.some(e.collection.id))
                        }
                    }
                    LabeledContent("Add tags") { TagEditor(tags: $rule.tags) }
                    Toggle("Mark as Read Later", isOn: $rule.markReadLater)
                }
            }
            .formStyle(.grouped)
            HStack {
                Text(matching == 1 ? "1 saved bookmark matches" : "\(matching) saved bookmarks match").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    store.saveRule(rule)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!rule.isComplete)
            }
        }
        .padding(20)
        .frame(width: 560, height: 540)
    }
}

/// Shows every change first; nothing happens until Apply, and Apply is one undo step.
struct RunRulesSheet: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var moveFiled = false
    @State private var changes: [RuleChange] = []
    @State private var skipped: Set<UUID> = []

    var body: some View {
        let chosen = changes.filter { !skipped.contains($0.id) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Run Rules on Existing Bookmarks").font(.title2.weight(.semibold))
            Toggle("Also move bookmarks that are already in a collection", isOn: $moveFiled)
                .onChange(of: moveFiled) { _, _ in refresh() }
            if changes.isEmpty {
                EmptyStateView(symbol: "checkmark.seal", title: "Nothing to change", message: "Every bookmark already looks the way your rules want it.")
            } else {
                List(changes) { c in
                    HStack(spacing: 10) {
                        Toggle("", isOn: Binding(get: { !skipped.contains(c.id) },
                                                 set: { on in if on { skipped.remove(c.id) } else { skipped.insert(c.id) } }))
                            .labelsHidden()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.bookmark(c.id)?.displayTitle ?? "").lineLimit(1)
                            Text(RuleText.change(c, store: store)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Text(c.ruleNames.joined(separator: ", ")).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                .listStyle(.inset)
            }
            HStack {
                Text("Edit › Undo in the main window puts everything back.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(chosen.count == 1 ? "Change 1 Bookmark" : "Change \(chosen.count) Bookmarks") {
                    store.applyRuleChanges(chosen)
                    dismiss()
                    Toast.show(chosen.count == 1 ? "Changed 1 bookmark" : "Changed \(chosen.count) bookmarks")
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 600, height: 500)
        .onAppear(perform: refresh)
    }

    private func refresh() {
        changes = store.previewRules(moveFiled: moveFiled)
        skipped = []
    }
}
