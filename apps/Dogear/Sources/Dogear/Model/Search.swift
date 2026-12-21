import Foundation

// MARK: - URL normalisation (duplicate detection)

enum URLNormalizer {
    static let trackingParams: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "mc_cid", "mc_eid", "igshid", "ref", "ref_src", "ref_url",
        "_hsenc", "_hsmi", "mkt_tok", "yclid", "si", "spm", "s_cid", "cmpid", "share", "trk",
    ]

    /// A comparison key that ignores scheme, www, trailing slash, fragment and tracking parameters.
    static func key(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = URLComponents(string: trimmed), let host = comps.host?.lowercased() else {
            return trimmed.lowercased()
        }
        var h = host
        if h.hasPrefix("www.") { h = String(h.dropFirst(4)) }
        if h.hasPrefix("m.") { h = String(h.dropFirst(2)) }
        var path = comps.percentEncodedPath
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/index.html") { path = String(path.dropLast(11)) }
        var queryItems = comps.queryItems ?? []
        queryItems = queryItems.filter { item in
            let n = item.name.lowercased()
            if n.hasPrefix("utm_") { return false }
            return !trackingParams.contains(n)
        }
        queryItems.sort { $0.name < $1.name }
        comps.queryItems = queryItems.isEmpty ? nil : queryItems
        var result = h
        if let port = comps.port, port != 80, port != 443 { result += ":\(port)" }
        result += path
        if let q = comps.percentEncodedQuery, !q.isEmpty { result += "?" + q }
        return result
    }

    /// Turns user input like "example.com/foo" into a URL with a scheme. Returns nil when it does not look like a link.
    static func normalizedInput(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if s.contains(" ") || s.contains("\n") { return nil }
        if s.hasPrefix("<"), s.hasSuffix(">") { s = String(s.dropFirst().dropLast()) }
        let lower = s.lowercased()
        let schemes = ["http://", "https://", "ftp://", "file://", "mailto:", "obsidian://", "things:", "x-devonthink"]
        if schemes.contains(where: { lower.hasPrefix($0) }) {
            return URL(string: s) != nil ? s : nil
        }
        if lower.contains("://") {
            return URL(string: s) != nil ? s : nil
        }
        // bare domain: must have a dot and a plausible TLD
        let hostPart = s.split(separator: "/").first.map(String.init) ?? s
        if hostPart.contains("."), let last = hostPart.split(separator: ".").last, last.count >= 2,
           last.allSatisfy({ $0.isLetter }) {
            let candidate = "https://" + s
            return URL(string: candidate) != nil ? candidate : nil
        }
        return nil
    }

    /// Finds all URLs in a block of text (used for paste and drops of plain text).
    static func extractURLs(from text: String) -> [String] {
        var out: [String] = []
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let ns = text as NSString
            for m in detector.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) {
                if let u = m.url, let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                    out.append(u.absoluteString)
                }
            }
        }
        if out.isEmpty, let single = normalizedInput(text) {
            out.append(single)
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }
}

// MARK: - Search query

/// Parses queries such as: `swift #ios -#old "exact phrase" -spam site:apple.com is:later is:pinned in:work`
struct SearchQuery {
    var terms: [String] = []
    var phrases: [String] = []
    var excluded: [String] = []
    var tags: [String] = []
    var excludedTags: [String] = []
    var sites: [String] = []
    var collections: [String] = []
    var wantsPinned = false
    var wantsLater = false
    var wantsBroken = false
    var wantsUntagged = false
    var wantsNote = false
    /// v1.1: `text:word` / `text:"two words"` must appear in the saved page text.
    var textTerms: [String] = []
    /// v1.1: plain words also match the saved page text (ranked below title/tag/URL matches). Set by the caller.
    var includePageText = false

    var isEmpty: Bool {
        terms.isEmpty && phrases.isEmpty && excluded.isEmpty && tags.isEmpty && excludedTags.isEmpty && sites.isEmpty
            && collections.isEmpty && !wantsPinned && !wantsLater && !wantsBroken && !wantsUntagged && !wantsNote
            && textTerms.isEmpty
    }

    init(_ text: String) {
        for token in SearchQuery.tokenize(text) {
            let quoted = token.hasPrefix("\"") && token.hasSuffix("\"") && token.count >= 2
            if quoted {
                let inner = String(token.dropFirst().dropLast()).lowercased()
                if !inner.isEmpty { phrases.append(inner) }
                continue
            }
            let t = token.lowercased()
            if t.hasPrefix("-#"), t.count > 2 {
                excludedTags.append(SearchQuery.unquote(String(t.dropFirst(2))))
            } else if t.hasPrefix("#"), t.count > 1 {
                tags.append(SearchQuery.unquote(String(t.dropFirst())))
            } else if t.hasPrefix("site:"), t.count > 5 {
                sites.append(String(t.dropFirst(5)))
            } else if t.hasPrefix("text:"), t.count > 5 {
                let v = SearchQuery.unquote(String(t.dropFirst(5)))
                if !v.isEmpty { textTerms.append(v) }
            } else if t.hasPrefix("in:"), t.count > 3 {
                collections.append(SearchQuery.unquote(String(t.dropFirst(3))))
            } else if t.hasPrefix("is:") || t.hasPrefix("has:") {
                let v = t.hasPrefix("is:") ? String(t.dropFirst(3)) : String(t.dropFirst(4))
                switch v {
                case "pinned", "pin", "starred", "favorite": wantsPinned = true
                case "later", "unread", "toread", "readlater": wantsLater = true
                case "broken", "dead": wantsBroken = true
                case "untagged", "notag": wantsUntagged = true
                case "note", "notes": wantsNote = true
                default: terms.append(t)
                }
            } else if t == "notag:true" {
                wantsUntagged = true
            } else if t.hasPrefix("-"), t.count > 1 {
                excluded.append(String(t.dropFirst()))
            } else if !t.isEmpty {
                terms.append(t)
            }
        }
    }

