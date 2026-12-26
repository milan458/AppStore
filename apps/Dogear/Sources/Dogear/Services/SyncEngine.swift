import Foundation
import IOKit
import SwiftUI

/// What each Mac writes into the sync folder (`library-<deviceID>.json`). Schema: see SPEC.md §7.
struct SyncFile: Codable {
    var deviceID: String
    var deviceName: String
    var writtenAt: Date
    var library: Library
    /// v1.1: app version that wrote the file ("1.1.0"). Absent in v1 files.
    var appVersion: String?
}

struct SyncPeer: Identifiable {
    var id: String
    var name: String
    var writtenAt: Date
    var bookmarkCount: Int
}

/// Folder-based sync (iCloud Drive, Dropbox, …).
/// Each Mac writes only `library-<deviceID>.json`; every Mac reads the others and merges per record.
/// Because no file has two writers, file-provider conflict copies are avoided.
@MainActor
final class SyncEngine: ObservableObject {
    @Published private(set) var lastSync: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var peers: [SyncPeer] = []
    @Published private(set) var isActive = false

    weak var store: LibraryStore?

    let deviceID: String
    let deviceName: String
    private var timer: Timer?
    private var seenDates: [String: Date] = [:]
    private var writeWorkItem: DispatchWorkItem?
    private var reading = false
    private let ioQueue = DispatchQueue(label: "com.inertiaprojects.dogear.sync", qos: .utility)
    /// v1.1: what each peer's file last said, for tombstone pruning. Keyed by file name.
    private var peerSnapshots: [String: PeerSnapshot] = [:]
    /// v1.1: true once every peer file in the folder has been read since sync started.
    private var hasFullPicture = false

    init() {
        let d = UserDefaults.standard
        // v1.1: a Mac restored or migrated from another Mac inherits its preferences, and with them the device ID.
        // Two Macs writing the same file would overwrite each other, so a new hardware ID means a new device ID.
        let hw = SyncEngine.hardwareUUID()
        let storedHW = d.string(forKey: Prefs.hardwareID)
        if let id = d.string(forKey: Prefs.deviceID), storedHW == nil || hw == nil || storedHW == hw {
            deviceID = id
        } else {
            let id = UUID().uuidString
            d.set(id, forKey: Prefs.deviceID)
            deviceID = id
        }
        if let hw = hw { d.set(hw, forKey: Prefs.hardwareID) }
        deviceName = Host.current().localizedName ?? "This Mac"
    }

