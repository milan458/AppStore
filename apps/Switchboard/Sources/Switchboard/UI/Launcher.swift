import AppKit
import SwiftUI

struct LauncherEntry: Identifiable {
    let id: UUID
    let title: String
    let subtitle: String
    let symbol: String
    let tintHex: String
    let hotkey: KeyCombo?
    let run: () -> Void
    /// v1.1: show this file's icon (apps) instead of a symbol.
    var iconPath: String? = nil
    /// v1.1: apps, settings panes and the calculator — only listed when searching.
    var isExtra: Bool = false
    /// v1.2: longer text to look in (clipboard entries, bookmark addresses). Plain word search, no fuzzy matching.
    var searchText: String? = nil
    /// v1.2: the clipboard entry behind this row, for ⌘⌫.
    var clipboardID: UUID? = nil
}

/// What the search panel looks through.
enum LauncherScope {
    case all, clipboard, bookmarks
    var placeholder: String {
        switch self {
        case .all: return "Search actions, apps, settings…"
        case .clipboard: return "Search what you copied…"
        case .bookmarks: return "Search Savelark bookmarks…"
        }
    }
}

final class LauncherModel: ObservableObject {
    @Published var query: String = "" {
        didSet { if oldValue != query { selected = 0 } }
    }
    @Published var selected: Int = 0
    @Published var scope: LauncherScope = .all
    var entries: [LauncherEntry] = []

    /// Stable id for the calculator row so selection and scrolling work.
    static let calculatorID = UUID()

    var results: [LauncherEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        if scope != .all {
            let words = q.lowercased().split(separator: " ")
            return Array(entries.filter { e in
                let hay = (e.title + " " + e.subtitle + " " + (e.searchText ?? "")).lowercased()
                return words.allSatisfy { hay.contains($0) }
            }.prefix(200))
        }
        if q.isEmpty { return entries.filter { !$0.isExtra } }
        var out: [LauncherEntry] = []
        if ConfigStore.shared.config.settings.launcherCalculator, let v = Calculator.evaluate(q) {
            let text = Calculator.format(v)
            out.append(LauncherEntry(id: LauncherModel.calculatorID, title: "= " + text, subtitle: "Calculator · ↩ copies the result",
                                     symbol: "function", tintHex: "", hotkey: nil,
                                     run: { KeySender.copy(text); HUD.shared.show(symbol: "doc.on.clipboard", text: "Copied \(text)") }))
        }
        var scored: [(Int, LauncherEntry)] = []
        for e in entries {
            if let text = e.searchText {
                // Words anywhere in the text, below title matches of actions.
                let words = q.lowercased().split(separator: " ")
                let title = e.title.lowercased(), hay = title + " " + text.lowercased() + " " + e.subtitle.lowercased()
                if words.allSatisfy({ hay.contains($0) }) { scored.append((title.hasPrefix(q.lowercased()) ? 700 : (title.contains(q.lowercased()) ? 480 : 250), e)) }
                continue
            }
            let s1 = LauncherModel.score(q, e.title)
            let s2 = LauncherModel.score(q, e.subtitle).map { $0 / 3 }
            if var best = [s1, s2].compactMap({ $0 }).max() {
                if e.isExtra { best -= 60 }
                scored.append((best, e))
            }
        }
        out += scored.sorted { $0.0 > $1.0 }.prefix(100).map { $0.1 }
        return out
    }

    static func score(_ query: String, _ text: String) -> Int? {
        let t = text.lowercased()
        let q = query.lowercased()
        if t.isEmpty { return nil }
        if t.hasPrefix(q) { return 1000 - t.count }
        if t.contains(" " + q) { return 800 - t.count }
        if t.contains(q) { return 600 - t.count }
        var idx = t.startIndex
        var gaps = 0
        for ch in q where ch != " " {
            guard let r = t[idx...].firstIndex(of: ch) else { return nil }
            gaps += t.distance(from: idx, to: r)
            idx = t.index(after: r)
        }
        return 300 - gaps
    }

    private func clipboardEntries() -> [LauncherEntry] {
        let ago = RelativeDateTimeFormatter()
        ago.unitsStyle = .short
        return ClipboardHistory.shared.entries.map { c in
            LauncherEntry(id: c.id, title: ClipboardRules.preview(c.text), subtitle: "Clipboard · " + (c.appName.isEmpty ? "" : c.appName + " · ") + ago.localizedString(for: c.copiedAt, relativeTo: Date()),
                          symbol: "doc.on.clipboard", tintHex: "", hotkey: nil, run: { ClipboardHistory.shared.use(c) },
                          isExtra: true, searchText: String(c.text.prefix(5_000)), clipboardID: c.id)
        }
    }

