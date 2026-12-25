import Foundation

// v1.2 auto-filing rules: "if the site is github.com, put it in Code and tag it #dev".
// Rules are part of the library file and sync. v1.1 ignores them.

enum RuleField: String, Codable, CaseIterable, Identifiable {
    case site, url, title
    /// Written by a newer version. Never matches, so an unknown condition can't make a rule match more than it should.
    case unsupported

    static var allCases: [RuleField] { [.site, .url, .title] }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .site: return "Website"
        case .url: return "Link"
        case .title: return "Title"
        case .unsupported: return "Unsupported"
        }
    }
}

enum RuleOperator: String, Codable, CaseIterable, Identifiable {
    case contains, doesNotContain, equals, startsWith, endsWith
    case unsupported

    static var allCases: [RuleOperator] { [.contains, .doesNotContain, .equals, .startsWith, .endsWith] }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .contains: return "contains"
        case .doesNotContain: return "doesn’t contain"
        case .equals: return "is"
        case .startsWith: return "starts with"
        case .endsWith: return "ends with"
        case .unsupported: return "unsupported"
        }
    }
}

struct RuleCondition: Codable, Identifiable, Hashable {
    var id = UUID()
    var field: RuleField
    var op: RuleOperator
    var value: String

    init(field: RuleField = .site, op: RuleOperator = .equals, value: String = "") {
        self.field = field
        self.op = op
        self.value = value
    }

    enum CodingKeys: String, CodingKey { case id, field, op, value }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        field = c.value(.field, RuleField.unsupported)
        op = c.value(.op, RuleOperator.unsupported)
        value = c.value(.value, "")
    }

    static func fold(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    /// "https://www.GitHub.com/foo" → "github.com".
    static func cleanSite(_ s: String) -> String {
        var v = fold(s)
        if let r = v.range(of: "://") { v = String(v[r.upperBound...]) }
        if let slash = v.firstIndex(of: "/") { v = String(v[..<slash]) }
        if v.hasPrefix("www.") { v = String(v.dropFirst(4)) }
        if v.hasPrefix("*.") { v = String(v.dropFirst(2)) }
        return v
    }

    func matches(_ b: Bookmark) -> Bool {
        let needle = field == .site ? RuleCondition.cleanSite(value) : RuleCondition.fold(value)
        if needle.isEmpty { return false } // an unfinished condition must not match everything
        let hay: String
        switch field {
        case .site: hay = RuleCondition.fold(b.host)
        case .url: hay = RuleCondition.fold(b.url)
        case .title: hay = RuleCondition.fold(b.title)
        case .unsupported: return false
        }
        switch op {
        case .contains: return hay.contains(needle)
        case .doesNotContain: return !hay.contains(needle)
        case .equals: return hay == needle || (field == .site && hay.hasSuffix("." + needle)) // sub-domains belong to the site
        case .startsWith: return hay.hasPrefix(needle)
        case .endsWith: return hay.hasSuffix(needle)
        case .unsupported: return false
        }
    }
}

