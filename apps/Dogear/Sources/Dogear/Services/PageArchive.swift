import AppKit
import Foundation
import WebKit

/// The readable part of a saved page (v1.1), produced by `ReaderScripts.extract` in a hidden web view.
struct ArticleContent: Codable {
    var title: String
    var byline: String
    var siteName: String
    /// Clean, script-free HTML (only text-level tags, links and images) built by the extractor.
    var html: String
    /// Plain text of `html` (paragraphs separated by blank lines). Used for full-text search and AI.
    var text: String
    var excerpt: String
    var wordCount: Int
    var sourceURL: String
    var extractedAt: Date

    enum CodingKeys: String, CodingKey {
        case title, byline, siteName, html, text, excerpt, wordCount, sourceURL, extractedAt
    }

    init(title: String, byline: String, siteName: String, html: String, text: String, excerpt: String,
         wordCount: Int, sourceURL: String, extractedAt: Date) {
        self.title = title
        self.byline = byline
        self.siteName = siteName
        self.html = html
        self.text = text
        self.excerpt = excerpt
        self.wordCount = wordCount
        self.sourceURL = sourceURL
        self.extractedAt = extractedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.value(.title, "")
        byline = c.value(.byline, "")
        siteName = c.value(.siteName, "")
        html = c.value(.html, "")
        text = c.value(.text, "")
        excerpt = c.value(.excerpt, "")
        wordCount = c.value(.wordCount, 0)
        sourceURL = c.value(.sourceURL, "")
        extractedAt = c.value(.extractedAt, Date())
    }

    var readingMinutes: Int { max(1, Int((Double(wordCount) / 230.0).rounded())) }
}

/// Saved copies of pages, stored per bookmark in
/// `~/Library/Application Support/com.inertiaprojects.dogear/Archive/<bookmark id>/`:
/// `page.webarchive` (the full page, opens offline) and `article.json` (reader text).
/// Archives are local to each Mac; they are not part of the sync file.
@MainActor
final class PageArchive: ObservableObject {
    static let shared = PageArchive()

    @Published private(set) var inProgress: Set<UUID> = []
    @Published private(set) var queued = 0
    /// Bumped whenever an archive is written or removed, so views can refresh.
    @Published private(set) var revision = 0

    let baseURL: URL
    private var queue: [(id: UUID, url: URL, keepWebArchive: Bool)] = []
    private var running = false
    private var articleCache: [UUID: ArticleContent] = [:]
    private var waiters: [UUID: [(ArticleContent?) -> Void]] = [:]

    /// Called after a page was captured (AI suggestions hook in here).
    var onCaptured: ((UUID, ArticleContent?) -> Void)?

    init() {
        let fm = FileManager.default
        baseURL = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("com.inertiaprojects.dogear/Archive", isDirectory: true)
        try? fm.createDirectory(at: baseURL, withIntermediateDirectories: true)
    }

    var enabled: Bool { UserDefaults.standard.bool(forKey: Prefs.archivePages) }

