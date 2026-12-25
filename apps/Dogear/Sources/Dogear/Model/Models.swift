import Foundation
import SwiftUI

// MARK: - Decoding helper (lenient, so older/newer files from other Macs still load)

extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        if let v = try? decodeIfPresent(T.self, forKey: key) {
            return v
        }
        return fallback
    }
}

// MARK: - Palette

enum PaletteColor: String, Codable, CaseIterable, Identifiable {
    case gray, red, orange, yellow, green, mint, teal, blue, indigo, purple, pink, brown

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .gray: return .gray
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .mint: return .mint
        case .teal: return .teal
        case .blue: return .blue
        case .indigo: return .indigo
        case .purple: return .purple
        case .pink: return .pink
        case .brown: return .brown
        }
    }

    var title: String { rawValue.capitalized }
}

enum LinkStatus: String, Codable {
    case unknown
    case ok
    case broken
}

// MARK: - Bookmark

struct Bookmark: Codable, Identifiable, Hashable {
    var id: UUID
    var url: String
    var title: String
    var summary: String
    var note: String
    var tags: [String]
    var collectionID: UUID?
    var isPinned: Bool
    var isReadLater: Bool
    var faviconURL: String?
    var imageURL: String?
    var siteName: String?
    var createdAt: Date
    var modifiedAt: Date
    var lastOpenedAt: Date?
    var openCount: Int
    var trashedAt: Date?
    var deleted: Bool
    var linkStatus: LinkStatus
    var lastCheckedAt: Date?
    var metadataFetchedAt: Date?
    /// v1.1: one-line on-device AI summary (empty when not generated).
    var aiSummary: String
    /// v1.1: clock for every field that has no stamp of its own in `fieldDates` (see SyncClock.swift).
    var fieldBase: Date
    /// v1.1: per-field modification stamps, keyed by `BookmarkField.rawValue`. Sparse.
    var fieldDates: [String: Date]
    /// v1.2: "Not now" in Rediscover hides the link until this date. Bookkeeping like `openCount`: the later date wins.
    var resurfaceAfter: Date?

    init(url: String, title: String = "", summary: String = "", note: String = "", tags: [String] = [],
         collectionID: UUID? = nil, isPinned: Bool = false, isReadLater: Bool = false, createdAt: Date = Date()) {
        self.id = UUID()
        self.url = url
        self.title = title
        self.summary = summary
        self.note = note
        self.tags = tags
        self.collectionID = collectionID
        self.isPinned = isPinned
        self.isReadLater = isReadLater
        self.faviconURL = nil
        self.imageURL = nil
        self.siteName = nil
        self.createdAt = createdAt
        self.modifiedAt = Date()
        self.lastOpenedAt = nil
        self.openCount = 0
        self.trashedAt = nil
        self.deleted = false
        self.linkStatus = .unknown
        self.lastCheckedAt = nil
        self.metadataFetchedAt = nil
        self.aiSummary = ""
        self.fieldBase = self.modifiedAt
        self.fieldDates = [:]
        self.resurfaceAfter = nil
    }

    enum CodingKeys: String, CodingKey {
        case id, url, title, summary, note, tags, collectionID, isPinned, isReadLater, faviconURL, imageURL, siteName
        case createdAt, modifiedAt, lastOpenedAt, openCount, trashedAt, deleted, linkStatus, lastCheckedAt, metadataFetchedAt
        case aiSummary, fieldBase, fieldDates, resurfaceAfter
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        url = c.value(.url, "")
        title = c.value(.title, "")
        summary = c.value(.summary, "")
        note = c.value(.note, "")
        tags = c.value(.tags, [String]())
        collectionID = c.value(.collectionID, UUID?.none)
        isPinned = c.value(.isPinned, false)
        isReadLater = c.value(.isReadLater, false)
        faviconURL = c.value(.faviconURL, String?.none)
        imageURL = c.value(.imageURL, String?.none)
        siteName = c.value(.siteName, String?.none)
        createdAt = c.value(.createdAt, Date())
        modifiedAt = c.value(.modifiedAt, Date.distantPast)
        lastOpenedAt = c.value(.lastOpenedAt, Date?.none)
        openCount = c.value(.openCount, 0)
        trashedAt = c.value(.trashedAt, Date?.none)
        deleted = c.value(.deleted, false)
        linkStatus = c.value(.linkStatus, LinkStatus.unknown)
        lastCheckedAt = c.value(.lastCheckedAt, Date?.none)
        metadataFetchedAt = c.value(.metadataFetchedAt, Date?.none)
        aiSummary = c.value(.aiSummary, "")
        // Files written by v1 have no field clocks: every field takes the record's modifiedAt (v1 semantics).
        fieldBase = c.value(.fieldBase, modifiedAt)
        fieldDates = c.value(.fieldDates, [String: Date]())
        resurfaceAfter = c.value(.resurfaceAfter, Date?.none)
    }

