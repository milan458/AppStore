import Foundation

/// A parsed search query. Supports free text (fuzzy) plus operators:
///   #tag  tag:name  site:example.com  in:Collection  in:"Two words"
///   is:pinned  is:readlater (is:unread)  is:untagged  is:unsorted  is:broken
///   prefix any operator or word with "-" to exclude it.
struct SearchQuery {
    var words: [String] = []
    var excludedWords: [String] = []
    var tags: [String] = []
    var excludedTags: [String] = []
    var sites: [String] = []
    var excludedSites: [String] = []
    var folderNames: [String] = []
    var flags: Set<String> = []
    var excludedFlags: Set<String> = []

    var isEmpty: Bool {
        words.isEmpty && excludedWords.isEmpty && tags.isEmpty && excludedTags.isEmpty && sites.isEmpty
            && excludedSites.isEmpty && folderNames.isEmpty && flags.isEmpty && excludedFlags.isEmpty
    }

    var hasFreeText: Bool { !words.isEmpty }

    init() {}

    init(_ text: String) {
        for rawToken in SearchQuery.tokenize(text) {
            var token = rawToken
            var negate = false
            if token.hasPrefix("-") && token.count > 1 {
                negate = true
                token.removeFirst()
            }
            let lower = token.lowercased()
            if lower.hasPrefix("#") && lower.count > 1 {
                let t = String(lower.dropFirst())
                if negate { excludedTags.append(t) } else { tags.append(t) }
            } else if lower.hasPrefix("tag:") && lower.count > 4 {
                let t = String(lower.dropFirst(4))
                if negate { excludedTags.append(t) } else { tags.append(t) }
            } else if lower.hasPrefix("site:") && lower.count > 5 {
                let s = String(lower.dropFirst(5))
                if negate { excludedSites.append(s) } else { sites.append(s) }
            } else if lower.hasPrefix("domain:") && lower.count > 7 {
                let s = String(lower.dropFirst(7))
                if negate { excludedSites.append(s) } else { sites.append(s) }
            } else if lower.hasPrefix("in:") && lower.count > 3 {
                folderNames.append(String(lower.dropFirst(3)))
            } else if lower.hasPrefix("is:") && lower.count > 3 {
                var f = String(lower.dropFirst(3))
                if f == "unread" || f == "toread" || f == "later" { f = "readlater" }
                if f == "pin" || f == "starred" || f == "favorite" { f = "pinned" }
                if negate { excludedFlags.insert(f) } else { flags.insert(f) }
            } else {
                if negate { excludedWords.append(lower) } else { words.append(lower) }
            }
        }
    }

    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        for ch in text {
            if ch == "\"" {
                inQuotes.toggle()
                continue
            }
            if ch.isWhitespace && !inQuotes {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }
}

struct SearchContext {
    var folderNamesByID: [UUID: String]
    var folderParents: [UUID: UUID]
    var brokenMode: LinkCheckMode

    func folderChainNames(_ id: UUID?) -> [String] {
        var names: [String] = []
        var cursor = id
        var guardCount = 0
        while let c = cursor, guardCount < 50 {
            if let n = folderNamesByID[c] { names.append(n.lowercased()) }
            cursor = folderParents[c]
            guardCount += 1
        }
        return names
    }
}

enum SearchEngine {
    /// Returns nil when the bookmark does not match, otherwise a relevance score (higher is better).
    static func score(_ b: Bookmark, query q: SearchQuery, context: SearchContext) -> Double? {
        let lowerTags = b.tags.map { $0.lowercased() }
        for t in q.tags {
            if !lowerTags.contains(where: { $0 == t || $0.hasPrefix(t + "/") }) { return nil }
        }
        for t in q.excludedTags {
            if lowerTags.contains(where: { $0 == t || $0.hasPrefix(t + "/") }) { return nil }
        }
        let host = b.host.lowercased()
        for s in q.sites {
            if !(host == s || host.hasSuffix("." + s) || host.contains(s)) { return nil }
        }
        for s in q.excludedSites {
            if host == s || host.hasSuffix("." + s) { return nil }
        }
        if !q.folderNames.isEmpty {
            let chain = context.folderChainNames(b.folderID)
            for f in q.folderNames {
                if !chain.contains(where: { $0 == f || $0.hasPrefix(f) }) { return nil }
            }
        }
        for f in q.flags {
            if !flag(f, b, context) { return nil }
        }
        for f in q.excludedFlags {
            if flag(f, b, context) { return nil }
        }

        if q.words.isEmpty && q.excludedWords.isEmpty { return 1 }

        let title = b.title.lowercased()
        let url = b.url.lowercased()
        let tagText = lowerTags.joined(separator: " ")
        let body = (b.summary + " " + b.note + " " + (b.siteName ?? "")).lowercased()

        for w in q.excludedWords {
            if title.contains(w) || url.contains(w) || tagText.contains(w) || body.contains(w) { return nil }
        }

        var total: Double = 0
        for w in q.words {
            var best: Double = 0
            best = max(best, fieldScore(w, title) * 3.0)
            best = max(best, fieldScore(w, host) * 2.2)
            best = max(best, fieldScore(w, tagText) * 2.5)
            if best < 1 {
                if url.contains(w) { best = max(best, 1.2) }
                if body.contains(w) { best = max(best, 1.0) }
            }
            if best == 0 {
                if let f = fuzzy(w, title) { best = f }
                else if let f = fuzzy(w, host) { best = f * 0.8 }
                else { return nil }
            }
            total += best
        }
        if b.isPinned { total += 0.5 }
        total += min(Double(b.openCount), 20) * 0.05
        return total
    }

    static func flag(_ f: String, _ b: Bookmark, _ context: SearchContext) -> Bool {
        switch f {
        case "pinned": return b.isPinned
        case "readlater": return b.isReadLater
        case "untagged": return b.tags.isEmpty
        case "unsorted": return b.folderID == nil
        case "broken": return context.brokenMode.isBroken(b.linkStatus)
        case "noted", "note": return !b.note.isEmpty
        default: return true
        }
    }

    /// 0 when not found; higher for word-start / exact matches.
    static func fieldScore(_ word: String, _ field: String) -> Double {
        guard !field.isEmpty, let range = field.range(of: word) else { return 0 }
        if field == word { return 3 }
        if range.lowerBound == field.startIndex { return 2.2 }
        let before = field[field.index(before: range.lowerBound)]
        if !before.isLetter && !before.isNumber { return 1.8 }
        return 1.0
    }

    /// Subsequence match ("gthb" → "github"). Returns a small score that prefers tight matches.
    static func fuzzy(_ word: String, _ field: String) -> Double? {
        guard word.count >= 2, !field.isEmpty else { return nil }
        let w = Array(word)
        var wi = 0
        var firstIndex = -1
        var lastIndex = -1
        var i = 0
        for ch in field {
            if wi < w.count && ch == w[wi] {
                if firstIndex < 0 { firstIndex = i }
                lastIndex = i
                wi += 1
            }
            i += 1
        }
        guard wi == w.count else { return nil }
        let span = Double(lastIndex - firstIndex + 1)
        let tightness = Double(w.count) / max(span, 1)
        return 0.3 + 0.5 * tightness
    }
}
