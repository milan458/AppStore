import AppKit
import ApplicationServices
import SwiftUI
import Carbon.HIToolbox

struct ClipEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var date = Date()
    var pinned = false
    var sourceApp = ""
}

/// Watches the general pasteboard and keeps a text history.
@MainActor
final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()
    static let fileName = "clipboard.json"

    @Published private(set) var entries: [ClipEntry] = []
    private var lastChange: Int
    private var skipChange: Int?
    private var timer: Timer?
    private let saver = Debouncer(delay: 1.0)

    private init() {
        entries = Persistence.load([ClipEntry].self, from: ClipboardStore.fileName) ?? []
        lastChange = NSPasteboard.general.changeCount
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.poll()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func ignoreNextChange() {
        skipChange = NSPasteboard.general.changeCount
        lastChange = NSPasteboard.general.changeCount
    }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        // Only record history while a Clipboard widget is in an enabled dock.
        guard HarborStore.shared.hasWidget(.clipboard) else { return }
        if skipChange == pb.changeCount { return }
        let settings = HarborStore.shared.widgets
        let types = pb.types ?? []
        if settings.clipboardIgnoreConcealed {
            let concealed = types.contains { t in
                t.rawValue == "org.nspasteboard.ConcealedType" || t.rawValue == "org.nspasteboard.TransientType"
                    || t.rawValue == "com.agilebits.onepassword"
            }
            if concealed { return }
        }
        var text: String?
        if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = s
        } else if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            text = urls.map { $0.path }.joined(separator: "\n")
        }
        guard let value = text else { return }
        let source = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
        if let existing = entries.firstIndex(where: { $0.text == value }) {
            var entry = entries.remove(at: existing)
            entry.date = Date()
            entries.insert(entry, at: 0)
        } else {
            entries.insert(ClipEntry(text: String(value.prefix(20000)), sourceApp: source), at: 0)
        }
        trim()
        save()
    }

    private func trim() {
        let maxItems = max(10, HarborStore.shared.widgets.clipboardMaxItems)
        var unpinnedCount = 0
        entries = entries.filter { entry in
            if entry.pinned { return true }
            unpinnedCount += 1
            return unpinnedCount <= maxItems
        }
    }

    func use(_ entry: ClipEntry) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.text, forType: .string)
        ignoreNextChange()
        if let i = entries.firstIndex(of: entry) {
            var moved = entries.remove(at: i)
            moved.date = Date()
            entries.insert(moved, at: 0)
            save()
        }
        if HarborStore.shared.widgets.clipboardPasteOnClick && AXIsProcessTrusted() {
            PopoverController.shared.close()
            NSApp.hide(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                ClipboardStore.sendPaste()
            }
        }
    }

    func togglePin(_ entry: ClipEntry) {
        guard let i = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[i].pinned.toggle()
        save()
    }

    func delete(_ entry: ClipEntry) {
        entries.removeAll { $0.id == entry.id }
        save()
    }

    func clearUnpinned() {
        entries.removeAll { !$0.pinned }
        save()
    }

    private func save() {
        saver.schedule {
            Persistence.save(ClipboardStore.shared.entries, to: ClipboardStore.fileName)
        }
    }

    /// Simulates ⌘V in the frontmost app (needs Accessibility).
    static func sendPaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: true)
        down?.flags = .maskCommand
        let up = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: false)
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}

struct ClipboardTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var store = ClipboardStore.shared

    var body: some View {
        if wide {
            VStack(alignment: .leading, spacing: 2) {
                Label("\(store.entries.count)", systemImage: "doc.on.clipboard")
                    .font(.system(size: tile * 0.15, weight: .bold))
                    .opacity(0.85)
                Text(store.entries.first?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Empty")
                    .font(.system(size: tile * 0.15, weight: .medium))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 3)
        } else {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: tile * 0.36, weight: .semibold))
        }
    }
}

struct ClipboardDetail: View {
    @ObservedObject private var store = ClipboardStore.shared
    @ObservedObject private var harbor = HarborStore.shared
    @State private var query = ""
    @State private var copiedID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .clipboard) {
                Menu {
                    Toggle("Paste on click (needs Accessibility)", isOn: $harbor.state.widgets.clipboardPasteOnClick)
                    Toggle("Ignore passwords and concealed items", isOn: $harbor.state.widgets.clipboardIgnoreConcealed)
                    Divider()
                    Button("Clear unpinned", role: .destructive) { store.clearUnpinned() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            TextField("Search clipboard", text: $query)
                .textFieldStyle(.roundedBorder)
            if filtered.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text(store.entries.isEmpty ? "Copy something to start your history" : "No matches")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filtered) { entry in
                            ClipRow(entry: entry, copied: copiedID == entry.id) {
                                store.use(entry)
                                copiedID = entry.id
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
    }

    private var filtered: [ClipEntry] {
        let list = store.entries.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            return a.date > b.date
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return list }
        return list.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }
}

struct ClipRow: View {
    let entry: ClipEntry
    let copied: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.text.trimmingCharacters(in: .whitespacesAndNewlines))
                    .lineLimit(3)
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 4) {
                    if entry.pinned { Image(systemName: "pin.fill").font(.system(size: 9)) }
                    Text(entry.date.formatted(.relative(presentation: .named)))
                    if !entry.sourceApp.isEmpty { Text("· \(entry.sourceApp)") }
                    if copied { Text("· Copied").foregroundStyle(Color.accentColor) }
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            }
            Button {
                ClipboardStore.shared.togglePin(entry)
            } label: {
                Image(systemName: entry.pinned ? "pin.slash" : "pin")
            }
            .buttonStyle(.borderless)
            .help(entry.pinned ? "Unpin" : "Pin")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(copied ? 0.1 : 0.05)))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .contextMenu {
            Button("Copy") { action() }
            Button(entry.pinned ? "Unpin" : "Pin") { ClipboardStore.shared.togglePin(entry) }
            Divider()
            Button("Delete", role: .destructive) { ClipboardStore.shared.delete(entry) }
        }
    }
}