    private func bookmarkEntries() -> [LauncherEntry] {
        guard ConfigStore.shared.config.settings.launcherBookmarks, let lib = DogearBridge.shared.library else { return [] }
        let names = Dictionary(lib.collections.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return lib.bookmarks.sorted { ($0.isPinned ? 0 : 1) < ($1.isPinned ? 0 : 1) }.map { b in
            let place = ["Savelark", b.collectionID.flatMap { names[$0] }, b.url.host].compactMap { $0 }.joined(separator: " · ")
            return LauncherEntry(id: b.id, title: b.title, subtitle: place, symbol: "bookmark", tintHex: "", hotkey: nil,
                                 run: { NSWorkspace.shared.open(b.url) }, isExtra: true, searchText: b.url.absoluteString + " " + b.tags.joined(separator: " "))
        }
    }

    func rebuild() {
        if scope == .clipboard { entries = clipboardEntries(); return }
        if scope == .bookmarks { entries = bookmarkEntries(); return }
        var list: [LauncherEntry] = []
        for bar in ConfigStore.shared.config.bars {
            for node in bar.nodes.allNodes() where node.kind == .action && !node.steps.isEmpty && node.isAvailableHere {
                let path = ([bar.name] + (bar.nodes.pathTitles(to: node.id) ?? [])).joined(separator: " › ")
                let n = node
                list.append(LauncherEntry(id: node.id, title: node.title, subtitle: path,
                                          symbol: node.symbol.isEmpty ? (node.steps.first?.type.symbol ?? "bolt") : node.symbol,
                                          tintHex: node.tintHex, hotkey: node.hotkey,
                                          run: { ActionRunner.shared.run(node: n) }))
            }
        }
        list.append(LauncherEntry(id: UUID(), title: "Open LagoonBar Editor", subtitle: "LagoonBar", symbol: "switch.2", tintHex: "", hotkey: nil,
                                  run: { EditorWindowController.shared.show(selecting: nil) }))
        let config = ConfigStore.shared.config
        if config.settings.clipboard.enabled {
            list.append(LauncherEntry(id: UUID(), title: "Clipboard History", subtitle: "LagoonBar", symbol: "clock.arrow.circlepath", tintHex: "", hotkey: nil,
                                      run: { LauncherController.shared.show(scope: .clipboard) }))
        }
        if let m = MeetingService.shared.joinable, let link = m.link {
            list.insert(LauncherEntry(id: UUID(), title: "Join \(m.title)", subtitle: "\(link.provider) · \(MeetingLogic.countdown(to: m.start, end: m.end, now: Date()))", symbol: "video", tintHex: "", hotkey: nil,
                                      run: { MeetingService.shared.join(m) }), at: 0)
        }
        let bookmarks = bookmarkEntries()
        if !bookmarks.isEmpty {
            list.append(LauncherEntry(id: UUID(), title: "Savelark Bookmarks", subtitle: "LagoonBar", symbol: "bookmark", tintHex: "", hotkey: nil,
                                      run: { LauncherController.shared.show(scope: .bookmarks) }))
        }
        list += bookmarks + clipboardEntries()
        for p in config.profiles {
            let id = p.id
            list.append(LauncherEntry(id: UUID(), title: "Switch to Profile: \(p.name)", subtitle: "LagoonBar · Profile", symbol: p.symbol, tintHex: "", hotkey: p.hotkey,
                                      run: { ProfileManager.shared.activate(id) }, isExtra: true))
        }
        if config.settings.launcherSettingsPanes {
            for pane in SettingsPanes.all {
                let url = SettingsPanes.url(pane.id)
                list.append(LauncherEntry(id: UUID(), title: pane.name, subtitle: "System Settings", symbol: pane.symbol, tintHex: "", hotkey: nil,
                                          run: { if let u = URL(string: url) { NSWorkspace.shared.open(u) } }, isExtra: true))
            }
        }
        if config.settings.launcherApps {
            for app in AppIndex.shared.apps {
                let path = app.path
                list.append(LauncherEntry(id: UUID(), title: app.name, subtitle: "Application", symbol: "app", tintHex: "", hotkey: nil,
                                          run: {
                                              let cfg = NSWorkspace.OpenConfiguration()
                                              cfg.activates = true
                                              NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: cfg, completionHandler: nil)
                                          }, iconPath: path, isExtra: true))
            }
            AppIndex.shared.refreshIfNeeded { [weak self] in
                guard let self = self, LauncherController.shared.isVisible, self.scope == .all else { return }
                let q = self.query
                self.rebuild()
                self.query = q
                self.objectWillChange.send()
            }
        }
        list.append(LauncherEntry(id: UUID(), title: "Refresh Live Items", subtitle: "LagoonBar", symbol: "arrow.clockwise", tintHex: "", hotkey: nil,
                                  run: { LiveScriptManager.shared.refreshAll() }))
        entries = list
    }

    func move(_ delta: Int) {
        let count = results.count
        if count == 0 { return }
        selected = max(0, min(count - 1, selected + delta))
    }
}

final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) {
        LauncherController.shared.close()
    }
}

final class LauncherController: NSObject, NSWindowDelegate {
    static let shared = LauncherController()
    let model = LauncherModel()
    private var panel: LauncherPanel?
    weak var searchField: NSTextField?

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() {
        if isVisible { close() } else { show() }
    }

    /// ⌘⌫ in the clipboard list forgets the selected entry.
    func deleteSelected() -> Bool {
        let results = model.results
        guard model.selected < results.count, let id = results[model.selected].clipboardID else { return false }
        ClipboardHistory.shared.remove(id)
        model.rebuild()
        model.selected = max(0, min(model.selected, model.results.count - 1))
        model.objectWillChange.send()
        return true
    }

