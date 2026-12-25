import AppKit
import SwiftUI

enum InstalledBrowsers {
    @MainActor static var list: [URL] = BrowserBridge.installedBrowsers()
}

// MARK: - Context menu (shared by all views)

struct BookmarkMenu: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    let ids: [UUID]

    var body: some View {
        let items = ids.compactMap { store.bookmark($0) }
        if items.isEmpty {
            EmptyView()
        } else if items.allSatisfy({ $0.trashedAt != nil }) {
            Button("Restore") { store.restore(ids) }
            Button("Delete Permanently", role: .destructive) {
                store.deletePermanently(ids)
                ui.selection.subtract(ids)
            }
        } else {
            Button(items.count == 1 ? "Open" : "Open \(items.count) Links") { app.open(items) }
            if items.count == 1, let b = items.first {
                Button("Open in Reader") { app.openReader(b.id) }
                if PageArchive.shared.hasSavedCopy(b.id) {
                    Button("Open Saved Copy") { app.openReader(b.id, mode: .archive) }
                }
                Button("Listen") { Listener.shared.listen(to: b) }
            }
            Menu("Open With") {
                ForEach(InstalledBrowsers.list, id: \.self) { appURL in
                    Button(BrowserBridge.appName(appURL)) { app.open(items, with: appURL) }
                }
            }
            Divider()
            Button("Copy Link") { BrowserBridge.copyLinks(items, markdown: false) }
            Button("Copy as Markdown") { BrowserBridge.copyLinks(items, markdown: true) }
            Divider()
            let allPinned = items.allSatisfy { $0.isPinned }
            Button(allPinned ? "Unpin" : "Pin") { store.setPinned(!allPinned, ids) }
            let allLater = items.allSatisfy { $0.isReadLater }
            Button(allLater ? "Mark as Read" : "Read Later") { store.setReadLater(!allLater, ids) }
            Menu("Move To") {
                Button("Unsorted") { store.move(ids, to: nil) }
                Divider()
                ForEach(store.flatCollections, id: \.collection.id) { entry in
                    Button(String(repeating: "   ", count: entry.depth) + entry.collection.name) {
                        store.move(ids, to: entry.collection.id)
                    }
                }
            }
            Menu("Add Tag") {
                ForEach(store.tagCounts.sorted { $0.count > $1.count }.prefix(20)) { t in
                    Button("#" + t.name) { store.addTag(t.name, to: ids) }
                }
            }
            Button("Refresh Preview") { app.metadata.enqueue(ids, front: true) }
            Button(items.count == 1 ? "Archive Page Now" : "Archive Pages Now") { PageArchive.shared.enqueue(ids, force: true) }
            let watchable = items.filter { PageWatcher.canWatch($0) }.map { $0.id }
            if !watchable.isEmpty {
                if watchable.allSatisfy({ PageWatcher.shared.isWatched($0) }) {
                    Button("Stop Watching for Changes") { for id in watchable { PageWatcher.shared.stop(id) } }
                } else {
                    Button("Watch for Changes") { PageWatcher.shared.watch(watchable) }
                }
            }
            if items.count == 1, let b = items.first, PageWatcher.canWatch(b) {
                Button("New Rule for \(b.host)…") {
                    app.ui.ruleEditor = FilingRule(conditions: [RuleCondition(field: .site, op: .equals, value: b.host)],
                                                   collectionID: b.collectionID, tags: b.tags)
                }
            }
            if AIAssistant.isSupported {
                Button("Summarize & Suggest Tags") { for id in ids.prefix(10) { AIAssistant.shared.run(id, force: true) } }
            }
            if items.count == 1, let b = items.first {
                Button("Show in Collection") { app.reveal(b.id) }
            }
            Divider()
            Button("Move to Trash", role: .destructive) {
                store.trash(ids)
                ui.selection.subtract(ids)
            }
        }
    }
}

/// Small status badges (pinned, read later, broken).
struct StatusBadges: View {
    let bookmark: Bookmark
    var body: some View {
        HStack(spacing: 4) {
            if bookmark.isPinned {
                Image(systemName: "pin.fill").foregroundStyle(.orange).help("Pinned")
            }
            if bookmark.isReadLater {
                Image(systemName: "eyeglasses").foregroundStyle(.blue).help("Read later")
            }
            if bookmark.linkStatus == .broken {
                Image(systemName: "bolt.horizontal.circle.fill").foregroundStyle(.pink).help("This link looks broken")
            }
            if !bookmark.note.isEmpty {
                Image(systemName: "note.text").foregroundStyle(.secondary).help("Has a note")
            }
        }
        .font(.caption)
    }
}

