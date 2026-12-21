import SwiftUI
import AppKit

// MARK: - Quick Save

@MainActor
final class QuickSaveModel: ObservableObject {
    @Published var url: String
    @Published var title: String
    @Published var note: String = ""
    @Published var tags: [String] = []
    @Published var folderID: UUID?
    @Published var readLater: Bool = false
    @Published var pinned: Bool = false
    let source: String?
    let problem: String?
    var onFinish: ((AddResult?) -> Void)?

    init(url: String, title: String, source: String?, problem: String?) {
        self.url = url
        self.title = title
        self.source = source
        self.problem = problem
        if let s = UserDefaults.standard.string(forKey: Prefs.defaultFolderForQuickSave), let id = UUID(uuidString: s),
           LibraryStore.shared.folder(id) != nil {
            folderID = id
        }
        if let existing = LibraryStore.shared.existingBookmark(matching: url) {
            tags = existing.tags
            folderID = existing.folderID
            readLater = existing.isReadLater
            pinned = existing.isPinned
        }
    }

    var existing: Bookmark? { LibraryStore.shared.existingBookmark(matching: url) }

    var canSave: Bool { URLTools.cleanURLString(url) != nil }

    func save() {
        guard canSave else { NSSound.beep(); return }
        UserDefaults.standard.set(folderID?.uuidString, forKey: Prefs.defaultFolderForQuickSave)
        let result = LibraryStore.shared.addBookmark(url: url, title: title, folderID: folderID, tags: tags,
                                                     note: note, readLater: readLater, pinned: pinned)
        if let r = result, r.wasExisting {
            // Saving an existing link again: apply edits fully (tags replace, title if typed).
            LibraryStore.shared.update(r.bookmark.id) { b in
                b.tags = tags
                if !title.isEmpty { b.title = title }
                b.isReadLater = readLater
                b.isPinned = pinned
                b.folderID = folderID
            }
        }
        onFinish?(result)
    }
}

struct QuickSaveView: View {
    @ObservedObject var model: QuickSaveModel
    @EnvironmentObject var store: LibraryStore
    @FocusState private var titleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "bookmark.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.existing == nil ? "Save to Dogear" : "Update Bookmark")
                        .font(.headline)
                    if let source = model.source {
                        Text("From \(source)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.top, 6)

            if let problem = model.problem, !problem.isEmpty {
                Label(problem.trimmingCharacters(in: .whitespaces), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.existing != nil {
                Label("You already saved this link. Saving updates it.", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Form {
                TextField("URL", text: $model.url, prompt: Text("https://"))
                TextField("Title", text: $model.title, prompt: Text("Fetched automatically if empty"))
                    .focused($titleFocused)
                FolderPicker(selection: $model.folderID, label: "Collection")
                LabeledContent("Tags") {
                    TagEditor(tags: $model.tags)
                }
                TextField("Note", text: $model.note, prompt: Text("Why are you saving this?"), axis: .vertical)
                    .lineLimit(2...5)
                HStack(spacing: 18) {
                    Toggle("Read Later", isOn: $model.readLater)
                    Toggle("Pin", isOn: $model.pinned)
                }
            }
            .formStyle(.columns)

            HStack {
                Text("esc to cancel").font(.caption).foregroundStyle(.tertiary)
                Spacer()
                Button("Cancel") { model.onFinish?(nil) }
                Button(model.existing == nil ? "Save" : "Update") { model.save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSave)
            }
        }
        .padding(18)
        .frame(width: 520)
        .task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            titleFocused = true
        }
    }
}

// MARK: - Quick Find

@MainActor
final class QuickFindModel: ObservableObject {
    @Published var query: String = "" {
        didSet { recompute() }
    }
    @Published private(set) var results: [Bookmark] = []
    @Published var selectedIndex: Int = 0

    let store: LibraryStore
    var onClose: (() -> Void)?
    var onOpenInApp: ((UUID) -> Void)?
    var returnApp: NSRunningApplication?

    init(store: LibraryStore) {
        self.store = store
        recompute()
    }

    func recompute() {
        let active = store.activeBookmarks
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            let pinned = active.filter { $0.isPinned }.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
            let recent = active.filter { !$0.isPinned }.sorted {
                ($0.lastOpenedAt ?? $0.createdAt) > ($1.lastOpenedAt ?? $1.createdAt)
            }
            results = Array((pinned + recent).prefix(40))
        } else {
            let q = SearchQuery(trimmed)
            let ctx = store.searchContext(mode: Prefs.linkMode)
            var scored: [(Bookmark, Double)] = []
            for b in active {
                if let s = SearchEngine.score(b, query: q, context: ctx) { scored.append((b, s)) }
            }
            scored.sort { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                return a.0.createdAt > b.0.createdAt
            }
            results = scored.prefix(60).map { $0.0 }
        }
        selectedIndex = 0
    }

    var selected: Bookmark? {
        guard selectedIndex >= 0, selectedIndex < results.count else { return nil }
        return results[selectedIndex]
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch event.keyCode {
        case 125: // down
            if !results.isEmpty { selectedIndex = min(selectedIndex + 1, results.count - 1) }
            return true
        case 126: // up
            if !results.isEmpty { selectedIndex = max(selectedIndex - 1, 0) }
            return true
        case 36, 76: // return / enter
            guard let b = selected else { NSSound.beep(); return true }
            if flags.contains(.command) {
                AppModel.shared.copyURLs([b.id])
                onClose?()
            } else if flags.contains(.option) {
                onOpenInApp?(b.id)
            } else {
                onClose?()
                AppModel.shared.open([b.id])
            }
            return true
        case 53: // escape
            if !query.isEmpty { query = "" } else { onClose?() }
            return true
        default:
            return false
        }
    }
}

struct QuickFindView: View {
    @ObservedObject var model: QuickFindModel
    @EnvironmentObject var store: LibraryStore
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                TextField("Search bookmarks…  #tag  site:  in:  is:pinned", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20))
                    .focused($focused)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            Divider()
            if model.results.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "bookmark.slash").font(.largeTitle).foregroundStyle(.tertiary)
                    Text(store.activeBookmarks.isEmpty ? "No bookmarks yet" : "No matches").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(height: 300)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.results.enumerated()), id: \.element.id) { index, b in
                                QuickFindRow(bookmark: b, selected: index == model.selectedIndex)
                                    .id(b.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) {
                                        model.selectedIndex = index
                                        model.onClose?()
                                        AppModel.shared.open([b.id])
                                    }
                                    .onTapGesture { model.selectedIndex = index }
                            }
                        }
                        .padding(8)
                    }
                    .frame(height: 320)
                    .onChange(of: model.selectedIndex) { _, newValue in
                        if newValue >= 0, newValue < model.results.count {
                            proxy.scrollTo(model.results[newValue].id)
                        }
                    }
                }
            }
            Divider()
            HStack(spacing: 14) {
                hint("↩", "Open")
                hint("⌘↩", "Copy link")
                hint("⌥↩", "Show in Dogear")
                Spacer()
                hint("esc", "Close")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .frame(width: 640)
        .task {
            try? await Task.sleep(nanoseconds: 60_000_000)
            focused = true
        }
    }

    private func hint(_ key: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.caption.monospaced())
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.15)))
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct QuickFindRow: View {
    let bookmark: Bookmark
    let selected: Bool
    @EnvironmentObject var store: LibraryStore

    var body: some View {
        HStack(spacing: 10) {
            FaviconView(bookmark: bookmark, size: 20)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(bookmark.displayTitle).lineLimit(1).font(.body.weight(.medium))
                    if bookmark.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange) }
                    if bookmark.isReadLater { Image(systemName: "eyeglasses").font(.caption2).foregroundStyle(.blue) }
                }
                HStack(spacing: 6) {
                    Text(bookmark.host).lineLimit(1)
                    if let f = store.folder(bookmark.folderID) {
                        Text("· \(f.name)").lineLimit(1)
                    }
                    ForEach(bookmark.tags.prefix(3), id: \.self) { t in
                        Text("#\(t)").foregroundStyle(store.tagColor(t))
                    }
                }
                .font(.caption)
                .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(selected ? Color.white : Color.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Color.accentColor : Color.clear)
        )
    }
}