    nonisolated static func hardwareUUID() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? String
    }

    static var iCloudDriveRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    static var iCloudDriveAvailable: Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: iCloudDriveRoot.path, isDirectory: &isDir) && isDir.boolValue
    }

    static var defaultFolder: URL? {
        guard iCloudDriveAvailable else { return nil }
        // Macs that synced before the app was renamed keep meeting in the old folder.
        let old = iCloudDriveRoot.appendingPathComponent("Dogear", isDirectory: true)
        if FileManager.default.fileExists(atPath: old.path) { return old }
        return iCloudDriveRoot.appendingPathComponent("Savelark", isDirectory: true)
    }

    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: Prefs.syncEnabled) }
        set {
            UserDefaults.standard.set(newValue, forKey: Prefs.syncEnabled)
            restart()
        }
    }

    var folderURL: URL? {
        get {
            if let p = UserDefaults.standard.string(forKey: Prefs.syncFolder), !p.isEmpty {
                return URL(fileURLWithPath: p, isDirectory: true)
            }
            return SyncEngine.defaultFolder
        }
        set {
            UserDefaults.standard.set(newValue?.path, forKey: Prefs.syncFolder)
            seenDates.removeAll()
            peerSnapshots.removeAll()
            restart()
        }
    }

    var folderDisplayName: String {
        guard let f = folderURL else { return "No folder" }
        if f.path.hasPrefix(SyncEngine.iCloudDriveRoot.path) {
            let rest = f.path.dropFirst(SyncEngine.iCloudDriveRoot.path.count)
            return "iCloud Drive" + (rest.isEmpty ? "" : rest)
        }
        return (f.path as NSString).abbreviatingWithTildeInPath
    }

    private var ownFileURL: URL? {
        folderURL?.appendingPathComponent("library-\(deviceID).json")
    }

    // MARK: Lifecycle

    func restart() {
        timer?.invalidate()
        timer = nil
        isActive = false
        hasFullPicture = false
        guard enabled, let folder = folderURL else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            writeReadme(in: folder)
        } catch {
            lastError = "Can’t create the sync folder: \(error.localizedDescription)"
            return
        }
        isActive = true
        lastError = nil
        // First pull what other Macs have, then publish our own state.
        poll(force: true)
        if let store = store { writeOwnFile(store.library, immediately: true) }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll(force: false) }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func syncNow() {
        guard isActive else { restart(); return }
        poll(force: true)
        if let store = store { writeOwnFile(store.library, immediately: true) }
    }

    private func writeReadme(in folder: URL) {
        let readme = folder.appendingPathComponent("README.txt")
        if FileManager.default.fileExists(atPath: readme.path) { return }
        let text = """
        This folder is used by Savelark to sync bookmarks between your Macs.
        Each Mac writes its own library-<id>.json file and merges the others.
        Don’t edit these files by hand. Deleting a file only removes that Mac's copy; it will be re-created.
        """
        try? text.write(to: readme, atomically: true, encoding: .utf8)
    }

    // MARK: Writing

    /// Called by the store after each local save.
    func localDidSave(_ library: Library) {
        guard isActive else { return }
        writeOwnFile(library, immediately: false)
    }

    private func writeOwnFile(_ library: Library, immediately: Bool) {
        writeWorkItem?.cancel()
        guard let url = ownFileURL else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let file = SyncFile(deviceID: deviceID, deviceName: deviceName, writtenAt: Date(), library: library, appVersion: version)
        let queue = ioQueue
        let work = DispatchWorkItem { [weak self] in
            queue.async {
                let error = SyncEngine.coordinatedWrite(file, to: url)
                Task { @MainActor in
                    guard let self = self else { return }
                    if let e = error {
                        self.lastError = "Couldn’t write to the sync folder: \(e)"
                    } else {
                        self.lastError = nil
                        self.lastSync = Date()
                    }
                }
            }
        }
        writeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (immediately ? 0 : 1.5), execute: work)
    }

    nonisolated static func coordinatedWrite(_ file: SyncFile, to url: URL) -> String? {
        let data: Data
        do {
            data = try JSONEncoder().encode(file)
        } catch {
            return error.localizedDescription
        }
        var coordError: NSError?
        var writeError: String?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { target in
            do {
                // .atomic writes a temporary file and renames it over the old one, so a reader never sees half a file.
                try data.write(to: target, options: [.atomic])
            } catch {
                writeError = error.localizedDescription
            }
        }
        if let e = coordError { return e.localizedDescription }
        return writeError
    }

    // MARK: Reading

    func poll(force: Bool) {
        guard isActive, !reading, let folder = folderURL else { return }
        reading = true
        let ownName = "library-\(deviceID).json"
        let seen: [String: Date] = force ? [:] : seenDates
        ioQueue.async {
            let result = SyncEngine.readPeers(folder: folder, ownName: ownName, seen: seen)
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.reading = false
                self.apply(result)
            }
        }
    }

    private struct ReadResult {
        var files: [(name: String, date: Date, file: SyncFile)] = []
        var dates: [String: Date] = [:]
        var present: Set<String> = []
        var unreadable: Set<String> = []
        var peers: [SyncPeer] = []
        var error: String?
    }

    nonisolated private static func readPeers(folder: URL, ownName: String, seen: [String: Date]) -> ReadResult {
        var result = ReadResult()
        let fm = FileManager.default
        let names: [String]
        do {
            names = try fm.contentsOfDirectory(atPath: folder.path)
        } catch {
            result.error = "Can’t read the sync folder: \(error.localizedDescription)"
            return result
        }
        for name in names {
            // Evicted iCloud files appear as ".library-xyz.json.icloud": ask for a download.
            if name.hasPrefix(".library-") && name.hasSuffix(".json.icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                try? fm.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(real))
                // Not downloaded yet: it still counts as a peer (and blocks tombstone pruning until read).
                result.present.insert(real)
                result.unreadable.insert(real)
                continue
            }
            guard name.hasPrefix("library-"), name.hasSuffix(".json") else { continue }
            // Skip temporary/conflict copies some sync services create ("library-x (1).json", "library-x.json.sb-…").
            if name.contains(" ") { continue }
            let url = folder.appendingPathComponent(name)
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
            result.present.insert(name)
            if name == ownName { continue }
            if let previous = seen[name], previous == date {
                result.dates[name] = date
                continue
            }
            var coordError: NSError?
            var data: Data?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordError) { target in
                data = try? Data(contentsOf: target)
            }
            // v1.1: only remember the date of a file that decoded. A half-downloaded file is retried next poll
            // instead of being skipped until it changes again.
            guard let d = data, let file = try? JSONDecoder().decode(SyncFile.self, from: d) else {
                result.unreadable.insert(name)
                continue
            }
            result.dates[name] = date
            result.files.append((name, date, file))
        }
        return result
    }

    private func apply(_ result: ReadResult) {
        if let e = result.error {
            lastError = e
            return
        }
        for (name, date) in result.dates { seenDates[name] = date }
        for name in result.unreadable { seenDates[name] = nil }
        var peerList = peers.filter { p in result.files.contains(where: { $0.file.deviceID == p.id }) == false }
        for f in result.files {
            peerList.append(SyncPeer(id: f.file.deviceID, name: f.file.deviceName, writtenAt: f.file.writtenAt,
                                     bookmarkCount: f.file.library.bookmarks.filter { $0.isLive }.count))
            peerSnapshots[f.name] = PeerSnapshot(writtenAt: f.file.writtenAt, liveIDs: f.file.library.liveIDs)
            store?.mergeRemote(f.file.library)
        }
        // Drop peers whose files vanished.
        peerList = peerList.filter { p in result.present.contains("library-\(p.id).json") }
        for name in Array(peerSnapshots.keys) where !result.present.contains(name) { peerSnapshots[name] = nil }
        peers = peerList.sorted { $0.name < $1.name }
        lastSync = Date()
        // Pruning needs every peer's current state: every present file (except ours) must have been read.
        let ownName = "library-\(deviceID).json"
        let others = result.present.subtracting([ownName])
        hasFullPicture = result.unreadable.isEmpty && others.allSatisfy { peerSnapshots[$0] != nil }
        pruneIfDue()
    }

    /// v1.1: drops tombstones older than 30 days that every Mac in the folder has seen, at most every 6 hours.
    private func pruneIfDue() {
        guard hasFullPicture, let store = store else { return }
        let d = UserDefaults.standard
        let last = d.object(forKey: Prefs.lastPrune) as? Date ?? .distantPast
        if Date().timeIntervalSince(last) < 6 * 3600 { return }
        d.set(Date(), forKey: Prefs.lastPrune)
        store.pruneTombstones(peers: Array(peerSnapshots.values))
    }

    /// Removes another Mac's file from the sync folder (for Macs that are no longer used). If that Mac is still
    /// syncing it simply writes its file again.
    func forget(_ peer: SyncPeer) {
        guard let folder = folderURL else { return }
        let name = "library-\(peer.id).json"
        let url = folder.appendingPathComponent(name)
        var coordError: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forDeleting, error: &coordError) { target in
            try? FileManager.default.removeItem(at: target)
        }
        peerSnapshots[name] = nil
        seenDates[name] = nil
        peers.removeAll { $0.id == peer.id }
    }
}
