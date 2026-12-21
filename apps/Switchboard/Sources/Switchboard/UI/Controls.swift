import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shortcut recorder

final class RecorderNSView: NSView {
    var combo: KeyCombo? { didSet { needsDisplay = true } }
    var onChange: ((KeyCombo?) -> Void)?
    var requireModifier = true
    var placeholder = "Record Shortcut"
    private(set) var recording = false {
        didSet {
            needsDisplay = true
            if oldValue != recording { HotkeyCenter.shared.isRecording = recording }
        }
    }

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 150, height: 24) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil && recording { recording = false }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        recording = true
    }

    override func resignFirstResponder() -> Bool {
        recording = false
        return true
    }

    private func finish() {
        recording = false
        window?.makeFirstResponder(nil)
    }

    override func keyDown(with event: NSEvent) {
        guard recording else {
            super.keyDown(with: event)
            return
        }
        let code = Int(event.keyCode)
        let mods = event.modifierFlags.intersection(KeyCombo.relevantMask)
        let plain = mods.subtracting(.function).isEmpty
        if code == 53 && plain {   // Escape cancels
            finish()
            return
        }
        if (code == 51 || code == 117) && plain {   // Delete clears
            combo = nil
            onChange?(nil)
            finish()
            return
        }
        var flags = mods
        if !KeyNames.isFunctionKey(code) { flags.remove(.function) }
        let c = KeyCombo(keyCode: code, modifiers: flags.rawValue)
        if requireModifier && !c.hasPrimaryModifier && !KeyNames.isFunctionKey(code) {
            NSSound.beep()
            return
        }
        combo = c
        onChange?(c)
        finish()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if recording && event.type == .keyDown {
            keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        (recording ? NSColor.controlAccentColor.withAlphaComponent(0.15) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = 1
        path.stroke()
        let text: String
        let color: NSColor
        if recording {
            text = "Type shortcut…"
            color = .controlAccentColor
        } else if let c = combo {
            text = c.displayString
            color = .labelColor
        } else {
            text = placeholder
            color = .secondaryLabelColor
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: color]
        let s = NSAttributedString(string: text, attributes: attrs)
        let size = s.size()
        s.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}

struct ShortcutRecorderRepresentable: NSViewRepresentable {
    @Binding var combo: KeyCombo?
    var requireModifier: Bool
    var placeholder: String

    func makeNSView(context: Context) -> RecorderNSView {
        let v = RecorderNSView()
        v.combo = combo
        v.requireModifier = requireModifier
        v.placeholder = placeholder
        v.onChange = { c in context.coordinator.parent.combo = c }
        return v
    }

    func updateNSView(_ nsView: RecorderNSView, context: Context) {
        context.coordinator.parent = self
        if nsView.combo != combo { nsView.combo = combo }
        nsView.requireModifier = requireModifier
        nsView.placeholder = placeholder
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator {
        var parent: ShortcutRecorderRepresentable
        init(_ p: ShortcutRecorderRepresentable) { parent = p }
    }
}

struct ShortcutField: View {
    @Binding var combo: KeyCombo?
    var requireModifier: Bool = true
    var placeholder: String = "Record Shortcut"

    var body: some View {
        HStack(spacing: 6) {
            ShortcutRecorderRepresentable(combo: $combo, requireModifier: requireModifier, placeholder: placeholder)
                .frame(width: 160, height: 24)
            if combo != nil {
                Button {
                    combo = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Clear shortcut")
            }
        }
    }
}

// MARK: - Code editor (no smart quotes)

struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    var monospaced: Bool = true
    /// v1.1: basic syntax coloring.
    var language: CodeLanguage = .none

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.borderType = .bezelBorder
        scroll.hasVerticalScroller = true
        if let tv = scroll.documentView as? NSTextView {
            tv.isAutomaticQuoteSubstitutionEnabled = false
            tv.isAutomaticDashSubstitutionEnabled = false
            tv.isAutomaticTextReplacementEnabled = false
            tv.isAutomaticSpellingCorrectionEnabled = false
            tv.isContinuousSpellCheckingEnabled = false
            tv.isGrammarCheckingEnabled = false
            tv.isRichText = false
            tv.allowsUndo = true
            tv.usesFindBar = true
            tv.font = monospaced ? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular) : NSFont.systemFont(ofSize: 13)
            tv.textContainerInset = NSSize(width: 4, height: 6)
            tv.string = text
            tv.delegate = context.coordinator
            context.coordinator.language = language
            if let storage = tv.textStorage { SyntaxHighlighter.apply(to: storage, language: language) }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? NSTextView else { return }
        var recolor = false
        if tv.string != text {
            tv.string = text
            recolor = true
        }
        if context.coordinator.language != language {
            context.coordinator.language = language
            recolor = true
        }
        if recolor, let storage = tv.textStorage { SyntaxHighlighter.apply(to: storage, language: language) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeEditor
        var language: CodeLanguage = .none
        init(_ p: CodeEditor) { parent = p }
        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if language != .none, let storage = tv.textStorage {
                SyntaxHighlighter.apply(to: storage, language: language)
            }
            parent.text = tv.string
        }
    }
}

// MARK: - SF Symbol picker

struct SymbolView: View {
    let name: String
    var tintHex: String = ""
    var size: CGFloat = 14

    var body: some View {
        if let img = SymbolImage.make(name, tintHex: tintHex, pointSize: size) {
            Image(nsImage: img)
                .renderingMode(NSColor(hex: tintHex) == nil ? .template : .original)
        } else {
            Image(systemName: "questionmark.square.dashed")
        }
    }
}

struct SymbolPickerButton: View {
    @Binding var symbol: String
    var allowNone: Bool = true
    @State private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            HStack(spacing: 6) {
                if symbol.isEmpty {
                    Text("None").foregroundStyle(.secondary)
                } else {
                    Image(systemName: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) == nil ? "questionmark.square.dashed" : symbol)
                        .frame(width: 18)
                    Text(symbol).lineLimit(1).foregroundStyle(.secondary).font(.caption)
                }
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            SymbolPickerGrid(symbol: $symbol, allowNone: allowNone, dismiss: { showing = false })
        }
    }
}

