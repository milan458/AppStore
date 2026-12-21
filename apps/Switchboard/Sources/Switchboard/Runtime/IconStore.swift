import AppKit
import UniformTypeIdentifiers

/// Custom image icons (PNG/JPEG/PDF/ICNS or downloaded from a URL), stored in
/// ~/Library/Application Support/com.inertiaprojects.switchboard/Icons/.
enum IconStore {
    static var directory: URL {
        let dir = ConfigStore.supportDirectory.appendingPathComponent("Icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var cache: [String: NSImage] = [:]
    private static let cacheLock = NSLock()

    static let allowedExtensions = ["png", "jpg", "jpeg", "gif", "tiff", "tif", "pdf", "icns", "heic", "svg"]

    /// The icon scaled to fit a square of `size` points, or nil if missing/unreadable.
    static func image(named name: String, size: CGFloat, template: Bool) -> NSImage? {
        guard !name.isEmpty, !name.contains("/") else { return nil }
        let key = "\(name)|\(size)|\(template)"
        cacheLock.lock()
        if let hit = cache[key] { cacheLock.unlock(); return hit }
        cacheLock.unlock()
        let url = directory.appendingPathComponent(name)
        guard let src = NSImage(contentsOf: url), src.size.width > 0, src.size.height > 0 else { return nil }
        let scale = min(size / src.size.width, size / src.size.height)
        let target = NSSize(width: max(1, src.size.width * scale), height: max(1, src.size.height * scale))
        let img = NSImage(size: target, flipped: false) { rect in
            src.draw(in: rect)
            return true
        }
        img.isTemplate = template
        cacheLock.lock()
        cache[key] = img
        cacheLock.unlock()
        return img
    }

    /// Copies an image file into the Icons folder. Returns the stored file name.
    static func importFile(_ url: URL) -> String? {
        guard NSImage(contentsOf: url) != nil else { return nil }
        let ext = url.pathExtension.lowercased().isEmpty ? "png" : url.pathExtension.lowercased()
        let name = UUID().uuidString + "." + ext
        do {
            try FileManager.default.copyItem(at: url, to: directory.appendingPathComponent(name))
            return name
        } catch {
            return nil
        }
    }

    /// Stores downloaded image data. Returns the stored file name.
    static func importData(_ data: Data, suggestedExtension: String) -> String? {
        guard let img = NSImage(data: data), img.size.width > 0 else { return nil }
        var ext = suggestedExtension.lowercased()
        if !allowedExtensions.contains(ext) { ext = "png" }
        var payload = data
        if ext == "png" && !isPNG(data) {
            // Re-encode unknown formats as PNG so the extension matches the content.
            guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else { return nil }
            payload = png
        }
        let name = UUID().uuidString + "." + ext
        do {
            try payload.write(to: directory.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            return nil
        }
    }

    private static func isPNG(_ d: Data) -> Bool {
        d.count > 8 && d.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47])
    }

    /// Downloads an image (max 5 MB). Completion runs on the main thread with the stored name or an error.
    static func download(_ urlString: String, completion: @escaping (String?, String?) -> Void) {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            completion(nil, "Enter an http(s) link to an image.")
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        URLSession.shared.dataTask(with: req) { data, response, error in
            var name: String?
            var message: String?
            if let e = error {
                message = e.localizedDescription
            } else if let d = data, d.count <= 5 * 1024 * 1024 {
                let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension
                name = importData(d, suggestedExtension: ext)
                if name == nil { message = "That link isn't an image Switchboard can read." }
            } else {
                message = "The image is missing or larger than 5 MB."
            }
            DispatchQueue.main.async { completion(name, message) }
        }.resume()
    }

    /// Asks for an image file. Returns the stored name.
    static func chooseFile() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .pdf]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return importFile(url)
    }
}
