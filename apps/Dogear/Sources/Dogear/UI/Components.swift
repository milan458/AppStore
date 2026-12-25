import AppKit
import SwiftUI

/// A coloured tag capsule.
struct TagChip: View {
    @EnvironmentObject var store: LibraryStore
    let tag: String
    var removable = false
    var onRemove: (() -> Void)?

    var body: some View {
        let color = store.tagColor(tag)?.color ?? Color.secondary
        HStack(spacing: 3) {
            Text("#" + tag)
                .lineLimit(1)
            if removable {
                Button {
                    onRemove?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                }
                .buttonStyle(.plain)
                .help("Remove tag")
            }
        }
        .font(.caption)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .foregroundStyle(store.tagColor(tag) == nil ? Color.secondary : color)
        .background(color.opacity(0.14), in: Capsule())
    }
}

/// Simple flow layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 10_000
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Token-style tag editor with autocomplete from existing tags.
struct TagEditor: View {
    @EnvironmentObject var store: LibraryStore
    @Binding var tags: [String]
    var placeholder = "Add tags…"
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var suggestions: [String] {
        let d = draft.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "#", with: "")
        guard !d.isEmpty else { return [] }
        let existing = Set(tags.map { $0.lowercased() })
        return store.tagCounts
            .filter { !existing.contains($0.name.lowercased()) && $0.name.lowercased().contains(d) }
            .sorted { a, b in
                let ap = a.name.lowercased().hasPrefix(d)
                let bp = b.name.lowercased().hasPrefix(d)
                if ap != bp { return ap }
                return a.count > b.count
            }
            .prefix(6)
            .map { $0.name }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !tags.isEmpty {
                FlowLayout(spacing: 4) {
                    ForEach(tags, id: \.self) { t in
                        TagChip(tag: t, removable: true) {
                            tags.removeAll { $0 == t }
                        }
                    }
                }
            }
            TextField("", text: $draft, prompt: Text(placeholder))
                .labelsHidden()
                .accessibilityLabel(placeholder)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { commitDraft() }
                .onChange(of: draft) { _, newValue in
                    if newValue.contains(",") { commitDraft() }
                }
            if focused && !suggestions.isEmpty {
                HStack(spacing: 4) {
                    ForEach(suggestions, id: \.self) { s in
                        Button("#" + s) {
                            add(s)
                            draft = ""
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                    }
                }
            }
        }
    }

    private func commitDraft() {
        let parts = draft.split(separator: ",").map { String($0) }
        for p in parts { add(p) }
        draft = ""
    }

    private func add(_ raw: String) {
        let t = store.cleanTag(raw)
        if t.isEmpty { return }
        if tags.contains(where: { $0.lowercased() == t.lowercased() }) { return }
        // Reuse the existing spelling of a known tag.
        if let known = store.tagCounts.first(where: { $0.name.lowercased() == t.lowercased() }) {
            tags.append(known.name)
        } else {
            tags.append(t)
        }
    }
}

/// Picker for a collection (or Unsorted), indented by depth.
struct CollectionPicker: View {
    @EnvironmentObject var store: LibraryStore
    var title = "Collection"
    @Binding var selection: UUID?

    var body: some View {
        Picker(title, selection: $selection) {
            Label("Unsorted", systemImage: "tray").tag(UUID?.none)
            if !store.flatCollections.isEmpty {
                Divider()
            }
            ForEach(store.flatCollections, id: \.collection.id) { entry in
                Text(String(repeating: "    ", count: entry.depth) + entry.collection.name)
                    .tag(UUID?.some(entry.collection.id))
            }
        }
    }
}

/// Icon for a collection in its colour.
struct CollectionIcon: View {
    let collection: BookmarkCollection
    var body: some View {
        Image(systemName: collection.symbol)
            .foregroundStyle(collection.color.color)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.title3.weight(.semibold))
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            if let t = actionTitle, let a = action {
                Button(t, action: a)
                    .controlSize(.large)
                    .padding(.top, 4)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Records a global shortcut: click, then press the keys.
struct ShortcutRecorder: View {
    let action: HotKeyAction
    @State private var shortcut: Shortcut?
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Type shortcut…" : (shortcut?.display ?? "Not set"))
                    .frame(minWidth: 110)
                    .monospacedDigit()
            }
            .buttonStyle(.bordered)
            .tint(recording ? Color.accentColor : nil)
            if shortcut != nil && !recording {
                Button {
                    HotKeyCenter.shared.setShortcut(nil, for: action)
                    shortcut = nil
                    AppState.shared.registerHotKeys()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear shortcut")
            }
            if shortcut != action.defaultShortcut && !recording {
                Button("Reset") {
                    HotKeyCenter.shared.setShortcut(action.defaultShortcut, for: action)
                    shortcut = action.defaultShortcut
                    AppState.shared.registerHotKeys()
                }
                .buttonStyle(.link)
            }
        }
        .onAppear { shortcut = HotKeyCenter.shared.shortcut(for: action) }
        .onDisappear { if recording { stop() } }
    }

    private func start() {
        recording = true
        HotKeyCenter.shared.suspend()
        let act = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let code = Int(event.keyCode)
            if code == 53 { // escape cancels
                Task { @MainActor in stop() }
                return nil
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let mods = Shortcut.carbonModifiers(flags)
            let hasModifier = flags.contains(.command) || flags.contains(.control) || flags.contains(.option)
            let isFunctionKey = (96...122).contains(code)
            if !hasModifier && !isFunctionKey {
                NSSound.beep()
                return nil
            }
            let s = Shortcut(keyCode: UInt32(event.keyCode), modifiers: mods, keyLabel: Shortcut.label(for: event))
            Task { @MainActor in
                HotKeyCenter.shared.setShortcut(s, for: act)
                shortcut = s
                stop()
            }
            return nil
        }
    }

    private func stop() {
        recording = false
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        HotKeyCenter.shared.resume()
        AppState.shared.registerHotKeys()
    }
}

/// Settings-style row label + content.
struct FormRow<Content: View>: View {
    let label: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        LabeledContent(label) { content() }
    }
}

/// v1.1: picks a browser (and, for Chromium browsers, a profile) for open-with rules. "" = default.
struct BrowserTargetPicker: View {
    var title: String
    @Binding var selection: String

    private struct Option: Identifiable {
        var id: String { value }
        var value: String
        var label: String
        var indent: Bool
    }

    private var options: [Option] {
        var out: [Option] = []
        for app in InstalledBrowsers.list {
            out.append(Option(value: BrowserTarget(appURL: app).encoded, label: BrowserBridge.appName(app), indent: false))
            let profiles = BrowserBridge.profiles(for: app)
            for p in profiles where profiles.count > 1 {
                out.append(Option(value: BrowserTarget(appURL: app, profile: p.dir).encoded,
                                  label: BrowserBridge.appName(app) + " – " + p.name, indent: true))
            }
        }
        // Keep a rule that points at a browser that is not installed (any more) selectable.
        if !selection.isEmpty, !out.contains(where: { $0.value == selection }), let t = BrowserTarget(encoded: selection) {
            out.append(Option(value: selection, label: t.displayName + " (not found)", indent: false))
        }
        return out
    }

    var body: some View {
        Picker(title, selection: $selection) {
            Text("Default browser").tag("")
            Divider()
            ForEach(options) { o in
                Text((o.indent ? "    " : "") + o.label).tag(o.value)
            }
        }
    }
}
