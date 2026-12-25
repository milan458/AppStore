import AppKit

/// Opt-in clipboard history (text only). Kept in one file readable only by this user; never part of the
/// configuration, so it can't reach an export, folder sync or an AI assistant.
final class ClipboardHistory: ObservableObject {
    static let shared = ClipboardHistory()

    @Published private(set) var entries: [ClipboardEntry] = []
    private var timer: Timer?
    private var lastChange = 0
    private var suspended = false
    private var loaded = false
    private var applied: ClipboardSettings?
    private var saveWork: DispatchWorkItem?
    /// A change that was noticed but may not be complete yet, and the app that was in front at that moment.
    private var pending: (change: Int, types: [String], front: NSRunningApplication?)?

    static var fileURL: URL { ConfigStore.supportDirectory.appendingPathComponent("clipboard-history.json") }
    private var settings: ClipboardSettings { ConfigStore.shared.config.settings.clipboard }

    /// macOS can refuse apps that read the clipboard in the background (System Settings › Privacy › Paste from Other Apps).
    static var isBlockedBySystem: Bool {
        if #available(macOS 15.4, *) { return NSPasteboard.general.accessBehavior == .alwaysDeny }
        return false
    }

    func sync(_ config: Config) {
        let s = config.settings.clipboard
        guard s != applied else { return }
        applied = s
        if s.enabled {
            load()
            trim()
            if timer == nil {
                // What is on the clipboard already was copied before the user opted in.
                lastChange = NSPasteboard.general.changeCount
                let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in self?.poll() }
                t.tolerance = 0.2
                RunLoop.main.add(t, forMode: .common)
                timer = t
            }
        } else {
            timer?.invalidate()
            timer = nil
            pending = nil
            entries = []
            loaded = false
            // Entries kept while recording is off still expire.
            let kept = (try? FileManager.default.attributesOfItem(atPath: ClipboardHistory.fileURL.path))?[.modificationDate] as? Date
            if let k = kept, Date().timeIntervalSince(k) > s.maxAgeDays * 86_400 { clearAll() }
        }
    }

    private func poll() {
        if suspended || timer == nil { return }
        if let oldest = entries.last, Date().timeIntervalSince(oldest.copiedAt) > settings.maxAgeDays * 86_400 { trim() }
        let pb = NSPasteboard.general
        let change = pb.changeCount
        guard change != lastChange else { return }
        if ClipboardHistory.isBlockedBySystem {
            lastChange = change
            return
        }
        // Copying empties the clipboard first and fills it afterwards, and only the first step changes changeCount.
        // So an empty clipboard is looked at again, and a filled one is used only once its types have stopped
        // changing; otherwise a copy could be lost, or a "concealed" marker that is added last could be missed.
        let types = (pb.types ?? []).map { $0.rawValue }
        guard let p = pending, p.change == change, p.types == types else {
            let front = pending?.change == change ? pending?.front : NSWorkspace.shared.frontmostApplication
            pending = (change: change, types: types, front: front)
            if !types.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.poll() }
            }
            return
        }
        if types.isEmpty { return }
        pending = nil
        lastChange = change
        let front = p.front
        let source = types.contains(ClipboardRules.sourceType) ? pb.string(forType: NSPasteboard.PasteboardType(ClipboardRules.sourceType)) : nil
        // Decided from the type names alone: private content is never read.
        guard types.contains(NSPasteboard.PasteboardType.string.rawValue),
              ClipboardRules.shouldRecord(types: types, frontmost: front?.bundleIdentifier, source: source, excluded: settings.excludedApps),
              let text = pb.string(forType: .string) else { return }
        let e = ClipboardEntry(text: text, copiedAt: Date(), appName: front?.localizedName ?? "", bundleID: front?.bundleIdentifier ?? "")
        let next = ClipboardRules.add(e, to: entries, maxItems: settings.maxItems, maxAgeDays: settings.maxAgeDays, now: Date())
        if next != entries { entries = next; scheduleSave() }
    }

    private func trim() {
        let next = ClipboardRules.trim(entries, maxItems: settings.maxItems, maxAgeDays: settings.maxAgeDays, now: Date())
        if next != entries { entries = next; scheduleSave() }
    }

    /// Main thread. While suspended, Switchboard's own temporary clipboard use isn't recorded.
    func suspend() { suspended = true }
    func resume() {
        suspended = false
        pending = nil
        lastChange = NSPasteboard.general.changeCount
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        scheduleSave()
    }

    /// Erases memory and disk, also when recording is off.
    func clearAll() {
        saveWork?.cancel()
        entries = []
        try? FileManager.default.removeItem(at: ClipboardHistory.fileURL)
    }

    /// Copies an entry back and, if wanted, pastes it into the app in front.
    func use(_ e: ClipboardEntry) {
        let paste = settings.pasteOnSelect && Permissions.accessibilityGranted
        KeySender.copy(e.text)
        guard paste else {
            HUD.shared.show(symbol: "doc.on.clipboard", text: "Copied")
            return
        }
        let target = AppTracker.shared.targetApp
        DispatchQueue.global(qos: .userInitiated).async {
            usleep(120_000)
            KeySender.waitForModifierRelease()
            if let t = target, !AppTracker.bringToFront(t) { return }
            KeySender.send(KeyCombo(keyCode: 9, modifiers: NSEvent.ModifierFlags.command.rawValue))
        }
    }

    // MARK: Disk

    private func load() {
        if loaded { return }
        loaded = true
        if let d = try? Data(contentsOf: ClipboardHistory.fileURL), let list = try? JSONDecoder().decode([ClipboardEntry].self, from: d) { entries = list }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w)
    }

    func saveNow() {
        saveWork?.cancel()
        guard loaded else { return }
        PrivateFile.write((try? JSONEncoder().encode(entries)) ?? Data("[]".utf8), to: ClipboardHistory.fileURL)
    }
}

enum PrivateFile {
    /// Writes a file only this user can read. It is created with those rights, not narrowed afterwards.
    @discardableResult
    static func write(_ data: Data, to url: URL) -> Bool {
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return false }
        if rename(tmp.path, url.path) == 0 { return true }
        try? FileManager.default.removeItem(at: tmp)
        return false
    }
}