    func folder(_ id: UUID) -> URL { baseURL.appendingPathComponent(id.uuidString, isDirectory: true) }
    func webArchiveURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("page.webarchive") }
    func articleURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("article.json") }

    func hasWebArchive(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: webArchiveURL(id).path) }
    func hasArticle(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: articleURL(id).path) }
    func isBusy(_ id: UUID) -> Bool { inProgress.contains(id) || queue.contains { $0.id == id } }

    func article(_ id: UUID) -> ArticleContent? {
        if let a = articleCache[id] { return a }
        guard let data = try? Data(contentsOf: articleURL(id)),
              let a = try? JSONDecoder().decode(ArticleContent.self, from: data) else { return nil }
        if articleCache.count > 40 { articleCache.removeAll() }
        articleCache[id] = a
        return a
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder(id))
        articleCache[id] = nil
        PageTextIndex.shared.remove(id)
        revision &+= 1
    }

    // MARK: Queue

    /// Archives pages in the background, one at a time (only when archiving is on, unless `force`).
    func enqueue(_ ids: [UUID], force: Bool = false) {
        guard force || enabled else { return }
        let store = AppState.shared.store
        for id in ids {
            guard let b = store.bookmark(id), b.isLive, let u = b.urlValue,
                  let s = u.scheme?.lowercased(), s == "http" || s == "https" else { continue }
            if queue.contains(where: { $0.id == id }) || inProgress.contains(id) { continue }
            if !force && hasWebArchive(id) { continue }
            queue.append((id, u, true))
        }
        queued = queue.count
        pump()
    }

    /// Reader view: returns the cached article, or captures the page now (and keeps a web archive when archiving is on).
    func loadArticle(_ id: UUID, refresh: Bool = false, completion: @escaping (ArticleContent?) -> Void) {
        if !refresh, let a = article(id) {
            completion(a)
            return
        }
        guard let b = AppState.shared.store.bookmark(id), let u = b.urlValue else {
            completion(nil)
            return
        }
        waiters[id, default: []].append(completion)
        if inProgress.contains(id) { return }
        if let i = queue.firstIndex(where: { $0.id == id }) {
            let item = queue.remove(at: i)
            queue.insert(item, at: 0)
        } else {
            queue.insert((id, u, enabled || hasWebArchive(id)), at: 0)
        }
        queued = queue.count
        pump()
    }

    private func pump() {
        guard !running, !queue.isEmpty else { return }
        running = true
        let item = queue.removeFirst()
        queued = queue.count
        inProgress.insert(item.id)
        let capturer = PageCapturer()
        capturer.capture(item.url, wantsWebArchive: item.keepWebArchive) { [weak self] result in
            MainActor.assumeIsolated {
                self?.finish(item.id, item.url, result)
                _ = capturer // keep alive until done
            }
        }
    }

    private func finish(_ id: UUID, _ url: URL, _ result: PageCapturer.Result) {
        let fm = FileManager.default
        var article: ArticleContent?
        if result.webArchive != nil || result.article != nil {
            try? fm.createDirectory(at: folder(id), withIntermediateDirectories: true)
        }
        if let data = result.webArchive {
            try? data.write(to: webArchiveURL(id), options: .atomic)
        }
        if var a = result.article, !a.text.isEmpty {
            a.sourceURL = url.absoluteString
            if let data = try? JSONEncoder().encode(a) {
                try? data.write(to: articleURL(id), options: .atomic)
            }
            articleCache[id] = a
            PageTextIndex.shared.set(id, text: a.title + "\n" + a.text)
            article = a
        }
        inProgress.remove(id)
        revision &+= 1
        running = false
        let callbacks = waiters.removeValue(forKey: id) ?? []
        for c in callbacks { c(article ?? self.article(id)) }
        onCaptured?(id, article)
        pump()
    }

    // MARK: Disk

    func diskUsage() -> Int64 {
        var total: Int64 = 0
        let fm = FileManager.default
        if let e = fm.enumerator(at: baseURL, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let url as URL in e {
                total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return total
    }

    func archivedCount() -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: baseURL.path).count) ?? 0
    }

    func removeAll() {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: baseURL.path)) ?? [] {
            try? fm.removeItem(at: baseURL.appendingPathComponent(name))
        }
        articleCache.removeAll()
        PageTextIndex.shared.removeAll()
        revision &+= 1
    }

    /// Deletes archives whose bookmark no longer exists or was permanently deleted.
    func removeOrphans(liveIDs: Set<UUID>) {
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: baseURL.path)) ?? [] {
            guard let id = UUID(uuidString: name) else { continue }
            if !liveIDs.contains(id) { remove(id) }
        }
    }
}

// MARK: - Capture

/// Loads one page in a hidden WKWebView, extracts the article and (optionally) a web archive.
@MainActor
final class PageCapturer: NSObject, WKNavigationDelegate {
    struct Result {
        var webArchive: Data?
        var article: ArticleContent?
        var error: String?
    }

    private var webView: WKWebView?
    private var completion: ((Result) -> Void)?
    private var wantsWebArchive = true
    private var timeoutWork: DispatchWorkItem?
    private var finished = false
    private var url: URL?

