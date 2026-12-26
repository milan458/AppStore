import Foundation
import SwiftUI

struct CollectionNode: Identifiable, Hashable {
    var id: UUID { collection.id }
    var collection: BookmarkCollection
    var children: [CollectionNode]?
}

struct TagCount: Identifiable, Hashable {
    var id: String { name.lowercased() }
    var name: String
    var count: Int
}

struct ImportedItem {
    var url: String
    var title: String
    var summary: String = ""
    var note: String = ""
    var tags: [String] = []
    var folderPath: [String] = []
    var createdAt: Date?
    var readLater: Bool = false
    var pinned: Bool = false
}

struct ImportSummary {
    var added = 0
    var skipped = 0
    var collectionsCreated = 0
}

enum DataFolder {
    /// `~/Library/Application Support/com.inertiaprojects.dogear`. The tests point DOGEAR_DATA_DIR somewhere else.
    static let base: URL = {
        let fm = FileManager.default
        let url: URL
        if let dir = ProcessInfo.processInfo.environment["DOGEAR_DATA_DIR"], !dir.isEmpty {
            url = URL(fileURLWithPath: dir, isDirectory: true)
        } else {
            url = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appendingPathComponent("com.inertiaprojects.dogear", isDirectory: true)
        }
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var library = Library()
    @Published private(set) var lastSaveError: String?

    // Derived caches, rebuilt after every change.
    private(set) var live: [Bookmark] = []
    private(set) var trashed: [Bookmark] = []
    private(set) var collections: [BookmarkCollection] = []
    private(set) var collectionTree: [CollectionNode] = []
    private(set) var flatCollections: [(collection: BookmarkCollection, depth: Int)] = []
    private(set) var tagCounts: [TagCount] = []
    private(set) var filters: [SavedFilter] = []
    private var bookmarkIndex: [UUID: Int] = [:]
    private var collectionByID: [UUID: BookmarkCollection] = [:]
    private var tagColorByKey: [String: PaletteColor] = [:]
    private var tagOpenWithByKey: [String: String] = [:]
    private var searchCache: (key: String, result: [Bookmark])?

    /// Called after the library is written locally (the sync engine hooks in here).
    var onSaved: ((Library) -> Void)?
    /// Called for bookmarks that need metadata.
    var onNeedsMetadata: (([UUID]) -> Void)?
    /// Called with bookmarks saved on this Mac (v1.1: page archive, AI suggestions).
    var onSavedNew: (([UUID]) -> Void)?
    /// Called with live bookmarks that arrived from another Mac.
    var onRemoteAdded: (([UUID]) -> Void)?
    /// Called after every change (Spotlight indexing).
    var onChanged: (() -> Void)?

    /// v1.1 undo/redo for edits, moves, trash and collection changes. Returned by the main window's delegate.
    let undoManager: UndoManager = {
        let u = UndoManager()
        u.levelsOfUndo = 60
        return u
    }()
    private var lastCoalesce: (key: String, time: Date)?

    /// Bumped on every change; used to cache search results.
    private(set) var version = 0
    private(set) var highlightsByBookmark: [UUID: [Highlight]] = [:]
    private(set) var liveHighlights: [Highlight] = []

    private var saveWorkItem: DispatchWorkItem?
    private let fileURL: URL

    /// v1.2, in list order / newest first.
    private(set) var rules: [FilingRule] = []
    private(set) var sessions: [TabSession] = []
    /// Links just saved without a title: rules about the title run once it arrives.
    private var awaitingTitle: Set<UUID> = []

    init(folder: URL = DataFolder.base) {
        fileURL = folder.appendingPathComponent("library.json")
        load()
    }

    var storageURL: URL { fileURL }

    // MARK: Persistence

    func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            library = Library()
            rebuild()
            return
        }
        do {
            library = try JSONDecoder().decode(Library.self, from: data)
            if library.formatVersion < Library.currentFormatVersion {
                // v1 → v1.1: keep a copy of the old file once, then upgrade in place on the next save.
                let backup = fileURL.deletingLastPathComponent().appendingPathComponent("library-v1-backup.json")
                if !FileManager.default.fileExists(atPath: backup.path) {
                    try? FileManager.default.copyItem(at: fileURL, to: backup)
                }
                library.formatVersion = Library.currentFormatVersion
            } else if library.schemaMinor < Library.currentSchemaMinor {
                // v1.1 → v1.2 only adds things, but an older Savelark would drop them again: keep the old file once.
                let backup = fileURL.deletingLastPathComponent().appendingPathComponent("library-v1.1-backup.json")
                if !FileManager.default.fileExists(atPath: backup.path) {
                    try? FileManager.default.copyItem(at: fileURL, to: backup)
                }
            }
            library.schemaMinor = max(library.schemaMinor, Library.currentSchemaMinor)
        } catch {
            // Keep a copy of the unreadable file instead of overwriting it.
            let backup = fileURL.deletingLastPathComponent()
                .appendingPathComponent("library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: fileURL, to: backup)
            library = Library()
        }
        rebuild()
    }

