import Foundation

// Per-field last-writer-wins (v1.1).
//
// Every synced field of a bookmark or collection has its own modification stamp. Stamps are stored
// sparsely: `fieldDates[field]` when the field was edited in v1.1, otherwise `fieldBase`. Files written by
// v1 have neither key, so every field of a v1 record takes the record's `modifiedAt` – exactly v1's
// whole-record semantics – and v1 and v1.1 Macs can share a sync folder.
//
// Merging takes, field by field, the value with the newer stamp. A permanent deletion (`deleted = true`
// on a bookmark or highlight) is sticky: once a Mac has seen it, no later edit brings the record back.

// MARK: - Highlight

struct Highlight: Codable, Identifiable, Hashable {
    var id: UUID
    var bookmarkID: UUID
    /// The highlighted text, as shown in the reader.
    var text: String
    /// Up to ~40 characters before/after the text, used to find the right occurrence again.
    var prefix: String
    var suffix: String
    var color: HighlightColor
    var note: String
    var createdAt: Date
    var modifiedAt: Date
    var deleted: Bool
    /// v1.2: zero-based page of a PDF highlight.
    var page: Int?
    /// v1.2: where an imported highlight was in its book ("Page 12 · Location 170").
    var location: String?

    init(bookmarkID: UUID, text: String, prefix: String, suffix: String, color: HighlightColor, note: String = "") {
        self.id = UUID()
        self.bookmarkID = bookmarkID
        self.text = text
        self.prefix = prefix
        self.suffix = suffix
        self.color = color
        self.note = note
        self.createdAt = Date()
        self.modifiedAt = Date()
        self.deleted = false
    }

    enum CodingKeys: String, CodingKey {
        case id, bookmarkID, text, prefix, suffix, color, note, createdAt, modifiedAt, deleted, page, location
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        bookmarkID = try c.decode(UUID.self, forKey: .bookmarkID)
        text = c.value(.text, "")
        prefix = c.value(.prefix, "")
        suffix = c.value(.suffix, "")
        color = c.value(.color, HighlightColor.yellow)
        note = c.value(.note, "")
        createdAt = c.value(.createdAt, Date())
        modifiedAt = c.value(.modifiedAt, Date.distantPast)
        deleted = c.value(.deleted, false)
        page = c.value(.page, Int?.none)
        location = c.value(.location, String?.none)
    }
}

enum HighlightColor: String, Codable, CaseIterable, Identifiable {
    case yellow, green, blue, pink, purple

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Background colour used in the reader (CSS) – readable in light and dark themes.
    var css: String {
        switch self {
        case .yellow: return "rgba(255, 214, 10, 0.45)"
        case .green: return "rgba(52, 199, 89, 0.38)"
        case .blue: return "rgba(10, 132, 255, 0.32)"
        case .pink: return "rgba(255, 55, 135, 0.32)"
        case .purple: return "rgba(175, 82, 222, 0.34)"
        }
    }
}

// MARK: - Bookmark fields

enum BookmarkField: String, CaseIterable {
    case url, title, summary, note, tags, collection, pinned, readLater, preview, trash, ai, deleted
}

extension Bookmark {
    func stamp(_ f: BookmarkField) -> Date { fieldDates[f.rawValue] ?? fieldBase }

    static func sameValue(_ f: BookmarkField, _ a: Bookmark, _ b: Bookmark) -> Bool {
        switch f {
        case .url: return a.url == b.url
        case .title: return a.title == b.title
        case .summary: return a.summary == b.summary
        case .note: return a.note == b.note
        case .tags: return a.tags == b.tags
        case .collection: return a.collectionID == b.collectionID
        case .pinned: return a.isPinned == b.isPinned
        case .readLater: return a.isReadLater == b.isReadLater
        case .preview: return a.faviconURL == b.faviconURL && a.imageURL == b.imageURL && a.siteName == b.siteName
        case .trash: return a.trashedAt == b.trashedAt
        case .ai: return a.aiSummary == b.aiSummary
        case .deleted: return a.deleted == b.deleted
        }
    }