    func show(scope: LauncherScope = .all) {
        guard LicenseCenter.shared.isUnlocked else { LicenseCenter.showPage(); return }
        model.scope = scope
        searchField?.placeholderString = scope.placeholder
        model.rebuild()
        model.query = ""
        model.selected = 0
        if panel == nil {
            let p = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
                                  styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.standardWindowButton(.closeButton)?.isHidden = true
            p.standardWindowButton(.miniaturizeButton)?.isHidden = true
            p.standardWindowButton(.zoomButton)?.isHidden = true
            p.isMovableByWindowBackground = true
            p.level = .modalPanel
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            p.isOpaque = false
            p.backgroundColor = .clear
            p.contentView = NSHostingView(rootView: LauncherView(model: model))
            p.delegate = self
            panel = p
        }
        guard let p = panel else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            let size = p.frame.size
            p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.minY + vf.height * 0.62 - size.height / 2))
        }
        p.makeKeyAndOrderFront(nil)
        if let f = searchField { p.makeFirstResponder(f) }
    }

    func close() {
        panel?.orderOut(nil)
    }

    func runSelected() {
        let results = model.results
        guard model.selected >= 0 && model.selected < results.count else { return }
        run(results[model.selected])
    }

    func run(_ entry: LauncherEntry) {
        close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { entry.run() }
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

struct LauncherSearchField: NSViewRepresentable {
    @Binding var text: String
    var onMove: (Int) -> Void
    var onSubmit: () -> Void
    var onCancel: () -> Void

    func makeNSView(context: Context) -> NSTextField {
        let tf = NSTextField()
        tf.isBordered = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = NSFont.systemFont(ofSize: 22, weight: .regular)
        tf.placeholderString = LauncherController.shared.model.scope.placeholder
        tf.delegate = context.coordinator
        tf.cell?.usesSingleLineMode = true
        tf.cell?.wraps = false
        LauncherController.shared.searchField = tf
        DispatchQueue.main.async { tf.window?.makeFirstResponder(tf) }
        return tf
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text { nsView.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: LauncherSearchField
        init(_ p: LauncherSearchField) { parent = p }

        func controlTextDidChange(_ obj: Notification) {
            if let tf = obj.object as? NSTextField { parent.text = tf.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.moveUp(_:)) { parent.onMove(-1); return true }
            if commandSelector == #selector(NSResponder.moveDown(_:)) { parent.onMove(1); return true }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) { parent.onSubmit(); return true }
            if commandSelector == #selector(NSResponder.deleteToBeginningOfLine(_:)) && parent.text.isEmpty { return LauncherController.shared.deleteSelected() }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) { parent.onCancel(); return true }
            return false
        }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct LauncherView: View {
    @ObservedObject var model: LauncherModel

    var body: some View {
        let results = model.results
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
                LauncherSearchField(text: $model.query,
                                    onMove: { model.move($0) },
                                    onSubmit: { LauncherController.shared.runSelected() },
                                    onCancel: {
                                        if model.query.isEmpty { LauncherController.shared.close() } else { model.query = "" }
                                    })
                .frame(height: 30)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
            Divider()
            if results.isEmpty {
                VStack(spacing: 6) {
                    Text(model.scope == .clipboard ? (model.query.isEmpty ? "Nothing copied yet" : "No matching copies") : "Nothing found").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { idx, entry in
                                LauncherRow(entry: entry, selected: idx == model.selected)
                                    .id(entry.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { LauncherController.shared.run(entry) }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: model.selected) { _, newValue in
                        if newValue < results.count {
                            proxy.scrollTo(results[newValue].id)
                        }
                    }
                }
            }
            Divider()
            HStack(spacing: 14) {
                Text("↑↓ Navigate")
                Text(model.scope == .clipboard ? "↩ Copy" : (model.scope == .bookmarks ? "↩ Open" : "↩ Run"))
                if model.scope == .clipboard { Text("⌘⌫ Forget") }
                Text("⎋ Close")
                Spacer()
                Text(model.query.isEmpty && model.scope == .all ? "\(results.count) actions" : "\(results.count) results")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        }
        .frame(width: 640, height: 420)
        .background(VisualEffectBackground())
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct LauncherRow: View {
    let entry: LauncherEntry
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let path = entry.iconPath {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                        .resizable()
                        .frame(width: 24, height: 24)
                } else {
                    SymbolView(name: entry.symbol, tintHex: entry.tintHex, size: 15)
                }
            }
            .frame(width: 26, height: 26)
            .background(RoundedRectangle(cornerRadius: 6).fill(entry.iconPath == nil ? Color.secondary.opacity(0.12) : Color.clear))
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title).font(.body.weight(.medium)).lineLimit(1)
                Text(entry.subtitle).font(.caption).foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary).lineLimit(1)
            }
            Spacer()
            if let hk = entry.hotkey {
                Text(hk.displayString).font(.caption.monospaced()).foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor : Color.clear))
    }
}
