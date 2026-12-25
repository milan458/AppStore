import AppKit
import IOKit

/// What each Mac writes into the sync folder (`switchboard-<deviceID>.json`).
struct SyncFile: Codable {
    var format = "switchboard-sync"
    var version = 1
    var deviceID: String
    var deviceName: String
    var writtenAt: Date
    var records: [String: SyncRecord]
}

struct SyncPeer: Identifiable, Equatable {
    var id: String
    var name: String
    var writtenAt: Date
}

/// Folder sync of menus and profiles (iCloud Drive or any shared folder). Settings, clipboard history,
/// window layouts and the assistant's access key stay on each Mac.
///
/// Live scripts and automatic triggers that arrive from another Mac are held until the user allows them
/// on this Mac, unless they chose to trust their other Macs' automations.
final class SyncEngine: ObservableObject {
    static let shared = SyncEngine()

    @Published private(set) var status = "Off"
    @Published private(set) var problem: String?
    @Published private(set) var peers: [SyncPeer] = []
    @Published private(set) var held: Set<UUID> = []

    private struct Stored: Codable {
        var hardwareID: String?
        var deviceID = UUID().uuidString
        var joined = false
        var state = SyncState()
        var held: Set<UUID> = []
    }
    private struct Content: Codable {
        var bars: [BarItem]
        var profiles: [Profile]
    }

    private var stored: Stored
    private var applied: SyncSettings?
    private var timer: Timer?
    private var busy = false
    private var seen: [String: Date] = [:]
    private var written: [String: SyncRecord]?
    private var generation = 0
    private let queue = DispatchQueue(label: "com.inertiaprojects.switchboard.sync", qos: .utility)

    private static var stateURL: URL { ConfigStore.supportDirectory.appendingPathComponent("sync-state.json") }
    private var settings: SyncSettings { ConfigStore.shared.config.settings.sync }

    private init() {
        stored = (try? Data(contentsOf: SyncEngine.stateURL)).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
        // A Mac set up from another Mac's backup inherits this file. Two Macs must not share one id.
        let hw = SyncEngine.hardwareUUID()
        if let old = stored.hardwareID, let hw = hw, old != hw { stored.deviceID = UUID().uuidString }
        stored.hardwareID = hw
        held = stored.held
    }

