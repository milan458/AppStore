import Foundation
import AppKit
import Combine
import SwiftUI

/// Owns the configuration, persists it as JSON and offers id-based editing helpers.
final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    @Published var config: Config {
        didSet {
            if config != oldValue { scheduleSave() }
        }
    }

    private var saveWorkItem: DispatchWorkItem?
    /// v1.2: called on the main thread after each save (folder sync).
    var onSave: (() -> Void)?

    static let folderName = "com.inertiaprojects.lagoonbar"
    static let formerFolderName = "com.inertiaprojects.switchboard"

    /// LagoonBar was called Switchboard up to 1.2. The first launch copies that version's files; the
    /// originals stay. The copy is made beside its destination and moved in one step.
    @discardableResult
    static func copyFormerData(in base: URL) -> Bool {
        let fm = FileManager.default
        let old = base.appendingPathComponent(formerFolderName), new = base.appendingPathComponent(folderName)
        guard fm.fileExists(atPath: old.appendingPathComponent("config.json").path), !fm.fileExists(atPath: new.path) else { return false }
        let part = base.appendingPathComponent(folderName + ".copying")
        try? fm.removeItem(at: part)
        do {
            try fm.copyItem(at: old, to: part)
            try fm.moveItem(at: part, to: new)
            return true
        } catch {
            NSLog("LagoonBar: could not copy Switchboard's files: %@", error.localizedDescription)
            try? fm.removeItem(at: part)
            return false
        }
    }

    static let supportDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        copyFormerData(in: base)
        let dir = base.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static var configURL: URL { supportDirectory.appendingPathComponent("config.json") }

    var isFirstLaunch: Bool = false

    private init() {
        let url = ConfigStore.configURL
        if let data = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode(Config.self, from: data) {
            config = decoded
            let before = config
            ConfigStore.migrate(&config, original: data)
            if before != config { saveNow() }
        } else {
            if FileManager.default.fileExists(atPath: url.path) {
                // Keep a copy of an unreadable file rather than overwriting it silently.
                let backup = ConfigStore.supportDirectory.appendingPathComponent("config-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.copyItem(at: url, to: backup)
            }
            var fresh = Config()
            fresh.bars = Templates.defaultBars()
            config = fresh
            isFirstLaunch = true
            saveNow()
        }
    }

    // MARK: Migration

    /// Brings an older config up to the current format. Keeps a one-time backup of the file as it
    /// was before the upgrade, and of any file written by a newer LagoonBar before overwriting it.
    static func migrate(_ config: inout Config, original: Data) {
        let dir = supportDirectory
        if config.version < Config.currentVersion {
            let backup = dir.appendingPathComponent("config-v\(config.version)-backup.json")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try? original.write(to: backup, options: .atomic)
            }
            // Every version so far only adds fields, whose defaults keep the older behavior.
            config.version = Config.currentVersion
        } else if config.version > Config.currentVersion {
            let backup = dir.appendingPathComponent("config-from-v\(config.version)-\(Int(Date().timeIntervalSince1970)).json")
            try? original.write(to: backup, options: .atomic)
            NSLog("LagoonBar: config was written by a newer version (%d); a backup was kept.", config.version)
            config.version = Config.currentVersion
        }
        // Early 1.1 builds stored ⌃⌥B as the keyboard-navigation default; it clashes with Dogear's
        // launcher. Move it to ⌃⌥K unless the user picked it themselves.
        if !config.settings.focusBarHotkeyUserSet && config.settings.focusBarHotkey == AppSettings.legacyFocusBarHotkey {
            config.settings.focusBarHotkey = AppSettings.defaultFocusBarHotkey
        }
        // Drop profile references to items that no longer exist.
        let ids = Set(config.bars.map { $0.id })
        for i in config.profiles.indices {
            config.profiles[i].barIDs.removeAll { !ids.contains($0) }
        }
        if let active = config.activeProfileID, !config.profiles.contains(where: { $0.id == active }) {
            config.activeProfileID = nil
        }
    }

    // MARK: Persistence

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    func saveNow() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(config) else {
            NSLog("LagoonBar: could not encode the configuration")
            return
        }
        do {
            try data.write(to: ConfigStore.configURL, options: .atomic)
        } catch {
            NSLog("LagoonBar: could not save the configuration: %@", error.localizedDescription)
        }
        onSave?()
    }

    // MARK: Lookup

    func bar(_ id: UUID) -> BarItem? {
        config.bars.first(where: { $0.id == id })
    }

    func node(_ id: UUID) -> MenuNode? {
        for b in config.bars {
            if let n = b.nodes.findNode(id) { return n }
        }
        return nil
    }

    func barContaining(node id: UUID) -> BarItem? {
        config.bars.first(where: { $0.nodes.findNode(id) != nil })
    }

    func node(named name: String) -> MenuNode? {
        let lower = name.lowercased()
        for b in config.bars {
            if let n = b.nodes.allNodes().first(where: { $0.kind == .action && $0.title.lowercased() == lower }) {
                return n
            }
        }
        return nil
    }

    // MARK: Editing

    func updateBar(_ id: UUID, _ change: (inout BarItem) -> Void) {
        guard let idx = config.bars.firstIndex(where: { $0.id == id }) else { return }
        var b = config.bars[idx]
        change(&b)
        config.bars[idx] = b
    }

    func updateNode(_ id: UUID, _ change: (inout MenuNode) -> Void) {
        var bars = config.bars
        for i in bars.indices {
            if bars[i].nodes.mutateNode(id, change) {
                config.bars = bars
                return
            }
        }
    }

    /// Children of a parent node, or the top level of the bar when parent is nil.
    func nodes(bar: UUID, parent: UUID?) -> [MenuNode] {
        guard let b = self.bar(bar) else { return [] }
        if let p = parent {
            return b.nodes.findNode(p)?.children ?? []
        }
        return b.nodes
    }

    func setNodes(bar: UUID, parent: UUID?, _ nodes: [MenuNode]) {
        if let p = parent {
            updateNode(p) { $0.children = nodes }
        } else {
            updateBar(bar) { $0.nodes = nodes }
        }
    }

    func appendNode(bar: UUID, parent: UUID?, _ node: MenuNode) {
        var list = nodes(bar: bar, parent: parent)
        list.append(node)
        setNodes(bar: bar, parent: parent, list)
    }

    func removeNode(_ id: UUID) {
        var bars = config.bars
        for i in bars.indices {
            if bars[i].nodes.removeNode(id) != nil {
                config.bars = bars
                return
            }
        }
    }

    func duplicateNode(_ id: UUID) -> UUID? {
        guard let n = node(id) else { return nil }
        var copy = n.withFreshIDs()
        if copy.kind != .separator { copy.title = n.title + " Copy" }
        var bars = config.bars
        for i in bars.indices {
            if bars[i].nodes.insertAfter(id, copy) {
                config.bars = bars
                return copy.id
            }
        }
        return nil
    }

    func addBar(_ bar: BarItem) {
        config.bars.append(bar)
    }

    func removeBar(_ id: UUID) {
        var c = config
        c.bars.removeAll(where: { $0.id == id })
        for i in c.profiles.indices { c.profiles[i].barIDs.removeAll { $0 == id } }
        config = c
    }

    func duplicateBar(_ id: UUID) -> UUID? {
        guard let idx = config.bars.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = config.bars[idx].withFreshIDs()
        copy.name = copy.name + " Copy"
        config.bars.insert(copy, at: idx + 1)
        return copy.id
    }

    /// Gives items that share an identifier (hand-edited files) their own, so each can be tracked.
    func repairDuplicateIDs() {
        var seen = Set<UUID>()
        func fix(_ list: [MenuNode]) -> [MenuNode] {
            list.map { n in
                var m = n
                if !seen.insert(m.id).inserted { m.id = UUID(); seen.insert(m.id) }
                m.children = fix(m.children)
                return m
            }
        }
        let bars = config.bars.map { b -> BarItem in
            var c = b
            if !seen.insert(c.id).inserted { c.id = UUID(); seen.insert(c.id) }
            c.nodes = fix(c.nodes)
            return c
        }
        if bars != config.bars { config.bars = bars }
    }

    // MARK: Bindings for SwiftUI

    func barBinding(_ id: UUID) -> Binding<BarItem> {
        Binding<BarItem>(
            get: { [weak self] in self?.bar(id) ?? BarItem(name: "Missing") },
            set: { [weak self] newValue in
                self?.updateBar(id) { $0 = newValue }
            }
        )
    }

    func nodeBinding(_ id: UUID) -> Binding<MenuNode> {
        Binding<MenuNode>(
            get: { [weak self] in self?.node(id) ?? MenuNode(title: "Missing") },
            set: { [weak self] newValue in
                self?.updateNode(id) { $0 = newValue }
            }
        )
    }

    var settingsBinding: Binding<AppSettings> {
        Binding<AppSettings>(
            get: { [weak self] in self?.config.settings ?? AppSettings() },
            set: { [weak self] newValue in self?.config.settings = newValue }
        )
    }

    // MARK: Import / export

    func exportData(bars: [BarItem]? = nil) -> Data? {
        var c = config
        if let bars = bars { c.bars = bars }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(c)
    }

    enum ImportMode { case merge, replace }

    /// Returns number of bar items imported.
    func importData(_ data: Data, mode: ImportMode) throws -> Int {
        let notConfig = NSError(domain: "LagoonBar", code: 1, userInfo: [NSLocalizedDescriptionKey: "This file is not a LagoonBar configuration."])
        guard let top = try? JSONSerialization.jsonObject(with: data, options: []) else { throw notConfig }
        var decoded = Config()
        if let dict = top as? [String: Any], dict["bars"] != nil {
            decoded = try JSONDecoder().decode(Config.self, from: data)
        } else if let dict = top as? [String: Any], dict["nodes"] != nil || dict["live"] != nil {
            decoded.bars = [try JSONDecoder().decode(BarItem.self, from: data)]
        } else if top is [Any] {
            decoded.bars = try JSONDecoder().decode([BarItem].self, from: data)
        } else {
            throw notConfig
        }
        if decoded.bars.isEmpty {
            throw NSError(domain: "LagoonBar", code: 2, userInfo: [NSLocalizedDescriptionKey: "The file contains no menu bar items."])
        }
        switch mode {
        case .merge:
            config.bars.append(contentsOf: decoded.bars.map { $0.withFreshIDs() })
        case .replace:
            var c = config
            c.bars = decoded.bars
            config = c
        }
        return decoded.bars.count
    }
}
