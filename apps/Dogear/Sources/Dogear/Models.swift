import Foundation
import SwiftUI

// MARK: - Link status

enum LinkStatus: String, Codable, CaseIterable {
    case ok
    case moved          // final URL differs from the saved one
    case notFound       // 404 / 410
    case unreachable    // DNS failure, connection refused, TLS failure
    case serverError    // 5xx
    case timeout
    case blocked        // 401 / 403 / 429: the site refused an automated request

    var label: String {
        switch self {
        case .ok: return "OK"
        case .moved: return "Moved"
        case .notFound: return "Not found"
        case .unreachable: return "Unreachable"
        case .serverError: return "Server error"
        case .timeout: return "Timed out"
        case .blocked: return "Blocked check"
        }
    }

    var symbol: String {
        switch self {
        case .ok: return "checkmark.circle"
        case .moved: return "arrow.turn.up.right"
        case .notFound: return "xmark.octagon"
        case .unreachable: return "wifi.exclamationmark"
        case .serverError: return "exclamationmark.triangle"
        case .timeout: return "clock.badge.exclamationmark"
        case .blocked: return "hand.raised"
        }
    }

    var color: Color {
        switch self {
        case .ok: return .green
        case .moved: return .blue
        case .notFound, .unreachable: return .red
        case .serverError, .timeout: return .orange
        case .blocked: return .secondary
        }
    }
}

enum LinkCheckMode: String, CaseIterable, Identifiable {
    case basic, standard, strict
    var id: String { rawValue }
    var label: String {
        switch self {
        case .basic: return "Basic — only 404 / 410"
        case .standard: return "Standard — also unreachable sites"
        case .strict: return "Strict — also server errors and timeouts"
        }
    }

    func isBroken(_ status: LinkStatus?) -> Bool {
        guard let status = status else { return false }
        switch self {
        case .basic: return status == .notFound
        case .standard: return status == .notFound || status == .unreachable
        case .strict: return status == .notFound || status == .unreachable || status == .serverError || status == .timeout
        }
    }
}

// MARK: - Bookmark

struct Bookmark: Codable, Identifiable, Hashable {
    var id: UUID
    var url: String
    var title: String
    var summary: String
    var note: String
    var tags: [String]
    var folderID: UUID?
    var isPinned: Bool
    var isReadLater: Bool
    var faviconURL: String?
    var imageURL: String?
    var siteName: String?
    var createdAt: Date
    var updatedAt: Date
    var lastOpenedAt: Date?
    var openCount: Int
    var trashedAt: Date?
    var linkStatus: LinkStatus?
    var linkCheckedAt: Date?
    var finalURL: String?
    var metadataFetchedAt: Date?

    init(url: String, title: String = "", folderID: UUID? = nil) {
        let now = Date()
        self.id = UUID()
        self.url = url
        self.title = title
        self.summary = ""
        self.note = ""
        self.tags = []
        self.folderID = folderID
        self.isPinned = false
        self.isReadLater = false
        self.faviconURL = nil
        self.imageURL = nil
        self.siteName = nil
        self.createdAt = now
        self.updatedAt = now
        self.lastOpenedAt = nil
        self.openCount = 0
        self.trashedAt = nil
        self.linkStatus = nil
        self.linkCheckedAt = nil
        self.finalURL = nil
        self.metadataFetchedAt = nil
    }

    enum CodingKeys: String, CodingKey {
        case id, url, title, summary, note, tags, folderID, isPinned, isReadLater, faviconURL, imageURL, siteName
        case createdAt, updatedAt, lastOpenedAt, openCount, trashedAt, linkStatus, linkCheckedAt, finalURL, metadataFetchedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        url = try c.decodeIfPresent(String.self, forKey: .url) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        folderID = try c.decodeIfPresent(UUID.self, forKey: .folderID)
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isReadLater = try c.decodeIfPresent(Bool.self, forKey: .isReadLater) ?? false
        faviconURL = try c.decodeIfPresent(String.self, forKey: .faviconURL)
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        siteName = try c.decodeIfPresent(String.self, forKey: .siteName)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        lastOpenedAt = try c.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
        openCount = try c.decodeIfPresent(Int.self, forKey: .openCount) ?? 0
        trashedAt = try c.decodeIfPresent(Date.self, forKey: .trashedAt)
        linkStatus = try? c.decodeIfPresent(LinkStatus.self, forKey: .linkStatus)
        linkCheckedAt = try c.decodeIfPresent(Date.self, forKey: .linkCheckedAt)
        finalURL = try c.decodeIfPresent(String.self, forKey: .finalURL)
        metadataFetchedAt = try c.decodeIfPresent(Date.self, forKey: .metadataFetchedAt)
    }