// MARK: - Shared editors

struct FolderPicker: View {
    @Binding var selection: UUID?
    var label: String
    @EnvironmentObject var store: LibraryStore

    var body: some View {
        Picker(label, selection: $selection) {
            Text("Unsorted").tag(UUID?.none)
            if !store.flatFolders.isEmpty { Divider() }
            ForEach(store.flatFolders) { item in
                Text(String(repeating: "    ", count: item.depth) + item.folder.name)
                    .tag(UUID?.some(item.folder.id))
            }
        }
    }
}

/// Token-style tag editor with autocomplete from existing tags.
struct TagEditor: View {
    @Binding var tags: [String]
    @EnvironmentObject var store: LibraryStore
    @State private var draft = ""

    var suggestions: [String] {
        let d = draft.trimmingCharacters(in: .whitespaces).lowercased()
        guard !d.isEmpty else { return [] }
        let current = Set(tags.map { $0.lowercased() })
        return store.tagCounts.filter { $0.id.contains(d) && !current.contains($0.id) }
            .sorted { $0.count > $1.count }
            .prefix(6).map { $0.name }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !tags.isEmpty {
                FlowLayout(spacing: 4) {
                    ForEach(tags, id: \.self) { tag in
                        TagChip(name: tag, color: store.tagColor(tag)) {
                            tags.removeAll { $0 == tag }
                        }
                    }
                }
            }
            TextField("", text: $draft, prompt: Text("Add tags, comma separated"))
                .onSubmit { commitDraft() }
                .onChange(of: draft) { _, newValue in
                    if newValue.contains(",") { commitDraft() }
                }
            if !suggestions.isEmpty {
                HStack(spacing: 4) {
                    ForEach(suggestions, id: \.self) { s in
                        Button {
                            add(s)
                            draft = ""
                        } label: {
                            Text("#\(s)").font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private func commitDraft() {
        for part in draft.split(separator: ",") {
            add(String(part))
        }
        draft = ""
    }

    private func add(_ raw: String) {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasPrefix("#") { t.removeFirst() }
        guard !t.isEmpty else { return }
        if let existing = store.tagCounts.first(where: { $0.id == t.lowercased() }) { t = existing.name }
        if !tags.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { tags.append(t) }
    }
}

struct TagChip: View {
    let name: String
    let color: Color
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 3) {
            Text(name).font(.caption)
            if let onRemove = onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.18)))
        .overlay(Capsule().strokeBorder(color.opacity(0.35), lineWidth: 0.5))
        .foregroundStyle(color)
    }
}

/// Simple wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 400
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
