import Foundation
import Security

// v1.4 GitHub widget: what is cached on disk, and where the token lives.
//
// The personal access token is stored ONLY in the macOS Keychain (service
// "com.inertiaprojects.lagoondock.github"). It is never written to state.json, to
// github-cache.json, to logs or to an export. Everything in this file that is Codable is
// safe to write to disk.

// MARK: - Keychain

enum GitHubKeychain {
    static let service = "com.inertiaprojects.lagoondock.github"
    /// Where the token was kept while the app was called Harbor.
    private static let formerService = "com.inertiaprojects.harbor.github"
    static let account = "personal-access-token"

    private static var baseQuery: [String: Any] { item(service) }

    private static func item(_ service: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    /// Replaces any stored token. Returns the Keychain status (errSecSuccess on success).
    @discardableResult
    static func save(_ token: String) -> OSStatus {
        _ = SecItemDelete(baseQuery as CFDictionary)
        var query = baseQuery
        query[kSecAttrLabel as String] = "LagoonDock: GitHub token"
        query[kSecValueData as String] = Data(token.utf8)
        return SecItemAdd(query as CFDictionary, nil)
    }

    /// Reads the token. macOS may ask for permission after LagoonDock is rebuilt or updated,
    /// so callers do this off the main thread.
    static func read() -> String? {
        if let token = read(service) { return token }
        guard let token = read(formerService) else { return nil }
        save(token)
        return token
    }

    private static func read(_ service: String) -> String? {
        var query = item(service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        guard status == errSecSuccess, let data = out as? Data else { return nil }
        let token = String(data: data, encoding: .utf8) ?? ""
        return token.isEmpty ? nil : token
    }

    @discardableResult
    static func delete() -> OSStatus {
        _ = SecItemDelete(item(formerService) as CFDictionary)
        return SecItemDelete(baseQuery as CFDictionary)
    }
}

// MARK: - Cached data

/// One day of the contribution calendar.
struct GitHubDay: Codable, Equatable {
    /// "2026-12-21"
    var date = ""
    var count = 0
    /// 0 (none) to 4 (most), GitHub's own quartiles when signed in.
    var level = 0
    /// 0 = Sunday, as GitHub lays its calendar out.
    var weekday = 0
}

/// A pull request or issue row.
struct GitHubItem: Codable, Equatable, Identifiable {
    var url = ""
    var repo = ""
    var title = ""
    var number = 0
    var updatedAt = Date.distantPast
    var isDraft = false
    /// "", "success", "failure" or "pending".
    var ci = ""

    var id: String { url }
}

/// Everything the tiles and the panel draw. Saved as github-cache.json so the widget has
/// data at launch and offline. Holds no token.
struct GitHubSnapshot: Codable, Equatable {
    var login = ""
    var name = ""
    var avatarURL = ""
    /// The API base this was fetched from, so a changed server never shows stale data.
    var apiBase = ""
    /// True when fetched with a token; false in username-only mode.
    var authenticated = false

    /// Oldest first. A year with a token; about 30 days of public activity without one.
    var days: [GitHubDay] = []
    var totalContributions = 0

    var reviewCount = 0
    var reviewItems: [GitHubItem] = []
    var myPRCount = 0
    var myPRItems: [GitHubItem] = []
    var issueCount = 0
    var issueItems: [GitHubItem] = []

    var notifications = 0
    /// More unread than one page (50).
    var notificationsMore = false
    /// False when the token cannot read notifications (fine-grained tokens cannot).
    var notificationsAvailable = false

    var publicRepos = 0
    var followers = 0

    var fetchedAt = Date.distantPast
    /// When the profile (name, avatar, counts) was last asked for.
    var profileAt = Date.distantPast
    /// ETag / Last-Modified per request URL, for conditional requests.
    var validators: [String: String] = [:]

    // MARK: Derived

    /// Days grouped into calendar weeks (columns), oldest first; a new column starts on Sunday.
    var weeks: [[GitHubDay]] {
        var result: [[GitHubDay]] = []
        var current: [GitHubDay] = []
        for day in days {
            if day.weekday == 0 && !current.isEmpty {
                result.append(current)
                current = []
            }
            current.append(day)
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// Today's count by the Mac's date. Zero when GitHub's calendar has not reached today yet.
    var today: Int {
        let key = GitHubSnapshot.dayString(Date())
        return days.last(where: { $0.date == key })?.count ?? 0
    }

    /// The current calendar week (the last column).
    var thisWeek: Int {
        (weeks.last ?? []).reduce(0) { $0 + $1.count }
    }

    var lastSevenDays: [GitHubDay] {
        Array(days.suffix(7))
    }

    /// Days in a row with at least one contribution, ending today, or yesterday when today is
    /// still empty (the streak is not broken until the day is over).
    var currentStreak: Int {
        var run = 0
        var index = days.count - 1
        let todayKey = GitHubSnapshot.dayString(Date())
        // Skip days GitHub lists that are still empty and not in the past (today, or ahead of the Mac).
        while index >= 0, days[index].count == 0, days[index].date >= todayKey {
            index -= 1
        }
        while index >= 0, days[index].count > 0 {
            run += 1
            index -= 1
        }
        return run
    }

    var longestStreak: Int {
        var best = 0
        var run = 0
        for day in days {
            if day.count > 0 {
                run += 1
                best = max(best, run)
            } else {
                run = 0
            }
        }
        return best
    }

    /// Made-up data for gallery and Settings previews (never shown as the user's own).
    static var sample: GitHubSnapshot {
        var s = GitHubSnapshot()
        s.login = "octo"
        s.authenticated = true
        s.notificationsAvailable = true
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        var days: [GitHubDay] = []
        let pattern = [0, 2, 5, 1, 0, 3, 8, 4, 0, 1, 6, 2, 3, 0, 9, 4, 1, 2, 0, 5, 7]
        for back in stride(from: 181, through: 0, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: -back, to: now) else { continue }
            let count = pattern[(back * 7 + back / 3) % pattern.count]
            var day = GitHubDay()
            day.date = dayString(date)
            day.count = back == 0 ? 4 : count
            day.level = day.count == 0 ? 0 : min(4, 1 + day.count / 3)
            day.weekday = calendar.component(.weekday, from: date) - 1
            days.append(day)
        }
        s.days = days
        s.totalContributions = days.reduce(0) { $0 + $1.count }
        s.reviewCount = 3
        s.myPRCount = 2
        s.issueCount = 4
        s.notifications = 7
        var item = GitHubItem()
        item.url = "https://github.com"
        item.repo = "octo/harbor"
        item.title = "Add contribution grid"
        item.number = 42
        item.ci = "success"
        s.reviewItems = [item]
        s.myPRItems = [item]
        s.fetchedAt = now
        return s
    }

    /// The sample with enough rows to need scrolling.
    static var fullSample: GitHubSnapshot {
        var s = sample
        s.fillLists()
        return s
    }

    private mutating func fillLists() {
        let titles = ["Glass material for the dock", "Scroll inside panels", "Flip clock at wide size", "Sync bookmarks in the background",
                      "Shortcut recorder", "Fold animation", "Remember the last display", "Quieter reminders"]
        func rows(_ count: Int, from start: Int) -> [GitHubItem] {
            (0..<count).map { i in
                var item = GitHubItem()
                item.number = start - i
                item.url = "https://github.com/octo/harbor/pull/\(item.number)"
                item.repo = i % 3 == 0 ? "octo/harbor" : "octo/tide"
                item.title = titles[(i + start) % titles.count]
                item.ci = ["success", "failure", "pending", "success"][i % 4]
                item.updatedAt = Date().addingTimeInterval(-Double(i + 1) * 5400)
                return item
            }
        }
        reviewItems = rows(4, from: 212)
        myPRItems = rows(12, from: 180)
        issueItems = rows(6, from: 90)
        reviewCount = 4
        myPRCount = 12
        issueCount = 6
    }
}

// MARK: - API replies (only the fields LagoonDock reads)

struct GitHubUserReply: Decodable {
    var login: String
    var name: String?
    var avatar_url: String?
    var public_repos: Int?
    var followers: Int?
}

struct GitHubSearchReply: Decodable {
    struct Item: Decodable {
        var title: String?
        var html_url: String?
        var number: Int?
        var repository_url: String?
        var updated_at: String?
        var draft: Bool?
    }
    var total_count: Int?
    var items: [Item]?
}

struct GitHubEventReply: Decodable {
    struct Payload: Decodable {
        var action: String?
        var size: Int?
        var ref_type: String?
    }
    var type: String?
    var created_at: String?
    var payload: Payload?
}

struct GitHubGraphReply: Decodable {
    struct Problem: Decodable {
        var message: String?
    }
    struct Rollup: Decodable {
        var state: String?
    }
    struct Commit: Decodable {
        var statusCheckRollup: Rollup?
    }
    struct CommitNode: Decodable {
        var commit: Commit?
    }
    struct Commits: Decodable {
        var nodes: [CommitNode?]?
    }
    struct PullNode: Decodable {
        var url: String?
        var commits: Commits?
    }
    struct Pulls: Decodable {
        var nodes: [PullNode?]?
    }
    struct Day: Decodable {
        var date: String?
        var contributionCount: Int?
        var contributionLevel: String?
        var color: String?
        var weekday: Int?
    }
    struct Week: Decodable {
        var contributionDays: [Day]?
    }
    struct Calendar: Decodable {
        var totalContributions: Int?
        var weeks: [Week]?
    }
    struct Collection: Decodable {
        var contributionCalendar: Calendar?
    }
    struct Viewer: Decodable {
        var contributionsCollection: Collection?
    }
    struct Payload: Decodable {
        var viewer: Viewer?
        var mine: Pulls?
        var review: Pulls?
    }
    var data: Payload?
    var errors: [Problem]?
    var message: String?
}

enum GitHubLevel {
    static func from(_ name: String?) -> Int {
        switch name ?? "" {
        case "FIRST_QUARTILE": return 1
        case "SECOND_QUARTILE": return 2
        case "THIRD_QUARTILE": return 3
        case "FOURTH_QUARTILE": return 4
        default: return 0
        }
    }

    /// Levels for counts that come without GitHub's quartiles (public activity).
    static func from(count: Int, max top: Int) -> Int {
        guard count > 0, top > 0 else { return 0 }
        let f = Double(count) / Double(top)
        if f > 0.75 { return 4 }
        if f > 0.5 { return 3 }
        if f > 0.25 { return 2 }
        return 1
    }
}