    private static func hardwareUUID() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
    }

    private func persist() {
        stored.held = held
        if let d = try? JSONEncoder().encode(stored) { PrivateFile.write(d, to: SyncEngine.stateURL) }
    }

    // MARK: Folder

    static var iCloudRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    static func folder(for s: SyncSettings) -> URL? {
        if !s.folder.isEmpty { return URL(fileURLWithPath: ScriptRunner.expandPath(s.folder), isDirectory: true) }
        return AppIndex.isDirectory(iCloudRoot.path) ? iCloudRoot.appendingPathComponent("Switchboard", isDirectory: true) : nil
    }

    static func folderName(_ s: SyncSettings) -> String {
        guard let f = folder(for: s) else { return "iCloud Drive isn’t available: choose a folder" }
        if f.path.hasPrefix(iCloudRoot.path) { return "iCloud Drive" + f.path.dropFirst(iCloudRoot.path.count) }
        return Panels.abbreviate(f.path)
    }

    // MARK: Held automations

    func isHeld(_ id: UUID) -> Bool { held.contains(id) }

    func allow(_ ids: [UUID]) {
        held.subtract(ids)
        persist()
        StatusBarController.shared.sync(ConfigStore.shared.config)
    }

    /// Items whose unattended part is new or different after a merge.
    static func newAutomations(before: [BarItem], after: [BarItem]) -> Set<UUID> {
        var oldNodes: [UUID: MenuNode] = [:], oldBars: [UUID: BarItem] = [:]
        for b in before {
            oldBars[b.id] = b
            for n in b.nodes.allNodes() { oldNodes[n.id] = n }
        }
        var out = Set<UUID>()
        for b in after {
            if b.isAutomatic && oldBars[b.id]?.live != b.live { out.insert(b.id) }
            for n in b.nodes.allNodes() where n.isAutomatic {
                let o = oldNodes[n.id]
                if o?.steps != n.steps || o?.triggers != n.triggers || o?.confirm != n.confirm { out.insert(n.id) }
            }
        }
        return out
    }

    // MARK: Lifecycle

    func sync(_ config: Config) {
        let s = config.settings.sync
        guard s != applied else { return }
        let restart = applied?.enabled != s.enabled || applied?.folder != s.folder
        applied = s
        if s.trustAutomations && !held.isEmpty { allow(Array(held)) }
        guard restart else { return }
        timer?.invalidate()
        timer = nil
        generation += 1
        seen = [:]
        written = nil
        peers = []
        problem = nil
        guard s.enabled else {
            ConfigStore.shared.onSave = nil
            status = "Off"
            return
        }
        status = "Starting…"
        ConfigStore.shared.onSave = { [weak self] in self?.localSaved() }
        poll()
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func syncNow() {
        seen = [:]
        written = nil
        poll()
    }

    private static func object<T: Encodable>(_ v: T) -> [String: Any] {
        guard let d = try? JSONEncoder().encode(v) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
    }

    private var localContent: Content { Content(bars: ConfigStore.shared.config.bars, profiles: ConfigStore.shared.config.profiles) }

    private func localSaved() {
        guard stored.joined, settings.enabled else { return }
        recordLocal(at: Date())
        writeOwn()
    }

    private func recordLocal(at date: Date) {
        ConfigStore.shared.repairDuplicateIDs()
        let current = SyncMerge.flatten(SyncEngine.object(localContent))
        if current == stored.state.shadow { return }
        SyncMerge.recordLocal(&stored.state, current: current, now: date)
        persist()
    }

    // MARK: Reading

    private struct Found {
        var files: [(name: String, date: Date, file: SyncFile)] = []
        var present = Set<String>()
        var waiting = 0
        var problem: String?
    }

    private func poll() {
        guard settings.enabled, !busy else { return }
        guard let folder = SyncEngine.folder(for: settings) else {
            problem = "iCloud Drive isn’t available on this Mac. Choose another folder."
            status = "Not syncing"
            return
        }
        busy = true
        let own = "switchboard-\(stored.deviceID).json", known = seen, gen = generation
        queue.async {
            let found = SyncEngine.read(folder, own: own, seen: known)
            DispatchQueue.main.async {
                self.busy = false
                if gen == self.generation { self.received(found) }
            }
        }
    }

    private static func read(_ folder: URL, own: String, seen: [String: Date]) -> Found {
        var out = Found()
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for name in try fm.contentsOfDirectory(atPath: folder.path) {
                if name.hasPrefix(".switchboard-") && name.hasSuffix(".json.icloud") {
                    // Not downloaded yet: ask for it.
                    let real = String(name.dropFirst().dropLast(".icloud".count))
                    if real == own { continue }
                    try? fm.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(real))
                    out.present.insert(real)
                    out.waiting += 1
                    continue
                }
                guard name.hasPrefix("switchboard-"), name.hasSuffix(".json"), !name.contains(" "), name != own else { continue }
                out.present.insert(name)
                let url = folder.appendingPathComponent(name)
                let date = ((try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date) ?? .distantPast
                if seen[name] == date { continue }
                var data: Data?
                var coordination: NSError?
                NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordination) { data = try? Data(contentsOf: $0) }
                if let d = data, let f = try? JSONDecoder().decode(SyncFile.self, from: d), f.format == "switchboard-sync" {
                    out.files.append((name, date, f))
                } else {
                    out.waiting += 1   // half-written or damaged: tried again next time
                }
            }
        } catch {
            out.problem = "Can’t use the sync folder: \(error.localizedDescription)"
        }
        return out
    }

    private func received(_ found: Found) {
        if let p = found.problem {
            problem = p
            status = "Not syncing"
            return
        }
        // Joining needs every Mac's file, or starter menus would show up twice.
        if !stored.joined && found.waiting > 0 {
            status = "Waiting for \(found.waiting == 1 ? "a file" : "\(found.waiting) files") to download…"
            return
        }
        problem = found.files.contains(where: { $0.file.version > 1 }) ? "Another Mac uses a newer Switchboard. Update this one to receive its changes." : nil
        let readable = found.files.filter { $0.file.version <= 1 }
        var list = peers.filter { p in found.present.contains("switchboard-\(p.id).json") && !readable.contains { $0.file.deviceID == p.id } }
        for f in readable {
            seen[f.name] = f.date
            list.append(SyncPeer(id: f.file.deviceID, name: f.file.deviceName, writtenAt: f.file.writtenAt))
        }
        list.sort { $0.name < $1.name }
        if list != peers { peers = list }

        let remote = readable.reduce(into: [String: SyncRecord]()) { $0 = SyncMerge.merge($0, $1.file.records) }
        if !stored.joined {
            join(remote)
        } else {
            recordLocal(at: Date())
            let merged = SyncMerge.pruned(SyncMerge.merge(stored.state.records, remote), now: Date())
            if merged != stored.state.records {
                stored.state.records = merged
                applyRecords()
            }
        }
        writeOwn()
        let time = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
        status = peers.isEmpty ? "Ready. No other Mac has joined yet." : "Up to date at \(time)"
    }

    private func join(_ remote: [String: SyncRecord]) {
        backUp("config-before-sync-\(Int(Date().timeIntervalSince1970)).json")
        ConfigStore.shared.repairDuplicateIDs()
        let local = SyncMerge.adoptingDuplicates(local: SyncEngine.object(localContent), remote: SyncMerge.build(remote))
        // This Mac's items count as edited when the configuration was last saved, not now.
        let edited = ((try? FileManager.default.attributesOfItem(atPath: ConfigStore.configURL.path))?[.modificationDate] as? Date) ?? Date()
        var mine = SyncState()
        SyncMerge.recordLocal(&mine, current: SyncMerge.flatten(local), now: edited)
        stored.state = SyncState(records: SyncMerge.merge(mine.records, remote), shadow: [:])
        stored.joined = true
        applyRecords()
    }

    private func applyRecords() {
        guard let data = try? JSONSerialization.data(withJSONObject: SyncMerge.build(stored.state.records)),
              let content = try? JSONDecoder().decode(Content.self, from: data) else {
            problem = "The synced menus couldn’t be read. Nothing was changed on this Mac."
            return
        }
        let before = ConfigStore.shared.config
        if !settings.trustAutomations {
            let fresh = SyncEngine.newAutomations(before: before.bars, after: content.bars)
            if !fresh.subtracting(held).isEmpty {
                Notifier.shared.show(title: "Automations from another Mac", body: "Scripts that would run by themselves are waiting for your OK in Switchboard › Sync.")
            }
            let existing = Set(content.bars.flatMap { b in [b.id] + b.nodes.allNodes().map { $0.id } })
            held = held.union(fresh).intersection(existing)
        }
        // The hold has to be on disk before the new content is.
        stored.state.shadow = SyncMerge.flatten(SyncEngine.object(content))
        persist()
        if content.bars != before.bars || content.profiles != before.profiles {
            if Date().timeIntervalSince(lastBackup) > 86_400 { backUp("config-last-sync-backup.json"); lastBackup = Date() }
            var c = before
            c.bars = content.bars
            c.profiles = content.profiles
            if let a = c.activeProfileID, !c.profiles.contains(where: { $0.id == a }) { c.activeProfileID = nil }
            ConfigStore.shared.config = c
        }
    }

    private var lastBackup = Date.distantPast

    private func backUp(_ name: String) {
        let to = ConfigStore.supportDirectory.appendingPathComponent(name)
        if let d = try? Data(contentsOf: ConfigStore.configURL) { PrivateFile.write(d, to: to) }
    }

    // MARK: Writing

    private func writeOwn() {
        guard stored.joined, settings.enabled, stored.state.records != written, let folder = SyncEngine.folder(for: settings) else { return }
        let records = stored.state.records
        let file = SyncFile(deviceID: stored.deviceID, deviceName: Host.current().localizedName ?? "Mac", writtenAt: Date(), records: records)
        written = records
        let gen = generation
        queue.async {
            let url = folder.appendingPathComponent("switchboard-\(file.deviceID).json")
            var failure: String?
            var coordination: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &coordination) { target in
                do { try JSONEncoder().encode(file).write(to: target, options: .atomic) } catch { failure = error.localizedDescription }
            }
            if let e = failure ?? coordination?.localizedDescription {
                DispatchQueue.main.async {
                    guard gen == self.generation else { return }
                    self.written = nil   // try again with the next poll
                    self.problem = "Couldn’t write to the sync folder: \(e)"
                }
            }
        }
    }
}