    var urlValue: URL? { URL(string: url) }

    var host: String {
        guard let h = URL(string: url)?.host else { return url }
        if h.hasPrefix("www.") { return String(h.dropFirst(4)) }
        return h
    }

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? host : t
    }

    var effectiveFaviconURL: String? {
        if let f = faviconURL, !f.isEmpty { return f }
        guard let u = URL(string: url), let scheme = u.scheme, let host = u.host else { return nil }
        return "\(scheme)://\(host)/favicon.ico"
    }

    var isTrashed: Bool { trashedAt != nil }

    var markdownLink: String {
        let t = displayTitle.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        return "[\(t)](\(url))"
    }
}

// MARK: - Folder (a "collection" in the UI)

struct Folder: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var parentID: UUID?
    var symbol: String
    var colorName: String
    var sortIndex: Double
    var createdAt: Date
    var updatedAt: Date

    init(name: String, parentID: UUID? = nil, symbol: String = "folder", colorName: String = "blue", sortIndex: Double = 0) {
        self.id = UUID()
        self.name = name
        self.parentID = parentID
        self.symbol = symbol
        self.colorName = colorName
        self.sortIndex = sortIndex
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    enum CodingKeys: String, CodingKey {
        case id, name, parentID, symbol, colorName, sortIndex, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        parentID = try c.decodeIfPresent(UUID.self, forKey: .parentID)
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? "folder"
        colorName = try c.decodeIfPresent(String.self, forKey: .colorName) ?? "blue"
        sortIndex = try c.decodeIfPresent(Double.self, forKey: .sortIndex) ?? 0
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }

    var color: Color { Palette.color(colorName) }
}

// MARK: - Tag style (colour for a tag name)

struct TagStyle: Codable, Identifiable, Hashable {
    var id: String          // lowercased tag name
    var name: String
    var colorName: String
    var updatedAt: Date

    init(name: String, colorName: String) {
        self.id = name.lowercased()
        self.name = name
        self.colorName = colorName
        self.updatedAt = Date()
    }
}

// MARK: - Saved filter (a saved search query)

struct SavedFilter: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var query: String
    var symbol: String
    var sortIndex: Double
    var updatedAt: Date

    init(name: String, query: String, symbol: String = "line.3.horizontal.decrease.circle") {
        self.id = UUID()
        self.name = name
        self.query = query
        self.symbol = symbol
        self.sortIndex = Date().timeIntervalSince1970
        self.updatedAt = Date()
    }
}

// MARK: - Tombstone (a permanently deleted record)

struct Tombstone: Codable, Hashable {
    var id: String
    var deletedAt: Date
}

// MARK: - Library (the whole document)

struct Library: Codable {
    var schemaVersion: Int
    var bookmarks: [Bookmark]
    var folders: [Folder]
    var tagStyles: [TagStyle]
    var filters: [SavedFilter]
    var tombstones: [Tombstone]

    init() {
        schemaVersion = 1
        bookmarks = []
        folders = []
        tagStyles = []
        filters = []
        tombstones = []
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, bookmarks, folders, tagStyles, filters, tombstones
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        bookmarks = try c.decodeIfPresent([Bookmark].self, forKey: .bookmarks) ?? []
        folders = try c.decodeIfPresent([Folder].self, forKey: .folders) ?? []
        tagStyles = try c.decodeIfPresent([TagStyle].self, forKey: .tagStyles) ?? []
        filters = try c.decodeIfPresent([SavedFilter].self, forKey: .filters) ?? []
        tombstones = try c.decodeIfPresent([Tombstone].self, forKey: .tombstones) ?? []
    }

