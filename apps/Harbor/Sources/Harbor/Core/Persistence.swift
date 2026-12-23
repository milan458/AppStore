import Foundation

/// JSON files in ~/Library/Application Support/com.inertiaprojects.lagoondock/
enum Persistence {
    static let bundleID = "com.inertiaprojects.lagoondock"

    static var directory: URL {
        #if DEBUG
        // Snapshot runs use throwaway sample data instead of the user's files.
        if let path = ProcessInfo.processInfo.environment["HARBOR_DATA_DIR"], !path.isEmpty {
            try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        #endif
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent(bundleID, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func url(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            NSLog("LagoonDock: could not decode \(name): \(error)")
            // Keep a copy of the unreadable file so nothing is silently lost.
            let backup = url(name + ".corrupt")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.copyItem(at: url(name), to: backup)
            return nil
        }
    }

    static func save<T: Encodable>(_ value: T, to name: String) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url(name), options: .atomic)
    }
}

/// Coalesces many rapid saves into one write.
final class Debouncer {
    private var work: DispatchWorkItem?
    private let delay: TimeInterval

    init(delay: TimeInterval) {
        self.delay = delay
    }

    func schedule(_ block: @escaping () -> Void) {
        work?.cancel()
        let item = DispatchWorkItem(block: block)
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func flush(_ block: () -> Void) {
        work?.cancel()
        work = nil
        block()
    }
}

extension KeyedDecodingContainer {
    /// Decodes a value if present and valid, otherwise returns the default.
    /// Keeps saved files readable when fields are added or renamed.
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        if let decoded = try? decodeIfPresent(T.self, forKey: key) {
            return decoded
        }
        return fallback
    }
}
