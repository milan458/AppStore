import AppKit

/// Reads and writes the real macOS Dock (com.apple.dock) and restarts it.
@MainActor
enum SystemDock {
    static let domain = "com.apple.dock" as CFString

    static func value(_ key: String) -> Any? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key as CFString, domain)
    }

    static func setValue(_ key: String, _ value: AnyObject?) {
        CFPreferencesSetAppValue(key as CFString, value, domain)
    }

    static var persistentApps: [[String: Any]] {
        (value("persistent-apps") as? [[String: Any]]) ?? []
    }

    static var persistentOthers: [[String: Any]] {
        (value("persistent-others") as? [[String: Any]]) ?? []
    }

    static var autohide: Bool { (value("autohide") as? NSNumber)?.boolValue ?? false }
    static var tileSize: Double { (value("tilesize") as? NSNumber)?.doubleValue ?? 48 }
    static var magnification: Bool { (value("magnification") as? NSNumber)?.boolValue ?? false }
    static var orientation: String { (value("orientation") as? String) ?? "bottom" }
    static var showRecents: Bool { (value("show-recents") as? NSNumber)?.boolValue ?? true }

    // MARK: Tiles

    static func encode(_ object: Any) -> Data? {
        try? PropertyListSerialization.data(fromPropertyList: object, format: .binary, options: 0)
    }

    static func decode(_ data: Data?) -> Any? {
        guard let data = data else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
    }

    static func tiles(from entries: [[String: Any]]) -> [PresetTile] {
        entries.map { entry in
            var tile = PresetTile()
            let type = entry["tile-type"] as? String ?? ""
            let data = entry["tile-data"] as? [String: Any] ?? [:]
            switch type {
            case "spacer-tile":
                tile.kind = .spacer
                tile.label = "Spacer"
            case "small-spacer-tile":
                tile.kind = .smallSpacer
                tile.label = "Small spacer"
            case "file-tile":
                tile.kind = .app
                tile.label = data["file-label"] as? String ?? ""
                if let fileData = data["file-data"] as? [String: Any],
                   let urlString = fileData["_CFURLString"] as? String {
                    if let url = URL(string: urlString), url.isFileURL {
                        tile.path = url.path
                    } else {
                        tile.path = urlString
                    }
                }
                if tile.label.isEmpty {
                    tile.label = (tile.path as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
                }
            default:
                tile.kind = .other
                tile.label = data["label"] as? String ?? type
            }
            tile.raw = encode(entry)
            return tile
        }
    }

    static func entry(for tile: PresetTile) -> [String: Any] {
        if let raw = decode(tile.raw) as? [String: Any] {
            return raw
        }
        switch tile.kind {
        case .spacer:
            return ["tile-type": "spacer-tile", "tile-data": [String: Any]()]
        case .smallSpacer:
            return ["tile-type": "small-spacer-tile", "tile-data": [String: Any]()]
        case .app, .other:
            let url = URL(fileURLWithPath: tile.path)
            var data: [String: Any] = [
                "file-data": ["_CFURLString": url.absoluteString, "_CFURLStringType": 15] as [String: Any],
                "file-label": tile.label,
                "file-type": 41
            ]
            if let bid = Bundle(url: url)?.bundleIdentifier {
                data["bundle-identifier"] = bid
            }
            return ["tile-type": "file-tile", "tile-data": data]
        }
    }

    /// Apps currently pinned in the macOS Dock, as Harbor dock items.
    static func pinnedAppItems() -> [DockItem] {
        tiles(from: persistentApps)
            .filter { $0.kind == .app && $0.path.hasSuffix(".app") && FileManager.default.fileExists(atPath: $0.path) }
            .map { DockItem.app(url: URL(fileURLWithPath: $0.path)) }
    }

    static func makeTile(appURL: URL) -> PresetTile {
        var tile = PresetTile()
        tile.kind = .app
        tile.path = appURL.path
        tile.label = FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: "")
        return tile
    }

    static func spacerTile(small: Bool) -> PresetTile {
        var tile = PresetTile()
        tile.kind = small ? .smallSpacer : .spacer
        tile.label = small ? "Small spacer" : "Spacer"
        return tile
    }

    // MARK: Capture / apply

    static func captureCurrent(name: String) -> SystemDockPreset {
        var preset = SystemDockPreset()
        preset.name = name
        preset.tiles = tiles(from: persistentApps)
        preset.others = encode(persistentOthers)
        preset.autohide = autohide
        preset.tileSize = tileSize
        preset.magnification = magnification
        preset.orientation = orientation
        preset.showRecents = showRecents
        return preset
    }

    static func apply(_ preset: SystemDockPreset) {
        let entries = preset.tiles.map { entry(for: $0) }
        setValue("persistent-apps", entries as NSArray)
        if preset.includeOthers, let others = decode(preset.others) as? [Any] {
            setValue("persistent-others", others as NSArray)
        }
        if preset.applySettings {
            setValue("autohide", NSNumber(value: preset.autohide))
            setValue("tilesize", NSNumber(value: Int(preset.tileSize)))
            setValue("magnification", NSNumber(value: preset.magnification))
            setValue("orientation", preset.orientation as NSString)
            setValue("show-recents", NSNumber(value: preset.showRecents))
        }
        CFPreferencesAppSynchronize(domain)
        restartDock()
    }

    static func restartDock() {
        Shell.runAsync("/usr/bin/killall", ["Dock"])
    }

    /// Quick toggle for macOS Dock auto-hide.
    static func setAutohide(_ on: Bool) {
        setValue("autohide", NSNumber(value: on))
        CFPreferencesAppSynchronize(domain)
        restartDock()
    }
}

