import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Screens

extension NSScreen {
    var displayID: CGDirectDisplayID {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return (deviceDescription[key] as? NSNumber)?.uint32Value ?? 0
    }

    /// Stable-ish identifier that survives reconnects: vendor, model, serial and name.
    var harborID: String {
        let id = displayID
        return "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))-\(localizedName)"
    }

    var isBuiltIn: Bool {
        CGDisplayIsBuiltin(displayID) != 0
    }

    static func screen(withHarborID id: String) -> NSScreen? {
        NSScreen.screens.first { $0.harborID == id }
    }
}

// MARK: - Colors

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        let r = Int(round(c.redComponent * 255))
        let g = Int(round(c.greenComponent * 255))
        let b = Int(round(c.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

extension Color {
    init(hex: String) {
        self.init(nsColor: NSColor(hex: hex) ?? .gray)
    }
}

// MARK: - Icons

@MainActor
enum IconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(forPath path: String) -> NSImage {
        if let cached = cache[path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = NSSize(width: 256, height: 256)
        cache[path] = image
        return image
    }

    static func icon(for app: NSRunningApplication) -> NSImage {
        if let path = app.bundleURL?.path {
            return icon(forPath: path)
        }
        return app.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
    }

    static func clear() {
        cache.removeAll()
    }
}

// MARK: - Drag and drop

final class URLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []

    func add(_ url: URL) {
        lock.lock()
        storage.append(url)
        lock.unlock()
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

enum DropLoader {
    static func loadFileURLs(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
        let collector = URLCollector()
        let group = DispatchGroup()
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url = url {
                    collector.add(url)
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            completion(collector.urls)
        }
    }
}

// MARK: - Hosting view that reacts to the first click in a non-key panel

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Plain non-flipped container so popover anchors use normal AppKit coordinates.
final class AnchorContainerView: NSView {
    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Shell helpers

enum Shell {
    @discardableResult
    static func run(_ launchPath: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    static func runAsync(_ launchPath: String, _ arguments: [String]) {
        DispatchQueue.global(qos: .userInitiated).async {
            run(launchPath, arguments)
        }
    }
}

enum AppleScriptRunner {
    /// NSAppleScript is not thread-safe, so every script runs on one serial queue.
    static let queue = DispatchQueue(label: "com.inertiaprojects.lagoondock.applescript", qos: .userInitiated)

    /// Runs AppleScript on the script queue and returns the string result on the main queue.
    static func run(_ source: String, completion: ((String?, String?) -> Void)? = nil) {
        queue.async {
            var errorInfo: NSDictionary?
            let script = NSAppleScript(source: source)
            let result = script?.executeAndReturnError(&errorInfo)
            let text = result?.stringValue
            let errorText = errorInfo?[NSAppleScript.errorMessage] as? String
            DispatchQueue.main.async {
                completion?(text, errorText)
            }
        }
    }

    /// Synchronous variant; call only from AppleScriptRunner.queue.
    static func runSync(_ source: String) -> NSAppleEventDescriptor? {
        var errorInfo: NSDictionary?
        let script = NSAppleScript(source: source)
        return script?.executeAndReturnError(&errorInfo)
    }
}

// MARK: - Motion

@MainActor
enum HarborMotion {
    #if DEBUG
    /// Lets the snapshot run film both ways, whatever the Mac is set to.
    static var debugReduced: Bool?
    /// Slows the panels down for the film.
    static var speed: Double = 1
    #else
    static let speed: Double = 1
    #endif

    static func ease(_ seconds: Double) -> Animation {
        .easeOut(duration: seconds / speed)
    }

    /// System Settings › Accessibility › Reduce Motion.
    static var reduced: Bool {
        #if DEBUG
        if let forced = debugReduced { return forced }
        #endif
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

// MARK: - Formatting

enum Format {
    static func bytes(_ value: Double) -> String {
        size(value)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        size(bytesPerSecond) + "/s"
    }

    /// Like ByteCountFormatter.string, but "0 KB" instead of "Zero KB" or "0 bytes".
    private static func size(_ value: Double) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        f.allowsNonnumericFormatting = false
        return f.string(fromByteCount: Int64(value))
    }

    static func duration(_ seconds: Int) -> String {
        let m = max(0, seconds) / 60
        let s = max(0, seconds) % 60
        // Two-digit minutes keep timers the same width from 00:00 to 99:59 (no layout shift).
        return String(format: "%02d:%02d", m, s)
    }
}
