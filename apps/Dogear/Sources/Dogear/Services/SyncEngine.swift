import Foundation
import SwiftUI

/// What each Mac writes into the sync folder.
struct SyncFile: Codable {
    var deviceID: String
    var deviceName: String
    var writtenAt: Date
    var library: Library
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

    init() {
        let d = UserDefaults.standard
        if let id = d.string(forKey: Prefs.deviceID) {
            deviceID = id
        } else {
            let id = UUID().uuidString
            d.set(id, forKey: Prefs.deviceID)
            deviceID = id
        }
        deviceName = Host.current().localizedName ?? "This Mac"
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
        iCloudDriveAvailable ? iCloudDriveRoot.appendingPathComponent("Dogear", isDirectory: true) : nil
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
        This folder is used by Dogear to sync bookmarks between your Macs.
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
        let file = SyncFile(deviceID: deviceID, deviceName: deviceName, writtenAt: Date(), library: library)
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
                try data.write(to: target, options: .atomic)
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
                continue
            }
            guard name.hasPrefix("library-"), name.hasSuffix(".json") else { continue }
            let url = folder.appendingPathComponent(name)
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
            result.dates[name] = date
            if name == ownName { continue }
            if let previous = seen[name], previous == date { continue }
            var coordError: NSError?
            var data: Data?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordError) { target in
                data = try? Data(contentsOf: target)
            }
            guard let d = data, let file = try? JSONDecoder().decode(SyncFile.self, from: d) else { continue }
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
        var peerList = peers.filter { p in result.files.contains(where: { $0.file.deviceID == p.id }) == false }
        for f in result.files {
            peerList.append(SyncPeer(id: f.file.deviceID, name: f.file.deviceName, writtenAt: f.file.writtenAt,
                                     bookmarkCount: f.file.library.bookmarks.filter { $0.isLive }.count))
            store?.mergeRemote(f.file.library)
        }
        // Drop peers whose files vanished.
        peerList = peerList.filter { p in result.dates.keys.contains("library-\(p.id).json") }
        peers = peerList.sorted { $0.name < $1.name }
        lastSync = Date()
    }
}
