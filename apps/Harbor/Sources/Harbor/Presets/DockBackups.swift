import Foundation

/// Rolling backups of the real macOS Dock, taken before every preset switch.
/// Stored as plists in Application Support/com.inertiaprojects.lagoondock/dock-backups/ (newest 10 kept).
@MainActor
enum DockBackups {
    struct Backup {
        let url: URL
        let date: Date
    }

    static var folder: URL {
        let dir = Persistence.directory.appendingPathComponent("dock-backups", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func saveCurrent() {
        let apps = SystemDock.persistentApps
        // Nothing worth keeping (e.g. the Dock prefs could not be read).
        guard !apps.isEmpty else { return }
        let payload: [String: Any] = [
            "persistent-apps": apps,
            "persistent-others": SystemDock.persistentOthers,
            "date": Date()
        ]
        guard let data = SystemDock.encode(payload) else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let url = folder.appendingPathComponent("dock-\(f.string(from: Date())).plist")
        try? data.write(to: url, options: .atomic)
        prune(keep: 10)
    }

    static func all() -> [Backup] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
                                                                  options: [.skipsHiddenFiles])) ?? []
        return urls.filter { $0.pathExtension == "plist" }.map { url in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return Backup(url: url, date: date)
        }
        .sorted { $0.url.lastPathComponent > $1.url.lastPathComponent }
    }

    static func latest() -> Backup? {
        all().first
    }

    private static func prune(keep: Int) {
        for old in all().dropFirst(keep) {
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    /// Writes a backup back into the Dock and restarts it. The backup file is consumed,
    /// so undoing again walks further back. Returns an error message on failure.
    static func restore(_ backup: Backup) -> String? {
        guard let data = try? Data(contentsOf: backup.url),
              let dict = SystemDock.decode(data) as? [String: Any],
              let apps = dict["persistent-apps"] as? [Any], !apps.isEmpty else {
            return "The backup file couldn't be read."
        }
        SystemDock.setValue("persistent-apps", apps as NSArray)
        if let others = dict["persistent-others"] as? [Any] {
            SystemDock.setValue("persistent-others", others as NSArray)
        }
        guard CFPreferencesAppSynchronize(SystemDock.domain) else {
            return "macOS didn't accept the restored Dock settings."
        }
        try? FileManager.default.removeItem(at: backup.url)
        SystemDock.restartDock()
        return nil
    }
}
