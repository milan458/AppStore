import Foundation
import AppKit
import CryptoKit
import SwiftUI

struct PageMetadata {
    var title: String?
    var description: String?
    var imageURL: String?
    var faviconURL: String?
    var siteName: String?
    var finalURL: String?
}

enum MetadataFetcher {
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.httpAdditionalHeaders = ["User-Agent": userAgent, "Accept-Language": "en;q=0.9, *;q=0.5"]
        return URLSession(configuration: config)
    }()

    static func fetch(_ urlString: String) async -> PageMetadata? {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml;q=0.9,*/*;q=0.5", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            let finalURL = response.url ?? url
            var meta = PageMetadata()
            meta.finalURL = finalURL.absoluteString
            if let mime = response.mimeType, !mime.contains("html") {
                // Not a web page (PDF, image…): use the file name as title.
                meta.title = finalURL.lastPathComponent.removingPercentEncoding
                if mime.hasPrefix("image/") { meta.imageURL = finalURL.absoluteString }
                meta.faviconURL = defaultFavicon(finalURL)
                return meta
            }
            let html = decodeHTML(data, response: response)
            return parse(html: html, baseURL: finalURL)
        } catch {
            return nil
        }
    }

    static func defaultFavicon(_ url: URL) -> String? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        return "\(scheme)://\(host)/favicon.ico"
    }

    static func decodeHTML(_ data: Data, response: URLResponse) -> String {
        let limited = data.count > 1_500_000 ? data.prefix(1_500_000) : data
        if let enc = response.textEncodingName?.lowercased() {
            if enc.contains("8859") || enc.contains("latin") || enc.contains("1252") {
                if let s = String(data: limited, encoding: .isoLatin1) { return s }
            }
        }
        if let s = String(data: limited, encoding: .utf8) { return s }
        return String(decoding: limited, as: UTF8.self)
    }

    static func parse(html fullHTML: String, baseURL: URL) -> PageMetadata {
        var meta = PageMetadata()
        meta.finalURL = baseURL.absoluteString
        // Only the <head> matters; cut the string to keep regexes fast.
        var html = fullHTML
        if let r = fullHTML.range(of: "</head>", options: .caseInsensitive) {
            html = String(fullHTML[..<r.lowerBound])
        } else if fullHTML.count > 300_000 {
            html = String(fullHTML.prefix(300_000))
        }

        var metaValues: [String: String] = [:]
        for tag in matches(of: "<meta\\b[^>]*>", in: html) {
            let attrs = attributes(of: tag)
            let key = (attrs["property"] ?? attrs["name"] ?? attrs["itemprop"] ?? "").lowercased()
            guard !key.isEmpty, let content = attrs["content"], !content.isEmpty else { continue }
            if metaValues[key] == nil { metaValues[key] = decodeEntities(content) }
        }

        var titleTag: String?
        if let t = firstCapture(of: "<title[^>]*>([\\s\\S]*?)</title>", in: html) {
            titleTag = decodeEntities(t).trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        }
        let title = metaValues["og:title"] ?? metaValues["twitter:title"] ?? titleTag
        meta.title = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let t = titleTag, let og = meta.title, t.count > og.count, t.hasPrefix(og) == false, og.count < 4 {
            meta.title = t
        }
        meta.description = (metaValues["og:description"] ?? metaValues["description"] ?? metaValues["twitter:description"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        meta.siteName = metaValues["og:site_name"] ?? metaValues["application-name"]
        if let img = metaValues["og:image"] ?? metaValues["og:image:url"] ?? metaValues["twitter:image"] ?? metaValues["twitter:image:src"] {
            meta.imageURL = resolve(img, baseURL)
        }

        // Icons: prefer large touch icons, then regular icons, then /favicon.ico.
        var bestIcon: (url: String, score: Int)?
        for tag in matches(of: "<link\\b[^>]*>", in: html) {
            let attrs = attributes(of: tag)
            guard let rel = attrs["rel"]?.lowercased(), let href = attrs["href"], !href.isEmpty else { continue }
            var score = -1
            if rel.contains("apple-touch-icon") { score = 50 }
            else if rel.contains("icon") {
                score = 20
                if let sizes = attrs["sizes"], let first = sizes.split(separator: "x").first, let n = Int(first) {
                    score = 10 + min(n, 256) / 8
                }
                if href.lowercased().hasSuffix(".svg") { score -= 15 }   // NSImage handles SVG poorly on older systems
            }
            if rel.contains("mask-icon") { score = -1 }
            if score >= 0, let resolved = resolve(href, baseURL) {
                if bestIcon == nil || score > bestIcon!.score { bestIcon = (resolved, score) }
            }
        }
        meta.faviconURL = bestIcon?.url ?? defaultFavicon(baseURL)
        return meta
    }

    static func resolve(_ href: String, _ base: URL) -> String? {
        let trimmed = decodeEntities(href).trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("data:") { return nil }
        if trimmed.hasPrefix("//") { return (base.scheme ?? "https") + ":" + trimmed }
        return URL(string: trimmed, relativeTo: base)?.absoluteURL.absoluteString
    }

    static func matches(of pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    static func firstCapture(of pattern: String, in text: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > 1 else { return nil }
        let r = m.range(at: 1)
        if r.location == NSNotFound { return nil }
        return ns.substring(with: r)
    }

    static func attributes(of tag: String) -> [String: String] {
        var result: [String: String] = [:]
        let pattern = "([a-zA-Z_:][-a-zA-Z0-9_:.]*)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))"
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return result }
        let ns = tag as NSString
        for m in re.matches(in: tag, options: [], range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: m.range(at: 1)).lowercased()
            var value = ""
            for g in 2...4 {
                let r = m.range(at: g)
                if r.location != NSNotFound { value = ns.substring(with: r); break }
            }
            if result[name] == nil { result[name] = value }
        }
        return result
    }

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = s
        let named: [String: String] = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&apos;": "'", "&#39;": "'",
            "&nbsp;": " ", "&ndash;": "–", "&mdash;": "—", "&hellip;": "…", "&rsquo;": "’", "&lsquo;": "‘",
            "&ldquo;": "“", "&rdquo;": "”", "&middot;": "·", "&bull;": "•", "&copy;": "©", "&reg;": "®", "&trade;": "™"
        ]
        if let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);", options: []) {
            let ns = out as NSString
            var result = ""
            var last = 0
            for m in re.matches(in: out, options: [], range: NSRange(location: 0, length: ns.length)) {
                result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let isHex = ns.substring(with: m.range(at: 1)) == "x"
                let digits = ns.substring(with: m.range(at: 2))
                if let code = UInt32(digits, radix: isHex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                    result += String(Character(scalar))
                } else {
                    result += ns.substring(with: m.range)
                }
                last = m.range.location + m.range.length
            }
            result += ns.substring(from: last)
            out = result
        }
        for (k, v) in named { out = out.replacingOccurrences(of: k, with: v) }
        return out
    }
}

// MARK: - Image cache

@MainActor
final class ImageCache {
    static let shared = ImageCache()

    private let memory = NSCache<NSString, NSImage>()
    private var failed = Set<String>()
    private var inFlight: [String: Task<NSImage?, Never>] = [:]
    private let directory: URL

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        directory = caches.appendingPathComponent("com.inertiaprojects.dogear/images", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        memory.countLimit = 600
    }

    func cached(_ urlString: String) -> NSImage? {
        memory.object(forKey: urlString as NSString)
    }

    func image(for urlString: String) async -> NSImage? {
        if let img = memory.object(forKey: urlString as NSString) { return img }
        if failed.contains(urlString) { return nil }
        if let task = inFlight[urlString] { return await task.value }
        let file = directory.appendingPathComponent(ImageCache.fileName(for: urlString))
        let task = Task<NSImage?, Never> {
            return await ImageCache.load(urlString: urlString, file: file)
        }
        inFlight[urlString] = task
        let img = await task.value
        inFlight[urlString] = nil
        if let img = img {
            memory.setObject(img, forKey: urlString as NSString)
        } else {
            failed.insert(urlString)
        }
        return img
    }

    func clearFailures() { failed.removeAll() }

    nonisolated static func fileName(for urlString: String) -> String {
        let digest = SHA256.hash(data: Data(urlString.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func load(urlString: String, file: URL) async -> NSImage? {
        if let data = try? Data(contentsOf: file), let img = NSImage(data: data), img.isValid {
            return img
        }
        guard let url = URL(string: urlString) else { return nil }
        if url.isFileURL {
            return NSImage(contentsOf: url)
        }
        do {
            var request = URLRequest(url: url)
            request.setValue(MetadataFetcher.userAgent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await MetadataFetcher.session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
            guard data.count > 0, data.count < 8_000_000, let img = NSImage(data: data), img.isValid,
                  img.size.width >= 1 else { return nil }
            try? data.write(to: file, options: .atomic)
            return img
        } catch {
            return nil
        }
    }
}

/// Shows a remote image (favicon or preview) with a placeholder.
struct RemoteImage<Placeholder: View>: View {
    let url: String?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var image: NSImage?
    @State private var loadedURL: String?

    var body: some View {
        Group {
            if let image = image, loadedURL == url {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let u = url, !u.isEmpty else {
                image = nil
                loadedURL = url
                return
            }
            if let cached = ImageCache.shared.cached(u) {
                image = cached
                loadedURL = u
                return
            }
            let img = await ImageCache.shared.image(for: u)
            image = img
            loadedURL = u
        }
    }
}

/// Favicon with a coloured letter tile fallback.
struct FaviconView: View {
    let bookmark: Bookmark
    var size: CGFloat = 16

    var body: some View {
        RemoteImage(url: bookmark.effectiveFaviconURL, contentMode: .fit) {
            LetterTile(text: bookmark.host, size: size)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

struct LetterTile: View {
    let text: String
    var size: CGFloat

    var body: some View {
        let letter = text.first.map { String($0).uppercased() } ?? "?"
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(Palette.color(Palette.stableColorName(for: text)).gradient)
            .overlay(
                Text(letter)
                    .font(.system(size: size * 0.58, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            )
            .frame(width: size, height: size)
    }
}