/// Applies presets (Dock + extras) and remembers which one is active.
@MainActor
final class PresetManager: ObservableObject {
    static let shared = PresetManager()

    @Published private(set) var activePresetID: UUID? {
        didSet { UserDefaults.standard.set(activePresetID?.uuidString, forKey: "activePresetID") }
    }

    init() {
        if let text = UserDefaults.standard.string(forKey: "activePresetID") {
            activePresetID = UUID(uuidString: text)
        }
    }
    @Published private(set) var lastAppliedAt: Date?
    @Published var lastMessage = ""

    func ensureBackup() {
        let store = HarborStore.shared
        if store.state.presets.isEmpty {
            var original = SystemDock.captureCurrent(name: "Original Dock (backup)")
            original.symbol = "clock.arrow.circlepath"
            original.applySettings = true
            store.state.presets.append(original)
        }
    }

    func saveCurrentDock(named name: String) -> SystemDockPreset {
        let preset = SystemDock.captureCurrent(name: name)
        HarborStore.shared.state.presets.append(preset)
        activePresetID = preset.id
        return preset
    }

    func updateFromCurrentDock(_ id: UUID) {
        let current = SystemDock.captureCurrent(name: "")
        guard let i = HarborStore.shared.state.presets.firstIndex(where: { $0.id == id }) else { return }
        HarborStore.shared.state.presets[i].tiles = current.tiles
        HarborStore.shared.state.presets[i].others = current.others
    }

    func apply(id: UUID, automatic: Bool = false) {
        guard let preset = HarborStore.shared.state.presets.first(where: { $0.id == id }) else { return }
        if automatic {
            // Never restart the Dock twice in a row for the same preset, and not more than every 5 s.
            if activePresetID == id { return }
            if let last = lastAppliedAt, Date().timeIntervalSince(last) < 5 { return }
        }
        if HarborStore.shared.settings.confirmBeforeApplyingPreset && !automatic {
            let alert = NSAlert()
            alert.messageText = "Switch the macOS Dock to “\(preset.name)”?"
            alert.informativeText = "The Dock restarts for a moment while it rearranges."
            alert.addButton(withTitle: "Switch")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            if alert.runModal() != .alertFirstButtonReturn { return }
        }
        SystemDock.apply(preset)
        for path in preset.launchApps where FileManager.default.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            if url.pathExtension.lowercased() == "app" {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
            } else {
                NSWorkspace.shared.open(url)
            }
        }
        if !preset.wallpaperPath.isEmpty, FileManager.default.fileExists(atPath: preset.wallpaperPath) {
            let url = URL(fileURLWithPath: preset.wallpaperPath)
            for screen in NSScreen.screens {
                try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
            }
        }
        if let profile = preset.harborProfileID {
            HarborStore.shared.applyProfile(profile)
        }
        activePresetID = id
        lastAppliedAt = Date()
        lastMessage = "Applied “\(preset.name)”"
    }

    func apply(named name: String) {
        if let p = HarborStore.shared.state.presets.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            apply(id: p.id)
        }
    }

    func apply(index: Int) {
        let presets = HarborStore.shared.state.presets
        guard index >= 0 && index < presets.count else { return }
        apply(id: presets[index].id)
    }
}