    private static func unquote(_ s: String) -> String {
        if s.hasPrefix("\"") && s.hasSuffix("\"") && s.count >= 2 { return String(s.dropFirst().dropLast()) }
        return s
    }

    /// Splits on whitespace but keeps "quoted strings" (also after a prefix like #"two words") together.
    static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inQuotes = false
        for ch in text {
            if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
            } else if ch.isWhitespace && !inQuotes {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    /// Returns a relevance score, or nil when the bookmark does not match.
    /// `pageText` is the lowercased saved text of the page, when there is one.
    func score(_ b: Bookmark, collectionName: String?, pageText: String? = nil) -> Double? {
        if wantsPinned && !b.isPinned { return nil }
        if wantsLater && !b.isReadLater { return nil }
        if wantsBroken && b.linkStatus != .broken { return nil }
        if wantsUntagged && !b.tags.isEmpty { return nil }
        if wantsNote && b.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }

        let lowerTags = b.tags.map { $0.lowercased() }
        for t in tags {
            if !lowerTags.contains(where: { $0 == t || $0.hasPrefix(t + "/") }) { return nil }
        }
        for t in excludedTags where lowerTags.contains(t) { return nil }

        let host = b.host.lowercased()
        if !sites.isEmpty && !sites.contains(where: { host == $0 || host.hasSuffix("." + $0) || host.contains($0) }) {
            return nil
        }
        if !collections.isEmpty {
            guard let cn = collectionName?.lowercased() else { return nil }
            if !collections.contains(where: { cn.contains($0) }) { return nil }
        }

        let title = b.title.lowercased()
        let url = b.url.lowercased()
        let summary = (b.aiSummary.isEmpty ? b.summary : b.summary + " " + b.aiSummary).lowercased()
        let note = b.note.lowercased()
        let tagText = lowerTags.joined(separator: " ")
        let body = includePageText ? pageText : nil

        var total = 1.0 + Double(phrases.count) * 3
        for t in textTerms {
            guard let text = pageText, text.contains(t) else { return nil }
            total += 1.0
        }
        for p in phrases {
            if !(title.contains(p) || url.contains(p) || summary.contains(p) || note.contains(p) || tagText.contains(p)) {
                guard let text = body, text.contains(p) else { return nil }
                total -= 2 // a phrase only in the page body ranks below one in the title or description
            }
        }
        for e in excluded {
            if title.contains(e) || url.contains(e) || summary.contains(e) || note.contains(e) || tagText.contains(e) {
                return nil
            }
        }

        for term in terms {
            var best = 0.0
            if let s = SearchQuery.fieldScore(term, in: title) { best = max(best, 4 * s) }
            if lowerTags.contains(term) { best = max(best, 4) } else if lowerTags.contains(where: { $0.hasPrefix(term) }) { best = max(best, 2.5) }
            if host.contains(term) { best = max(best, host.hasPrefix(term) ? 3 : 2) }
            if url.contains(term) { best = max(best, 1.2) }
            if let s = SearchQuery.fieldScore(term, in: summary) { best = max(best, 1.2 * s) }
            if let s = SearchQuery.fieldScore(term, in: note) { best = max(best, 1.5 * s) }
            if best == 0, term.count >= 2, let f = SearchQuery.fuzzy(term, in: title) { best = 1.5 * f }
            if best == 0, term.count >= 3, let f = SearchQuery.fuzzy(term, in: host) { best = 1.0 * f }
            if best == 0, let text = body, text.contains(term) { best = 0.8 }
            if best == 0 { return nil }
            total += best
        }
        if b.isPinned { total += 0.5 }
        if b.openCount > 0 { total += min(1.0, log(Double(b.openCount) + 1) / 3) }
        return total
    }

    /// Substring score: 1.0 for a word-prefix match, 0.6 for a mid-word match.
    static func fieldScore(_ term: String, in field: String) -> Double? {
        guard let r = field.range(of: term) else { return nil }
        if r.lowerBound == field.startIndex { return 1.0 }
        let prev = field[field.index(before: r.lowerBound)]
        if prev.isLetter || prev.isNumber { return 0.6 }
        return 1.0
    }

    /// Ordered-subsequence match. Returns density in (0, 1].
    static func fuzzy(_ term: String, in field: String) -> Double? {
        if field.isEmpty { return nil }
        var ti = term.startIndex
        var firstMatch: String.Index?
        var lastMatch: String.Index?
        var fi = field.startIndex
        while fi < field.endIndex && ti < term.endIndex {
            if field[fi] == term[ti] {
                if firstMatch == nil { firstMatch = fi }
                lastMatch = fi
                ti = term.index(after: ti)
            }
            fi = field.index(after: fi)
        }
        guard ti == term.endIndex, let a = firstMatch, let z = lastMatch else { return nil }
        let span = field.distance(from: a, to: z) + 1
        let density = Double(term.count) / Double(span)
        if density < 0.34 { return nil }
        return density
    }
}
