import AppKit
import SwiftUI

struct MainView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    @State private var tagDraft = ""

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 340)
        } detail: {
            ContentArea()
                .inspector(isPresented: $ui.showInspector) {
                    InspectorView()
                        .inspectorColumnWidth(min: 260, ideal: 300, max: 420)
                }
        }
        .searchable(text: $ui.searchText, placement: .toolbar, prompt: "Search  #tag  site:  is:later")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("View", selection: $ui.viewMode) {
                    ForEach(ViewMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .help("Grid, List or Compact (⌘1, ⌘2, ⌘3)")

                Menu {
                    Picker("Sort By", selection: $ui.sortOrder) {
                        ForEach(SortOrder.allCases) { s in
                            Text(s.title).tag(s)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .help("Sort order")

                Button {
                    app.newBookmark()
                } label: {
                    Label("Add Bookmark", systemImage: "plus")
                }
                .help("New bookmark (⌘N)")

                Button {
                    ui.showInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help("Show or hide the inspector (⌥⌘I)")
            }
        }
        .sheet(isPresented: $ui.showNewBookmark) {
            NewBookmarkSheet(initialURL: ui.newBookmarkURL)
                .environmentObject(store)
                .environmentObject(app)
        }
        .sheet(item: $ui.collectionEditor) { req in
            CollectionEditorSheet(request: req)
                .environmentObject(store)
                .environmentObject(ui)
        }
        .sheet(item: $ui.filterEditor) { f in
            FilterEditorSheet(filter: f)
                .environmentObject(store)
                .environmentObject(ui)
        }
        .sheet(isPresented: $ui.showSaveSession) {
            SaveSessionSheet()
                .environmentObject(store)
                .environmentObject(app)
        }
        .sheet(item: $ui.showingChanges) { r in
            ChangesSheet(id: r.id)
                .environmentObject(store)
                .environmentObject(app)
        }
        .sheet(item: $ui.ruleEditor) { r in
            RuleEditorSheet(rule: r)
                .environmentObject(store)
        }
        .sheet(isPresented: $ui.showSearchHelp) {
            SearchHelpView()
        }
        .alert("Rename Tag", isPresented: Binding(get: { ui.renamingTag != nil }, set: { if !$0 { ui.renamingTag = nil } })) {
            TextField("Tag name", text: $tagDraft)
            Button("Rename") {
                if let old = ui.renamingTag {
                    store.renameTag(old, to: tagDraft)
                    if case .tag(let current) = ui.sidebar, current.lowercased() == old.lowercased() {
                        ui.sidebar = .tag(store.cleanTag(tagDraft))
                    }
                }
                ui.renamingTag = nil
            }
            Button("Cancel", role: .cancel) { ui.renamingTag = nil }
        } message: {
            Text("The tag is renamed on every bookmark that uses it.")
        }
        .onChange(of: ui.renamingTag) { _, newValue in
            tagDraft = newValue ?? ""
        }
        .frame(minWidth: 760, minHeight: 460)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    @EnvironmentObject var sync: SyncEngine
    @EnvironmentObject var checker: LinkChecker
    @EnvironmentObject var metadata: MetadataQueue
    @AppStorage("sidebar.showTags") private var showTags = true
    @ObservedObject private var rediscover = Rediscover.shared
    @ObservedObject private var watcher = PageWatcher.shared

    var body: some View {
        let directCounts = Dictionary(grouping: store.live, by: { $0.collectionID }).mapValues { $0.count }
        List(selection: $ui.sidebar) {
            Section("Library") {
                smartRow(.all, "All Bookmarks", "books.vertical", .accentColor)
                smartRow(.unsorted, "Unsorted", "tray", .gray)
                smartRow(.readLater, "Read Later", "eyeglasses", .orange)
                smartRow(.pinned, "Pinned", "pin", .red)
                smartRow(.recent, "Added This Week", "clock", .teal)
                if !store.liveHighlights.isEmpty || ui.sidebar == .highlights {
                    Label {
                        Text("Highlights")
                    } icon: {
                        Image(systemName: "highlighter").foregroundStyle(.yellow)
                    }
                    .badge(store.liveHighlights.count)
                    .tag(SidebarItem.highlights)
                }
                plainRow(.ask, "Ask Your Library", "questionmark.bubble", .purple, count: 0)
                plainRow(.rediscover, "Rediscover", "clock.arrow.circlepath", .indigo, count: rediscover.current(in: store).count)
                if !watcher.states.isEmpty || ui.sidebar == .changes {
                    plainRow(.changes, "Page Changes", "bell.badge", .blue, count: watcher.unseenCount)
                }
                plainRow(.sessions, "Sessions", "macwindow.on.rectangle", .brown, count: store.sessions.count)
            }

            Section {
                OutlineGroup(store.collectionTree, children: \.children) { node in
                    CollectionRow(collection: node.collection, count: totalCount(node, directCounts))
                        .tag(SidebarItem.collection(node.collection.id))
                        .dropDestination(for: URL.self) { urls, _ in
                            handleDrop(urls, on: .collection(node.collection.id))
                        }
                }
            } header: {
                HStack {
                    Text("Collections")
                    Spacer()
                    Button {
                        ui.collectionEditor = CollectionEditorRequest(id: nil, parentID: nil)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.plain)
                    .help("New collection")
                }
            }

            if !store.filters.isEmpty {
                Section("Saved Searches") {
                    ForEach(store.filters) { f in
                        Label(f.name, systemImage: f.symbol)
                            .badge(store.count(for: .filter(f.id)))
                            .tag(SidebarItem.filter(f.id))
                            .contextMenu {
                                Button("Edit…") { ui.filterEditor = f }
                                Button("Delete", role: .destructive) {
                                    if ui.sidebar == .filter(f.id) { ui.sidebar = .all }
                                    store.deleteFilter(f.id)
                                }
                            }
                    }
                }
            }

            if !store.tagCounts.isEmpty {
                Section(isExpanded: $showTags) {
                    ForEach(store.tagCounts) { t in
                        TagRow(tag: t)
                            .tag(SidebarItem.tag(t.name))
                            .dropDestination(for: URL.self) { urls, _ in
                                handleDrop(urls, on: .tag(t.name))
                            }
                    }
                } header: {
                    Text("Tags")
                }
            }

            Section("Maintenance") {
                smartRow(.duplicates, "Duplicates", "square.on.square", .purple)
                smartRow(.broken, "Broken Links", "bolt.horizontal.circle", .pink)
                smartRow(.trash, "Trash", "trash", .gray)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            SidebarStatus()
        }
    }

    private func totalCount(_ node: CollectionNode, _ direct: [UUID?: Int]) -> Int {
        var n = direct[node.collection.id] ?? 0
        for c in node.children ?? [] { n += totalCount(c, direct) }
        return n
    }

    /// A list that links can't be dropped on.
    private func plainRow(_ item: SidebarItem, _ title: String, _ symbol: String, _ color: Color, count: Int) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .badge(count)
        .tag(item)
    }

    private func smartRow(_ item: SidebarItem, _ title: String, _ symbol: String, _ color: Color) -> some View {
        let count = store.count(for: item)
        return Label {
            Text(title)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .badge(count)
        .tag(item)
        .dropDestination(for: URL.self) { urls, _ in
            handleDrop(urls, on: item)
        }
    }

    /// Dropping links: moves/tags/pins existing bookmarks, adds new ones; dropping a collection nests it.
    private func handleDrop(_ urls: [URL], on item: SidebarItem) -> Bool {
        var existingIDs: [UUID] = []
        var newURLs: [String] = []
        var files: [URL] = []
        var handled = false
        for u in urls {
            if case .showCollection(let id)? = DeepLink(u) {
                if case .collection(let target) = item, target != id {
                    store.moveCollection(id, under: target)
                    handled = true
                } else if item == .all || item == .unsorted {
                    store.moveCollection(id, under: nil)
                    handled = true
                }
                continue
            }
            let s = u.absoluteString
            if let e = store.existing(urlKey: URLNormalizer.key(s)) {
                existingIDs.append(e.id)
            } else if u.isFileURL {
                files.append(u)
            } else if let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                newURLs.append(s)
            }
        }
        if !files.isEmpty {
            switch item {
            case .collection(let id): handled = app.addPDFs(files, collectionID: id) > 0
            case .tag(let name): handled = app.addPDFs(files, tags: [name]) > 0
            case .trash: break
            default: handled = app.addPDFs(files) > 0
            }
        }
        if !newURLs.isEmpty && !app.canSave() { newURLs = [] }
        if existingIDs.isEmpty && newURLs.isEmpty { return handled }
        // If a dragged bookmark is part of the selection, act on the whole selection.
        if existingIDs.count == 1, ui.selection.contains(existingIDs[0]) {
            existingIDs = Array(ui.selection)
        }
        switch item {
        case .collection(let id):
            store.move(existingIDs, to: id)
            store.addURLs(newURLs, collectionID: id)
        case .unsorted:
            store.move(existingIDs, to: nil)
            store.addURLs(newURLs)
        case .tag(let name):
            store.addTag(name, to: existingIDs)
            store.addURLs(newURLs, tags: [name])
        case .pinned:
            store.setPinned(true, existingIDs)
            let before = Set(store.live.map { $0.id })
            store.addURLs(newURLs)
            store.setPinned(true, store.live.filter { !before.contains($0.id) }.map { $0.id })
        case .readLater:
            store.setReadLater(true, existingIDs)
            store.addURLs(newURLs, readLater: true)
        case .trash:
            store.trash(existingIDs)
        case .all, .recent:
            store.addURLs(newURLs)
        default:
            return handled
        }
        return true
    }
}

struct CollectionRow: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    let collection: BookmarkCollection
    let count: Int

    var body: some View {
        Label {
            Text(collection.name)
        } icon: {
            CollectionIcon(collection: collection)
        }
        .badge(count)
        .onDrag {
            NSItemProvider(object: DeepLink.collectionURL(collection.id) as NSURL)
        }
        .contextMenu {
            Button("Open All Links") {
                let items = store.items(for: .collection(collection.id))
                app.openAll(items, from: collection.name)
            }
            .disabled(count == 0)
            Button("Copy Link to Collection") { BrowserBridge.copyToPasteboard(DeepLink.collectionURL(collection.id).absoluteString) }
            Divider()
            Button("New Sub-collection…") {
                ui.collectionEditor = CollectionEditorRequest(id: nil, parentID: collection.id)
            }
            Button("Edit…") {
                ui.collectionEditor = CollectionEditorRequest(id: collection.id, parentID: collection.parentID)
            }
            if collection.parentID != nil {
                Button("Move to Top Level") { store.moveCollection(collection.id, under: nil) }
            }
            Divider()
            Button("Delete Collection", role: .destructive) {
                if case .collection(let id) = ui.sidebar, store.descendantIDs(of: collection.id).contains(id) {
                    ui.sidebar = .all
                }
                store.deleteCollection(collection.id)
            }
        }
    }
}

struct TagRow: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    let tag: TagCount

    var body: some View {
        Label {
            Text(tag.name)
        } icon: {
            Image(systemName: "number")
                .foregroundStyle(store.tagColor(tag.name)?.color ?? Color.secondary)
        }
        .badge(tag.count)
        .contextMenu {
            Button("Rename…") { ui.renamingTag = tag.name }
            Menu("Color") {
                Button("None") { store.setTagColor(tag.name, nil) }
                Divider()
                ForEach(PaletteColor.allCases) { c in
                    Button(c.title) { store.setTagColor(tag.name, c) }
                }
            }
            BrowserTargetPicker(title: "Open Links In", selection: Binding(
                get: { store.tagOpenWith(tag.name) ?? "" },
                set: { store.setTagOpenWith(tag.name, $0) }
            ))
            Divider()
            Button("Remove Tag from All Bookmarks", role: .destructive) {
                if ui.sidebar == .tag(tag.name) { ui.sidebar = .all }
                store.deleteTag(tag.name)
            }
        }
    }
}

struct SidebarStatus: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var sync: SyncEngine
    @EnvironmentObject var checker: LinkChecker
    @EnvironmentObject var metadata: MetadataQueue

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MiniListenBar()
            if checker.isRunning {
                HStack(spacing: 6) {
                    ProgressView(value: checker.progress).controlSize(.small)
                    Text("\(checker.checked)/\(checker.total)").font(.caption2).monospacedDigit()
                    Button {
                        checker.cancel()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                }
            }
            if metadata.pending > 0 {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Fetching previews (\(metadata.pending))").font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let warning = app.hotKeyWarning {
                Label(warning, systemImage: "keyboard.badge.exclamationmark")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(3)
            }
            Button {
                app.showSettings(tab: .sync)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: syncSymbol)
                        .foregroundStyle(sync.lastError != nil ? Color.orange : Color.secondary)
                    Text(syncText)
                        .lineLimit(1)
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(sync.lastError ?? "Sync settings")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var syncSymbol: String {
        if sync.lastError != nil { return "exclamationmark.icloud" }
        return sync.isActive ? "checkmark.icloud" : "icloud.slash"
    }

    private var syncText: String {
        if sync.lastError != nil { return "Sync problem" }
        guard sync.isActive else { return "Sync off" }
        if let d = sync.lastSync { return "Synced \(d.relativeDescription)" }
        return "Syncing…"
    }
}

// MARK: - Content

struct ContentArea: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var ui: UIState
    @EnvironmentObject var checker: LinkChecker
    @State private var dropTargeted = false
    @State private var confirmEmptyTrash = false

    private var sidebar: SidebarItem { ui.sidebar ?? .all }

    private var visible: [Bookmark] {
        let base = store.items(for: sidebar)
        let q = ui.searchText.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { return store.search(q, in: base) }
        if sidebar == .trash { return base }
        return ui.sortOrder.sort(base)
    }

    var body: some View {
        let items = visible
        VStack(spacing: 0) {
            LicenseBar()
            header(count: items.count)
            Divider()
            Group {
                if sidebar == .highlights {
                    HighlightsListView(query: ui.searchText)
                } else if sidebar == .ask {
                    AskView()
                } else if sidebar == .rediscover {
                    RediscoverView()
                } else if sidebar == .sessions {
                    SessionsView(query: ui.searchText)
                } else if sidebar == .changes {
                    ChangesListView(items: items)
                } else if sidebar == .duplicates && ui.searchText.isEmpty {
                    DuplicatesView()
                } else if items.isEmpty {
                    emptyState
                } else {
                    switch ui.viewMode {
                    case .grid: BookmarkGridView(items: items)
                    case .list: BookmarkListView(items: items)
                    case .compact: BookmarkTableView(items: items)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(title)
        .dropDestination(for: URL.self) { urls, _ in
            let strings = urls.filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }.map { $0.absoluteString }
            let pdfs = app.addPDFs(urls)
            if strings.isEmpty { return pdfs > 0 }
            guard app.canSave() else { return false }
            let n = store.addURLs(strings, collectionID: app.currentCollectionID(), readLater: sidebar == .readLater)
            if n > 0 { Toast.show(n == 1 ? "Added 1 link" : "Added \(n) links") }
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .confirmationDialog("Permanently delete \(store.trashed.count) bookmarks?", isPresented: $confirmEmptyTrash) {
            Button("Empty Trash", role: .destructive) { store.emptyTrash() }
        } message: {
            Text("This can’t be undone, and the bookmarks are removed from your other Macs too.")
        }
    }

    private var title: String {
        switch sidebar {
        case .all: return "All Bookmarks"
        case .unsorted: return "Unsorted"
        case .readLater: return "Read Later"
        case .pinned: return "Pinned"
        case .recent: return "Added This Week"
        case .broken: return "Broken Links"
        case .duplicates: return "Duplicates"
        case .trash: return "Trash"
        case .highlights: return "Highlights"
        case .ask: return "Ask Your Library"
        case .rediscover: return "Rediscover"
        case .changes: return "Page Changes"
        case .sessions: return "Sessions"
        case .collection(let id): return store.collection(id)?.name ?? "Collection"
        case .tag(let t): return "#" + t
        case .filter(let id): return store.filter(id)?.name ?? "Saved Search"
        }
    }

    @ViewBuilder
    private func header(count: Int) -> some View {
        if ui.toolbarMissing {
            FallbackToolbar()
                .padding(.horizontal, 16)
                .padding(.top, 8)
        }
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    if case .collection(let id) = sidebar, let c = store.collection(id) {
                        CollectionIcon(collection: c)
                    }
                    Text(title).font(.title3.weight(.semibold)).lineLimit(1)
                }
                Text(subtitle(count: count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !ui.searchText.isEmpty {
                Button("Save Search…") {
                    ui.filterEditor = SavedFilter(name: ui.searchText, query: ui.searchText)
                }
                Button {
                    ui.showSearchHelp = true
                } label: {
                    Image(systemName: "questionmark.circle")
                }
                .buttonStyle(.borderless)
                .help("Search syntax")
            }
            switch sidebar {
            case .trash:
                Button("Empty Trash…") { confirmEmptyTrash = true }
                    .disabled(store.trashed.isEmpty)
            case .broken, .all:
                Button(checker.isRunning ? "Checking…" : "Check Links") {
                    checker.check(sidebar == .broken ? store.items(for: .broken) : store.live, store: store)
                }
                .disabled(checker.isRunning || store.live.isEmpty)
                .help("Looks for pages that return 404/410 or whose website no longer exists")
            case .collection(let id):
                Button("Open All") { app.openAll(store.items(for: .collection(id)), from: title) }
                    .disabled(count == 0)
                    .help("Open every link in this collection")
            case .rediscover:
                Button("Pick Others") { Rediscover.shared.refresh(store: store, reshuffle: true) }
                    .help("Choose other links for this week")
            case .sessions:
                Button("Save Browser Tabs…") { app.saveSession() }
            case .highlights:
                Menu("Export") {
                    Button("Copy All as Markdown") {
                        BrowserBridge.copyToPasteboard(HighlightExport.markdown(for: allHighlightGroups()))
                        Toast.show("Highlights copied")
                    }
                    Button("Save Markdown File…") {
                        HighlightExport.save(HighlightExport.markdown(for: allHighlightGroups()), suggestedName: "Savelark Highlights")
                    }
                }
                .fixedSize()
                .disabled(store.liveHighlights.isEmpty)
            case .readLater:
                Button("Open Next") {
                    if let next = SortOrder.oldest.sort(store.items(for: .readLater)).first { app.open([next]) }
                }
                .disabled(count == 0)
                .help("Open the oldest unread link")
            default:
                EmptyView()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func allHighlightGroups() -> [(Bookmark, [Highlight])] {
        let ids = Set(store.liveHighlights.map { $0.bookmarkID })
        return store.live.filter { ids.contains($0.id) }
            .sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
            .map { ($0, store.highlights(for: $0.id)) }
    }

    private func subtitle(count: Int) -> String {
        if sidebar == .highlights {
            let n = store.liveHighlights.count
            return (n == 1 ? "1 highlight" : "\(n) highlights") + " in \(count == 1 ? "1 bookmark" : "\(count) bookmarks")"
        }
        if sidebar == .sessions { return store.sessions.count == 1 ? "1 session" : "\(store.sessions.count) sessions" }
        if sidebar == .ask { return "Answers from your own bookmarks" }
        if sidebar == .rediscover { return "Saved a while ago and never opened · new picks every week" }
        var s = count == 1 ? "1 bookmark" : "\(count) bookmarks"
        if !ui.searchText.isEmpty { s += " matching “\(ui.searchText)”" }
        if ui.selection.count > 1 { s += " · \(ui.selection.count) selected" }
        if case .filter(let id) = sidebar, let f = store.filter(id) { s += " · \(f.query)" }
        return s
    }

    @ViewBuilder
    private var emptyState: some View {
        if !ui.searchText.isEmpty {
            EmptyStateView(symbol: "magnifyingglass", title: "No results",
                           message: "Try fewer words, or use #tag, site:example.com, is:later, is:pinned.",
                           actionTitle: "Search Tips") { ui.showSearchHelp = true }
        } else {
            switch sidebar {
            case .all:
                if store.live.isEmpty {
                    EmptyStateView(symbol: "bookmark", title: "Save your first link",
                                   message: "Press \(HotKeyCenter.shared.shortcut(for: .saveTab)?.display ?? "the save shortcut") in Safari, Chrome, Arc, Brave or Edge, drop a link here, or import your browser bookmarks.",
                                   actionTitle: "Import Bookmarks…") { app.showSettings(tab: .importExport) }
                } else {
                    EmptyStateView(symbol: "bookmark", title: "Nothing here", message: "")
                }
            case .readLater:
                EmptyStateView(symbol: "eyeglasses", title: "All caught up",
                               message: "Mark links as Read Later from Quick Save or the inspector, or drop links onto Read Later in the sidebar.")
            case .pinned:
                EmptyStateView(symbol: "pin", title: "No pinned links",
                               message: "Pinned links appear first in the menu bar and the launcher. Pin with ⇧⌘P.")
            case .broken:
                EmptyStateView(symbol: "checkmark.seal", title: "No broken links found",
                               message: "Click Check Links on All Bookmarks to scan your library.")
            case .trash:
                EmptyStateView(symbol: "trash", title: "Trash is empty", message: "Deleted bookmarks stay here until you empty the trash.")
            case .collection:
                EmptyStateView(symbol: "folder", title: "Empty collection",
                               message: "Drag bookmarks onto this collection in the sidebar, or drop links here.")
            case .unsorted:
                EmptyStateView(symbol: "tray", title: "Everything is organised", message: "Bookmarks without a collection appear here.")
            default:
                EmptyStateView(symbol: "bookmark", title: "Nothing here", message: "")
            }
        }
    }
}
