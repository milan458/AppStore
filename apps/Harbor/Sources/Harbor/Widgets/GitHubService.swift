import AppKit
import Foundation

// v1.4 GitHub widget: fetching.
//
// Requests go only to the API base in Settings (https://api.github.com unless a GitHub
// Enterprise URL is set) and to the avatar URL GitHub returns. The token is sent as a Bearer
// header to the API base only; redirects to another host are refused so it can never follow one.

enum GitHubStatus: Equatable {
    case notConnected
    case ok
    /// GitHub answered 401: the token is wrong, expired or revoked.
    case badToken
    case rateLimited(Date?)
    case offline
    case failed(String)
}

enum GitHubFailure: Error {
    case offline
    case unauthorized
    case rateLimited(Date?)
    case forbidden
    case notFound
    case http(Int)
    case invalid
}

/// Refuses redirects that leave the host the request was made to.
final class GitHubRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let from = task.originalRequest?.url?.host?.lowercased()
        let to = request.url?.host?.lowercased()
        completionHandler(from != nil && from == to ? request : nil)
    }
}

/// What one refresh builds up before it is committed.
struct GitHubWork {
    var snapshot: GitHubSnapshot
    var notes: [String] = []
}

@MainActor
final class GitHubService: ObservableObject {
    static let shared = GitHubService()
    static let cacheFile = "github-cache.json"
    static let avatarFile = "github-avatar.png"
    static let defaultBase = "https://api.github.com"
    static let tokenPage = "https://github.com/settings/personal-access-tokens/new"
    /// Refresh interval while a GitHub tile is in a shown dock.
    static let interval: TimeInterval = 5 * 60

    @Published private(set) var snapshot: GitHubSnapshot?
    @Published private(set) var status: GitHubStatus = .notConnected
    @Published private(set) var loading = false
    @Published private(set) var connecting = false
    @Published private(set) var avatar: NSImage?
    @Published private(set) var connectError: String?
    /// Parts of the last refresh that did not work (for the panel's footer).
    @Published private(set) var notes: [String] = []