// MARK: - Grid

struct BookmarkGridView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    let items: [Bookmark]

    private let columns = [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 16, alignment: .top)]
    @State private var gridWidth: CGFloat = 800
    /// v1.1: where a ⇧-range starts (last plain or ⌘ click) and the item the keyboard is on.
    @State private var anchorID: UUID?
    @State private var cursorID: UUID?

    /// Number of columns the adaptive grid produces for the current width.
    private var columnCount: Int {
        let available = gridWidth - 32
        return max(1, Int((available + 16) / (210 + 16)))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    ForEach(items) { b in
                        BookmarkCard(bookmark: b, selected: ui.selection.contains(b.id))
                            .id(b.id)
                            .onTapGesture(count: 2) { app.open([b]) }
                            .simultaneousGesture(TapGesture().onEnded { select(b) })
                            .contextMenu {
                                BookmarkMenu(ids: ui.selection.contains(b.id) ? Array(ui.selection) : [b.id])
                            }
                            .onDrag {
                                if let u = b.urlValue { return NSItemProvider(object: u as NSURL) }
                                return NSItemProvider(object: b.url as NSString)
                            }
                    }
                }
                .padding(16)
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { gridWidth = geo.size.width }
                            .onChange(of: geo.size.width) { _, w in gridWidth = w }
                    }
                )
            }
            .background(Color(nsColor: .underPageBackgroundColor).opacity(0.35))
            .focusable()
            .focusEffectDisabled()
            .onKeyPress(.return) {
                let chosen = items.filter { ui.selection.contains($0.id) }
                if chosen.isEmpty { return .ignored }
                app.open(chosen)
                return .handled
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                let extend = press.modifiers.contains(.shift)
                switch press.key {
                case .leftArrow: return move(by: -1, extend: extend, proxy: proxy)
                case .rightArrow: return move(by: 1, extend: extend, proxy: proxy)
                case .upArrow: return move(by: -columnCount, extend: extend, proxy: proxy)
                default: return move(by: columnCount, extend: extend, proxy: proxy)
                }
            }
            .onDeleteCommand { app.trashSelection() }
        }
    }

    /// Arrow keys move the selection; with ⇧ they extend it from the anchor (Finder-style).
    private func move(by delta: Int, extend: Bool, proxy: ScrollViewProxy) -> KeyPress.Result {
        guard !items.isEmpty else { return .ignored }
        var current: Int?
        if let c = cursorID, ui.selection.contains(c) { current = items.firstIndex { $0.id == c } }
        if current == nil { current = items.lastIndex(where: { ui.selection.contains($0.id) }) }
        var next: Int
        if let c = current {
            next = c + delta
        } else {
            next = 0
        }
        next = min(max(next, 0), items.count - 1)
        let id = items[next].id
        if extend {
            let anchor = anchorID.flatMap { a in items.firstIndex { $0.id == a } } ?? current ?? next
            if anchorID == nil || items.firstIndex(where: { $0.id == anchorID }) == nil { anchorID = items[anchor].id }
            let range = anchor <= next ? anchor...next : next...anchor
            ui.selection = Set(items[range].map { $0.id })
        } else {
            ui.selection = [id]
            anchorID = id
        }
        cursorID = id
        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id) }
        return .handled
    }

    private func select(_ b: Bookmark) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if ui.selection.contains(b.id) { ui.selection.remove(b.id) } else { ui.selection.insert(b.id) }
            anchorID = b.id
        } else if flags.contains(.shift), let target = items.firstIndex(where: { $0.id == b.id }) {
            let anchorIndex = anchorID.flatMap { a in items.firstIndex { $0.id == a } }
                ?? items.firstIndex(where: { ui.selection.contains($0.id) })
                ?? target
            let range = anchorIndex <= target ? anchorIndex...target : target...anchorIndex
            ui.selection = Set(items[range].map { $0.id })
        } else {
            ui.selection = [b.id]
            anchorID = b.id
        }
        cursorID = b.id
    }
}

