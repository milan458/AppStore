import Foundation

/// v1.2: each week, a few links that were saved and never opened come back.
struct WeeklyPicks: Codable, Equatable {
    var week: String
    var ids: [UUID]
}

enum Resurfacing {
    static let count = 7
    static let minimumAge: TimeInterval = 7 * 24 * 3600
    static let snooze: TimeInterval = 60 * 24 * 3600

    /// ISO week, for example "2026-W52".
    static func week(of date: Date, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%04d-W%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
    }

    static func isCandidate(_ b: Bookmark, now: Date) -> Bool {
        b.isLive && b.openCount == 0 && b.linkStatus != .broken && !b.isBook
            && now.timeIntervalSince(b.createdAt) >= minimumAge
            && (b.resurfaceAfter ?? .distantPast) <= now
    }

    /// The picks for this week. Stable within the week: `current` is kept as it is, and opened or dismissed links
    /// simply drop out of what is shown. A new week (or `reshuffle`) picks again, not repeating the current ones
    /// while there are others.
    static func picks(current: WeeklyPicks?, bookmarks: [Bookmark], now: Date, week: String, reshuffle: Bool = false) -> WeeklyPicks {
        if let c = current, c.week == week, !reshuffle, !c.ids.isEmpty { return c }
        let candidates = bookmarks.filter { isCandidate($0, now: now) }
        let previous = Set(current?.ids ?? [])
        let salt = week + (reshuffle ? "|" + (current?.ids.map { $0.uuidString }.joined() ?? "") : "")
        let ranked = candidates.map { b in (b.id, previous.contains(b.id), StableHash.fnv1a(salt + b.id.uuidString)) }
            .sorted { a, b in
                if a.1 != b.1 { return !a.1 }
                return a.2 < b.2
            }
        return WeeklyPicks(week: week, ids: ranked.prefix(count).map { $0.0 })
    }
}
