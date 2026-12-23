import AppKit

/// Up to 1.8 this app was called Harbor. The first launch as LagoonDock copies Harbor's files and
/// settings, so nothing has to be set up again. Harbor's own copies are left alone.
@MainActor
enum FormerName {
    static let bundleID = "com.inertiaprojects.harbor"
    private static let doneKey = "carriedOverFromHarbor"
    private(set) static var carriedOver = false

    /// Call before anything reads the settings.
    static func carryOver() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        defaults.set(true, forKey: doneKey)
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let old = base.appendingPathComponent(bundleID, isDirectory: true)
        let new = base.appendingPathComponent(Persistence.bundleID, isDirectory: true)
        let files = FileManager.default
        guard files.fileExists(atPath: old.appendingPathComponent("state.json").path),
              !files.fileExists(atPath: new.appendingPathComponent("state.json").path) else { return }
        quitHarbor()
        guard copyFiles(from: old, to: new) else { return }
        for (key, value) in defaults.persistentDomain(forName: bundleID) ?? [:] where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        carriedOver = true
    }

    /// Quitting lets Harbor save its last changes and put the macOS Dock back; two sets of docks would overlap.
    private static func quitHarbor() {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        running.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(5)
        while running.contains(where: { !$0.isTerminated }), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// Copies everything that isn't there yet, and points saved pictures at their new place.
    static func copyFiles(from old: URL, to new: URL) -> Bool {
        let files = FileManager.default
        do {
            try files.createDirectory(at: new, withIntermediateDirectories: true)
            for item in try files.contentsOfDirectory(at: old, includingPropertiesForKeys: nil) {
                let target = new.appendingPathComponent(item.lastPathComponent)
                guard !files.fileExists(atPath: target.path) else { continue }
                if item.pathExtension == "json", let text = try? String(contentsOf: item, encoding: .utf8) {
                    // JSON may write "/" as "\/".
                    let moved = text
                        .replacingOccurrences(of: old.lastPathComponent + "/", with: new.lastPathComponent + "/")
                        .replacingOccurrences(of: old.lastPathComponent + "\\/", with: new.lastPathComponent + "\\/")
                    try moved.write(to: target, atomically: true, encoding: .utf8)
                } else {
                    try files.copyItem(at: item, to: target)
                }
            }
            return true
        } catch {
            NSLog("LagoonDock: could not copy Harbor's files: \(error)")
            return false
        }
    }

    static func explain() {
        let alert = NSAlert()
        alert.messageText = "Harbor is now LagoonDock"
        alert.informativeText = "Your docks, widgets and settings are all here. macOS sees a new app, so it needs its permissions once more, "
            + "and Open at Login if you used it. When everything looks right, you can move Harbor to the Trash."
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }
}