struct BookmarkCard: View {
    @EnvironmentObject var store: LibraryStore
    @AppStorage(Prefs.showPreviews) private var showPreviews = true
    let bookmark: Bookmark
    let selected: Bool
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showPreviews {
                Color.clear
                    .aspectRatio(1.91, contentMode: .fit)
                    .overlay {
                        RemoteImage(url: bookmark.imageURL) { placeholder }
                    }
                    .overlay(alignment: .topTrailing) {
                        StatusBadges(bookmark: bookmark)
                            .padding(5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(6)
                            .opacity(bookmark.isPinned || bookmark.isReadLater || bookmark.linkStatus == .broken || !bookmark.note.isEmpty ? 1 : 0)
                    }
                    .clipped()
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(bookmark.displayTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !bookmark.summary.isEmpty {
                    Text(bookmark.summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                HStack(spacing: 5) {
                    FaviconView(bookmark: bookmark, size: 14)
                    Text(bookmark.host)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !showPreviews { StatusBadges(bookmark: bookmark) }
                }
                if !bookmark.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(bookmark.tags.prefix(3), id: \.self) { t in
                            TagChip(tag: t)
                        }
                        if bookmark.tags.count > 3 {
                            Text("+\(bookmark.tags.count - 3)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(10)
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(hover ? 0.18 : 0.08),
                              lineWidth: selected ? 2.5 : 1)
        )
        .shadow(color: .black.opacity(hover ? 0.12 : 0.05), radius: hover ? 6 : 3, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onHover { hover = $0 }
        .help(bookmark.url)
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [hueColor.opacity(0.35), hueColor.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
            FaviconView(bookmark: bookmark, size: 36)
                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
        }
    }

    private var hueColor: Color {
        var sum = 0
        for s in bookmark.host.unicodeScalars { sum = (sum &* 31 &+ Int(s.value)) % 100_003 }
        return Color(hue: Double(sum % 360) / 360.0, saturation: 0.5, brightness: 0.8)
    }
}

// MARK: - List

struct BookmarkListView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    let items: [Bookmark]

    var body: some View {
        List(selection: $ui.selection) {
            ForEach(items) { b in
                BookmarkRow(bookmark: b)
                    .tag(b.id)
                    .onDrag {
                        if let u = b.urlValue { return NSItemProvider(object: u as NSURL) }
                        return NSItemProvider(object: b.url as NSString)
                    }
            }
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: UUID.self) { ids in
            BookmarkMenu(ids: Array(ids))
        } primaryAction: { ids in
            app.open(ids.compactMap { store.bookmark($0) })
        }
        .onDeleteCommand { app.trashSelection() }
    }
}

struct BookmarkRow: View {
    @EnvironmentObject var store: LibraryStore
    @AppStorage(Prefs.showPreviews) private var showPreviews = true
    let bookmark: Bookmark

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            FaviconView(bookmark: bookmark, size: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(bookmark.displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    StatusBadges(bookmark: bookmark)
                }
                if !bookmark.summary.isEmpty {
                    Text(bookmark.summary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text(bookmark.host)
                    Text("·")
                    Text(bookmark.createdAt.shortDescription)
                    if let c = store.collection(bookmark.collectionID) {
                        Text("·")
                        Image(systemName: c.symbol).foregroundStyle(c.color.color)
                        Text(c.name)
                    }
                    ForEach(bookmark.tags.prefix(4), id: \.self) { t in
                        TagChip(tag: t)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            if showPreviews, let img = bookmark.imageURL {
                RemoteImage(url: img) { Color.secondary.opacity(0.1) }
                    .frame(width: 84, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .padding(.vertical, 5)
        .help(bookmark.url)
    }
}

// MARK: - Compact (table)

struct BookmarkTableView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    let items: [Bookmark]

    var body: some View {
        Table(items, selection: $ui.selection) {
            TableColumn("Title") { (b: Bookmark) in
                HStack(spacing: 6) {
                    FaviconView(bookmark: b, size: 14)
                    Text(b.displayTitle).lineLimit(1)
                    StatusBadges(bookmark: b)
                }
                .help(b.url)
            }
            .width(min: 200, ideal: 380)
            TableColumn("Website") { (b: Bookmark) in
                Text(b.host).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 90, ideal: 150)
            TableColumn("Collection") { (b: Bookmark) in
                Text(store.collection(b.collectionID)?.name ?? "—").foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 80, ideal: 130)
            TableColumn("Tags") { (b: Bookmark) in
                Text(b.tags.map { "#" + $0 }.joined(separator: " ")).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 80, ideal: 160)
            TableColumn("Added") { (b: Bookmark) in
                Text(b.createdAt.shortDescription).foregroundStyle(.secondary).monospacedDigit()
            }
            .width(min: 80, ideal: 100)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            BookmarkMenu(ids: Array(ids))
        } primaryAction: { ids in
            app.open(ids.compactMap { store.bookmark($0) })
        }
        .onDeleteCommand { app.trashSelection() }
    }
}
