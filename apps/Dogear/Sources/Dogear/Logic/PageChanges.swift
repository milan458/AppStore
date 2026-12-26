import Foundation

// v1.2 page change alerts: turning a page into comparable lines, comparing two versions, and deciding when to look again.

enum PageText {
    private static func regex(_ p: String) -> NSRegularExpression {
        // Patterns are constants covered by the tests.
        try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
    }

    private static let comments = regex(#"<!--[\s\S]*?-->"#)
    private static let junk = ["script", "style", "noscript", "template", "svg", "nav", "footer", "aside", "form", "iframe", "head"]
        .map { regex("<\($0)(?:\\s[^>]*)?>[\\s\\S]*?</\($0)\\s*>") }
    private static let breaks = regex(#"</?(?:p|div|section|article|main|header|h[1-6]|li|ul|ol|dl|dt|dd|table|tr|blockquote|pre|figure|figcaption|br|hr|td|th|option|details|summary)(?:\s[^>]*)?/?>"#)
    private static let tags = regex(#"<[^>]*>"#)
    private static let mainPart = regex(#"<(main|article)(?:\s[^>]*)?>[\s\S]*</\1\s*>"#)

    private static func replace(_ re: NSRegularExpression, _ s: String, _ with: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: with)
    }

    /// The visible text of a page as trimmed, non-empty lines, without menus, footers and scripts.
    static func lines(html: String) -> [String] {
        var s = replace(comments, html, " ")
        for re in junk { s = replace(re, s, "\n") }
        if let m = mainPart.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) {
            let part = clean((s as NSString).substring(with: m.range))
            if part.joined().count >= 200 { return part }
        }
        return clean(s)
    }

    private static func clean(_ html: String) -> [String] {
        // Line breaks in the source mean nothing; only the tags break lines.
        var s = html.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        s = replace(breaks, s, "\n")
        s = replace(tags, s, "")
        return lines(text: MetadataFetcher.decodeEntities(s))
    }

    static func lines(text: String) -> [String] {
        text.components(separatedBy: .newlines).compactMap { line in
            let t = line.split { $0.isWhitespace }.joined(separator: " ")
            return t.isEmpty ? nil : t
        }
    }

    private static let noise: [(NSRegularExpression, String)] = [
        (regex(#"\b(?:\d+|an?|one)\s*(?:seconds?|secs?|minutes?|mins?|hours?|hrs?|days?|weeks?|months?|years?|[smhdwy])\s+ago\b"#), "~ago"),
        (regex(#"\b(?:just now|yesterday|today)\b"#), "~ago"),
        (regex(#"\b\d{1,2}:\d{2}(?::\d{2})?(?:\s*[ap]\.?m\.?)?"#), "~time"),
        (regex(#"[\d.,]+\s*[km]?\+?\s+(views?|comments?|likes?|shares?|reads?|replies|reply|points?|followers?|votes?|online|watching)\b"#), "# $1"),
    ]

    /// Two lines with the same key count as unchanged: "3 hours ago" and "5 hours ago", "12 comments" and "14 comments".
    static func key(_ line: String) -> String {
        var s = line.lowercased()
        for (re, r) in noise { s = replace(re, s, r) }
        return s
    }
}

struct PageChange: Codable, Equatable, Identifiable {
    struct Edit: Codable, Equatable, Hashable {
        var before: String
        var after: String
    }

    var id = UUID()
    var date: Date
    var added: [String]
    var removed: [String]
    /// Lines that are recognisably the same line with other words or numbers in it.
    var edited: [Edit]

    var count: Int { added.count + removed.count + edited.count }

    var headline: String {
        if let e = edited.first { return e.after }
        if let a = added.first { return a }
        return removed.first.map { "Removed: " + $0 } ?? ""
    }
}

enum PageDiff {
    static let maxLines = 6000

    /// nil when nothing worth reporting changed. Moved lines are not a change.
    static func compare(old: [String], new: [String], date: Date = Date()) -> PageChange? {
        var added = missing(from: old, in: new)
        var removed = missing(from: new, in: old)
        if added.isEmpty && removed.isEmpty { return nil }
        var edited: [PageChange.Edit] = []
        if added.count <= 300 && removed.count <= 300 {
            var restAdded: [String] = []
            for a in added {
                let wa = words(a)
                var best: (index: Int, score: Double)?
                for (i, r) in removed.enumerated() {
                    let s = similarity(wa, words(r))
                    if s >= 0.5 && s > (best?.score ?? 0) { best = (i, s) }
                }
                if let b = best {
                    edited.append(PageChange.Edit(before: removed.remove(at: b.index), after: a))
                } else {
                    restAdded.append(a)
                }
            }
            added = restAdded
        }
        return PageChange(date: date, added: Array(added.prefix(200)), removed: Array(removed.prefix(200)), edited: Array(edited.prefix(200)))
    }

    /// Lines of `b` that `a` doesn't have (counting repeats), in order.
    private static func missing(from a: [String], in b: [String]) -> [String] {
        var have: [String: Int] = [:]
        for l in a.prefix(maxLines) { have[PageText.key(l), default: 0] += 1 }
        var out: [String] = []
        for l in b.prefix(maxLines) {
            let k = PageText.key(l)
            if let n = have[k], n > 0 { have[k] = n - 1 } else { out.append(l) }
        }
        return out
    }

    private static func words(_ s: String) -> [String: Int] {
        var d: [String: Int] = [:]
        for w in s.lowercased().split(whereSeparator: { $0.isWhitespace }) { d[String(w), default: 0] += 1 }
        return d
    }

    /// Shared words divided by the longer line's words.
    private static func similarity(_ a: [String: Int], _ b: [String: Int]) -> Double {
        let na = a.values.reduce(0, +), nb = b.values.reduce(0, +)
        if na == 0 || nb == 0 { return 0 }
        var shared = 0
        for (w, n) in a { shared += min(n, b[w] ?? 0) }
        return Double(shared) / Double(max(na, nb))
    }
}

enum WatchInterval: Int, Codable, CaseIterable, Identifiable {
    case daily = 1, threeDays = 3, weekly = 7

    var id: Int { rawValue }
    var seconds: TimeInterval { Double(rawValue) * 24 * 3600 }
    var title: String {
        switch self {
        case .daily: return "Once a day"
        case .threeDays: return "Every 3 days"
        case .weekly: return "Once a week"
        }
    }
}

/// When to ask a site again. Never more than once a day by itself; problems make it ask less often, not more.
enum WatchSchedule {
    static let maxDelay: TimeInterval = 14 * 24 * 3600
    static let giveUpAfter = 8
    /// "Check Now" can't be used on the same page more often than this.
    static let manualGap: TimeInterval = 5 * 60
    /// Pause between two pages of the same site, and between any two pages.
    static let sameHostGap: TimeInterval = 60
    static let anyGap: TimeInterval = 5

    /// The spread (up to +10 %) keeps many pages from coming due at the same moment.
    static func afterSuccess(_ now: Date, interval: WatchInterval, id: UUID) -> Date {
        let spread = Double(StableHash.fnv1a(id.uuidString) % 1000) / 1000 * 0.1
        return now.addingTimeInterval(interval.seconds * (1 + spread))
    }

    /// `failures` counts this one. Doubles each time: with a daily check, 2, 4, 8 and then 14 days.
    static func afterFailure(_ now: Date, interval: WatchInterval, failures: Int, retryAfter: TimeInterval?) -> Date {
        let doubled = interval.seconds * pow(2, Double(min(max(failures, 1), 10)))
        return now.addingTimeInterval(max(min(doubled, maxDelay), min(retryAfter ?? 0, 60 * 24 * 3600)))
    }

    /// The `Retry-After` header: seconds or an HTTP date.
    static func retryAfter(_ header: String?, now: Date) -> TimeInterval? {
        guard let h = header?.trimmingCharacters(in: .whitespaces), !h.isEmpty else { return nil }
        if let s = Double(h) { return max(0, s) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: h).map { max(0, $0.timeIntervalSince(now)) }
    }
}

/// What Savelark remembers about a watched page. Kept on this Mac only (`Watch/`), like saved pages.
struct WatchState: Codable, Equatable {
    /// The address the baseline belongs to; editing the bookmark's link starts over.
    var url = ""
    var interval: WatchInterval = .daily
    var addedAt = Date()
    var nextCheck = Date()
    var lastChecked: Date?
    var lastProblem: String?
    var failures = 0
    /// Stopped after repeated failures. "Check Now" starts it again.
    var paused = false
    var etag: String?
    var lastModified: String?
    /// The page needs its scripts to show text, so it is read with the hidden web view.
    var needsBrowser = false
    var hasBaseline = false
    /// Newest first, at most `maxChanges`.
    var changes: [PageChange] = []
    var unseen = 0

    static let maxChanges = 10

    init() {}

    enum CodingKeys: String, CodingKey {
        case url, interval, addedAt, nextCheck, lastChecked, lastProblem, failures, paused, etag, lastModified, needsBrowser, hasBaseline, changes, unseen
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.value(.url, "")
        interval = c.value(.interval, WatchInterval.daily)
        addedAt = c.value(.addedAt, Date())
        nextCheck = c.value(.nextCheck, Date())
        lastChecked = c.value(.lastChecked, Date?.none)
        lastProblem = c.value(.lastProblem, String?.none)
        failures = c.value(.failures, 0)
        paused = c.value(.paused, false)
        etag = c.value(.etag, String?.none)
        lastModified = c.value(.lastModified, String?.none)
        needsBrowser = c.value(.needsBrowser, false)
        hasBaseline = c.value(.hasBaseline, false)
        changes = c.value(.changes, [PageChange]())
        unseen = c.value(.unseen, 0)
    }

    mutating func succeeded(at now: Date, id: UUID) {
        lastChecked = now
        lastProblem = nil
        failures = 0
        paused = false
        nextCheck = WatchSchedule.afterSuccess(now, interval: interval, id: id)
    }

    mutating func failed(_ problem: String, at now: Date, retryAfter: TimeInterval? = nil) {
        lastChecked = now
        lastProblem = problem
        failures += 1
        paused = failures >= WatchSchedule.giveUpAfter
        nextCheck = WatchSchedule.afterFailure(now, interval: interval, failures: failures, retryAfter: retryAfter)
    }

    mutating func record(_ change: PageChange) {
        changes.insert(change, at: 0)
        if changes.count > WatchState.maxChanges { changes.removeLast(changes.count - WatchState.maxChanges) }
        unseen += 1
    }
}
