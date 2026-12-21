import AppKit
import CryptoKit
import SwiftUI

/// Memory + disk cache for favicons and preview images. Images are not synced; each Mac fetches its own.
@MainActor
final class ImageCache {
    static let shared = ImageCache()

    private let memory = NSCache<NSString, NSImage>()
    private var inflight: [String: Task<NSImage?, Never>] = [:]
    private var failed: Set<String> = []
    let directory: URL

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        directory = base.appendingPathComponent("com.inertiaprojects.dogear/images", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        memory.countLimit = 600
    }

    nonisolated static func fileName(for url: String) -> String {
        let digest = SHA256.hash(data: Data(url.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func cached(_ url: String) -> NSImage? {
        memory.object(forKey: url as NSString)
    }

    func image(for url: String) async -> NSImage? {
        if let img = memory.object(forKey: url as NSString) { return img }
        if failed.contains(url) { return nil }
        if let task = inflight[url] { return await task.value }
        let fileURL = directory.appendingPathComponent(ImageCache.fileName(for: url))
        let task = Task<NSImage?, Never> {
            await ImageCache.load(url: url, fileURL: fileURL)
        }
        inflight[url] = task
        let result = await task.value
        inflight[url] = nil
        if let img = result {
            memory.setObject(img, forKey: url as NSString)
        } else {
            failed.insert(url)
        }
        return result
    }

    nonisolated static func load(url: String, fileURL: URL) async -> NSImage? {
        if let data = try? Data(contentsOf: fileURL), let img = NSImage(data: data), img.isValid {
            return img
        }
        guard let remote = URL(string: url) else { return nil }
        do {
            let (data, response) = try await HTTP.session.data(from: remote)
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 { return nil }
            guard data.count > 0, data.count < 8_000_000, let img = NSImage(data: data), img.isValid,
                  img.size.width >= 1 else { return nil }
            try? data.write(to: fileURL, options: .atomic)
            return img
        } catch {
            return nil
        }
    }

    func clearDisk() {
        memory.removeAllObjects()
        failed.removeAll()
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func diskUsage() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for f in files {
            if let size = try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize { total += Int64(size) }
        }
        return total
    }
}

/// Displays a cached remote image, or the placeholder while loading / on failure.
struct RemoteImage<Placeholder: View>: View {
    let url: String?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder

    @State private var image: NSImage?
    @State private var loadedURL: String?

    var body: some View {
        Group {
            if let img = image, loadedURL == url {
                Image(nsImage: img)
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
            if let c = ImageCache.shared.cached(u) {
                image = c
                loadedURL = u
                return
            }
            let img = await ImageCache.shared.image(for: u)
            image = img
            loadedURL = u
        }
    }
}

/// Site icon with a letter-tile fallback.
struct FaviconView: View {
    let bookmark: Bookmark
    var size: CGFloat = 16

    var body: some View {
        RemoteImage(url: bookmark.faviconCandidate, contentMode: .fit) {
            LetterTile(text: bookmark.host, size: size)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
    }
}

struct LetterTile: View {
    let text: String
    var size: CGFloat

    private var hue: Double {
        var sum = 0
        for s in text.unicodeScalars { sum = (sum &* 31 &+ Int(s.value)) % 100_003 }
        return Double(sum % 360) / 360.0
    }

    var body: some View {
        let letter = text.first.map { String($0).uppercased() } ?? "•"
        RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
            .fill(Color(hue: hue, saturation: 0.45, brightness: 0.75))
            .overlay(
                Text(letter)
                    .font(.system(size: size * 0.58, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            )
            .frame(width: size, height: size)
    }
}