    static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) {
                if let date = ISO8601Parsing.parse(s) { return date }
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Bad date \(s)")
            }
            let t = try c.decode(Double.self)
            return Date(timeIntervalSinceReferenceDate: t)
        }
        return d
    }
}

enum ISO8601Parsing {
    static func parse(_ s: String) -> Date? {
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: s) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: s)
    }
}

// MARK: - Merge (used by sync)

enum LibraryMerger {
    static let tombstoneLifetime: TimeInterval = 90 * 24 * 3600

    /// Merges `other` into `base` per record. Newest `updatedAt` wins; tombstones beat older edits.
    /// Returns the merged library and whether it differs from `base`.
    static func merge(_ base: Library, with other: Library) -> (Library, Bool) {
        var changed = false
        var result = base

        // Tombstones: union, keep the latest deletion per id.
        var tombs: [String: Date] = [:]
        for t in base.tombstones { tombs[t.id] = max(tombs[t.id] ?? .distantPast, t.deletedAt) }
        for t in other.tombstones {
            let existing = tombs[t.id]
            if existing == nil || t.deletedAt > existing! {
                tombs[t.id] = t.deletedAt
                changed = true
            }
        }
        let cutoff = Date().addingTimeInterval(-tombstoneLifetime)
        result.tombstones = tombs.filter { $0.value > cutoff }.map { Tombstone(id: $0.key, deletedAt: $0.value) }.sorted { $0.id < $1.id }

        func isDead(_ id: String, _ updated: Date) -> Bool {
            if let d = tombs[id] { return d >= updated }
            return false
        }

        // Bookmarks
        var bm: [UUID: Bookmark] = [:]
        var order: [UUID] = []
        for b in base.bookmarks { bm[b.id] = b; order.append(b.id) }
        for b in other.bookmarks {
            if let existing = bm[b.id] {
                if b.updatedAt > existing.updatedAt { bm[b.id] = b; changed = true }
            } else {
                bm[b.id] = b; order.append(b.id); changed = true
            }
        }
        var newBookmarks: [Bookmark] = []
        for id in order {
            guard let b = bm[id] else { continue }
            if isDead(id.uuidString, b.updatedAt) {
                if base.bookmarks.contains(where: { $0.id == id }) { changed = true }
                continue
            }
            newBookmarks.append(b)
        }
        result.bookmarks = newBookmarks

        // Folders
        var fm: [UUID: Folder] = [:]
        var forder: [UUID] = []
        for f in base.folders { fm[f.id] = f; forder.append(f.id) }
        for f in other.folders {
            if let existing = fm[f.id] {
                if f.updatedAt > existing.updatedAt { fm[f.id] = f; changed = true }
            } else {
                fm[f.id] = f; forder.append(f.id); changed = true
            }
        }
        var newFolders: [Folder] = []
        for id in forder {
            guard let f = fm[id] else { continue }
            if isDead(id.uuidString, f.updatedAt) {
                if base.folders.contains(where: { $0.id == id }) { changed = true }
                continue
            }
            newFolders.append(f)
        }
        result.folders = newFolders

        // Tag styles
        var tm: [String: TagStyle] = [:]
        var torder: [String] = []
        for t in base.tagStyles { tm[t.id] = t; torder.append(t.id) }
        for t in other.tagStyles {
            if let existing = tm[t.id] {
                if t.updatedAt > existing.updatedAt { tm[t.id] = t; changed = true }
            } else {
                tm[t.id] = t; torder.append(t.id); changed = true
            }
        }
        result.tagStyles = torder.compactMap { tm[$0] }.filter { !isDead("tag:" + $0.id, $0.updatedAt) }

        // Filters
        var sm: [UUID: SavedFilter] = [:]
        var sorder: [UUID] = []
        for s in base.filters { sm[s.id] = s; sorder.append(s.id) }
        for s in other.filters {
            if let existing = sm[s.id] {
                if s.updatedAt > existing.updatedAt { sm[s.id] = s; changed = true }
            } else {
                sm[s.id] = s; sorder.append(s.id); changed = true
            }
        }
        var newFilters: [SavedFilter] = []
        for id in sorder {
            guard let s = sm[id] else { continue }
            if isDead(id.uuidString, s.updatedAt) {
                if base.filters.contains(where: { $0.id == id }) { changed = true }
                continue
            }
            newFilters.append(s)
        }
        result.filters = newFilters

        return (result, changed)
    }
}