struct FilingRule: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var isEnabled: Bool
    /// true: every condition must match. false: any one is enough.
    var matchAll: Bool
    var conditions: [RuleCondition]
    var collectionID: UUID?
    var tags: [String]
    var markReadLater: Bool
    var sortIndex: Double
    var createdAt: Date
    var modifiedAt: Date
    var deleted: Bool

    init(name: String = "", conditions: [RuleCondition] = [RuleCondition()], matchAll: Bool = true, collectionID: UUID? = nil,
         tags: [String] = [], markReadLater: Bool = false, sortIndex: Double = 0) {
        id = UUID()
        self.name = name
        isEnabled = true
        self.matchAll = matchAll
        self.conditions = conditions
        self.collectionID = collectionID
        self.tags = tags
        self.markReadLater = markReadLater
        self.sortIndex = sortIndex
        createdAt = Date()
        modifiedAt = Date()
        deleted = false
    }

    enum CodingKeys: String, CodingKey {
        case id, name, isEnabled, matchAll, conditions, collectionID, tags, markReadLater, sortIndex, createdAt, modifiedAt, deleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = c.value(.name, "")
        isEnabled = c.value(.isEnabled, true)
        matchAll = c.value(.matchAll, true)
        conditions = c.value(.conditions, [RuleCondition]())
        collectionID = c.value(.collectionID, UUID?.none)
        tags = c.value(.tags, [String]())
        markReadLater = c.value(.markReadLater, false)
        sortIndex = c.value(.sortIndex, 0.0)
        createdAt = c.value(.createdAt, Date())
        modifiedAt = c.value(.modifiedAt, Date.distantPast)
        deleted = c.value(.deleted, false)
    }

    var usesTitle: Bool { conditions.contains { $0.field == .title } }
    var hasAction: Bool { collectionID != nil || !tags.isEmpty || markReadLater }
    var isComplete: Bool {
        hasAction && !conditions.isEmpty && conditions.allSatisfy { !RuleCondition.fold($0.value).isEmpty }
    }

    func matches(_ b: Bookmark) -> Bool {
        if conditions.isEmpty { return false }
        return matchAll ? conditions.allSatisfy { $0.matches(b) } : conditions.contains { $0.matches(b) }
    }

    var displayName: String {
        let n = name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { return n }
        guard let c = conditions.first else { return "Untitled rule" }
        return "\(c.field.title) \(c.op.title) \(c.value)" + (conditions.count > 1 ? " +\(conditions.count - 1)" : "")
    }
}

/// What the rules would do to one bookmark.
struct RuleChange: Identifiable, Hashable {
    var id: UUID
    var moveTo: UUID?
    var addTags: [String]
    var readLater: Bool
    var ruleNames: [String]

    func apply(to b: inout Bookmark) {
        if let c = moveTo { b.collectionID = c }
        for t in addTags where !b.tags.contains(where: { $0.lowercased() == t.lowercased() }) { b.tags.append(t) }
        if readLater { b.isReadLater = true }
    }
}

enum RuleEngine {
    enum Moment {
        /// The link was just saved. Rules that look at the title wait until the title is known.
        case saving
        /// The page title of a just-saved link arrived.
        case titleArrived
        /// "Run on existing bookmarks". Links you already opened are not marked Read Later again.
        case existing(moveFiled: Bool)
    }

    /// Rules run in list order. The first matching rule with a collection decides the collection; tags add up.
    /// A collection chosen by the user is never overridden, except by `.existing(moveFiled: true)`.
    static func change(for b: Bookmark, rules: [FilingRule], moment: Moment, collectionExists: (UUID) -> Bool) -> RuleChange? {
        var out = RuleChange(id: b.id, moveTo: nil, addTags: [], readLater: false, ruleNames: [])
        let hasCollection = b.collectionID.map(collectionExists) ?? false
        var mayMove = !hasCollection
        var mayMarkLater = true
        if case .existing(let moveFiled) = moment {
            if moveFiled { mayMove = true }
            mayMarkLater = b.openCount == 0
        }
        var decidedCollection = false
        let titleUnknown = b.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        for r in rules where r.isEnabled && !r.deleted {
            if titleUnknown && r.usesTitle { continue }
            guard r.matches(b) else { continue }
            var did = false
            if !decidedCollection, let c = r.collectionID, collectionExists(c) {
                decidedCollection = true
                if mayMove && b.collectionID != c { out.moveTo = c; did = true }
            }
            for t in r.tags {
                let k = t.lowercased()
                if b.tags.contains(where: { $0.lowercased() == k }) || out.addTags.contains(where: { $0.lowercased() == k }) { continue }
                out.addTags.append(t)
                did = true
            }
            if r.markReadLater && !b.isReadLater && mayMarkLater && !out.readLater { out.readLater = true; did = true }
            if did { out.ruleNames.append(r.displayName) }
        }
        return out.ruleNames.isEmpty ? nil : out
    }
}