    func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.saveNow() }
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    func saveNow() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        let snapshot = library
        let url = fileURL
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: url, options: .atomic)
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
        }
        onSaved?(snapshot)
    }

    private func commit() {
        rebuild()
        scheduleSave()
        onChanged?()
    }

    // MARK: Derived data

    private func rebuild() {
        version &+= 1
        searchCache = nil
        bookmarkIndex = [:]
        for (i, b) in library.bookmarks.enumerated() { bookmarkIndex[b.id] = i }
        live = library.bookmarks.filter { $0.isLive }
        trashed = library.bookmarks.filter { !$0.deleted && $0.trashedAt != nil }
            .sorted { ($0.trashedAt ?? .distantPast) > ($1.trashedAt ?? .distantPast) }

        collections = library.collections.filter { !$0.deleted }
        collectionByID = [:]
        for c in collections { collectionByID[c.id] = c }
        // Orphans (parent deleted or missing) are shown at the root.
        var childrenByParent: [UUID?: [BookmarkCollection]] = [:]
        for c in collections {
            var parent = c.parentID
            if let p = parent, collectionByID[p] == nil { parent = nil }
            childrenByParent[parent, default: []].append(c)
        }
        func sorted(_ list: [BookmarkCollection]) -> [BookmarkCollection] {
            list.sorted {
                if $0.sortIndex == $1.sortIndex { return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                return $0.sortIndex < $1.sortIndex
            }
        }
        var visited = Set<UUID>()
        func build(_ parent: UUID?, depth: Int) -> [CollectionNode] {
            var nodes: [CollectionNode] = []
            for c in sorted(childrenByParent[parent] ?? []) {
                if visited.contains(c.id) { continue }
                visited.insert(c.id)
                flatCollections.append((c, depth))
                let kids = build(c.id, depth: depth + 1)
                nodes.append(CollectionNode(collection: c, children: kids.isEmpty ? nil : kids))
            }
            return nodes
        }
        flatCollections = []
        collectionTree = build(nil, depth: 0)
        // Cycles (possible after odd merges) would leave collections unvisited: attach them at the root.
        for c in collections where !visited.contains(c.id) {
            visited.insert(c.id)
            flatCollections.append((c, 0))
            collectionTree.append(CollectionNode(collection: c, children: nil))
        }

        var counts: [String: (String, Int)] = [:]
        for b in live {
            for t in b.tags {
                let k = t.lowercased()
                if let existing = counts[k] { counts[k] = (existing.0, existing.1 + 1) } else { counts[k] = (t, 1) }
            }
        }
        tagCounts = counts.values.map { TagCount(name: $0.0, count: $0.1) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        tagColorByKey = [:]
        tagOpenWithByKey = [:]
        for s in library.tagStyles where !s.deleted {
            if s.hasColor { tagColorByKey[s.key] = s.color }
            if let o = s.openWith, !o.isEmpty { tagOpenWithByKey[s.key] = o }
        }

        var byBookmark: [UUID: [Highlight]] = [:]
        var liveHL: [Highlight] = []
        for h in library.highlights where !h.deleted {
            guard let i = bookmarkIndex[h.bookmarkID], !library.bookmarks[i].deleted else { continue }
            byBookmark[h.bookmarkID, default: []].append(h)
            if library.bookmarks[i].isLive { liveHL.append(h) }
        }
        for k in byBookmark.keys { byBookmark[k]?.sort { $0.createdAt < $1.createdAt } }
        highlightsByBookmark = byBookmark
        liveHighlights = liveHL.sorted { $0.createdAt > $1.createdAt }

        rules = library.rules.filter { !$0.deleted }.sorted { ($0.sortIndex, $0.createdAt) < ($1.sortIndex, $1.createdAt) }
        sessions = library.sessions.filter { !$0.deleted }.sorted { $0.createdAt > $1.createdAt }

        filters = library.filters.filter { !$0.deleted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Lookup

    func bookmark(_ id: UUID) -> Bookmark? {
        guard let i = bookmarkIndex[id] else { return nil }
        return library.bookmarks[i]
    }

    func collection(_ id: UUID?) -> BookmarkCollection? {
        guard let id = id else { return nil }
        return collectionByID[id]
    }

    func filter(_ id: UUID) -> SavedFilter? {
        filters.first { $0.id == id }
    }

    func tagColor(_ tag: String) -> PaletteColor? {
        tagColorByKey[tag.lowercased()]
    }

    func tagOpenWith(_ tag: String) -> String? {
        tagOpenWithByKey[tag.lowercased()]
    }

    /// The browser rule for a bookmark: its collection (or the nearest parent with a rule), then its tags.
    func openWithRule(for b: Bookmark) -> String? {
        var current = collection(b.collectionID)
        var guardCount = 0
        while let c = current, guardCount < 32 {
            if let o = c.openWith, !o.isEmpty { return o }
            current = collection(c.parentID)
            guardCount += 1
        }
        for t in b.tags {
            if let o = tagOpenWith(t) { return o }
        }
        return nil
    }

    /// The collection and all of its descendants.
    func descendantIDs(of id: UUID) -> Set<UUID> {
        var result: Set<UUID> = [id]
        var changed = true
        while changed {
            changed = false
            for c in collections where !result.contains(c.id) {
                if let p = c.parentID, result.contains(p) {
                    result.insert(c.id)
                    changed = true
                }
            }
        }
        return result
    }

    func collectionPath(_ id: UUID?) -> String {
        var names: [String] = []
        var current = collection(id)
        var guardCount = 0
        while let c = current, guardCount < 32 {
            names.insert(c.name, at: 0)
            current = collection(c.parentID)
            guardCount += 1
        }
        return names.joined(separator: " › ")
    }

    /// Memoised URL normalisation (parsing every URL on each lookup is slow for big libraries).
    private var keyMemo: [String: String] = [:]

    func urlKey(_ url: String) -> String {
        if let k = keyMemo[url] { return k }
        let k = URLNormalizer.key(url)
        if keyMemo.count > 50_000 { keyMemo.removeAll() }
        keyMemo[url] = k
        return k
    }

    func existing(urlKey key: String) -> Bookmark? {
        live.first { urlKey($0.url) == key }
    }

    func duplicateGroups() -> [[Bookmark]] {
        let grouped = Dictionary(grouping: live) { urlKey($0.url) }
        return grouped.values.filter { $0.count > 1 }
            .map { $0.sorted { $0.createdAt < $1.createdAt } }
            .sorted { $0[0].displayTitle.localizedCaseInsensitiveCompare($1[0].displayTitle) == .orderedAscending }
    }

    func items(for item: SidebarItem) -> [Bookmark] {
        switch item {
        case .all:
            return live
        case .unsorted:
            return live.filter { $0.collectionID == nil || collection($0.collectionID) == nil }
        case .readLater:
            return live.filter { $0.isReadLater }
        case .pinned:
            return live.filter { $0.isPinned }
        case .recent:
            let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
            return live.filter { $0.createdAt >= cutoff }
        case .broken:
            return live.filter { $0.linkStatus == .broken }
        case .duplicates:
            return duplicateGroups().flatMap { $0 }
        case .trash:
            return trashed
        case .highlights:
            let ids = Set(liveHighlights.map { $0.bookmarkID })
            return live.filter { ids.contains($0.id) }
        case .rediscover:
            return Rediscover.shared.current(in: self)
        case .changes:
            return live.filter { PageWatcher.shared.isWatched($0.id) }
        case .sessions, .ask:
            return []
        case .collection(let id):
            let ids = descendantIDs(of: id)
            return live.filter { b in
                guard let c = b.collectionID else { return false }
                return ids.contains(c)
            }
        case .tag(let name):
            let k = name.lowercased()
            return live.filter { b in b.tags.contains { $0.lowercased() == k || $0.lowercased().hasPrefix(k + "/") } }
        case .filter(let id):
            guard let f = filter(id) else { return [] }
            return search(f.query, in: live)
        }
    }

    func count(for item: SidebarItem) -> Int {
        switch item {
        case .all: return live.count
        case .trash: return trashed.count
        default: return items(for: item).count
        }
    }

    /// Filters and orders by relevance. An empty query returns the input untouched.
    func search(_ text: String, in items: [Bookmark]) -> [Bookmark] {
        var q = SearchQuery(text)
        if q.isEmpty { return items }
        q.includePageText = UserDefaults.standard.bool(forKey: Prefs.searchPageText)
        let index = PageTextIndex.shared
        let key = "\(text)\u{1F}\(q.includePageText)\u{1F}\(version)\u{1F}\(index.version)\u{1F}\(items.count)\u{1F}\(items.first?.id.uuidString ?? "")\u{1F}\(items.last?.id.uuidString ?? "")"
        if let c = searchCache, c.key == key { return c.result }
        let usesText = q.includePageText || !q.textTerms.isEmpty
        var scored: [(Bookmark, Double)] = []
        for b in items {
            let pageText = usesText ? index.text(for: b.id) : nil
            if let s = q.score(b, collectionName: collection(b.collectionID)?.name, pageText: pageText) {
                scored.append((b, s))
            }
        }
        scored.sort {
            if $0.1 == $1.1 { return $0.0.createdAt > $1.0.createdAt }
            return $0.1 > $1.1
        }
        let result = scored.map { $0.0 }
        searchCache = (key, result)
        return result
    }

    // MARK: Undo

    /// Records the current state of the given records so the change about to happen can be undone.
    /// `coalesceKey` merges rapid edits of one field (typing) into one undo step.
    private func registerUndo(bookmarks ids: [UUID], collections cids: [UUID] = [], name: String, coalesceKey: String? = nil) {
        let now = Date()
        if let k = coalesceKey {
            if let last = lastCoalesce, last.key == k, now.timeIntervalSince(last.time) < 2.0 {
                lastCoalesce = (k, now)
                return
            }
            lastCoalesce = (k, now)
        } else {
            lastCoalesce = nil
        }
        let oldB = ids.compactMap { bookmark($0) }
        let oldC = cids.compactMap { cid in library.collections.first { $0.id == cid } }
        if oldB.isEmpty && oldC.isEmpty { return }
        registerRestore(oldB, oldC, name: name)
    }

    private func registerRestore(_ oldB: [Bookmark], _ oldC: [BookmarkCollection], name: String) {
        undoManager.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated { target.restore(snapshot: oldB, oldC, name: name) }
        }
        undoManager.setActionName(name)
    }

    /// Puts the given record values back (as a new, synced edit) and registers the reverse step.
    private func restore(snapshot oldB: [Bookmark], _ oldC: [BookmarkCollection], name: String) {
        lastCoalesce = nil
        let curB = oldB.compactMap { bookmark($0.id) }
        let curC = oldC.compactMap { o in library.collections.first { $0.id == o.id } }
        registerRestore(curB, curC, name: name)
        let now = Date()
        for old in oldB {
            guard let i = bookmarkIndex[old.id] else { continue }
            var b = library.bookmarks[i]
            if b.deleted { continue } // permanent deletions are final
            let before = b
            for f in BookmarkField.allCases where f != .deleted { b.copyField(f, from: old) }
            if b.stampChanges(from: before, at: now) {
                b.modifiedAt = now
                library.bookmarks[i] = b
            }
        }
        for old in oldC {
            guard let i = library.collections.firstIndex(where: { $0.id == old.id }) else { continue }
            var c = library.collections[i]
            let before = c
            for f in CollectionField.allCases { c.copyField(f, from: old) }
            if c.stampChanges(from: before, at: now) {
                c.modifiedAt = now
                library.collections[i] = c
            }
        }
        commit()
    }

    /// Registers "undo add" for freshly created bookmarks: undo moves them to the Trash.
    private func registerUndoAdd(_ added: [Bookmark]) {
        guard !added.isEmpty else { return }
        lastCoalesce = nil
        let now = Date()
        let trashedVersions = added.map { b -> Bookmark in
            var t = b
            t.trashedAt = now
            return t
        }
        registerRestore(trashedVersions, [], name: added.count == 1 ? "Add Bookmark" : "Add Bookmarks")
    }

    // MARK: Bookmark mutations

    /// Adds a bookmark. If the URL already exists (normalised), the existing bookmark is returned and nothing is added.
    @discardableResult
    func add(url: String, title: String = "", summary: String = "", note: String = "", tags: [String] = [],
             collectionID: UUID? = nil, pinned: Bool = false, readLater: Bool = false,
             allowDuplicate: Bool = false) -> (bookmark: Bookmark, isNew: Bool) {
        if !allowDuplicate, let dupe = existing(urlKey: URLNormalizer.key(url)) {
            return (dupe, false)
        }
        var b = Bookmark(url: url, title: title, summary: summary, note: note, tags: cleanTags(tags),
                         collectionID: collectionID, isPinned: pinned, isReadLater: readLater)
        applyRulesOnSave(&b)
        library.bookmarks.append(b)
        registerUndoAdd([b])
        commit()
        onNeedsMetadata?([b.id])
        onSavedNew?([b.id])
        return (b, true)
    }

    /// Adds several URLs at once (paste/drop). Returns how many were new.
    @discardableResult
    func addURLs(_ urls: [String], collectionID: UUID? = nil, tags: [String] = [], readLater: Bool = false) -> Int {
        var added: [Bookmark] = []
        var keys = Set(live.map { urlKey($0.url) })
        for u in urls {
            let k = URLNormalizer.key(u)
            if keys.contains(k) { continue }
            keys.insert(k)
            var b = Bookmark(url: u, tags: cleanTags(tags), collectionID: collectionID, isReadLater: readLater)
            applyRulesOnSave(&b)
            library.bookmarks.append(b)
            added.append(b)
        }
        if !added.isEmpty {
            registerUndoAdd(added)
            commit()
            onNeedsMetadata?(added.map { $0.id })
            onSavedNew?(added.map { $0.id })
        }
        return added.count
    }

    /// Changes one bookmark. Synced fields that change get a fresh per-field stamp and bump `modifiedAt`;
    /// local bookkeeping (open count, link status) does not. `bumpModified` is kept for source compatibility:
    /// the stamp is now decided by what actually changed.
    func update(_ id: UUID, bumpModified: Bool = true, undo: String? = nil, coalesce: Bool = false, _ change: (inout Bookmark) -> Void) {
        guard let i = bookmarkIndex[id] else { return }
        var b = library.bookmarks[i]
        let before = b
        change(&b)
        if b == before { return }
        if let name = undo {
            registerUndo(bookmarks: [id], name: name, coalesceKey: coalesce ? "edit-\(id.uuidString)" : nil)
        }
        let now = Date()
        if b.stampChanges(from: before, at: now) { b.modifiedAt = now }
        library.bookmarks[i] = b
        commit()
    }

    func updateMany(_ ids: [UUID], bumpModified: Bool = true, undo: String? = nil, _ change: (inout Bookmark) -> Void) {
        var changed = false
        let now = Date()
        var undoRegistered = false
        for id in ids {
            guard let i = bookmarkIndex[id] else { continue }
            var b = library.bookmarks[i]
            let before = b
            change(&b)
            if b != before {
                if let name = undo, !undoRegistered {
                    registerUndo(bookmarks: ids, name: name)
                    undoRegistered = true
                }
                if b.stampChanges(from: before, at: now) { b.modifiedAt = now }
                library.bookmarks[i] = b
                changed = true
            }
        }
        if changed { commit() }
    }

    func binding(for id: UUID) -> Binding<Bookmark>? {
        guard let current = bookmark(id) else { return nil }
        return Binding(
            get: { [weak self] in
                MainActor.assumeIsolated { self?.bookmark(id) ?? current }
            },
            set: { [weak self] newValue in
                MainActor.assumeIsolated { self?.applyEdit(id, newValue) }
            }
        )
    }

    private func applyEdit(_ id: UUID, _ newValue: Bookmark) {
        update(id, undo: "Edit", coalesce: true) { b in
            b.url = newValue.url
            b.title = newValue.title
            b.summary = newValue.summary
            b.note = newValue.note
            b.tags = newValue.tags
            b.collectionID = newValue.collectionID
            b.isPinned = newValue.isPinned
            b.isReadLater = newValue.isReadLater
            b.imageURL = newValue.imageURL
        }
    }

    func markOpened(_ ids: [UUID]) {
        updateMany(ids, bumpModified: false) { b in
            b.openCount += 1
            b.lastOpenedAt = Date()
        }
    }

    func trash(_ ids: [UUID]) {
        let now = Date()
        updateMany(ids, undo: "Move to Trash") { $0.trashedAt = now }
    }

    func restore(_ ids: [UUID]) {
        updateMany(ids, undo: "Restore") { $0.trashedAt = nil }
    }

    func deletePermanently(_ ids: [UUID]) {
        updateMany(ids) { b in
            b.deleted = true
            b.title = ""
            b.summary = ""
            b.note = ""
            b.tags = []
            b.imageURL = nil
            b.faviconURL = nil
            b.aiSummary = ""
        }
        // Highlights go with the bookmark.
        let set = Set(ids)
        let now = Date()
        var touched = false
        for i in library.highlights.indices where set.contains(library.highlights[i].bookmarkID) && !library.highlights[i].deleted {
            library.highlights[i].deleted = true
            library.highlights[i].text = ""
            library.highlights[i].note = ""
            library.highlights[i].modifiedAt = now
            touched = true
        }
        if touched { commit() }
        for id in ids {
            PageArchive.shared.remove(id)
            PageWatcher.shared.stop(id)
        }
    }

    func emptyTrash() {
        deletePermanently(trashed.map { $0.id })
    }

    func move(_ ids: [UUID], to collectionID: UUID?) {
        updateMany(ids, undo: "Move") { $0.collectionID = collectionID }
    }

    func addTag(_ tag: String, to ids: [UUID]) {
        let t = cleanTag(tag)
        if t.isEmpty { return }
        updateMany(ids, undo: "Add Tag") { b in
            if !b.tags.contains(where: { $0.lowercased() == t.lowercased() }) { b.tags.append(t) }
        }
    }

    func removeTag(_ tag: String, from ids: [UUID]) {
        let k = tag.lowercased()
        updateMany(ids, undo: "Remove Tag") { b in b.tags.removeAll { $0.lowercased() == k } }
    }

    func setPinned(_ value: Bool, _ ids: [UUID]) { updateMany(ids, undo: value ? "Pin" : "Unpin") { $0.isPinned = value } }
    func setReadLater(_ value: Bool, _ ids: [UUID]) { updateMany(ids, undo: value ? "Read Later" : "Mark as Read") { $0.isReadLater = value } }

    func setAISummary(_ id: UUID, _ text: String) {
        update(id) { $0.aiSummary = text }
    }

    func applyMetadata(_ id: UUID, _ meta: PageMetadata) {
        let runRules = awaitingTitle.remove(id) != nil
        update(id) { b in
            let t = b.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if let title = meta.title, !title.isEmpty, t.isEmpty || t == b.url || t == b.host {
                b.title = title
            }
            if let d = meta.summary, !d.isEmpty, b.summary.isEmpty { b.summary = d }
            if let img = meta.imageURL, !img.isEmpty { b.imageURL = img }
            if let icon = meta.iconURL, !icon.isEmpty { b.faviconURL = icon }
            if let site = meta.siteName, !site.isEmpty { b.siteName = site }
            b.metadataFetchedAt = Date()
            if runRules, let c = self.ruleChange(for: b, .titleArrived) { c.apply(to: &b) }
        }
    }

    // MARK: Filing rules (v1.2)

    private func ruleChange(for b: Bookmark, _ moment: RuleEngine.Moment) -> RuleChange? {
        RuleEngine.change(for: b, rules: rules, moment: moment) { self.collectionByID[$0] != nil }
    }

    private func applyRulesOnSave(_ b: inout Bookmark) {
        if rules.isEmpty { return }
        if b.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { awaitingTitle.insert(b.id) }
        if let c = ruleChange(for: b, .saving) { c.apply(to: &b) }
    }

    /// What "Run on Existing Bookmarks" would change. Nothing is changed yet.
    func previewRules(moveFiled: Bool, only rule: UUID? = nil) -> [RuleChange] {
        let list = rule == nil ? rules : rules.filter { $0.id == rule }
        return live.compactMap { b in
            RuleEngine.change(for: b, rules: list, moment: .existing(moveFiled: moveFiled)) { self.collectionByID[$0] != nil }
        }
    }

    /// One undo step for all of them.
    func applyRuleChanges(_ changes: [RuleChange]) {
        var byID: [UUID: RuleChange] = [:]
        for c in changes { byID[c.id] = c }
        updateMany(changes.map { $0.id }, undo: "Run Rules") { b in byID[b.id]?.apply(to: &b) }
    }

    /// Adds the rule, or replaces the one with the same id.
    func saveRule(_ rule: FilingRule) {
        var r = rule
        r.tags = cleanTags(r.tags)
        r.modifiedAt = Date()
        if let i = library.rules.firstIndex(where: { $0.id == r.id }) {
            library.rules[i] = r
        } else {
            r.sortIndex = (rules.map { $0.sortIndex }.max() ?? 0) + 1
            library.rules.append(r)
        }
        commit()
    }

    func deleteRule(_ id: UUID) {
        guard let i = library.rules.firstIndex(where: { $0.id == id }) else { return }
        library.rules[i].deleted = true
        library.rules[i].modifiedAt = Date()
        commit()
    }

    func moveRules(from source: IndexSet, to destination: Int) {
        var list = rules
        list.move(fromOffsets: source, toOffset: destination)
        let now = Date()
        for (n, r) in list.enumerated() {
            guard let i = library.rules.firstIndex(where: { $0.id == r.id }), library.rules[i].sortIndex != Double(n) else { continue }
            library.rules[i].sortIndex = Double(n)
            library.rules[i].modifiedAt = now
        }
        commit()
    }

    // MARK: Rediscover (v1.2)

    /// Hides links from Rediscover until `date`.
    func postponeResurfacing(_ ids: [UUID], until date: Date) {
        updateMany(ids) { $0.resurfaceAfter = date }
    }

    // MARK: Tab sessions (v1.2)

    func addSession(_ s: TabSession) {
        library.sessions.append(s)
        commit()
    }

    func renameSession(_ id: UUID, _ name: String) {
        guard let i = library.sessions.firstIndex(where: { $0.id == id }) else { return }
        library.sessions[i].name = name
        library.sessions[i].modifiedAt = Date()
        commit()
    }

    func deleteSession(_ id: UUID) {
        guard let i = library.sessions.firstIndex(where: { $0.id == id }) else { return }
        library.sessions[i].deleted = true
        library.sessions[i].windows = []
        library.sessions[i].modifiedAt = Date()
        commit()
    }

    func setLinkStatus(_ id: UUID, _ status: LinkStatus) {
        update(id, bumpModified: false) { b in
            b.linkStatus = status
            b.lastCheckedAt = Date()
        }
    }

    /// Keeps the oldest bookmark of each group, folds tags/notes/pins of the others into it and trashes the rest.
    func mergeDuplicates(_ group: [Bookmark]) {
        guard group.count > 1 else { return }
        let sorted = group.sorted { $0.createdAt < $1.createdAt }
        let keeper = sorted[0]
        let others = Array(sorted.dropFirst())
        update(keeper.id, undo: "Merge Duplicates") { k in
            for o in others {
                for t in o.tags where !k.tags.contains(where: { $0.lowercased() == t.lowercased() }) { k.tags.append(t) }
                let note = o.note.trimmingCharacters(in: .whitespacesAndNewlines)
                if !note.isEmpty && !k.note.contains(note) {
                    k.note = k.note.isEmpty ? note : k.note + "\n\n" + note
                }
                if k.summary.isEmpty { k.summary = o.summary }
                if k.collectionID == nil { k.collectionID = o.collectionID }
                k.isPinned = k.isPinned || o.isPinned
                k.isReadLater = k.isReadLater || o.isReadLater
                k.openCount += o.openCount
            }
        }
        trash(others.map { $0.id })
    }

    // MARK: Tags

    func cleanTag(_ t: String) -> String {
        var s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix("#") { s.removeFirst() }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func cleanTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for t in tags {
            let c = cleanTag(t)
            if c.isEmpty { continue }
            if seen.insert(c.lowercased()).inserted { out.append(c) }
        }
        return out
    }

    func renameTag(_ old: String, to new: String) {
        let n = cleanTag(new)
        let k = old.lowercased()
        if n.isEmpty || n.lowercased() == k && n == old { return }
        let ids = live.filter { $0.tags.contains { $0.lowercased() == k } }.map { $0.id }
        updateMany(ids, undo: "Rename Tag") { b in
            b.tags = b.tags.map { $0.lowercased() == k ? n : $0 }
            b.tags = self.cleanTags(b.tags)
        }
        if let color = tagColor(old) {
            setTagColor(n, color)
        }
        if let rule = tagOpenWith(old) {
            setTagOpenWith(n, rule)
        }
    }

    func deleteTag(_ tag: String) {
        let ids = live.filter { b in b.tags.contains { $0.lowercased() == tag.lowercased() } }.map { $0.id }
        removeTag(tag, from: ids)
    }

    func setTagColor(_ tag: String, _ color: PaletteColor?) {
        let k = tag.lowercased()
        if let i = library.tagStyles.firstIndex(where: { $0.key == k }) {
            if let color = color {
                library.tagStyles[i].color = color
                library.tagStyles[i].hasColor = true
                library.tagStyles[i].deleted = false
            } else {
                library.tagStyles[i].hasColor = false
                // Keep the record while it still carries a browser rule.
                let rule = library.tagStyles[i].openWith ?? ""
                library.tagStyles[i].deleted = rule.isEmpty
            }
            library.tagStyles[i].modifiedAt = Date()
        } else if let color = color {
            library.tagStyles.append(TagStyle(name: tag, color: color))
        }
        commit()
    }

    /// v1.1 browser routing per tag. nil removes the rule.
    func setTagOpenWith(_ tag: String, _ rule: String?) {
        let k = tag.lowercased()
        let value = (rule?.isEmpty ?? true) ? nil : rule
        if let i = library.tagStyles.firstIndex(where: { $0.key == k }) {
            library.tagStyles[i].openWith = value
            if value != nil {
                library.tagStyles[i].deleted = false
            } else if !library.tagStyles[i].hasColor {
                library.tagStyles[i].deleted = true
            }
            library.tagStyles[i].modifiedAt = Date()
        } else if let v = value {
            var style = TagStyle(name: tag, color: .gray)
            style.hasColor = false
            style.openWith = v
            library.tagStyles.append(style)
        } else {
            return
        }
        commit()
    }

    // MARK: Collections

    @discardableResult
    func addCollection(name: String, parentID: UUID? = nil, symbol: String = "folder", color: PaletteColor = .blue) -> BookmarkCollection {
        let siblings = collections.filter { $0.parentID == parentID }
        let maxIndex = siblings.map { $0.sortIndex }.max() ?? 0
        let c = BookmarkCollection(name: name, parentID: parentID, symbol: symbol, color: color, sortIndex: maxIndex + 1)
        library.collections.append(c)
        lastCoalesce = nil
        var removed = c
        removed.deleted = true
        registerRestore([], [removed], name: "New Collection")
        commit()
        return c
    }

    func updateCollection(_ id: UUID, undo: String? = "Edit Collection", _ change: (inout BookmarkCollection) -> Void) {
        guard let i = library.collections.firstIndex(where: { $0.id == id }) else { return }
        var c = library.collections[i]
        let before = c
        change(&c)
        if c == before { return }
        if let name = undo { registerUndo(bookmarks: [], collections: [id], name: name) }
        let now = Date()
        c.stampChanges(from: before, at: now)
        c.modifiedAt = now
        library.collections[i] = c
        commit()
    }

    /// Re-parents a collection. Refuses to create cycles.
    func moveCollection(_ id: UUID, under parentID: UUID?) {
        if let p = parentID, descendantIDs(of: id).contains(p) { return }
        updateCollection(id, undo: "Move Collection") { $0.parentID = parentID }
    }

    /// Deletes a collection and its sub-collections. Their bookmarks move to Unsorted (they are not deleted).
    func deleteCollection(_ id: UUID) {
        let ids = descendantIDs(of: id)
        let affected = library.bookmarks.filter { b in b.collectionID.map { ids.contains($0) } ?? false }.map { $0.id }
        registerUndo(bookmarks: affected, collections: Array(ids), name: "Delete Collection")
        let now = Date()
        for i in library.collections.indices where ids.contains(library.collections[i].id) {
            let before = library.collections[i]
            library.collections[i].deleted = true
            library.collections[i].stampChanges(from: before, at: now)
            library.collections[i].modifiedAt = now
        }
        for i in library.bookmarks.indices {
            if let c = library.bookmarks[i].collectionID, ids.contains(c) {
                let before = library.bookmarks[i]
                library.bookmarks[i].collectionID = nil
                library.bookmarks[i].stampChanges(from: before, at: now)
                library.bookmarks[i].modifiedAt = now
            }
        }
        commit()
    }

    // MARK: Saved filters

    @discardableResult
    func addFilter(name: String, query: String) -> SavedFilter {
        let f = SavedFilter(name: name, query: query)
        library.filters.append(f)
        commit()
        return f
    }

    func updateFilter(_ id: UUID, name: String, query: String) {
        guard let i = library.filters.firstIndex(where: { $0.id == id }) else { return }
        library.filters[i].name = name
        library.filters[i].query = query
        library.filters[i].modifiedAt = Date()
        commit()
    }

    func deleteFilter(_ id: UUID) {
        guard let i = library.filters.firstIndex(where: { $0.id == id }) else { return }
        library.filters[i].deleted = true
        library.filters[i].modifiedAt = Date()
        commit()
    }

    // MARK: Import / merge

    func importItems(_ items: [ImportedItem], into parentID: UUID?, folderName: String?) -> ImportSummary {
        var summary = ImportSummary()
        var keys = Set(live.map { urlKey($0.url) })
        var newIDs: [UUID] = []

        var root = parentID
        if let name = folderName, !name.isEmpty {
            let c = BookmarkCollection(name: name, parentID: parentID, symbol: "square.and.arrow.down", color: .gray,
                                       sortIndex: (collections.map { $0.sortIndex }.max() ?? 0) + 1)
            library.collections.append(c)
            collectionByID[c.id] = c
            root = c.id
            summary.collectionsCreated += 1
        }

        var pathCache: [String: UUID] = [:]
        func collectionID(for path: [String]) -> UUID? {
            if path.isEmpty { return root }
            let key = path.joined(separator: "\u{1F}")
            if let id = pathCache[key] { return id }
            let parent = collectionID(for: Array(path.dropLast()))
            let name = path.last!
            if let found = library.collections.first(where: { !$0.deleted && $0.parentID == parent && $0.name == name }) {
                pathCache[key] = found.id
                return found.id
            }
            let c = BookmarkCollection(name: name, parentID: parent, symbol: "folder", color: .blue,
                                       sortIndex: Double(library.collections.count + 1))
            library.collections.append(c)
            summary.collectionsCreated += 1
            pathCache[key] = c.id
            return c.id
        }

        for item in items {
            guard let url = URLNormalizer.normalizedInput(item.url) ?? (URL(string: item.url) != nil ? item.url : nil) else {
                summary.skipped += 1
                continue
            }
            let k = URLNormalizer.key(url)
            if keys.contains(k) {
                summary.skipped += 1
                continue
            }
            keys.insert(k)
            var b = Bookmark(url: url, title: item.title, summary: item.summary, note: item.note,
                             tags: cleanTags(item.tags), collectionID: collectionID(for: item.folderPath),
                             isPinned: item.pinned, isReadLater: item.readLater, createdAt: item.createdAt ?? Date())
            b.modifiedAt = Date()
            library.bookmarks.append(b)
            newIDs.append(b.id)
            summary.added += 1
        }
        commit()
        if !newIDs.isEmpty { onNeedsMetadata?(newIDs) }
        return summary
    }

    /// v1.2: highlights from Kindle or Readwise. A source goes to the bookmark with its link or title when there is
    /// one, otherwise it gets a bookmark in `collectionName`. Importing the same file again adds nothing, and
    /// highlights deleted in Savelark don't come back.
    func importHighlights(_ sources: [HighlightSource], collectionName: String) -> HighlightImportSummary {
        var summary = HighlightImportSummary()
        var byKey: [String: UUID] = [:]
        var byTitle: [String: UUID] = [:]
        for b in live {
            byKey[urlKey(b.url)] = b.id
            let t = HighlightImport.squash(b.title)
            if t.count > 3 { byTitle[t] = b.id }
        }
        var known: [UUID: Set<String>] = [:]
        for h in library.highlights where !h.deleted { known[h.bookmarkID, default: []].insert(HighlightImport.squash(h.text)) }
        var usedIDs = Set(library.highlights.map { $0.id })
        var target: UUID?
        var needMetadata: [UUID] = []

        for s in sources {
            let id: UUID
            if let found = byKey[urlKey(s.bookmarkURL)] ?? byTitle[HighlightImport.squash(s.title)] {
                id = found
            } else {
                if target == nil {
                    if let c = collections.first(where: { $0.parentID == nil && $0.name == collectionName }) {
                        target = c.id
                    } else {
                        let c = BookmarkCollection(name: collectionName, symbol: "books.vertical", color: .brown,
                                                   sortIndex: (collections.map { $0.sortIndex }.max() ?? 0) + 1)
                        library.collections.append(c)
                        target = c.id
                    }
                }
                var b = Bookmark(url: s.bookmarkURL, title: s.title, summary: s.author.isEmpty ? "" : "By " + s.author,
                                 tags: cleanTags(s.tags), collectionID: target,
                                 createdAt: s.highlights.compactMap { $0.createdAt }.min() ?? Date())
                // The same ID on every Mac, unless that bookmark was already deleted for good.
                let stable = StableHash.uuid("bookmark|" + s.key)
                if let i = bookmarkIndex[stable] {
                    if !library.bookmarks[i].deleted {
                        let before = library.bookmarks[i]
                        library.bookmarks[i].trashedAt = nil
                        library.bookmarks[i].stampChanges(from: before, at: Date())
                        library.bookmarks[i].modifiedAt = Date()
                        b = library.bookmarks[i]
                    } else {
                        library.bookmarks.append(b)
                    }
                } else {
                    b.id = stable
                    library.bookmarks.append(b)
                }
                id = b.id
                byKey[urlKey(b.url)] = id
                bookmarkIndex[id] = bookmarkIndex[id] ?? (library.bookmarks.count - 1)
                summary.newBookmarks += 1
                if !b.isBook { needMetadata.append(id) }
            }
            var added = 0
            for h in s.highlights {
                let squashed = HighlightImport.squash(h.text)
                let hid = StableHash.uuid("highlight|" + s.key + "|" + squashed)
                if known[id]?.contains(squashed) == true || usedIDs.contains(hid) { summary.skipped += 1; continue }
                var new = Highlight(bookmarkID: id, text: h.text, prefix: "", suffix: "", color: h.color, note: h.note)
                new.id = hid
                new.location = h.location.isEmpty ? nil : h.location
                if let d = h.createdAt { new.createdAt = d }
                library.highlights.append(new)
                known[id, default: []].insert(squashed)
                usedIDs.insert(hid)
                added += 1
            }
            summary.highlights += added
            if added > 0 { summary.sources += 1 }
        }
        commit()
        if !needMetadata.isEmpty { onNeedsMetadata?(needMetadata) }
        return summary
    }

    struct RestoredExtras: Equatable {
        var highlights = 0
        var sessions = 0
        var rules = 0
    }

    /// v1.2: the parts of a Savelark JSON backup that `importItems` doesn't cover. Call it after `importItems`, which
    /// gives the backup's bookmarks new IDs: highlights find theirs again through the link.
    func restoreExtras(from backup: Library) -> RestoredExtras {
        var out = RestoredExtras()
        var target: [UUID: UUID] = [:]
        var byKey: [String: UUID] = [:]
        for b in live { byKey[urlKey(b.url)] = b.id }
        for b in backup.bookmarks where b.isLive { target[b.id] = byKey[urlKey(b.url)] }

        var known: [UUID: Set<String>] = [:]
        for h in library.highlights where !h.deleted { known[h.bookmarkID, default: []].insert(HighlightImport.squash(h.text)) }
        var usedIDs = Set(library.highlights.map { $0.id })
        let now = Date()
        for h in backup.highlights where !h.deleted {
            guard let id = target[h.bookmarkID] else { continue }
            let squashed = HighlightImport.squash(h.text)
            if known[id]?.contains(squashed) == true { continue }
            var new = h
            // A deleted highlight can't be revived under its old ID (deletions are final), so it gets a new one.
            if usedIDs.contains(new.id) { new.id = UUID() }
            new.bookmarkID = id
            new.modifiedAt = now
            library.highlights.append(new)
            usedIDs.insert(new.id)
            known[id, default: []].insert(squashed)
            out.highlights += 1
        }

        for s in backup.sessions where !s.deleted {
            if sessions.contains(where: { $0.id == s.id || ($0.name == s.name && $0.windows == s.windows) }) { continue }
            var new = s
            if library.sessions.contains(where: { $0.id == s.id }) { new.id = UUID() }
            new.modifiedAt = now
            library.sessions.append(new)
            out.sessions += 1
        }

        var names: [UUID: BookmarkCollection] = [:]
        for c in backup.collections where !c.deleted { names[c.id] = c }
        for r in backup.rules where !r.deleted {
            var new = r
            if let c = r.collectionID, collectionByID[c] == nil {
                var path: [String] = []
                var current = names[c]
                while let x = current, path.count < 32 {
                    path.insert(x.name, at: 0)
                    current = x.parentID.flatMap { names[$0] }
                }
                let wanted = path.joined(separator: " › ")
                new.collectionID = flatCollections.first { e in
                    let p = collectionPath(e.collection.id)
                    return !wanted.isEmpty && (p == wanted || p.hasSuffix(" › " + wanted))
                }?.collection.id
            }
            if !new.hasAction { continue }
            if rules.contains(where: { $0.id == r.id || ($0.conditions.map { [$0.field.rawValue, $0.op.rawValue, $0.value] } == new.conditions.map { [$0.field.rawValue, $0.op.rawValue, $0.value] }
                && $0.collectionID == new.collectionID && $0.tags == new.tags && $0.markReadLater == new.markReadLater) }) { continue }
            if library.rules.contains(where: { $0.id == r.id }) { new.id = UUID() }
            new.modifiedAt = now
            library.rules.append(new)
            out.rules += 1
        }
        if out != RestoredExtras() { commit() }
        return out
    }

    // MARK: Highlights (v1.1)

    func highlights(for bookmarkID: UUID) -> [Highlight] {
        highlightsByBookmark[bookmarkID] ?? []
    }

    @discardableResult
    func addHighlight(_ h: Highlight) -> Highlight {
        library.highlights.append(h)
        commit()
        return h
    }

    func updateHighlight(_ id: UUID, _ change: (inout Highlight) -> Void) {
        guard let i = library.highlights.firstIndex(where: { $0.id == id }) else { return }
        var h = library.highlights[i]
        let before = h
        change(&h)
        if h == before { return }
        h.modifiedAt = Date()
        library.highlights[i] = h
        commit()
    }

    func deleteHighlight(_ id: UUID) {
        updateHighlight(id) { h in
            h.deleted = true
            h.text = ""
            h.note = ""
        }
    }

    /// Merges a library from another device. Returns true if anything changed.
    @discardableResult
    func mergeRemote(_ other: Library) -> Bool {
        var copy = library
        let result = copy.merge(other, ignoreTombstonesBefore: LibraryStore.tombstoneCutoff())
        if result.changed {
            library = copy
            rebuild()
            saveNow()
            onChanged?()
            if !result.addedBookmarkIDs.isEmpty { onRemoteAdded?(result.addedBookmarkIDs) }
        }
        return result.changed
    }

    /// Tombstones older than this may be pruned (v1.1: 30 days).
    static func tombstoneCutoff() -> Date {
        Date().addingTimeInterval(-30 * 24 * 3600)
    }

    /// Removes tombstones every known Mac has seen. Returns how many were removed.
    @discardableResult
    func pruneTombstones(peers: [PeerSnapshot]) -> Int {
        var copy = library
        let n = copy.pruneTombstones(before: LibraryStore.tombstoneCutoff(), peers: peers)
        if n > 0 {
            library = copy
            rebuild()
            saveNow()
        }
        return n
    }

    /// Replaces everything (used by "Restore from JSON backup").
    func replaceLibrary(_ new: Library) {
        library = new
        library.formatVersion = Library.currentFormatVersion
        undoManager.removeAllActions()
        commit()
    }

    func bookmarksNeedingMetadata() -> [UUID] {
        live.filter { $0.metadataFetchedAt == nil }.map { $0.id }
    }
}
