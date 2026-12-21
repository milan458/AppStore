import Foundation
import SwiftUI
import AppKit

struct FolderNode: Identifiable, Hashable {
    let folder: Folder
    var children: [FolderNode]?
    var id: UUID { folder.id }
}

struct FlatFolder: Identifiable, Hashable {
    let folder: Folder
    let depth: Int
    var id: UUID { folder.id }
}

struct TagCount: Identifiable, Hashable {
    let name: String
    let count: Int
    var id: String { name.lowercased() }
}

enum AddResult {
    case added(Bookmark)
    case existing(Bookmark)

    var bookmark: Bookmark {
        switch self {
        case .added(let b): return b
        case .existing(let b): return b
        }
    }

    var wasExisting: Bool {
        if case .existing = self { return true }
        return false
    }
}

@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var library: Library = Library()
    @Published private(set) var folderTree: [FolderNode] = []
    @Published private(set) var tagCounts: [TagCount] = []
    @Published private(set) var lastSaveError: String?

    /// Called (debounced) after any local change has been written to disk.
    var onLocalChangeSaved: (() -> Void)?

    private var saveTask: Task<Void, Never>?
    private var bookmarkIndex: [UUID: Int] = [:]

    let supportDirectory: URL
    let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        supportDirectory = base.appendingPathComponent("com.inertiaprojects.dogear", isDirectory: true)
        fileURL = supportDirectory.appendingPathComponent("library.json")
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        load()
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            library = Library()
            rebuildIndexes()
            return
        }
        do {
            library = try Library.makeDecoder().decode(Library.self, from: data)
        } catch {
            // Keep a copy of the unreadable file so nothing is lost, then start fresh.
            let backup = supportDirectory.appendingPathComponent("library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: fileURL, to: backup)
            library = Library()
            lastSaveError = "Could not read the library file. A backup was kept at \(backup.path)."
        }
        rebuildIndexes()
    }

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        writeToDisk()
    }

    private func writeToDisk() {
        do {
            let data = try Library.makeEncoder().encode(library)
            try data.write(to: fileURL, options: .atomic)
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            if Task.isCancelled { return }
            guard let self = self else { return }
            self.saveTask = nil
            self.writeToDisk()
            self.onLocalChangeSaved?()
        }
    }

    private func commit(_ newLibrary: Library) {
        library = newLibrary
        rebuildIndexes()
        scheduleSave()
    }

    /// Replaces the library with a merged copy that came from sync. Saves without echoing back.
    func applySynced(_ merged: Library) {
        library = merged
        rebuildIndexes()
        writeToDisk()
    }

    private func rebuildIndexes() {
        var idx: [UUID: Int] = [:]
        for (i, b) in library.bookmarks.enumerated() { idx[b.id] = i }
        bookmarkIndex = idx

        // Folder tree
        let folders = library.folders
        let ids = Set(folders.map { $0.id })
        var byParent: [UUID?: [Folder]] = [:]
        for f in folders {
            var parent = f.parentID
            if let p = parent, !ids.contains(p) || p == f.id { parent = nil }
            byParent[parent, default: []].append(f)
        }
        var visited = Set<UUID>()
        func build(_ parent: UUID?) -> [FolderNode] {
            let list = (byParent[parent] ?? []).sorted {
                if $0.sortIndex != $1.sortIndex { return $0.sortIndex < $1.sortIndex }
                return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            var nodes: [FolderNode] = []
            for f in list {
                if visited.contains(f.id) { continue }
                visited.insert(f.id)
                let kids = build(f.id)
                nodes.append(FolderNode(folder: f, children: kids.isEmpty ? nil : kids))
            }
            return nodes
        }
        var tree = build(nil)
        // Folders caught in a parent cycle are shown at the top level.
        for f in folders where !visited.contains(f.id) {
            visited.insert(f.id)
            tree.append(FolderNode(folder: f, children: nil))
        }
        folderTree = tree

        // Tags
        var counts: [String: (String, Int)] = [:]
        for b in library.bookmarks where b.trashedAt == nil {
            for t in b.tags {
                let key = t.lowercased()
                let existing = counts[key]
                counts[key] = (existing?.0 ?? t, (existing?.1 ?? 0) + 1)
            }
        }
        tagCounts = counts.values.map { TagCount(name: $0.0, count: $0.1) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Queries

    var activeBookmarks: [Bookmark] { library.bookmarks.filter { $0.trashedAt == nil } }
    var trashedBookmarks: [Bookmark] { library.bookmarks.filter { $0.trashedAt != nil } }

    func bookmark(_ id: UUID) -> Bookmark? {
        guard let i = bookmarkIndex[id], i < library.bookmarks.count else { return nil }
        return library.bookmarks[i]
    }

    func folder(_ id: UUID?) -> Folder? {
        guard let id = id else { return nil }
        return library.folders.first { $0.id == id }
    }

    func folderPath(_ id: UUID?) -> String {
        var names: [String] = []
        var cursor = id
        var count = 0
        while let c = cursor, let f = folder(c), count < 50 {
            names.insert(f.name, at: 0)
            cursor = f.parentID
            count += 1
        }
        return names.joined(separator: " › ")
    }

    /// The folder and all of its descendants.
    func folderAndDescendants(_ id: UUID) -> Set<UUID> {
        var result: Set<UUID> = [id]
        var changed = true
        while changed {
            changed = false
            for f in library.folders {
                if let p = f.parentID, result.contains(p), !result.contains(f.id) {
                    result.insert(f.id)
                    changed = true
                }
            }
        }
        return result
    }

    /// Flat list of folders in tree order with their depth, for pickers.
    var flatFolders: [FlatFolder] {
        var out: [FlatFolder] = []
        func walk(_ nodes: [FolderNode], _ depth: Int) {
            for n in nodes {
                out.append(FlatFolder(folder: n.folder, depth: depth))
                if let c = n.children { walk(c, depth + 1) }
            }
        }
        walk(folderTree, 0)
        return out
    }

    func tagStyle(_ name: String) -> TagStyle? {
        let key = name.lowercased()
        return library.tagStyles.first { $0.id == key }
    }

    func tagColor(_ name: String) -> Color {
        if let s = tagStyle(name) { return Palette.color(s.colorName) }
        return Palette.color(Palette.stableColorName(for: name))
    }

    func existingBookmark(matching url: String) -> Bookmark? {
        let key = URLTools.normalizedKey(url)
        return library.bookmarks.first { $0.trashedAt == nil && URLTools.normalizedKey($0.url) == key }
    }

    func searchContext(mode: LinkCheckMode) -> SearchContext {
        var names: [UUID: String] = [:]
        var parents: [UUID: UUID] = [:]
        for f in library.folders {
            names[f.id] = f.name
            if let p = f.parentID { parents[f.id] = p }
        }
        return SearchContext(folderNamesByID: names, folderParents: parents, brokenMode: mode)
    }

    // MARK: Bookmark mutations

    @discardableResult
    func addBookmark(url rawURL: String, title: String = "", folderID: UUID? = nil, tags: [String] = [],
                     note: String = "", readLater: Bool = false, pinned: Bool = false,
                     allowDuplicate: Bool = false) -> AddResult? {
        guard let url = URLTools.cleanURLString(rawURL) else { return nil }
        if !allowDuplicate, let existing = existingBookmark(matching: url) {
            // Re-saving an existing link updates it instead of creating a duplicate.
            update(existing.id) { b in
                if b.title.isEmpty && !title.isEmpty { b.title = title }
                for t in tags where !b.tags.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { b.tags.append(t) }
                if !note.isEmpty { b.note = b.note.isEmpty ? note : b.note + "\n\n" + note }
                if let f = folderID { b.folderID = f }
                if readLater { b.isReadLater = true }
                if pinned { b.isPinned = true }
            }
            return .existing(bookmark(existing.id) ?? existing)
        }
        var b = Bookmark(url: url, title: title, folderID: folderID)
        b.tags = normalizeTags(tags)
        b.note = note
        b.isReadLater = readLater
        b.isPinned = pinned
        var lib = library
        lib.bookmarks.insert(b, at: 0)
        commit(lib)
        return .added(b)
    }

    /// Bulk insert used by importers. Returns the number inserted.
    func insertBookmarks(_ items: [Bookmark], folders newFolders: [Folder]) {
        var lib = library
        lib.folders.append(contentsOf: newFolders)
        lib.bookmarks.insert(contentsOf: items, at: 0)
        commit(lib)
    }

    func update(_ id: UUID, _ body: (inout Bookmark) -> Void) {
        guard let i = bookmarkIndex[id], i < library.bookmarks.count else { return }
        var lib = library
        var b = lib.bookmarks[i]
        let before = b
        body(&b)
        if b == before { return }
        b.tags = normalizeTags(b.tags)
        b.updatedAt = Date()
        lib.bookmarks[i] = b
        commit(lib)
    }

    func updateMany(_ ids: Set<UUID>, _ body: (inout Bookmark) -> Void) {
        guard !ids.isEmpty else { return }
        var lib = library
        let now = Date()
        var any = false
        for i in lib.bookmarks.indices where ids.contains(lib.bookmarks[i].id) {
            var b = lib.bookmarks[i]
            let before = b
            body(&b)
            if b != before {
                b.tags = normalizeTags(b.tags)
                b.updatedAt = now
                lib.bookmarks[i] = b
                any = true
            }
        }
        if any { commit(lib) }
    }

    func trash(_ ids: Set<UUID>) {
        let now = Date()
        updateMany(ids) { $0.trashedAt = now }
    }

    func restore(_ ids: Set<UUID>) {
        let folderIDs = Set(library.folders.map { $0.id })
        updateMany(ids) { b in
            b.trashedAt = nil
            if let f = b.folderID, !folderIDs.contains(f) { b.folderID = nil }
        }
    }

    func deletePermanently(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        var lib = library
        let now = Date()
        lib.bookmarks.removeAll { ids.contains($0.id) }
        for id in ids { lib.tombstones.append(Tombstone(id: id.uuidString, deletedAt: now)) }
        commit(lib)
    }

    func emptyTrash() {
        deletePermanently(Set(trashedBookmarks.map { $0.id }))
    }

    func markOpened(_ id: UUID, clearReadLater: Bool) {
        update(id) { b in
            b.lastOpenedAt = Date()
            b.openCount += 1
            if clearReadLater { b.isReadLater = false }
        }
    }

    func applyMetadata(_ id: UUID, _ meta: PageMetadata, overwriteTitle: Bool) {
        update(id) { b in
            if overwriteTitle || b.title.trimmingCharacters(in: .whitespaces).isEmpty {
                if let t = meta.title, !t.isEmpty { b.title = t }
            }
            if let d = meta.description, !d.isEmpty, b.summary.isEmpty || overwriteTitle { b.summary = d }
            if let f = meta.faviconURL { b.faviconURL = f }
            if let i = meta.imageURL { b.imageURL = i }
            if let s = meta.siteName { b.siteName = s }
            b.metadataFetchedAt = Date()
        }
    }

    // MARK: Folder mutations

    @discardableResult
    func addFolder(name: String, parentID: UUID? = nil, symbol: String = "folder", colorName: String? = nil) -> Folder {
        let siblings = library.folders.filter { $0.parentID == parentID }
        let nextIndex = (siblings.map { $0.sortIndex }.max() ?? 0) + 1
        let f = Folder(name: name, parentID: parentID, symbol: symbol,
                       colorName: colorName ?? Palette.stableColorName(for: name), sortIndex: nextIndex)
        var lib = library
        lib.folders.append(f)
        commit(lib)
        return f
    }

    func updateFolder(_ id: UUID, _ body: (inout Folder) -> Void) {
        guard let i = library.folders.firstIndex(where: { $0.id == id }) else { return }
        var lib = library
        var f = lib.folders[i]
        body(&f)
        // Never allow a folder to become its own ancestor.
        if let p = f.parentID, folderAndDescendants(id).contains(p) { f.parentID = lib.folders[i].parentID }
        f.updatedAt = Date()
        lib.folders[i] = f
        commit(lib)
    }

    func moveFolder(_ id: UUID, direction: Int) {
        guard let f = folder(id) else { return }
        let siblings = library.folders.filter { $0.parentID == f.parentID }.sorted {
            if $0.sortIndex != $1.sortIndex { return $0.sortIndex < $1.sortIndex }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        guard let pos = siblings.firstIndex(where: { $0.id == id }) else { return }
        let target = pos + direction
        guard target >= 0, target < siblings.count else { return }
        var ordered = siblings
        ordered.swapAt(pos, target)
        var lib = library
        let now = Date()
        for (n, s) in ordered.enumerated() {
            if let i = lib.folders.firstIndex(where: { $0.id == s.id }) {
                if lib.folders[i].sortIndex != Double(n) {
                    lib.folders[i].sortIndex = Double(n)
                    lib.folders[i].updatedAt = now
                }
            }
        }
        commit(lib)
    }

    /// Deletes a folder and its sub-folders. Bookmarks inside move to Unsorted.
    func deleteFolder(_ id: UUID) {
        let doomed = folderAndDescendants(id)
        var lib = library
        let now = Date()
        lib.folders.removeAll { doomed.contains($0.id) }
        for i in lib.bookmarks.indices {
            if let f = lib.bookmarks[i].folderID, doomed.contains(f) {
                lib.bookmarks[i].folderID = nil
                lib.bookmarks[i].updatedAt = now
            }
        }
        for d in doomed { lib.tombstones.append(Tombstone(id: d.uuidString, deletedAt: now)) }
        commit(lib)
    }

    // MARK: Tags

    func normalizeTags(_ tags: [String]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for t in tags {
            var clean = t.trimmingCharacters(in: .whitespacesAndNewlines)
            while clean.hasPrefix("#") { clean.removeFirst() }
            clean = clean.replacingOccurrences(of: ",", with: " ").trimmingCharacters(in: .whitespaces)
            if clean.isEmpty { continue }
            let key = clean.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            // Reuse the spelling of an existing tag so "Swift" and "swift" stay one tag.
            if let existing = tagCounts.first(where: { $0.id == key }) { out.append(existing.name) } else { out.append(clean) }
        }
        return out
    }

    func renameTag(_ old: String, to new: String) {
        let newName = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty else { return }
        let key = old.lowercased()
        var lib = library
        let now = Date()
        for i in lib.bookmarks.indices {
            if lib.bookmarks[i].tags.contains(where: { $0.lowercased() == key }) {
                var tags = lib.bookmarks[i].tags.map { $0.lowercased() == key ? newName : $0 }
                var seen = Set<String>()
                tags = tags.filter { seen.insert($0.lowercased()).inserted }
                lib.bookmarks[i].tags = tags
                lib.bookmarks[i].updatedAt = now
            }
        }
        if let si = lib.tagStyles.firstIndex(where: { $0.id == key }) {
            var style = lib.tagStyles[si]
            lib.tagStyles.remove(at: si)
            lib.tombstones.append(Tombstone(id: "tag:" + key, deletedAt: now))
            style.id = newName.lowercased()
            style.name = newName
            style.updatedAt = now.addingTimeInterval(0.001)
            lib.tagStyles.removeAll { $0.id == style.id }
            lib.tagStyles.append(style)
        }
        commit(lib)
    }

    func deleteTag(_ name: String) {
        let key = name.lowercased()
        var lib = library
        let now = Date()
        for i in lib.bookmarks.indices {
            if lib.bookmarks[i].tags.contains(where: { $0.lowercased() == key }) {
                lib.bookmarks[i].tags.removeAll { $0.lowercased() == key }
                lib.bookmarks[i].updatedAt = now
            }
        }
        commit(lib)
    }

    func setTagColor(_ name: String, colorName: String) {
        var lib = library
        let key = name.lowercased()
        if let i = lib.tagStyles.firstIndex(where: { $0.id == key }) {
            lib.tagStyles[i].colorName = colorName
            lib.tagStyles[i].updatedAt = Date()
        } else {
            lib.tagStyles.append(TagStyle(name: name, colorName: colorName))
        }
        commit(lib)
    }

    // MARK: Saved filters

    @discardableResult
    func addFilter(name: String, query: String) -> SavedFilter {
        let f = SavedFilter(name: name, query: query)
        var lib = library
        lib.filters.append(f)
        commit(lib)
        return f
    }

    func updateFilter(_ id: UUID, _ body: (inout SavedFilter) -> Void) {
        guard let i = library.filters.firstIndex(where: { $0.id == id }) else { return }
        var lib = library
        body(&lib.filters[i])
        lib.filters[i].updatedAt = Date()
        commit(lib)
    }

    func deleteFilter(_ id: UUID) {
        var lib = library
        lib.filters.removeAll { $0.id == id }
        lib.tombstones.append(Tombstone(id: id.uuidString, deletedAt: Date()))
        commit(lib)
    }

    // MARK: Duplicates

    /// Groups of active bookmarks sharing a normalized URL, oldest first in each group.
    func duplicateGroups() -> [[Bookmark]] {
        var groups: [String: [Bookmark]] = [:]
        for b in library.bookmarks where b.trashedAt == nil {
            groups[URLTools.normalizedKey(b.url), default: []].append(b)
        }
        return groups.values.filter { $0.count > 1 }
            .map { $0.sorted { $0.createdAt < $1.createdAt } }
            .sorted { ($0.first?.displayTitle ?? "").localizedCaseInsensitiveCompare($1.first?.displayTitle ?? "") == .orderedAscending }
    }

    /// Keeps the oldest bookmark of a group, merges tags/notes/flags into it, and trashes the rest.
    func resolveDuplicateGroup(_ group: [Bookmark], keep keepID: UUID? = nil) {
        guard group.count > 1 else { return }
        let keeper = group.first(where: { $0.id == keepID }) ?? group[0]
        let others = group.filter { $0.id != keeper.id }
        update(keeper.id) { k in
            for o in others {
                for t in o.tags where !k.tags.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { k.tags.append(t) }
                if !o.note.isEmpty && !k.note.contains(o.note) { k.note = k.note.isEmpty ? o.note : k.note + "\n\n" + o.note }
                if o.isPinned { k.isPinned = true }
                if o.isReadLater { k.isReadLater = true }
                if k.folderID == nil, let f = o.folderID { k.folderID = f }
                if k.summary.isEmpty { k.summary = o.summary }
                if k.imageURL == nil { k.imageURL = o.imageURL }
                k.openCount += o.openCount
            }
        }
        trash(Set(others.map { $0.id }))
    }
}