    mutating func copyField(_ f: BookmarkField, from o: Bookmark) {
        switch f {
        case .url: url = o.url
        case .title: title = o.title
        case .summary: summary = o.summary
        case .note: note = o.note
        case .tags: tags = o.tags
        case .collection: collectionID = o.collectionID
        case .pinned: isPinned = o.isPinned
        case .readLater: isReadLater = o.isReadLater
        case .preview:
            faviconURL = o.faviconURL
            imageURL = o.imageURL
            siteName = o.siteName
        case .trash: trashedAt = o.trashedAt
        case .ai: aiSummary = o.aiSummary
        case .deleted: deleted = o.deleted
        }
    }

    /// Stamps every synced field that differs from `old` with `date`. Returns true if any field changed.
    @discardableResult
    mutating func stampChanges(from old: Bookmark, at date: Date) -> Bool {
        var any = false
        for f in BookmarkField.allCases where !Bookmark.sameValue(f, self, old) {
            fieldDates[f.rawValue] = date
            any = true
        }
        return any
    }

    /// When the bookmark was permanently deleted (for tombstone pruning).
    var deletedAt: Date { deleted ? stamp(.deleted) : .distantFuture }

    /// Per-field merge of `remote` into `local`. Returns nil when nothing changes.
    static func merged(local: Bookmark, remote: Bookmark) -> Bookmark? {
        if local.deleted { return nil } // sticky tombstone
        var m = local
        var changed = false
        if remote.deleted {
            m.deleted = true
            m.title = ""
            m.summary = ""
            m.note = ""
            m.tags = []
            m.imageURL = nil
            m.faviconURL = nil
            m.aiSummary = ""
            m.fieldDates[BookmarkField.deleted.rawValue] = remote.stamp(.deleted)
            m.modifiedAt = max(local.modifiedAt, remote.modifiedAt)
            return m
        }
        for f in BookmarkField.allCases where f != .deleted {
            let rd = remote.stamp(f)
            let ld = local.stamp(f)
            if rd > ld {
                if !sameValue(f, m, remote) { m.copyField(f, from: remote) }
                m.fieldDates[f.rawValue] = rd
                changed = true
            }
        }
        // Local bookkeeping: never an "edit", but keep the larger values.
        if remote.openCount > m.openCount {
            m.openCount = remote.openCount
            changed = true
        }
        if let ro = remote.lastOpenedAt, ro > (m.lastOpenedAt ?? .distantPast) {
            m.lastOpenedAt = ro
            changed = true
        }
        if let rs = remote.resurfaceAfter, rs > (m.resurfaceAfter ?? .distantPast) {
            m.resurfaceAfter = rs
            changed = true
        }
        if !changed { return nil }
        m.modifiedAt = max(local.modifiedAt, remote.modifiedAt)
        return m
    }
}

// MARK: - Collection fields

enum CollectionField: String, CaseIterable {
    case name, parent, symbol, color, sortIndex, openWith, deleted
}

extension BookmarkCollection {
    func stamp(_ f: CollectionField) -> Date { fieldDates[f.rawValue] ?? fieldBase }

    static func sameValue(_ f: CollectionField, _ a: BookmarkCollection, _ b: BookmarkCollection) -> Bool {
        switch f {
        case .name: return a.name == b.name
        case .parent: return a.parentID == b.parentID
        case .symbol: return a.symbol == b.symbol
        case .color: return a.color == b.color
        case .sortIndex: return a.sortIndex == b.sortIndex
        case .openWith: return a.openWith == b.openWith
        case .deleted: return a.deleted == b.deleted
        }
    }

    mutating func copyField(_ f: CollectionField, from o: BookmarkCollection) {
        switch f {
        case .name: name = o.name
        case .parent: parentID = o.parentID
        case .symbol: symbol = o.symbol
        case .color: color = o.color
        case .sortIndex: sortIndex = o.sortIndex
        case .openWith: openWith = o.openWith
        case .deleted: deleted = o.deleted
        }
    }