    private var token: String?
    private var tokenLoaded = false
    private var keychainFailed = false
    private var lastAttempt = Date.distantPast
    private var blockedUntil: Date?
    private var timer: Timer?
    private let redirectGuard = GitHubRedirectGuard()
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        session = URLSession(configuration: config)
        if isConfigured {
            if let cached = Persistence.load(GitHubSnapshot.self, from: GitHubService.cacheFile),
               cached.apiBase == apiBase,
               cached.authenticated == hasToken,
               login.isEmpty || cached.login.lowercased() == login.lowercased() {
                snapshot = cached
            }
            if let data = try? Data(contentsOf: Persistence.url(GitHubService.avatarFile)) {
                avatar = NSImage(data: data)
            }
            status = .ok
        }
    }

    // MARK: Settings

    private var settings: WidgetSettings { HarborStore.shared.state.widgets }

    var hasToken: Bool { settings.githubTokenStored }
    var login: String { settings.githubLogin }
    var isConfigured: Bool { hasToken || !login.isEmpty }

    var apiBase: String {
        GitHubService.normalisedBase(settings.githubBaseURL) ?? GitHubService.defaultBase
    }

    /// Returns a clean https API base, or nil when the text is not a usable URL.
    static func normalisedBase(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return defaultBase }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return text
    }

    var isEnterprise: Bool { apiBase != GitHubService.defaultBase }

    /// GitHub Enterprise Server serves REST at /api/v3 and GraphQL at /api/graphql.
    private var graphQLURL: URL? {
        let base = apiBase
        if base.hasSuffix("/api/v3") {
            return URL(string: String(base.dropLast(3)) + "/graphql")
        }
        return URL(string: base + "/graphql")
    }

    /// The website that goes with the API base.
    var webBase: String {
        guard let url = URL(string: apiBase), let host = url.host else { return "https://github.com" }
        if host.lowercased() == "api.github.com" { return "https://github.com" }
        if let port = url.port { return "https://\(host):\(port)" }
        return "https://\(host)"
    }

    var profileURL: URL? {
        let name = snapshot?.login ?? login
        return URL(string: name.isEmpty ? webBase : webBase + "/" + name)
    }

    var notificationsURL: URL? { URL(string: webBase + "/notifications") }
    var reviewsURL: URL? { URL(string: webBase + "/pulls/review-requested") }
    var pullsURL: URL? { URL(string: webBase + "/pulls") }
    var issuesURL: URL? { URL(string: webBase + "/issues/assigned") }

    // MARK: Scheduling

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                GitHubService.shared.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    /// Every minute: refresh when a GitHub tile is shown and the last attempt is 5 minutes old.
    private func tick() {
        guard isConfigured, !keychainFailed, HarborStore.shared.hasWidget(.github) else { return }
        if Date().timeIntervalSince(lastAttempt) >= GitHubService.interval {
            refresh()
        }
    }

    /// Called when the panel opens (and when a tile first appears): refresh unless we just did.
    func refreshIfStale(after seconds: TimeInterval = 30) {
        guard isConfigured else { return }
        if Date().timeIntervalSince(lastAttempt) >= seconds { refresh() }
    }

    func refresh() {
        guard isConfigured, !loading else { return }
        if let until = blockedUntil {
            if until > Date() {
                // Respect the rate limit: no request before GitHub says we may.
                status = .rateLimited(until)
                return
            }
            blockedUntil = nil
        }
        loading = true
        lastAttempt = Date()
        Task {
            await self.run()
            self.loading = false
        }
    }

    private func run() async {
        if hasToken {
            guard let token = await loadToken() else {
                keychainFailed = true
                status = .failed("LagoonDock couldn't read its GitHub token from the Keychain. Press Refresh to try again, or disconnect and sign in again.")
                return
            }
            keychainFailed = false
            await refreshSignedIn(token)
        } else if !login.isEmpty {
            await refreshPublic(login)
        } else {
            status = .notConnected
        }
    }

    private func loadToken() async -> String? {
        if tokenLoaded, let token = token { return token }
        let value = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: GitHubKeychain.read())
            }
        }
        token = value
        tokenLoaded = value != nil
        return value
    }

    // MARK: Connect / disconnect

    /// Validates the token with GET /user, then stores it in the Keychain.
    func connect(token raw: String) {
        let candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty, !connecting else { return }
        connecting = true
        connectError = nil
        Task {
            defer { self.connecting = false }
            do {
                guard let url = URL(string: self.apiBase + "/user") else { throw GitHubFailure.invalid }
                let reply = try await self.send(self.request(url, token: candidate))
                let user = try JSONDecoder().decode(GitHubUserReply.self, from: reply.0)
                let saved = GitHubKeychain.save(candidate)
                guard saved == errSecSuccess else {
                    self.connectError = "The token works, but macOS wouldn't store it in the Keychain (error \(saved)). Nothing was saved."
                    return
                }
                self.clearCache()
                self.token = candidate
                self.tokenLoaded = true
                self.keychainFailed = false
                HarborStore.shared.state.widgets.githubTokenStored = true
                HarborStore.shared.state.widgets.githubLogin = user.login
                self.status = .ok
                self.lastAttempt = Date.distantPast
                self.refresh()
            } catch {
                self.connectError = GitHubService.message(for: error, signingIn: true)
            }
        }
    }

    /// Username-only mode: public data, no token.
    func connectPublic(login raw: String) {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.hasPrefix("@") { name.removeFirst() }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !name.isEmpty, name.count <= 60, name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            connectError = "That doesn't look like a GitHub username."
            return
        }
        guard !connecting else { return }
        connecting = true
        connectError = nil
        Task {
            defer { self.connecting = false }
            do {
                guard let url = URL(string: self.apiBase + "/users/" + name) else { throw GitHubFailure.invalid }
                let reply = try await self.send(self.request(url, token: nil))
                let user = try JSONDecoder().decode(GitHubUserReply.self, from: reply.0)
                self.clearCache()
                HarborStore.shared.state.widgets.githubLogin = user.login
                self.status = .ok
                self.lastAttempt = Date.distantPast
                self.refresh()
            } catch GitHubFailure.notFound {
                self.connectError = "There is no GitHub user named “\(name)”."
            } catch {
                self.connectError = GitHubService.message(for: error, signingIn: false)
            }
        }
    }

    /// Deletes the Keychain item and everything cached.
    func disconnect() {
        GitHubKeychain.delete()
        token = nil
        tokenLoaded = false
        keychainFailed = false
        clearCache()
        HarborStore.shared.state.widgets.githubTokenStored = false
        HarborStore.shared.state.widgets.githubLogin = ""
        connectError = nil
        status = .notConnected
    }

    private func clearCache() {
        try? FileManager.default.removeItem(at: Persistence.url(GitHubService.cacheFile))
        try? FileManager.default.removeItem(at: Persistence.url(GitHubService.avatarFile))
        snapshot = nil
        avatar = nil
        notes = []
        blockedUntil = nil
    }

    func clearConnectError() {
        connectError = nil
    }

    static func message(for error: Error, signingIn: Bool) -> String {
        guard let failure = error as? GitHubFailure else {
            return "GitHub's reply could not be read."
        }
        switch failure {
        case .offline: return "Can't reach GitHub. Check your connection and try again."
        case .unauthorized: return signingIn ? "GitHub rejected that token (401). Check that it was copied in full and has not expired." : "GitHub rejected the request (401)."
        case .rateLimited: return "GitHub's rate limit was reached. Try again in a little while."
        case .forbidden: return "GitHub refused the request (403). The token may lack a permission, or your organisation may need to approve it."
        case .notFound: return "GitHub couldn't find that (404). Check the Enterprise URL if you set one."
        case .http(let code): return "GitHub answered with an error (\(code))."
        case .invalid: return "GitHub's reply could not be read."
        }
    }

    // MARK: Repositories (for Agents)

    /// "owner/name" of what this account can reach, last pushed to first. nil when GitHub didn't answer.
    func repositories() async -> [String]? {
        struct Repo: Decodable { let full_name: String; let archived: Bool? }
        // Claude's cloud works with github.com.
        guard isConfigured, !isEnterprise else { return [] }
        let token = hasToken ? await loadToken() : nil
        if hasToken && token == nil { return nil }
        let path = token == nil ? "/users/\(login)/repos" : "/user/repos"
        guard let url = URL(string: apiBase + path + "?per_page=100&sort=pushed"),
              let reply = try? await send(request(url, token: token)),
              let list = try? JSONDecoder().decode([Repo].self, from: reply.0) else { return nil }
        return list.filter { $0.archived != true }.map(\.full_name)
    }

    // MARK: HTTP

    private func request(_ url: URL, token: String?) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        r.setValue("LagoonDock", forHTTPHeaderField: "User-Agent")
        if let token = token {
            r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        return r
    }

    /// Sends a request and maps the status. A 304 is returned as it is.
    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: redirectGuard)
        } catch {
            throw GitHubFailure.offline
        }
        guard let http = response as? HTTPURLResponse else { throw GitHubFailure.invalid }
        let remaining = Int(http.value(forHTTPHeaderField: "X-RateLimit-Remaining") ?? "")
        var until: Date?
        if let retry = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") {
            until = Date().addingTimeInterval(retry)
        } else if let reset = Double(http.value(forHTTPHeaderField: "X-RateLimit-Reset") ?? "") {
            until = Date(timeIntervalSince1970: reset)
        }
        let code = http.statusCode
        if code == 304 || (200...299).contains(code) {
            // Nearly out of quota: hold off until the window resets instead of running it to zero.
            if let remaining = remaining, remaining <= 2, let until = until, until > Date() {
                blockedUntil = until
            }
            return (data, http)
        }
        if code == 401 { throw GitHubFailure.unauthorized }
        if code == 403 || code == 429 {
            let body = (String(data: data.prefix(600), encoding: .utf8) ?? "").lowercased()
            let limited = code == 429 || remaining == 0
                || http.value(forHTTPHeaderField: "Retry-After") != nil || body.contains("rate limit")
            if limited {
                throw GitHubFailure.rateLimited(until ?? Date().addingTimeInterval(60))
            }
            throw GitHubFailure.forbidden
        }
        if code == 404 { throw GitHubFailure.notFound }
        if (300...399).contains(code) { throw GitHubFailure.invalid }
        throw GitHubFailure.http(code)
    }

    /// Conditional GET. Returns nil when GitHub answers 304 (nothing changed).
    private func get(_ url: URL, token: String?, work: inout GitHubWork, conditional: Bool = true) async throws -> (Data, HTTPURLResponse)? {
        var r = request(url, token: token)
        let key = url.absoluteString
        if conditional, let validator = work.snapshot.validators[key] {
            if validator.hasPrefix("E:") {
                r.setValue(String(validator.dropFirst(2)), forHTTPHeaderField: "If-None-Match")
            } else if validator.hasPrefix("M:") {
                r.setValue(String(validator.dropFirst(2)), forHTTPHeaderField: "If-Modified-Since")
            }
        }
        let reply = try await send(r)
        if reply.1.statusCode == 304 { return nil }
        if let etag = reply.1.value(forHTTPHeaderField: "ETag"), !etag.isEmpty {
            work.snapshot.validators[key] = "E:" + etag
        } else if let modified = reply.1.value(forHTTPHeaderField: "Last-Modified"), !modified.isEmpty {
            work.snapshot.validators[key] = "M:" + modified
        } else {
            work.snapshot.validators[key] = nil
        }
        return reply
    }

    /// Errors that end the whole refresh are rethrown; the rest only cost one section.
    private func soften(_ error: Error, _ what: String, _ work: inout GitHubWork) throws {
        if let failure = error as? GitHubFailure {
            switch failure {
            case .offline, .unauthorized, .rateLimited: throw failure
            case .forbidden: work.notes.append("\(what): not allowed for this token")
            case .notFound: work.notes.append("\(what): not found")
            case .http(let code): work.notes.append("\(what): error \(code)")
            case .invalid: work.notes.append("\(what): unreadable reply")
            }
        } else {
            work.notes.append("\(what): unreadable reply")
        }
    }

    private static let isoParser: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func parseDate(_ text: String?) -> Date {
        guard let text = text else { return Date.distantPast }
        return isoParser.date(from: text) ?? Date.distantPast
    }

    // MARK: Signed in

    private func refreshSignedIn(_ token: String) async {
        var base = snapshot ?? GitHubSnapshot()
        if !base.authenticated || base.apiBase != apiBase {
            base = GitHubSnapshot()
        }
        base.authenticated = true
        base.apiBase = apiBase
        var work = GitHubWork(snapshot: base)
        do {
            try await loadUser(path: "/user", token: token, work: &work)
            if work.snapshot.login.lowercased() != login.lowercased(), !work.snapshot.login.isEmpty {
                HarborStore.shared.state.widgets.githubLogin = work.snapshot.login
            }
            let ci = try await loadCalendar(token: token, work: &work)
            try await loadSearch("is:open is:pr review-requested:@me archived:false", token: token, work: &work, what: "Review requests") { snapshot, count, items in
                snapshot.reviewCount = count
                snapshot.reviewItems = items
            }
            try await loadSearch("is:open is:pr author:@me archived:false", token: token, work: &work, what: "Your pull requests") { snapshot, count, items in
                snapshot.myPRCount = count
                snapshot.myPRItems = items
            }
            try await loadSearch("is:open is:issue assignee:@me archived:false", token: token, work: &work, what: "Assigned issues") { snapshot, count, items in
                snapshot.issueCount = count
                snapshot.issueItems = items
            }
            if let ci = ci {
                for i in work.snapshot.reviewItems.indices {
                    work.snapshot.reviewItems[i].ci = ci[work.snapshot.reviewItems[i].url] ?? ""
                }
                for i in work.snapshot.myPRItems.indices {
                    work.snapshot.myPRItems[i].ci = ci[work.snapshot.myPRItems[i].url] ?? ""
                }
            }
            try await loadNotifications(token: token, work: &work)
            commit(work)
            await loadAvatar(work.snapshot.avatarURL)
        } catch {
            fail(error)
        }
    }

    private func loadUser(path: String, token: String?, work: inout GitHubWork) async throws {
        guard let url = URL(string: apiBase + path) else { throw GitHubFailure.invalid }
        // No stored login means nothing to keep on a 304, so ask unconditionally.
        guard let reply = try await get(url, token: token, work: &work, conditional: !work.snapshot.login.isEmpty) else { return }
        guard let user = try? JSONDecoder().decode(GitHubUserReply.self, from: reply.0) else { throw GitHubFailure.invalid }
        work.snapshot.login = user.login
        work.snapshot.name = user.name ?? ""
        work.snapshot.avatarURL = user.avatar_url ?? ""
        work.snapshot.publicRepos = user.public_repos ?? 0
        work.snapshot.followers = user.followers ?? 0
    }

    private static let calendarFields = "viewer { contributionsCollection { contributionCalendar { totalContributions weeks { contributionDays { date contributionCount contributionLevel color weekday } } } } }"
    private static let rollupFields = "nodes { ... on PullRequest { url commits(last: 1) { nodes { commit { statusCheckRollup { state } } } } } }"

    private func graph(_ query: String, variables: [String: String], token: String) async throws -> GitHubGraphReply {
        guard let url = graphQLURL else { throw GitHubFailure.invalid }
        var r = request(url, token: token)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        let reply = try await send(r)
        guard let decoded = try? JSONDecoder().decode(GitHubGraphReply.self, from: reply.0) else { throw GitHubFailure.invalid }
        return decoded
    }

    /// The contribution calendar, plus (in the same request, so it is cheap) the CI state of
    /// open pull requests. Returns the CI states by pull request URL, or nil if unavailable.
    private func loadCalendar(token: String, work: inout GitHubWork) async throws -> [String: String]? {
        let name = work.snapshot.login
        var ciByURL: [String: String]? = nil
        var calendar: GitHubGraphReply.Calendar? = nil
        do {
            let full = "query($mine: String!, $review: String!) { \(GitHubService.calendarFields) mine: search(query: $mine, type: ISSUE, first: 50) { \(GitHubService.rollupFields) } review: search(query: $review, type: ISSUE, first: 50) { \(GitHubService.rollupFields) } }"
            let reply = try await graph(full, variables: [
                "mine": "is:open is:pr author:\(name) archived:false sort:updated-desc",
                "review": "is:open is:pr review-requested:\(name) archived:false sort:updated-desc"
            ], token: token)
            calendar = reply.data?.viewer?.contributionsCollection?.contributionCalendar
            if let data = reply.data, data.mine != nil || data.review != nil {
                var map: [String: String] = [:]
                for node in (data.mine?.nodes ?? []) + (data.review?.nodes ?? []) {
                    guard let node = node, let url = node.url else { continue }
                    var state = ""
                    if let commits = node.commits?.nodes, let first = commits.first, let last = first {
                        state = last.commit?.statusCheckRollup?.state ?? ""
                    }
                    switch state {
                    case "SUCCESS": map[url] = "success"
                    case "FAILURE", "ERROR": map[url] = "failure"
                    case "PENDING", "EXPECTED": map[url] = "pending"
                    default: break
                    }
                }
                ciByURL = map
            }
            if calendar == nil {
                // Some servers or tokens reject the CI part: ask for the calendar alone.
                let reply = try await graph("query { \(GitHubService.calendarFields) }", variables: [:], token: token)
                calendar = reply.data?.viewer?.contributionsCollection?.contributionCalendar
                if calendar == nil {
                    work.notes.append("Contributions: \(reply.errors?.first?.message ?? reply.message ?? "not available for this token")")
                }
            }
        } catch {
            try soften(error, "Contributions", &work)
        }
        if let calendar = calendar {
            var days: [GitHubDay] = []
            for week in calendar.weeks ?? [] {
                for d in week.contributionDays ?? [] {
                    var day = GitHubDay()
                    day.date = d.date ?? ""
                    day.count = d.contributionCount ?? 0
                    day.level = GitHubLevel.from(d.contributionLevel)
                    if day.level == 0 && day.count > 0 { day.level = 1 }
                    day.weekday = d.weekday ?? 0
                    days.append(day)
                }
            }
            if !days.isEmpty {
                work.snapshot.days = days
                work.snapshot.totalContributions = calendar.totalContributions ?? days.reduce(0) { $0 + $1.count }
            }
        }
        return ciByURL
    }

    private func loadSearch(_ query: String, token: String, work: inout GitHubWork, what: String,
                            apply: (inout GitHubSnapshot, Int, [GitHubItem]) -> Void) async throws {
        guard let first = searchURL(query, page: 1) else { return }
        do {
            // Newest first, so any change shows up on page 1: a 304 there means the list is unchanged.
            guard let reply = try await get(first, token: token, work: &work) else { return }
            guard let decoded = try? JSONDecoder().decode(GitHubSearchReply.self, from: reply.0) else { throw GitHubFailure.invalid }
            var items = GitHubService.items(decoded)
            let total = decoded.total_count ?? items.count
            do {
                var page = 2
                while (page - 1) * GitHubService.pageSize < total, page <= GitHubService.maxPages {
                    guard let url = searchURL(query, page: page),
                          let next = try await get(url, token: token, work: &work, conditional: false),
                          let more = try? JSONDecoder().decode(GitHubSearchReply.self, from: next.0) else { throw GitHubFailure.invalid }
                    let known = Set(items.map { $0.url })
                    items += GitHubService.items(more).filter { !known.contains($0.url) }
                    page += 1
                }
            } catch {
                // Keep what arrived, and ask for all of it again next time.
                work.snapshot.validators[first.absoluteString] = nil
                try soften(error, what, &work)
            }
            apply(&work.snapshot, total, items)
        } catch {
            try soften(error, what, &work)
        }
    }

    /// GitHub's largest page, and enough of them for 300 in each list.
    private static let pageSize = 100
    private static let maxPages = 3

    private func searchURL(_ query: String, page: Int) -> URL? {
        var components = URLComponents(string: apiBase + "/search/issues")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "sort", value: "updated"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "per_page", value: "\(GitHubService.pageSize)"),
            URLQueryItem(name: "page", value: "\(page)")
        ]
        return components?.url
    }

    private static func items(_ reply: GitHubSearchReply) -> [GitHubItem] {
        var items: [GitHubItem] = []
        var seen = Set<String>()
        for raw in reply.items ?? [] {
            guard let link = raw.html_url, !link.isEmpty, seen.insert(link).inserted else { continue }
            var item = GitHubItem()
            item.url = link
            item.title = raw.title ?? ""
            item.number = raw.number ?? 0
            item.isDraft = raw.draft ?? false
            item.updatedAt = GitHubService.parseDate(raw.updated_at)
            let parts = (raw.repository_url ?? "").split(separator: "/")
            if parts.count >= 2 {
                item.repo = String(parts[parts.count - 2]) + "/" + String(parts[parts.count - 1])
            }
            items.append(item)
        }
        return items
    }

    /// Unread notifications. Fine-grained tokens cannot read them (GitHub answers 403);
    /// the widget then says so instead of showing a count.
    private func loadNotifications(token: String, work: inout GitHubWork) async throws {
        guard let url = URL(string: apiBase + "/notifications?per_page=50") else { return }
        do {
            guard let reply = try await get(url, token: token, work: &work) else { return }
            guard let list = (try? JSONSerialization.jsonObject(with: reply.0)) as? [Any] else { throw GitHubFailure.invalid }
            work.snapshot.notifications = list.count
            work.snapshot.notificationsMore = (reply.1.value(forHTTPHeaderField: "Link") ?? "").contains("rel=\"next\"")
            work.snapshot.notificationsAvailable = true
        } catch GitHubFailure.forbidden {
            work.snapshot.notificationsAvailable = false
            work.snapshot.notifications = 0
        } catch GitHubFailure.notFound {
            work.snapshot.notificationsAvailable = false
            work.snapshot.notifications = 0
        } catch {
            try soften(error, "Notifications", &work)
        }
    }

    // MARK: Username only (public data)

    private func refreshPublic(_ name: String) async {
        var base = snapshot ?? GitHubSnapshot()
        if base.authenticated || base.apiBase != apiBase || base.login.lowercased() != name.lowercased() {
            base = GitHubSnapshot()
        }
        base.authenticated = false
        base.apiBase = apiBase
        var work = GitHubWork(snapshot: base)
        do {
            // The profile rarely changes; one request an hour is plenty without a token (60 an hour in all).
            if work.snapshot.login.isEmpty || Date().timeIntervalSince(work.snapshot.profileAt) > 3600 {
                try await loadUser(path: "/users/" + name, token: nil, work: &work)
                work.snapshot.profileAt = Date()
            }
            try await loadPublicEvents(name, work: &work)
            commit(work)
            await loadAvatar(work.snapshot.avatarURL)
        } catch GitHubFailure.notFound {
            status = .failed("There is no GitHub user named “\(name)”.")
        } catch {
            fail(error)
        }
    }

    /// Public activity per day for the last five weeks, from the public events feed.
    private func loadPublicEvents(_ name: String, work: inout GitHubWork) async throws {
        guard let url = URL(string: apiBase + "/users/" + name + "/events/public?per_page=100") else { return }
        do {
            guard let reply = try await get(url, token: nil, work: &work, conditional: !work.snapshot.days.isEmpty) else {
                // Nothing new: still roll the window forward so "today" is today.
                work.snapshot.days = GitHubService.window(counts: Dictionary(uniqueKeysWithValues: work.snapshot.days.map { ($0.date, $0.count) }))
                work.snapshot.totalContributions = work.snapshot.days.reduce(0) { $0 + $1.count }
                return
            }
            guard let events = try? JSONDecoder().decode([GitHubEventReply].self, from: reply.0) else { throw GitHubFailure.invalid }
            var counts: [String: Int] = [:]
            for event in events {
                let date = GitHubService.parseDate(event.created_at)
                guard date > Date.distantPast else { continue }
                var weight = 0
                switch event.type ?? "" {
                case "PushEvent": weight = max(1, min(event.payload?.size ?? 1, 50))
                case "PullRequestEvent", "IssuesEvent": weight = event.payload?.action == "opened" ? 1 : 0
                case "PullRequestReviewEvent": weight = 1
                case "CreateEvent": weight = event.payload?.ref_type == "repository" ? 1 : 0
                default: weight = 0
                }
                if weight > 0 {
                    counts[GitHubSnapshot.dayString(date), default: 0] += weight
                }
            }
            work.snapshot.days = GitHubService.window(counts: counts)
            work.snapshot.totalContributions = work.snapshot.days.reduce(0) { $0 + $1.count }
        } catch {
            try soften(error, "Public activity", &work)
        }
    }

    /// The last 35 days, oldest first, with levels relative to the busiest day.
    static func window(counts: [String: Int]) -> [GitHubDay] {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        var days: [GitHubDay] = []
        for back in stride(from: 34, through: 0, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: -back, to: now) else { continue }
            var day = GitHubDay()
            day.date = GitHubSnapshot.dayString(date)
            day.count = counts[day.date] ?? 0
            day.weekday = calendar.component(.weekday, from: date) - 1
            days.append(day)
        }
        let top = days.map { $0.count }.max() ?? 0
        for i in days.indices {
            days[i].level = GitHubLevel.from(count: days[i].count, max: top)
        }
        return days
    }

    // MARK: Results

    private func commit(_ work: GitHubWork) {
        var s = work.snapshot
        s.fetchedAt = Date()
        snapshot = s
        notes = work.notes
        Persistence.save(s, to: GitHubService.cacheFile)
        // A low-quota block (if any) only delays the next refresh; this data is fresh.
        status = .ok
    }

    private func fail(_ error: Error) {
        guard let failure = error as? GitHubFailure else {
            status = .failed("GitHub's reply could not be read.")
            return
        }
        switch failure {
        case .unauthorized:
            status = .badToken
        case .rateLimited(let until):
            blockedUntil = until
            status = .rateLimited(until)
        case .offline:
            status = .offline
        default:
            status = .failed(GitHubService.message(for: failure, signingIn: false))
        }
    }

    /// The avatar comes from the URL GitHub returned, without the token.
    private func loadAvatar(_ address: String) async {
        guard !address.isEmpty, var components = URLComponents(string: address),
              components.scheme?.lowercased() == "https" else { return }
        if avatar != nil, UserDefaults.standard.string(forKey: "github.avatarURL") == address { return }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "s" }
        items.append(URLQueryItem(name: "s", value: "128"))
        components.queryItems = items
        guard let url = components.url else { return }
        var r = URLRequest(url: url)
        r.setValue("LagoonDock", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: r),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = NSImage(data: data) else { return }
        avatar = image
        try? data.write(to: Persistence.url(GitHubService.avatarFile), options: .atomic)
        UserDefaults.standard.set(address, forKey: "github.avatarURL")
    }

    // MARK: Text for the UI

    /// "Updated 3 min ago", or "" before the first fetch.
    var updatedText: String {
        guard let fetched = snapshot?.fetchedAt, fetched > Date.distantPast else { return "" }
        let seconds = Date().timeIntervalSince(fetched)
        if seconds < 60 { return "Updated just now" }
        if seconds < 3600 { return "Updated \(Int(seconds / 60)) min ago" }
        if seconds < 86400 { return "Updated \(Int(seconds / 3600)) h ago" }
        return "Updated \(Int(seconds / 86400)) d ago"
    }

    /// One line describing a problem, or nil when all is well.
    var problemText: String? {
        switch status {
        case .ok, .notConnected: return nil
        case .badToken: return "GitHub rejected the token (401). It may have expired or been revoked. Disconnect and sign in with a new one."
        case .rateLimited(let until):
            if let until = until, until > Date() {
                let f = DateFormatter()
                f.timeStyle = .short
                f.dateStyle = .none
                return "Rate limited by GitHub. LagoonDock will try again after \(f.string(from: until))."
            }
            return "Rate limited by GitHub. LagoonDock will try again shortly."
        case .offline: return snapshot == nil ? "Offline. Nothing saved yet." : "Offline. Showing the last saved data."
        case .failed(let text): return text
        }
    }

    /// A few words for a tile.
    var shortProblem: String? {
        switch status {
        case .ok, .notConnected: return nil
        case .badToken: return "Token invalid"
        case .rateLimited: return "Rate limited"
        case .offline: return "Offline"
        case .failed: return "Error"
        }
    }
}
