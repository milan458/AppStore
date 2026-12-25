import Foundation

struct PageMetadata {
    var title: String?
    var summary: String?
    var imageURL: String?
    var iconURL: String?
    var siteName: String?
}

enum HTTP {
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.httpMaximumConnectionsPerHost = 4
        config.requestCachePolicy = .useProtocolCachePolicy
        config.httpAdditionalHeaders = [
            "User-Agent": userAgent,
            "Accept-Language": "en-US,en;q=0.9",
        ]
        return URLSession(configuration: config)
    }()
}

/// Fetches a page and extracts title, description, og:image and the best icon with simple HTML parsing.
enum MetadataFetcher {
    static func fetch(_ url: URL) async -> PageMetadata? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        // v1.2: don't download a whole PDF to learn that it has no web page title; the archive reads it.
        if url.pathExtension.lowercased() == "pdf" {
            var head = URLRequest(url: url)
            head.httpMethod = "HEAD"
            if let (_, r) = try? await HTTP.session.data(for: head), r.mimeType?.lowercased() == "application/pdf" {
                var meta = PageMetadata()
                meta.title = url.lastPathComponent.removingPercentEncoding
                meta.iconURL = defaultIcon(url)
                return meta
            }
        }
        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await HTTP.session.data(for: request)
            let finalURL = response.url ?? url
            if let http = response as? HTTPURLResponse {
                let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                if !type.isEmpty && !type.contains("html") && !type.contains("xml") {
                    // Not a web page (PDF, image…): use the file name as a title.
                    var meta = PageMetadata()
                    meta.title = finalURL.lastPathComponent.removingPercentEncoding
                    meta.iconURL = defaultIcon(finalURL)
                    if type.hasPrefix("image/") { meta.imageURL = finalURL.absoluteString }
                    return meta
                }
            }
            let limited = data.count > 1_500_000 ? data.prefix(1_500_000) : data
            let html = String(data: limited, encoding: .utf8) ?? String(decoding: limited, as: UTF8.self)
            return parse(html: html, baseURL: finalURL)
        } catch {
            return nil
        }
    }

    static func defaultIcon(_ url: URL) -> String? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        return "\(scheme)://\(host)/favicon.ico"
    }

    static func parse(html: String, baseURL: URL) -> PageMetadata {
        // Only look at the head; it is where metadata lives and keeps regexes fast.
        var head = html
        if let r = html.range(of: "</head>", options: .caseInsensitive) {
            head = String(html[..<r.upperBound])
        } else if html.count > 300_000 {
            head = String(html.prefix(300_000))
        }

        var meta: [String: String] = [:]
        for tag in matches(#"<meta\s[^>]*>"#, in: head) {
            let attrs = attributes(of: tag)
            let key = (attrs["property"] ?? attrs["name"] ?? attrs["itemprop"] ?? "").lowercased()
            guard !key.isEmpty, let content = attrs["content"], !content.isEmpty else { continue }
            if meta[key] == nil { meta[key] = decodeEntities(content) }
        }

        var result = PageMetadata()
        var title = meta["og:title"] ?? meta["twitter:title"]
        if title == nil, let t = firstCapture(#"<title[^>]*>([\s\S]*?)</title>"#, in: head) {
            title = decodeEntities(t)
        }
        result.title = title.map(clean)
        result.summary = (meta["og:description"] ?? meta["description"] ?? meta["twitter:description"]).map(clean)
        result.siteName = meta["og:site_name"].map(clean)

        if let img = meta["og:image"] ?? meta["og:image:url"] ?? meta["og:image:secure_url"]
            ?? meta["twitter:image"] ?? meta["twitter:image:src"] ?? meta["image"] {
            result.imageURL = resolve(img, base: baseURL)
        }

        // Icons: prefer apple-touch-icon (large), then the biggest declared icon, then /favicon.ico.
        var best: (url: String, score: Int)?
        for tag in matches(#"<link\s[^>]*>"#, in: head) {
            let attrs = attributes(of: tag)
            guard let rel = attrs["rel"]?.lowercased(), let href = attrs["href"], !href.isEmpty else { continue }
            var score = -1
            if rel.contains("apple-touch-icon") {
                score = 180
            } else if rel.split(separator: " ").contains("icon") {
                score = 32
                if let sizes = attrs["sizes"], let n = Int(sizes.lowercased().split(separator: "x").first ?? "") {
                    score = n
                }
                if href.lowercased().hasSuffix(".svg") { score = 20 } // NSImage renders SVG poorly on older systems
            }
            if score < 0 { continue }
            if let r = resolve(href, base: baseURL), score > (best?.score ?? -1) {
                best = (r, score)
            }
        }
        result.iconURL = best?.url ?? defaultIcon(baseURL)
        return result
    }

    static func clean(_ s: String) -> String {
        let collapsed = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func resolve(_ href: String, base: URL) -> String? {
        let trimmed = decodeEntities(href).trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("data:") { return nil }
        if trimmed.hasPrefix("//") { return (base.scheme ?? "https") + ":" + trimmed }
        return URL(string: trimmed, relativeTo: base)?.absoluteURL.absoluteString
    }

    // MARK: Regex helpers

    static func matches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 else { return nil }
        let r = m.range(at: 1)
        if r.location == NSNotFound { return nil }
        return ns.substring(with: r)
    }

    /// Attribute parser for a single tag: handles "double", 'single' and unquoted values.
    static func attributes(of tag: String) -> [String: String] {
        var out: [String: String] = [:]
        let pattern = #"([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return out }
        let ns = tag as NSString
        for m in re.matches(in: tag, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: m.range(at: 1)).lowercased()
            var value = ""
            for i in 2...4 {
                let r = m.range(at: i)
                if r.location != NSNotFound {
                    value = ns.substring(with: r)
                    break
                }
            }
            if out[name] == nil { out[name] = value }
        }
        return out
    }

    static func decodeEntities(_ s: String) -> String {
        if !s.contains("&") { return s }
        var result = s
        let named: [String: String] = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
            "&nbsp;": " ", "&ndash;": "–", "&mdash;": "—", "&hellip;": "…", "&rsquo;": "’", "&lsquo;": "‘",
            "&rdquo;": "”", "&ldquo;": "“", "&middot;": "·", "&bull;": "•", "&copy;": "©", "&reg;": "®", "&trade;": "™",
        ]
        guard let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") else { return result }
        let ns = result as NSString
        var pieces: [String] = []
        var last = 0
        for m in re.matches(in: result, range: NSRange(location: 0, length: ns.length)) {
            pieces.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            let isHex = m.range(at: 1).length > 0
            let digits = ns.substring(with: m.range(at: 2))
            if let code = UInt32(digits, radix: isHex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                pieces.append(String(Character(scalar)))
            } else {
                pieces.append(ns.substring(with: m.range))
            }
            last = m.range.location + m.range.length
        }
        pieces.append(ns.substring(from: last))
        result = pieces.joined()
        for (k, v) in named { result = result.replacingOccurrences(of: k, with: v) }
        return result
    }
}

/// Runs metadata fetches in the background with limited concurrency.
@MainActor
final class MetadataQueue: ObservableObject {
    @Published private(set) var pending = 0
    private var queue: [UUID] = []
    private var running = 0
    private let maxConcurrent = 4
    weak var store: LibraryStore?

    func enqueue(_ ids: [UUID], front: Bool = false) {
        let fresh = ids.filter { !queue.contains($0) }
        if front { queue.insert(contentsOf: fresh, at: 0) } else { queue.append(contentsOf: fresh) }
        pending = queue.count + running
        pump()
    }

    private func pump() {
        while running < maxConcurrent, !queue.isEmpty {
            let id = queue.removeFirst()
            guard let store = store, let b = store.bookmark(id), let url = b.urlValue else { continue }
            running += 1
            Task { @MainActor in
                let meta = await MetadataFetcher.fetch(url)
                if let meta = meta {
                    store.applyMetadata(id, meta)
                } else {
                    store.update(id, bumpModified: false) { $0.metadataFetchedAt = Date() }
                }
                self.running -= 1
                self.pending = self.queue.count + self.running
                self.pump()
            }
        }
        pending = queue.count + running
    }
}