    @discardableResult
    mutating func stampChanges(from old: BookmarkCollection, at date: Date) -> Bool {
        var any = false
        for f in CollectionField.allCases where !BookmarkCollection.sameValue(f, self, old) {
            fieldDates[f.rawValue] = date
            any = true
        }
        return any
    }

    var deletedAt: Date { deleted ? stamp(.deleted) : .distantFuture }

    /// Collections are not sticky-deleted (deleting one is undoable); `deleted` is an ordinary field.
    static func merged(local: BookmarkCollection, remote: BookmarkCollection) -> BookmarkCollection? {
        var m = local
        var changed = false
        for f in CollectionField.allCases {
            let rd = remote.stamp(f)
            if rd > local.stamp(f) {
                if !sameValue(f, m, remote) { m.copyField(f, from: remote) }
                m.fieldDates[f.rawValue] = rd
                changed = true
            }
        }
        if !changed { return nil }
        m.modifiedAt = max(local.modifiedAt, remote.modifiedAt)
        return m
    }
}

// MARK: - Library merge & tombstone pruning

/// What another Mac's sync file says, reduced to what pruning needs.
struct PeerSnapshot {
    var writtenAt: Date
    /// IDs of every bookmark, collection, filter and highlight the peer has and has NOT deleted.
    var liveIDs: Set<UUID>
}

struct MergeResult {
    var changed = false
    var addedBookmarkIDs: [UUID] = []
}

extension Library {
    /// Merges `other` into self. Tombstones deleted before `ignoreTombstonesBefore` that we don't have
    /// are not added (we pruned them already; a v1 peer may still carry them).
    mutating func merge(_ other: Library, ignoreTombstonesBefore cutoff: Date? = nil) -> MergeResult {
        var result = MergeResult()

        var bIndex: [UUID: Int] = [:]
        for (i, b) in bookmarks.enumerated() { bIndex[b.id] = i }
        for remote in other.bookmarks {
            if let i = bIndex[remote.id] {
                if let m = Bookmark.merged(local: bookmarks[i], remote: remote) {
                    bookmarks[i] = m
                    result.changed = true
                }
            } else {
                if remote.deleted, let c = cutoff, remote.deletedAt < c { continue }
                bIndex[remote.id] = bookmarks.count
                let r = remote
                bookmarks.append(r)
                if r.isLive { result.addedBookmarkIDs.append(r.id) }
                result.changed = true
            }
        }

        var cIndex: [UUID: Int] = [:]
        for (i, c) in collections.enumerated() { cIndex[c.id] = i }
        for remote in other.collections {
            if let i = cIndex[remote.id] {
                if let m = BookmarkCollection.merged(local: collections[i], remote: remote) {
                    collections[i] = m
                    result.changed = true
                }
            } else {
                if remote.deleted, let c = cutoff, remote.deletedAt < c { continue }
                cIndex[remote.id] = collections.count
                collections.append(remote)
                result.changed = true
            }
        }

        var fIndex: [UUID: Int] = [:]
        for (i, f) in filters.enumerated() { fIndex[f.id] = i }
        for remote in other.filters {
            if let i = fIndex[remote.id] {
                if remote.modifiedAt > filters[i].modifiedAt {
                    filters[i] = remote
                    result.changed = true
                }
            } else {
                if remote.deleted, let c = cutoff, remote.modifiedAt < c { continue }
                fIndex[remote.id] = filters.count
                filters.append(remote)
                result.changed = true
            }
        }

        var tIndex: [String: Int] = [:]
        for (i, t) in tagStyles.enumerated() { tIndex[t.key] = i }
        for remote in other.tagStyles {
            if let i = tIndex[remote.key] {
                if remote.modifiedAt > tagStyles[i].modifiedAt {
                    tagStyles[i] = remote
                    result.changed = true
                }
            } else {
                tIndex[remote.key] = tagStyles.count
                tagStyles.append(remote)
                result.changed = true
            }
        }

        var hIndex: [UUID: Int] = [:]
        for (i, h) in highlights.enumerated() { hIndex[h.id] = i }
        for remote in other.highlights {
            if let i = hIndex[remote.id] {
                let local = highlights[i]
                if local.deleted { continue } // sticky
                if remote.deleted || remote.modifiedAt > local.modifiedAt {
                    var h = remote
                    // A v1.1 Mac drops these two when it edits a highlight; they never change, so keep ours.
                    if h.page == nil { h.page = local.page }
                    if h.location == nil { h.location = local.location }
                    highlights[i] = h
                    result.changed = true
                }
            } else {
                if remote.deleted, let c = cutoff, remote.modifiedAt < c { continue }
                hIndex[remote.id] = highlights.count
                highlights.append(remote)
                result.changed = true
            }
        }

        // v1.2 records: newest edit of the whole record wins, like saved filters.
        if Library.mergeRecords(&rules, other.rules, cutoff: cutoff, date: { $0.modifiedAt }, isDeleted: { $0.deleted }) { result.changed = true }
        if Library.mergeRecords(&sessions, other.sessions, cutoff: cutoff, date: { $0.modifiedAt }, isDeleted: { $0.deleted }) { result.changed = true }
        return result
    }