    var urlValue: URL? { URL(string: url) }

    /// v1.2: a book created by a highlight import (`dogear://book/<key>`), not a web page.
    var isBook: Bool { url.hasPrefix("dogear://book/") }
    /// v1.2: a file on this Mac (local PDFs).
    var isFile: Bool { url.lowercased().hasPrefix("file:") }

    var host: String {
        if isBook { return "Book" }
        if isFile { return "Local file" }
        guard let h = URL(string: url)?.host else { return url }
        if h.hasPrefix("www.") { return String(h.dropFirst(4)) }
        return h
    }

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty && isFile { return urlValue?.lastPathComponent ?? host }
        return t.isEmpty ? host : t
    }

    var isLive: Bool { !deleted && trashedAt == nil }

    var markdownLink: String {
        let t = displayTitle.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
        return "[\(t)](\(url))"
    }

    var faviconCandidate: String? {
        if let f = faviconURL, !f.isEmpty { return f }
        guard let u = URL(string: url), let scheme = u.scheme, scheme.lowercased().hasPrefix("http"), let h = u.host else { return nil }
        return "\(scheme)://\(h)/favicon.ico"
    }
}

// MARK: - Collection

struct BookmarkCollection: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var parentID: UUID?
    var symbol: String
    var color: PaletteColor
    var sortIndex: Double
    var createdAt: Date
    var modifiedAt: Date
    var deleted: Bool
    /// v1.1: browser rule. `BrowserTarget.encoded` ("<app path>" or "<app path>|<profile dir>"), nil = default.
    var openWith: String?
    var fieldBase: Date
    var fieldDates: [String: Date]

    init(name: String, parentID: UUID? = nil, symbol: String = "folder", color: PaletteColor = .blue, sortIndex: Double = 0) {
        self.id = UUID()
        self.name = name
        self.parentID = parentID
        self.symbol = symbol
        self.color = color
        self.sortIndex = sortIndex
        self.createdAt = Date()
        self.modifiedAt = Date()
        self.deleted = false
        self.openWith = nil
        self.fieldBase = self.modifiedAt
        self.fieldDates = [:]
    }

    enum CodingKeys: String, CodingKey {
        case id, name, parentID, symbol, color, sortIndex, createdAt, modifiedAt, deleted
        case openWith, fieldBase, fieldDates
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = c.value(.name, "Untitled")
        parentID = c.value(.parentID, UUID?.none)
        symbol = c.value(.symbol, "folder")
        color = c.value(.color, PaletteColor.blue)
        sortIndex = c.value(.sortIndex, 0.0)
        createdAt = c.value(.createdAt, Date())
        modifiedAt = c.value(.modifiedAt, Date.distantPast)
        deleted = c.value(.deleted, false)
        openWith = c.value(.openWith, String?.none)
        fieldBase = c.value(.fieldBase, modifiedAt)
        fieldDates = c.value(.fieldDates, [String: Date]())
    }
}

// MARK: - Saved filter (saved search)

struct SavedFilter: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var query: String
    var symbol: String
    var createdAt: Date
    var modifiedAt: Date
    var deleted: Bool

    init(name: String, query: String, symbol: String = "line.3.horizontal.decrease.circle") {
        self.id = UUID()
        self.name = name
        self.query = query
        self.symbol = symbol
        self.createdAt = Date()
        self.modifiedAt = Date()
        self.deleted = false
    }

    enum CodingKeys: String, CodingKey {
        case id, name, query, symbol, createdAt, modifiedAt, deleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = c.value(.name, "Search")
        query = c.value(.query, "")
        symbol = c.value(.symbol, "line.3.horizontal.decrease.circle")
        createdAt = c.value(.createdAt, Date())
        modifiedAt = c.value(.modifiedAt, Date.distantPast)
        deleted = c.value(.deleted, false)
    }
}

// MARK: - Tag style

struct TagStyle: Codable, Hashable {
    var name: String
    var color: PaletteColor
    var modifiedAt: Date
    var deleted: Bool
    /// v1.1: browser rule for bookmarks with this tag (see BookmarkCollection.openWith).
    var openWith: String?
    /// v1.1: false when the style only carries an open-with rule and no colour.
    var hasColor: Bool

    init(name: String, color: PaletteColor) {
        self.name = name
        self.color = color
        self.modifiedAt = Date()
        self.deleted = false
        self.openWith = nil
        self.hasColor = true
    }

