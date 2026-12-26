import Foundation

/// v1.2 page change alerts. Opt-in per bookmark and kept on this Mac only (folder `Watch/`: `watch.json` plus the last
/// text of each page), so two Macs don't both ask the site and both notify.
/// Requests go only to the watched page itself, one at a time, at most once a day by themselves.
@MainActor
final class PageWatcher: ObservableObject {
    static let shared = PageWatcher()

    @Published private(set) var states: [UUID: WatchState] = [:]
    @Published private(set) var checking: UUID?

    private let folder: URL
    private var queue: [UUID] = []
    private var worker: Task<Void, Never>?
    private var timer: Timer?
    private var lastRequest = Date.distantPast
    private var lastRequestByHost: [String: Date] = [:]
    weak var store: LibraryStore?

    /// Says who is asking, and has no cookies: a watched page is read as a stranger would see it.
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 25
        c.timeoutIntervalForResource = 60
        c.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) Savelark/1.4 (personal bookmark page check)",
            "Accept-Language": "en-US,en;q=0.9",
        ]
        return URLSession(configuration: c)
    }()

    init(folder: URL = DataFolder.base.appendingPathComponent("Watch", isDirectory: true)) {
        self.folder = folder
        if let d = try? Data(contentsOf: folder.appendingPathComponent("watch.json")),
           let raw = try? JSONDecoder().decode([String: WatchState].self, from: d) {
            for (k, v) in raw { if let id = UUID(uuidString: k) { states[id] = v } }
        }
    }

    func start(store: LibraryStore) {
        self.store = store
        let t = Timer(timeInterval: 15 * 60, repeats: true) { _ in
            Task { @MainActor in PageWatcher.shared.tick() }
        }
        t.tolerance = 120
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // Not in the first seconds after login, when the network may not be up yet.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { Task { @MainActor in PageWatcher.shared.tick() } }
    }

    // MARK: State

    func isWatched(_ id: UUID) -> Bool { states[id] != nil }
    var unseenCount: Int { states.values.filter { $0.unseen > 0 }.count }

    static func canWatch(_ b: Bookmark) -> Bool { ["http", "https"].contains(b.urlValue?.scheme?.lowercased() ?? "") }

    func watch(_ ids: [UUID], interval: WatchInterval = .daily) {
        for id in ids {
            guard let b = store?.bookmark(id), PageWatcher.canWatch(b) else { continue }
            if states[id] != nil { setInterval(id, interval); continue }
            var s = WatchState()
            s.interval = interval
            s.url = b.url
            states[id] = s
            enqueue(id) // the first check only stores the text to compare with
        }
        save()
        if UserDefaults.standard.bool(forKey: Prefs.watchNotify) { Notifier.shared.requestPermission() }
    }

    func setInterval(_ id: UUID, _ interval: WatchInterval) {
        guard var s = states[id], s.interval != interval else { return }
        s.interval = interval
        if s.failures == 0, let last = s.lastChecked { s.nextCheck = WatchSchedule.afterSuccess(last, interval: interval, id: id) }
        states[id] = s
        save()
    }

    func stop(_ id: UUID) {
        guard states[id] != nil else { return }
        states[id] = nil
        queue.removeAll { $0 == id }
        try? FileManager.default.removeItem(at: textURL(id))
        save()
    }

    func markSeen(_ id: UUID) {
        guard let s = states[id], s.unseen > 0 else { return }
        states[id]?.unseen = 0
        save()
    }

    func canCheckNow(_ id: UUID) -> Bool {
        guard let s = states[id], checking != id, !queue.contains(id) else { return false }
        return Date().timeIntervalSince(s.lastChecked ?? .distantPast) >= WatchSchedule.manualGap
    }

    func checkNow(_ id: UUID) {
        if canCheckNow(id) { enqueue(id) }
    }

    private func textURL(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".txt") }

    private func save() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var raw: [String: WatchState] = [:]
        for (k, v) in states { raw[k.uuidString] = v }
        if let d = try? JSONEncoder().encode(raw) {
            try? d.write(to: folder.appendingPathComponent("watch.json"), options: .atomic)
        }
    }

    // MARK: Checking

    /// Queues every page that is due.
    func tick() {
        guard let store = store else { return }
        for id in Array(states.keys) {
            guard let b = store.bookmark(id), !b.deleted else { stop(id); continue } // the bookmark is gone for good
            guard b.isLive, let s = states[id], !s.paused, s.nextCheck <= Date() else { continue }
            enqueue(id)
        }
    }

    private func enqueue(_ id: UUID) {
        if queue.contains(id) || checking == id { return }
        queue.append(id)
        if worker == nil { worker = Task { @MainActor in await self.work() } }
    }

    private func work() async {
        while !queue.isEmpty {
            // Prefer a page whose site hasn't just been asked.
            let now = Date()
            func wait(_ id: UUID) -> TimeInterval {
                let host = store?.bookmark(id)?.host ?? ""
                return max(WatchSchedule.sameHostGap - now.timeIntervalSince(lastRequestByHost[host] ?? .distantPast),
                           WatchSchedule.anyGap - now.timeIntervalSince(lastRequest), 0)
            }
            let next = queue.enumerated().min { wait($0.element) < wait($1.element) }!
            let pause = wait(next.element)
            if pause > 0 {
                try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
                continue
            }
            queue.remove(at: next.offset)
            await check(next.element)
        }
        worker = nil
    }

    private func check(_ id: UUID) async {
        guard let store = store, let b = store.bookmark(id), b.isLive, let url = b.urlValue, var s = states[id] else { return }
        checking = id
        lastRequest = Date()
        lastRequestByHost[b.host] = Date()
        if s.url != b.url {
            var fresh = WatchState()
            fresh.interval = s.interval
            fresh.url = b.url
            s = fresh
        }
        let result: Fetched = s.needsBrowser ? await captured(url) : await PageWatcher.fetch(url, etag: s.hasBaseline ? s.etag : nil,
                                                                                            lastModified: s.hasBaseline ? s.lastModified : nil)
        var outcome = result
        if !s.hasBaseline, case .text(let lines, _, _) = result, lines.joined().count < 200 {
            // Almost no text without running the page's scripts.
            let viaBrowser = await captured(url)
            if case .text = viaBrowser {
                s.needsBrowser = true
                outcome = viaBrowser
            }
        }
        checking = nil
        guard let latest = states[id] else { return } // stopped meanwhile
        s.interval = latest.interval
        s.unseen = latest.unseen
        let now = Date()
        switch outcome {
        case .unchanged:
            s.succeeded(at: now, id: id)
        case .failed(let problem, let retry, let gone):
            s.failed(problem, at: now, retryAfter: retry)
            if gone { store.setLinkStatus(id, .broken) }
        case .text(let lines, let etag, let modified):
            let old = s.hasBaseline ? ((try? String(contentsOf: textURL(id), encoding: .utf8)) ?? "").components(separatedBy: "\n").filter { !$0.isEmpty } : []
            if lines.isEmpty {
                s.failed("The page has no text to compare.", at: now)
            } else if s.failures < 3, PageWatcher.looksBlocked(old: old, new: lines) {
                s.failed("The site returned an almost empty page, possibly a robot check.", at: now)
            } else {
                if !old.isEmpty, let change = PageDiff.compare(old: old, new: lines, date: now) {
                    s.record(change)
                    notify(b, change)
                }
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? lines.joined(separator: "\n").write(to: textURL(id), atomically: true, encoding: .utf8)
                s.hasBaseline = true
                s.etag = etag
                s.lastModified = modified
                s.succeeded(at: now, id: id)
            }
        }
        states[id] = s
        save()
    }

    /// A page that suddenly lost nearly all its text is more likely an error or a robot check than an edit.
    nonisolated static func looksBlocked(old: [String], new: [String]) -> Bool {
        let before = old.reduce(0) { $0 + $1.count }
        return before > 1000 && new.reduce(0) { $0 + $1.count } * 10 < before
    }

    private func notify(_ b: Bookmark, _ c: PageChange) {
        guard UserDefaults.standard.bool(forKey: Prefs.watchNotify) else { return }
        Notifier.shared.post(id: "watch-" + b.id.uuidString, title: "Changed: " + b.displayTitle,
                             body: String(c.headline.prefix(180)), action: .changes)
    }

    enum Fetched {
        case text([String], etag: String?, lastModified: String?)
        case unchanged
        case failed(String, retryAfter: TimeInterval?, gone: Bool)
    }

    private func captured(_ url: URL) async -> Fetched {
        await withCheckedContinuation { continuation in
            let capturer = PageCapturer()
            capturer.capture(url, wantsWebArchive: false) { r in
                if let a = r.article {
                    continuation.resume(returning: .text(PageText.lines(text: a.text), etag: nil, lastModified: nil))
                } else {
                    continuation.resume(returning: .failed(r.error ?? "No text found on the page.", retryAfter: nil, gone: false))
                }
                _ = capturer // keep alive until done
            }
        }
    }

    nonisolated static func fetch(_ url: URL, etag: String?, lastModified: String?) async -> Fetched {
        var r = URLRequest(url: url)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.setValue("text/html,application/xhtml+xml,application/pdf;q=0.9,text/plain;q=0.8,*/*;q=0.5", forHTTPHeaderField: "Accept")
        if let e = etag { r.setValue(e, forHTTPHeaderField: "If-None-Match") }
        if let m = lastModified { r.setValue(m, forHTTPHeaderField: "If-Modified-Since") }
        do {
            let (data, response) = try await session.data(for: r)
            guard let http = response as? HTTPURLResponse else { return .failed("The site gave no answer.", retryAfter: nil, gone: false) }
            let retry = WatchSchedule.retryAfter(http.value(forHTTPHeaderField: "Retry-After"), now: Date())
            switch http.statusCode {
            case 304: return .unchanged
            case 200..<300: break
            case 404, 410: return .failed("The page no longer exists (\(http.statusCode)).", retryAfter: retry, gone: true)
            case 401, 403: return .failed("The site doesn’t let Savelark read this page (\(http.statusCode)).", retryAfter: retry, gone: false)
            case 429: return .failed("The site asked for fewer visits; waiting longer.", retryAfter: retry, gone: false)
            default: return .failed("The site answered with an error (\(http.statusCode)).", retryAfter: retry, gone: false)
            }
            let tag = http.value(forHTTPHeaderField: "ETag"), modified = http.value(forHTTPHeaderField: "Last-Modified")
            let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if type.contains("pdf") {
                guard let pdf = PDFText.extract(data: data) else { return .failed("The PDF couldn’t be read.", retryAfter: nil, gone: false) }
                return .text(PageText.lines(text: pdf.text), etag: tag, lastModified: modified)
            }
            let limited = data.prefix(4_000_000)
            var encoding = String.Encoding.utf8
            if let name = http.textEncodingName {
                let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
                if cf != kCFStringEncodingInvalidId { encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf)) }
            }
            let text = String(data: limited, encoding: encoding) ?? String(decoding: limited, as: UTF8.self)
            if type.contains("html") || type.contains("xml") || type.isEmpty {
                return .text(PageText.lines(html: text), etag: tag, lastModified: modified)
            }
            if type.hasPrefix("text/") || type.contains("json") {
                return .text(PageText.lines(text: text), etag: tag, lastModified: modified)
            }
            return .failed("Savelark can only compare pages with text.", retryAfter: nil, gone: false)
        } catch {
            return .failed(error.localizedDescription, retryAfter: nil, gone: false)
        }
    }
}