    private static func mergeRecords<T: Identifiable>(_ mine: inout [T], _ theirs: [T], cutoff: Date?, date: (T) -> Date,
                                                      isDeleted: (T) -> Bool) -> Bool where T.ID == UUID {
        var changed = false
        for remote in theirs {
            if let i = mine.firstIndex(where: { $0.id == remote.id }) {
                if date(remote) > date(mine[i]) { mine[i] = remote; changed = true }
            } else {
                if isDeleted(remote), let c = cutoff, date(remote) < c { continue }
                mine.append(remote)
                changed = true
            }
        }
        return changed
    }

    /// IDs of everything this library has and has not deleted.
    var liveIDs: Set<UUID> {
        var s = Set<UUID>()
        for b in bookmarks where !b.deleted { s.insert(b.id) }
        for c in collections where !c.deleted { s.insert(c.id) }
        for f in filters where !f.deleted { s.insert(f.id) }
        for h in highlights where !h.deleted { s.insert(h.id) }
        for r in rules where !r.deleted { s.insert(r.id) }
        for t in sessions where !t.deleted { s.insert(t.id) }
        return s
    }

    /// Removes tombstones deleted before `cutoff` that every known peer has seen: the peer wrote its file after
    /// the deletion and does not hold the record alive. A peer whose file is older than a deletion blocks
    /// pruning of that record, so a Mac that was offline can never resurrect it. Returns how many were removed.
    mutating func pruneTombstones(before cutoff: Date, peers: [PeerSnapshot]) -> Int {
        func seenByAll(_ id: UUID, _ deletedAt: Date) -> Bool {
            if deletedAt >= cutoff { return false }
            for p in peers {
                if p.writtenAt <= deletedAt { return false }
                if p.liveIDs.contains(id) { return false }
            }
            return true
        }
        func total() -> Int { bookmarks.count + collections.count + filters.count + highlights.count + rules.count + sessions.count }
        let before = total()
        bookmarks.removeAll { $0.deleted && seenByAll($0.id, $0.deletedAt) }
        collections.removeAll { $0.deleted && seenByAll($0.id, $0.deletedAt) }
        filters.removeAll { $0.deleted && seenByAll($0.id, $0.modifiedAt) }
        // A highlight disappears with its bookmark too.
        let bookmarkIDs = Set(bookmarks.map { $0.id })
        highlights.removeAll { h in
            (h.deleted && seenByAll(h.id, h.modifiedAt)) || (!bookmarkIDs.contains(h.bookmarkID) && h.deleted)
        }
        rules.removeAll { $0.deleted && seenByAll($0.id, $0.modifiedAt) }
        sessions.removeAll { $0.deleted && seenByAll($0.id, $0.modifiedAt) }
        return before - total()
    }
}
