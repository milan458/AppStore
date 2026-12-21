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

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("com.inertiaprojects.switchboard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var configURL: URL { supportDirectory.appendingPathComponent("config.json") }

    var isFirstLaunch: Bool = false

    private init() {
        let url = ConfigStore.configURL
        if let data = try? Data(contentsOf: url), let decoded = try? JSONDecoder().decode(Config.self, from: data) {
            config = decoded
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
        guard let data = try? encoder.encode(config) else { return }
        try? data.write(to: ConfigStore.configURL, options: .atomic)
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
        config.bars.removeAll(where: { $0.id == id })
    }

    func duplicateBar(_ id: UUID) -> UUID? {
        guard let idx = config.bars.firstIndex(where: { $0.id == id }) else { return nil }
        var copy = config.bars[idx].withFreshIDs()
        copy.name = copy.name + " Copy"
        config.bars.insert(copy, at: idx + 1)
        return copy.id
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
        let notConfig = NSError(domain: "Switchboard", code: 1, userInfo: [NSLocalizedDescriptionKey: "This file is not a Switchboard configuration."])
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
            throw NSError(domain: "Switchboard", code: 2, userInfo: [NSLocalizedDescriptionKey: "The file contains no menu bar items."])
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