    func capture(_ url: URL, wantsWebArchive: Bool, completion: @escaping (Result) -> Void) {
        self.url = url
        self.completion = completion
        self.wantsWebArchive = wantsWebArchive
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 900), configuration: config)
        wv.customUserAgent = HTTP.userAgent
        wv.navigationDelegate = self
        webView = wv
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        wv.load(request)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                // Slow pages: take what has loaded so far.
                self?.extract()
            }
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            // Give client-side rendering a moment.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                MainActor.assumeIsolated { self?.extract() }
            }
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let ns = error as NSError
        // A page that redirects or replaces itself cancels the first load; the next one will finish.
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        let message = error.localizedDescription
        MainActor.assumeIsolated { self.fail(message) }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let ns = error as NSError
        // A page that redirects or replaces itself cancels the first load; the next one will finish.
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        let message = error.localizedDescription
        MainActor.assumeIsolated { self.fail(message) }
    }

    private func fail(_ message: String) {
        guard !finished else { return }
        finished = true
        timeoutWork?.cancel()
        let c = completion
        cleanUp()
        c?(Result(webArchive: nil, article: nil, error: message))
    }

    private func extract() {
        guard !finished, let wv = webView else { return }
        finished = true
        timeoutWork?.cancel()
        wv.evaluateJavaScript(ReaderScripts.extract) { [weak self] value, _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                let article = (value as? String).flatMap { PageCapturer.decodeArticle($0, url: self.url) }
                if self.wantsWebArchive {
                    wv.createWebArchiveData { result in
                        MainActor.assumeIsolated {
                            let data = try? result.get()
                            self.deliver(Result(webArchive: data, article: article, error: nil))
                        }
                    }
                } else {
                    self.deliver(Result(webArchive: nil, article: article, error: nil))
                }
            }
        }
    }

    private func deliver(_ r: Result) {
        let c = completion
        cleanUp()
        c?(r)
    }

    private func cleanUp() {
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
        completion = nil
    }

    static func decodeArticle(_ json: String, url: URL?) -> ArticleContent? {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let text = (obj["text"] as? String) ?? ""
        if text.trimmingCharacters(in: .whitespacesAndNewlines).count < 80 { return nil }
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        // Cap the stored text so search stays fast on huge pages.
        let capped = text.count > 200_000 ? String(text.prefix(200_000)) : text
        return ArticleContent(title: (obj["title"] as? String) ?? "",
                              byline: (obj["byline"] as? String) ?? "",
                              siteName: (obj["siteName"] as? String) ?? "",
                              html: (obj["html"] as? String) ?? "",
                              text: capped,
                              excerpt: (obj["excerpt"] as? String) ?? "",
                              wordCount: words,
                              sourceURL: url?.absoluteString ?? "",
                              extractedAt: Date())
    }
}

// MARK: - Full-text index

/// Lowercased page text per bookmark, loaded from the archive folder in the background at launch.
@MainActor
final class PageTextIndex {
    static let shared = PageTextIndex()
    private var texts: [UUID: String] = [:]
    private(set) var version = 0
    private(set) var loaded = false

    func text(for id: UUID) -> String? { texts[id] }
    var count: Int { texts.count }

    func set(_ id: UUID, text: String) {
        texts[id] = text.lowercased()
        version &+= 1
    }

    func remove(_ id: UUID) {
        if texts.removeValue(forKey: id) != nil { version &+= 1 }
    }

    func removeAll() {
        texts.removeAll()
        version &+= 1
    }

    func loadAll(from base: URL, completion: @escaping () -> Void) {
        DispatchQueue.global(qos: .utility).async {
            var found: [UUID: String] = [:]
            let fm = FileManager.default
            for name in (try? fm.contentsOfDirectory(atPath: base.path)) ?? [] {
                guard let id = UUID(uuidString: name) else { continue }
                let url = base.appendingPathComponent(name).appendingPathComponent("article.json")
                guard let data = try? Data(contentsOf: url),
                      let a = try? JSONDecoder().decode(ArticleContent.self, from: data) else { continue }
                found[id] = (a.title + "\n" + a.text).lowercased()
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let index = PageTextIndex.shared
                    for (k, v) in found where index.texts[k] == nil { index.texts[k] = v }
                    index.loaded = true
                    index.version &+= 1
                    completion()
                }
            }
        }
    }
}
