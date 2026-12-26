import AppKit

/// Reads Dogear's bookmarks for the search panel and the collection picker. Strictly read-only:
/// the file is opened for reading and never created, changed or locked.
final class DogearBridge {
    static let shared = DogearBridge()
    /// Savelark was called Dogear and kept its bundle ID, data folder and dogear:// links.
    static let bundleID = "com.inertiaprojects.dogear"

    private var cached: DogearLibrary?
    private var stamp: Date?
    private let lock = NSLock()

    static var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    static var libraryURL: URL {
        ConfigStore.supportDirectory.deletingLastPathComponent().appendingPathComponent(bundleID).appendingPathComponent("library.json")
    }

    /// nil when Dogear isn't installed or has no readable library.
    var library: DogearLibrary? {
        guard DogearBridge.appURL != nil else { return nil }
        lock.lock()
        defer { lock.unlock() }
        let url = DogearBridge.libraryURL
        guard let changed = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else {
            cached = nil
            stamp = nil
            return nil
        }
        if changed == stamp { return cached }
        // A file caught in the middle of a save doesn't parse; keep the last good copy and try again next time.
        if let d = try? Data(contentsOf: url), let lib = DogearLibrary.parse(d) {
            cached = lib
            stamp = changed
        }
        return cached
    }

    /// Returns an error message, or nil.
    func openCollection(_ raw: String, openAll: Bool) -> String? {
        guard let id = UUID(uuidString: raw) else { return "No Savelark collection chosen." }
        guard DogearBridge.appURL != nil else { return "Savelark isn’t installed on this Mac." }
        if let lib = library, lib.collectionName(id) == nil { return "That Savelark collection no longer exists." }
        guard let url = DogearLinks.collection(id, openAll: openAll) else { return "Invalid collection." }
        return NSWorkspace.shared.open(url) ? nil : "Savelark couldn’t be opened."
    }
}
