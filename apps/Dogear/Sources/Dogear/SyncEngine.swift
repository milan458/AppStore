import Foundation
import AppKit

/// Folder-based sync. Each Mac writes only its own `<name>-<id>.dogear.json` into the sync folder and
/// merges everyone else's files per record (newest `updatedAt` wins, tombstones beat older edits).
/// Works with iCloud Drive, Dropbox, Google Drive, Syncthing or a network share. No account, no server.
@MainActor
final class SyncEngine: ObservableObject {
    static let shared = SyncEngine()

    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var folderPath: String?
    @Published private(set) var lastSync: Date?
    @Published private(set) var status: String = "Off"
    @Published private(set) var peerNames: [String] = []
    @Published private(set) var lastError: String?

    private var pollTask: Task<Void, Never>?
    private var lastSeenModDates: [String: Date] = [:]
    private var lastOwnWrite: Date?
    private let store = LibraryStore.shared

    static let fileSuffix = ".dogear.json"

    static var iCloudDriveRoot: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    static var iCloudDriveAvailable: Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: iCloudDriveRoot.path, isDirectory: &isDir) && isDir.boolValue
    }

    static var defaultFolder: URL { iCloudDriveRoot.appendingPathComponent("Dogear", isDirectory: true) }

    var deviceID: String {
        let d = UserDefaults.standard
        if let id = d.string(forKey: "sync.deviceID") { return id }
        let id = String(UUID().uuidString.prefix(8)).lowercased()
        d.set(id, forKey: "sync.deviceID")
        return id
    }

    var deviceName: String {
        let raw = Host.current().localizedName ?? "Mac"
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let cleaned = String(raw.unicodeScalars.filter { allowed.contains($0) }).trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Mac" : cleaned
    }

    var ownFileName: String { "\(deviceName)-\(deviceID)\(SyncEngine.fileSuffix)" }

    var folderURL: URL? {
        guard let p = folderPath else { return nil }
        return URL(fileURLWithPath: p, isDirectory: true)
    }

    var usesICloud: Bool {
        guard let p = folderPath else { return false }
        return p.hasPrefix(SyncEngine.iCloudDriveRoot.path)
    }

    // MARK: Lifecycle

    func start() {
        let d = UserDefaults.standard
        isEnabled = d.bool(forKey: "sync.enabled")
        folderPath = d.string(forKey: "sync.folderPath")
        store.onLocalChangeSaved = { [weak self] in
            self?.writeOwnFile()
        }
        if isEnabled && folderPath != nil {
            beginSyncing()
        } else {
            status = "Off — library is stored on this Mac only"
        }
    }

    /// Turns sync on with the given folder (nil = the default iCloud Drive folder).
    func enable(folder: URL?) {
        var target = folder ?? SyncEngine.defaultFolder
        if folder != nil && target.lastPathComponent != "Dogear" {
            target = target.appendingPathComponent("Dogear", isDirectory: true)
        }
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        } catch {
            lastError = "Couldn't create \(target.path): \(error.localizedDescription)"
            status = "Error"
            return
        }
        folderPath = target.path
        isEnabled = true
        lastSeenModDates = [:]
        UserDefaults.standard.set(target.path, forKey: "sync.folderPath")
        UserDefaults.standard.set(true, forKey: "sync.enabled")
        beginSyncing()
    }

    func disable() {
        pollTask?.cancel()
        pollTask = nil
        isEnabled = false
        UserDefaults.standard.set(false, forKey: "sync.enabled")
        status = "Off — library is stored on this Mac only"
        peerNames = []
    }

    private func beginSyncing() {
        lastError = nil
        status = "Syncing…"
        syncNow()
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if Task.isCancelled { break }
                self?.pollPeers()
            }
        }
    }

    func syncNow() {
        guard isEnabled else { return }
        lastSeenModDates = [:]
        pollPeers()
        writeOwnFile()
    }

    func revealFolder() {
        guard let url = folderURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: Reading peers

    func pollPeers() {
        guard isEnabled, let folder = folderURL else { return }
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else {
            lastError = "Can't read the sync folder. Check that it still exists."
            status = "Error"
            return
        }
        var merged = store.library
        var anyChange = false
        var peers: [String] = []
        for name in names {
            // iCloud placeholders look like ".Name.dogear.json.icloud": ask iCloud to download them.
            if name.hasPrefix(".") && name.hasSuffix(SyncEngine.fileSuffix + ".icloud") {
                let url = folder.appendingPathComponent(name)
                try? fm.startDownloadingUbiquitousItem(at: url)
                continue
            }
            guard name.hasSuffix(SyncEngine.fileSuffix), name != ownFileName else { continue }
            let url = folder.appendingPathComponent(name)
            peers.append(String(name.dropLast(SyncEngine.fileSuffix.count)))
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            let mod = (attrs?[.modificationDate] as? Date) ?? Date()
            if let seen = lastSeenModDates[name], seen == mod { continue }
            guard let data = try? Data(contentsOf: url) else { continue }
            guard let peerLib = try? Library.makeDecoder().decode(Library.self, from: data) else {
                lastError = "Skipped \(name): it isn't a valid Dogear library (maybe still downloading)."
                continue
            }
            lastSeenModDates[name] = mod
            let (result, changed) = LibraryMerger.merge(merged, with: peerLib)
            if changed {
                merged = result
                anyChange = true
            }
        }
        peerNames = peers.map { p in
            // "MacBook Pro-1a2b3c4d" → "MacBook Pro"
            if let dash = p.lastIndex(of: "-") { return String(p[..<dash]) }
            return p
        }.sorted()
        if anyChange {
            store.applySynced(merged)
            writeOwnFile()
        }
        lastSync = Date()
        if lastError == nil || !anyChange { status = "Up to date" }
    }

    // MARK: Writing our own file

    func writeOwnFile() {
        guard isEnabled, let folder = folderURL else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try Library.makeEncoder().encode(store.library)
            let url = folder.appendingPathComponent(ownFileName)
            try data.write(to: url, options: .atomic)
            lastOwnWrite = Date()
            lastSync = Date()
            lastError = nil
            status = "Up to date"
        } catch {
            lastError = "Couldn't write to the sync folder: \(error.localizedDescription)"
            status = "Error"
        }
    }
}
