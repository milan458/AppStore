import AppKit
import Combine

final class BarMenu: NSMenu {
    var barID: UUID?
    var isControlMenu = false
}

/// Owns the NSStatusItems and builds their menus on demand.
final class StatusBarController: NSObject, NSMenuDelegate {
    static let shared = StatusBarController()

    private var items: [UUID: NSStatusItem] = [:]
    private var controlItem: NSStatusItem?
    private var cancellable: AnyCancellable?

    func start() {
        LiveScriptManager.shared.onUpdate = { [weak self] id in
            guard let self = self, let bar = ConfigStore.shared.bar(id), let item = self.items[id] else { return }
            self.applyAppearance(bar, to: item)
        }
        cancellable = ConfigStore.shared.$config
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] cfg in self?.sync(cfg) }
        sync(ConfigStore.shared.config)
    }

    func sync(_ config: Config) {
        let visible = config.bars.filter { $0.isVisible }
        let visibleIDs = Set(visible.map { $0.id })

        for (id, item) in items where !visibleIDs.contains(id) {
            NSStatusBar.system.removeStatusItem(item)
            items[id] = nil
        }
        for bar in visible {
            let item: NSStatusItem
            if let existing = items[bar.id] {
                item = existing
            } else {
                item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.autosaveName = "switchboard.bar." + bar.id.uuidString
                items[bar.id] = item
            }
            configure(item, for: bar)
        }

        let wantControl = config.settings.showControlItem || visible.isEmpty
        if wantControl && controlItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.autosaveName = "switchboard.control"
            item.button?.image = SymbolImage.make("switch.2")
            item.button?.toolTip = "Switchboard"
            let menu = BarMenu(title: "Switchboard")
            menu.isControlMenu = true
            menu.delegate = self
            item.menu = menu
            controlItem = item
        } else if !wantControl, let c = controlItem {
            NSStatusBar.system.removeStatusItem(c)
            controlItem = nil
        }

        LiveScriptManager.shared.sync(config.bars)
        HotkeyCenter.shared.sync(config)
    }

    private func configure(_ item: NSStatusItem, for bar: BarItem) {
        // A ⌘-drag out of the menu bar hides the item; visibility is controlled from the editor instead.
        if !item.isVisible { item.isVisible = true }
        applyAppearance(bar, to: item)
        item.button?.identifier = NSUserInterfaceItemIdentifier(bar.id.uuidString)
        item.button?.toolTip = bar.name
        switch bar.mode {
        case .menu:
            if !(item.menu is BarMenu) || (item.menu as? BarMenu)?.barID != bar.id {
                let menu = BarMenu(title: bar.name)
                menu.barID = bar.id
                menu.delegate = self
                item.menu = menu
            }
            item.button?.target = nil
            item.button?.action = nil
        case .button:
            item.menu = nil
            item.button?.target = self
            item.button?.action = #selector(buttonClicked(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    func applyAppearance(_ bar: BarItem, to item: NSStatusItem) {
        guard let button = item.button else { return }
        var title = bar.showTitle ? bar.title : ""
        var image: NSImage? = bar.symbol.isEmpty ? nil : SymbolImage.make(bar.symbol, tintHex: bar.tintHex)
        var color: NSColor? = nil

        if bar.live.enabled {
            if let header = LiveScriptManager.shared.currentHeader(bar.id) {
                title = header.title
                if let sf = header.params["sfimage"], let img = NSImage(systemSymbolName: sf, accessibilityDescription: nil) {
                    img.isTemplate = true
                    image = img
                }
                if let c = header.params["color"] { color = LiveMenuTarget.color(c) }
            } else if title.isEmpty && image == nil {
                title = "…"
            }
        }
        if title.isEmpty && image == nil {
            image = SymbolImage.make("bolt.fill")
        }
        button.image = image
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        if let c = color {
            button.attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: c, .font: NSFont.menuBarFont(ofSize: 0)])
        } else {
            button.title = title
        }
    }

    // MARK: - Activation

    func activateBar(_ id: UUID) {
        guard let bar = ConfigStore.shared.bar(id), let item = items[id] else { return }
        switch bar.mode {
        case .menu:
            item.button?.performClick(nil)
        case .button:
            if let first = bar.firstAction { ActionRunner.shared.run(node: first) }
        }
    }

    @objc func buttonClicked(_ sender: NSStatusBarButton) {
        guard let raw = sender.identifier?.rawValue, let id = UUID(uuidString: raw),
              let bar = ConfigStore.shared.bar(id), let item = items[id] else { return }
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || (event?.modifierFlags.contains(.option) ?? false) || (event?.modifierFlags.contains(.control) ?? false)
        if wantsMenu {
            let menu = BarMenu(title: bar.name)
            menu.barID = id
            rebuild(menu)
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else if let first = bar.firstAction {
            ActionRunner.shared.run(node: first)
        } else {
            EditorWindowController.shared.show(selecting: id)
        }
    }

    // MARK: - Menus

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let m = menu as? BarMenu else { return }
        rebuild(m)
    }

    func rebuild(_ menu: BarMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        if menu.isControlMenu {
            buildControlMenu(menu)
            return
        }
        guard let id = menu.barID, let bar = ConfigStore.shared.bar(id) else { return }
        var hasContent = false
        if bar.live.enabled {
            hasContent = LiveScriptManager.shared.appendMenuItems(for: id, to: menu)
            if hasContent && !bar.nodes.isEmpty { menu.addItem(.separator()) }
        }
        addNodes(bar.nodes.filter { !$0.isHidden }, to: menu)
        if !bar.nodes.isEmpty { hasContent = true }
        if !hasContent {
            let empty = NSMenuItem(title: "No actions yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        if bar.showFooter {
            menu.addItem(.separator())
            if bar.live.enabled {
                let r = NSMenuItem(title: "Refresh", action: #selector(refreshLive(_:)), keyEquivalent: "r")
                r.target = self
                r.representedObject = id.uuidString
                menu.addItem(r)
            }
            let edit = NSMenuItem(title: "Edit “\(bar.name)”…", action: #selector(editBar(_:)), keyEquivalent: ",")
            edit.target = self
            edit.representedObject = id.uuidString
            menu.addItem(edit)
            if controlItem == nil {
                let quit = NSMenuItem(title: "Quit Switchboard", action: #selector(quit(_:)), keyEquivalent: "q")
                quit.target = self
                menu.addItem(quit)
            }
        }
    }

    private func addNodes(_ nodes: [MenuNode], to menu: NSMenu) {
        for n in nodes where !n.isHidden {
            switch n.kind {
            case .separator:
                menu.addItem(.separator())
            case .header:
                menu.addItem(NSMenuItem.sectionHeader(title: n.title))
            case .submenu:
                let item = NSMenuItem(title: n.title, action: nil, keyEquivalent: "")
                item.image = n.symbol.isEmpty ? nil : SymbolImage.make(n.symbol, tintHex: n.tintHex)
                let sub = NSMenu(title: n.title)
                sub.autoenablesItems = false
                addNodes(n.children, to: sub)
                if sub.items.isEmpty {
                    let e = NSMenuItem(title: "Empty", action: nil, keyEquivalent: "")
                    e.isEnabled = false
                    sub.addItem(e)
                }
                item.submenu = sub
                menu.addItem(item)
            case .action:
                let item = NSMenuItem(title: n.title, action: #selector(runNode(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = n.id.uuidString
                item.image = n.symbol.isEmpty ? appIcon(for: n) : SymbolImage.make(n.symbol, tintHex: n.tintHex)
                if let combo = n.hotkey, let ke = KeyNames.menuKeyEquivalent(for: combo.keyCode) {
                    item.keyEquivalent = ke
                    item.keyEquivalentModifierMask = combo.modifierFlags
                }
                if n.steps.count == 1, n.steps[0].type == .systemToggle, n.steps[0].toggle.isStateful, n.steps[0].toggleMode == .toggle {
                    if let on = SystemToggles.currentState(n.steps[0].toggle) {
                        item.state = on ? .on : .off
                    }
                }
                item.toolTip = n.steps.map { $0.type.label + ": " + $0.summary }.joined(separator: "\n")
                menu.addItem(item)
            }
        }
    }

    /// Actions without a symbol that open an app show that app's icon.
    private func appIcon(for node: MenuNode) -> NSImage? {
        guard let first = node.steps.first, first.type == .openApp, !first.appPath.isEmpty else { return nil }
        let path = ScriptRunner.expandPath(first.appPath)
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }

    private func buildControlMenu(_ menu: NSMenu) {
        let header = NSMenuItem.sectionHeader(title: "Switchboard")
        menu.addItem(header)
        let search = NSMenuItem(title: "Search Actions…", action: #selector(openLauncher(_:)), keyEquivalent: "")
        search.target = self
        if let combo = ConfigStore.shared.config.settings.launcherHotkey, let ke = KeyNames.menuKeyEquivalent(for: combo.keyCode) {
            search.keyEquivalent = ke
            search.keyEquivalentModifierMask = combo.modifierFlags
        } else if let combo = ConfigStore.shared.config.settings.launcherHotkey, combo.keyCode == 49 {
            search.keyEquivalent = " "
            search.keyEquivalentModifierMask = combo.modifierFlags
        }
        menu.addItem(search)
        let editor = NSMenuItem(title: "Open Editor…", action: #selector(openEditor(_:)), keyEquivalent: ",")
        editor.target = self
        menu.addItem(editor)

        let hidden = ConfigStore.shared.config.bars.filter { !$0.isVisible }
        if !hidden.isEmpty {
            menu.addItem(.separator())
            let hh = NSMenuItem.sectionHeader(title: "Hidden Items")
            menu.addItem(hh)
            for bar in hidden {
                let mi = NSMenuItem(title: bar.name, action: nil, keyEquivalent: "")
                mi.image = SymbolImage.make(bar.symbol, tintHex: bar.tintHex)
                let sub = NSMenu(title: bar.name)
                sub.autoenablesItems = false
                addNodes(bar.nodes, to: sub)
                mi.submenu = sub
                menu.addItem(mi)
            }
        }

        menu.addItem(.separator())
        let refresh = NSMenuItem(title: "Refresh Live Items", action: #selector(refreshAll(_:)), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)
        let pause = NSMenuItem(title: "Pause Hotkeys", action: #selector(togglePause(_:)), keyEquivalent: "")
        pause.target = self
        pause.state = HotkeyCenter.shared.isSuspended ? .on : .off
        menu.addItem(pause)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Switchboard", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    // MARK: - Menu actions

    @objc func runNode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = UUID(uuidString: raw) else { return }
        ActionRunner.shared.run(nodeID: id)
    }

    @objc func editBar(_ sender: NSMenuItem) {
        let id = (sender.representedObject as? String).flatMap { UUID(uuidString: $0) }
        EditorWindowController.shared.show(selecting: id)
    }

    @objc func refreshLive(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let id = UUID(uuidString: raw) {
            LiveScriptManager.shared.refresh(id)
        }
    }

    @objc func refreshAll(_ sender: Any?) {
        LiveScriptManager.shared.refreshAll()
    }

    @objc func togglePause(_ sender: Any?) {
        HotkeyCenter.shared.isSuspended.toggle()
    }

    @objc func openLauncher(_ sender: Any?) {
        LauncherController.shared.show()
    }

    @objc func openEditor(_ sender: Any?) {
        EditorWindowController.shared.show(selecting: nil)
    }

    @objc func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }
}