// MARK: - Palette

enum Palette {
    static let names: [String] = ["blue", "purple", "pink", "red", "orange", "yellow", "green", "mint", "teal", "cyan", "indigo", "brown", "gray"]

    static func color(_ name: String) -> Color {
        switch name {
        case "blue": return .blue
        case "purple": return .purple
        case "pink": return .pink
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "mint": return .mint
        case "teal": return .teal
        case "cyan": return .cyan
        case "indigo": return .indigo
        case "brown": return .brown
        default: return .gray
        }
    }

    static func stableColorName(for text: String) -> String {
        var hash: UInt32 = 2166136261
        for byte in text.lowercased().utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16777619
        }
        return names[Int(hash % UInt32(names.count - 1))]
    }

    static let folderSymbols: [String] = [
        "folder", "tray", "archivebox", "bookmark", "star", "heart", "flag", "tag", "book", "books.vertical",
        "newspaper", "doc.text", "graduationcap", "briefcase", "hammer", "wrench.and.screwdriver", "paintbrush",
        "photo", "film", "music.note", "gamecontroller", "cart", "bag", "creditcard", "house", "airplane",
        "car", "globe", "map", "leaf", "flame", "bolt", "lightbulb", "cpu", "terminal", "chevron.left.forwardslash.chevron.right",
        "person", "person.2", "bubble.left", "envelope", "calendar", "clock", "chart.bar", "sparkles", "fork.knife", "cup.and.saucer",
        "dumbbell", "sportscourt", "pawprint", "camera"
    ]
}

// MARK: - URL helpers

enum URLTools {
    static let trackingParams: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id", "utm_name",
        "fbclid", "gclid", "dclid", "msclkid", "mc_cid", "mc_eid", "igshid", "ref_src", "ref", "_hsenc", "_hsmi", "yclid", "si"
    ]

    /// Key used to find duplicates: ignores scheme, www., trailing slash, fragment, tracking params and case of host.
    static func normalizedKey(_ raw: String) -> String {
        guard var comps = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return raw.lowercased()
        }
        var host = (comps.host ?? "").lowercased()
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        if host.hasPrefix("m.") { host = String(host.dropFirst(2)) }
        var path = comps.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/index.html") { path = String(path.dropLast(11)) }
        var query = ""
        if let items = comps.queryItems {
            let kept = items.filter { !trackingParams.contains($0.name.lowercased()) }
                .sorted { $0.name < $1.name }
            if !kept.isEmpty {
                query = "?" + kept.map { "\($0.name)=\($0.value ?? "")" }.joined(separator: "&")
            }
        }
        comps.fragment = nil
        var port = ""
        if let p = comps.port, p != 80, p != 443 { port = ":\(p)" }
        return host + port + path + query
    }

    /// Turns user input into a URL string, adding https:// when the scheme is missing.
    static func cleanURLString(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if s.hasPrefix("<") && s.hasSuffix(">") { s = String(s.dropFirst().dropLast()) }
        if s.contains(" ") || s.contains("\n") { return nil }
        if !s.contains("://") {
            if s.hasPrefix("mailto:") || s.hasPrefix("file:") { return s }
            guard s.contains(".") else { return nil }
            s = "https://" + s
        }
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased() else { return nil }
        if scheme == "http" || scheme == "https" {
            guard let h = u.host, !h.isEmpty else { return nil }
        }
        return s
    }

    /// Extracts every URL found in a block of text (one per line, or anywhere in the text).
    static func extractURLs(from text: String) -> [String] {
        var results: [String] = []
        var seen = Set<String>()
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let ns = text as NSString
            for m in detector.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) {
                if let u = m.url, let scheme = u.scheme, scheme == "http" || scheme == "https" {
                    let s = u.absoluteString
                    if !seen.contains(s) { seen.insert(s); results.append(s) }
                }
            }
        }
        if results.isEmpty {
            for line in text.components(separatedBy: .newlines) {
                if let s = cleanURLString(line), !seen.contains(s) { seen.insert(s); results.append(s) }
            }
        }
        return results
    }
}