    enum CodingKeys: String, CodingKey {
        case name, color, modifiedAt, deleted, openWith, hasColor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.value(.name, "")
        color = c.value(.color, PaletteColor.gray)
        modifiedAt = c.value(.modifiedAt, Date.distantPast)
        deleted = c.value(.deleted, false)
        openWith = c.value(.openWith, String?.none)
        hasColor = c.value(.hasColor, true)
    }

    var key: String { name.lowercased() }
}

// MARK: - Library document

struct Library: Codable {
    /// 1 = v1.0. 2 = v1.1 (per-field clocks, highlights, open-with rules, aiSummary). Readers must ignore unknown keys.
    static let currentFormatVersion = 2

    var formatVersion: Int
    var bookmarks: [Bookmark]
    var collections: [BookmarkCollection]
    var filters: [SavedFilter]
    var tagStyles: [TagStyle]
    var highlights: [Highlight]
    /// v1.2. `formatVersion` stays 2 because nothing in it changed meaning; this only says which additions to expect.
    var rules: [FilingRule]
    var sessions: [TabSession]
    var schemaMinor: Int

    static let currentSchemaMinor = 1

    init() {
        formatVersion = Library.currentFormatVersion
        bookmarks = []
        collections = []
        filters = []
        tagStyles = []
        highlights = []
        rules = []
        sessions = []
        schemaMinor = Library.currentSchemaMinor
    }

    enum CodingKeys: String, CodingKey {
        case formatVersion, bookmarks, collections, filters, tagStyles, highlights, rules, sessions, schemaMinor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = c.value(.formatVersion, 1)
        bookmarks = c.value(.bookmarks, [Bookmark]())
        collections = c.value(.collections, [BookmarkCollection]())
        filters = c.value(.filters, [SavedFilter]())
        tagStyles = c.value(.tagStyles, [TagStyle]())
        highlights = c.value(.highlights, [Highlight]())
        rules = c.value(.rules, [FilingRule]())
        sessions = c.value(.sessions, [TabSession]())
        schemaMinor = c.value(.schemaMinor, 0)
    }
}

// MARK: - Sort & view mode

enum ViewMode: String, CaseIterable, Identifiable {
    case grid, list, compact
    var id: String { rawValue }
    var title: String {
        switch self {
        case .grid: return "Grid"
        case .list: return "List"
        case .compact: return "Compact"
        }
    }
    var symbol: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet.below.rectangle"
        case .compact: return "list.bullet"
        }
    }
}

enum SortOrder: String, CaseIterable, Identifiable {
    case newest, oldest, titleAZ, titleZA, site, mostOpened, recentlyOpened
    var id: String { rawValue }
    var title: String {
        switch self {
        case .newest: return "Date Added (Newest)"
        case .oldest: return "Date Added (Oldest)"
        case .titleAZ: return "Title (A–Z)"
        case .titleZA: return "Title (Z–A)"
        case .site: return "Website"
        case .mostOpened: return "Most Opened"
        case .recentlyOpened: return "Recently Opened"
        }
    }

    func sort(_ items: [Bookmark]) -> [Bookmark] {
        switch self {
        case .newest:
            return items.sorted { $0.createdAt > $1.createdAt }
        case .oldest:
            return items.sorted { $0.createdAt < $1.createdAt }
        case .titleAZ:
            return items.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        case .titleZA:
            return items.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedDescending }
        case .site:
            return items.sorted {
                if $0.host == $1.host { return $0.createdAt > $1.createdAt }
                return $0.host < $1.host
            }
        case .mostOpened:
            return items.sorted {
                if $0.openCount == $1.openCount { return $0.createdAt > $1.createdAt }
                return $0.openCount > $1.openCount
            }
        case .recentlyOpened:
            return items.sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
        }
    }
}

// MARK: - Sidebar

enum SidebarItem: Hashable {
    case all
    case unsorted
    case readLater
    case pinned
    case recent
    case broken
    case duplicates
    case trash
    case highlights
    case ask
    case rediscover
    case changes
    case sessions
    case collection(UUID)
    case tag(String)
    case filter(UUID)
}

/// Common SF Symbols offered for collections.
let collectionSymbols: [String] = [
    "folder", "tray", "archivebox", "bookmark", "star", "heart", "flag", "tag", "bolt", "lightbulb",
    "book", "books.vertical", "newspaper", "doc.text", "graduationcap", "briefcase", "cart", "creditcard",
    "hammer", "wrench.and.screwdriver", "chevron.left.forwardslash.chevron.right", "terminal", "cpu",
    "paintbrush", "paintpalette", "photo", "camera", "film", "music.note", "gamecontroller", "sportscourt",
    "airplane", "car", "map", "globe", "house", "building.2", "fork.knife", "cup.and.saucer", "leaf",
    "pawprint", "person", "person.2", "sparkles", "brain", "chart.bar", "dollarsign.circle", "gift",
]