struct SymbolPickerGrid: View {
    @Binding var symbol: String
    var allowNone: Bool
    var dismiss: () -> Void
    @State private var query = ""

    var filtered: [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return SymbolCatalog.names }
        return SymbolCatalog.names.filter { $0.contains(q) }
    }

    var customValid: Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return !q.isEmpty && NSImage(systemSymbolName: q, accessibilityDescription: nil) != nil && !SymbolCatalog.names.contains(q)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Search or type any SF Symbol name", text: $query)
                    .textFieldStyle(.roundedBorder)
                if allowNone {
                    Button("None") { symbol = ""; dismiss() }
                }
            }
            if customValid {
                Button {
                    symbol = query.trimmingCharacters(in: .whitespaces)
                    dismiss()
                } label: {
                    Label("Use “\(query)”", systemImage: query.trimmingCharacters(in: .whitespaces))
                }
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 4), count: 9), spacing: 4) {
                    ForEach(filtered, id: \.self) { name in
                        Button {
                            symbol = name
                            dismiss()
                        } label: {
                            Image(systemName: name)
                                .font(.system(size: 15))
                                .frame(width: 32, height: 32)
                                .background(RoundedRectangle(cornerRadius: 6).fill(name == symbol ? Color.accentColor.opacity(0.25) : Color.clear))
                        }
                        .buttonStyle(.plain)
                        .help(name)
                    }
                }
            }
            .frame(height: 260)
            Text("Tip: any name from Apple's SF Symbols app works.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(width: 360)
    }
}

// MARK: - Color

struct TintPicker: View {
    @Binding var hex: String

    var body: some View {
        HStack(spacing: 8) {
            ColorPicker("", selection: Binding<Color>(
                get: { Color(nsColor: NSColor(hex: hex) ?? NSColor.labelColor) },
                set: { hex = NSColor($0).hexString }
            ), supportsOpacity: false)
            .labelsHidden()
            if hex.isEmpty {
                Text("Automatic").foregroundStyle(.secondary).font(.caption)
            } else {
                Button("Reset") { hex = "" }.buttonStyle(.link)
            }
        }
    }
}

// MARK: - Paths & apps

enum Panels {
    static func choosePath(directories: Bool, files: Bool, startAt: String? = nil) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directories
        panel.canChooseFiles = files
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        if let s = startAt, !s.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: ScriptRunner.expandPath(s))
        }
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    static func chooseApp() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [UTType.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    static func abbreviate(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}

struct PathField: View {
    let label: String
    @Binding var path: String
    var directories: Bool = true
    var files: Bool = true
    var placeholder: String = "~/path/to/item"

    var body: some View {
        HStack {
            TextField(label, text: $path, prompt: Text(placeholder))
            Button("Choose…") {
                if let p = Panels.choosePath(directories: directories, files: files, startAt: path) {
                    path = Panels.abbreviate(p)
                }
            }
        }
    }
}

struct AppPickerField: View {
    let label: String
    @Binding var path: String
    var emptyLabel: String = "None"

    var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleURL != nil && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    var body: some View {
        LabeledContent(label) {
            HStack(spacing: 6) {
                if path.isEmpty {
                    Text(emptyLabel).foregroundStyle(.secondary)
                } else {
                    Image(nsImage: AppInfo.icon(forPath: ScriptRunner.expandPath(path)))
                        .resizable()
                        .frame(width: 18, height: 18)
                    Text(AppInfo.displayName(forPath: ScriptRunner.expandPath(path))).lineLimit(1)
                }
                Spacer(minLength: 4)
                Menu {
                    Button("Choose from Applications…") {
                        if let p = Panels.chooseApp() { path = p }
                    }
                    Divider()
                    ForEach(runningApps, id: \.processIdentifier) { app in
                        Button(app.localizedName ?? "App") {
                            if let u = app.bundleURL { path = u.path }
                        }
                    }
                    if !path.isEmpty {
                        Divider()
                        Button("Clear (\(emptyLabel))") { path = "" }
                    }
                } label: {
                    Text("Choose")
                }
                .fixedSize()
            }
        }
    }
}

final class ShortcutsCache: ObservableObject {
    static let shared = ShortcutsCache()
    @Published var names: [String] = []
    @Published var loading = false

    func load(force: Bool = false) {
        if loading || (!names.isEmpty && !force) { return }
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let list = ScriptRunner.listShortcuts()
            DispatchQueue.main.async {
                self.names = list
                self.loading = false
            }
        }
    }
}

struct ShortcutNameField: View {
    @Binding var name: String
    @ObservedObject var cache = ShortcutsCache.shared

    var body: some View {
        HStack {
            TextField("Shortcut", text: $name, prompt: Text("Shortcut name"))
            Menu {
                if cache.loading {
                    Text("Loading…")
                } else if cache.names.isEmpty {
                    Text("No shortcuts found")
                }
                ForEach(cache.names, id: \.self) { n in
                    Button(n) { name = n }
                }
                Divider()
                Button("Reload List") { cache.load(force: true) }
                Button("Open Shortcuts App") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
                }
            } label: {
                Text("Choose")
            }
            .fixedSize()
        }
        .onAppear { cache.load() }
    }
}

struct HelpText: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
