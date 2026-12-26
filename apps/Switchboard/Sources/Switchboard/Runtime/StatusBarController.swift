import AppKit
import Combine

final class BarMenu: NSMenu {
    var barID: UUID?
    var isControlMenu = false
}

/// Identifies an app command in a menu item (app-centric bars).
final class AppCommandPayload: NSObject {
    let barID: UUID
    let kind: AppActionKind
    init(_ b: UUID, _ k: AppActionKind) { barID = b; kind = k }
}

/// Owns the NSStatusItems and builds their menus on demand.
final class StatusBarController: NSObject, NSMenuDelegate {
    static let shared = StatusBarController()

    private var items: [UUID: NSStatusItem] = [:]
    private var controlItem: NSStatusItem?
    private var cancellable: AnyCancellable?

    func start() {
        LiveScriptManager.shared.onUpdate = { [weak self] id in
            guard let self = self, let bar = ConfigStore.shared.bar(id) else { return }
            if let item = self.items[id] { self.applyAppearance(bar, to: item) }
            FloatingBarController.shared.refreshAppearance(of: id)
            NotchBarController.shared.refreshAppearance(of: id)
        }
        cancellable = ConfigStore.shared.$config
            .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
            .sink { [weak self] cfg in self?.sync(cfg) }
        sync(ConfigStore.shared.config)
        licenseWatch = LicenseCenter.shared.$isUnlocked.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.sync(ConfigStore.shared.config)
        }
        // Notch mode moves to the floating bar and back as displays come and go.
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            if ConfigStore.shared.config.settings.displayMode == .notch { self?.sync(ConfigStore.shared.config) }
        }
    }

    private var screenObserver: NSObjectProtocol?
    private var licenseWatch: AnyCancellable?

    /// What a plain click does on an item set to "run the first action".
    static func runClick(_ bar: BarItem) {
        if bar.isAppItem {
            var step = Step(type: .appAction)
            step.appPath = bar.appPath
            step.appAction = .open
            ActionRunner.shared.run(steps: [step], title: bar.name)
        } else if let first = bar.firstAction {
            ActionRunner.shared.run(node: first)
        } else {
            EditorWindowController.shared.show(selecting: bar.id)
        }
    }

    /// Bars currently on screen in some form (menu bar, floating bar or the collapsed menu).
    private(set) var shownBars: [UUID] = []

    func sync(_ saved: Config) {
        let config = LicenseCenter.gate(saved)
        let onScreen = ProfileManager.shared.visibleBars(config)
        shownBars = onScreen.map { $0.id }
        let mode = config.settings.displayMode
        let visible = mode == .menuBar ? onScreen : []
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

        // The control item doubles as the "collapsed" icon and is the way back from the floating bar.
        let wantControl = config.settings.showControlItem || visible.isEmpty || mode != .menuBar
        if wantControl && controlItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.autosaveName = "switchboard.control"
            item.button?.image = BrandMark.menuBar
            item.button?.toolTip = "LagoonBar"
            let menu = BarMenu(title: "LagoonBar")
            menu.isControlMenu = true
            menu.delegate = self
            item.menu = menu
            controlItem = item
        } else if !wantControl, let c = controlItem {
            NSStatusBar.system.removeStatusItem(c)
            controlItem = nil
        }
        if let c = controlItem {
            c.button?.toolTip = mode == .collapsed ? "LagoonBar — all items" : "LagoonBar"
        }

        let useNotch = mode == .notch && NotchBarController.notchedScreen != nil
        NotchBarController.shared.update(bars: useNotch ? onScreen : nil)
        FloatingBarController.shared.update(bars: mode == .floating || (mode == .notch && !useNotch) ? onScreen : nil, settings: config.settings)
        LiveScriptManager.shared.sync(onScreen)
        // Triggers first: the leader-key hotkey depends on which sequences exist.
        TriggerCenter.shared.sync(config)
        HotkeyCenter.shared.sync(config)
        MeetingService.shared.sync(config)
        ClipboardHistory.shared.sync(config)
        AssistantServer.shared.sync(config)
        SyncEngine.shared.sync(config)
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

    /// The bar's own icon: custom image, then the app's icon (app items), then the SF Symbol.
    static func barImage(_ bar: BarItem, size: CGFloat = 18) -> NSImage? {
        if !bar.iconImage.isEmpty, let img = IconStore.image(named: bar.iconImage, size: size, template: bar.iconTemplate) {
            return img
        }
        if bar.isAppItem {
            let path = ScriptRunner.expandPath(bar.appPath)
            if FileManager.default.fileExists(atPath: path) {
                let icon = NSWorkspace.shared.icon(forFile: path)
                let copy = icon.copy() as? NSImage ?? icon
                copy.size = NSSize(width: size, height: size)
                return copy
            }
        }
        if bar.symbol.isEmpty { return nil }
        return SymbolImage.make(bar.symbol, tintHex: bar.tintHex, pointSize: size > 18 ? size * 0.8 : 0)
    }

    static func nodeImage(_ n: MenuNode) -> NSImage? {
        if !n.iconImage.isEmpty, let img = IconStore.image(named: n.iconImage, size: 16, template: false) {
            return img
        }
        return n.symbol.isEmpty ? nil : SymbolImage.make(n.symbol, tintHex: n.tintHex)
    }

    /// Title, icon and color shown for a bar (status item, floating bar, collapsed menu).
    static func appearance(_ bar: BarItem, iconSize: CGFloat = 18) -> (title: String, image: NSImage?, color: NSColor?) {
        var title = bar.showTitle ? bar.title : ""
        var image: NSImage? = barImage(bar, size: iconSize)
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
        return (title, image, color)
    }

    func applyAppearance(_ bar: BarItem, to item: NSStatusItem) {
        guard let button = item.button else { return }
        let look = StatusBarController.appearance(bar)
        let title = look.title
        let image = look.image
        let color = look.color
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
        guard let bar = ConfigStore.shared.bar(id) else { return }
        if bar.mode == .button && !bar.isAppItem {
            if let first = bar.firstAction { ActionRunner.shared.run(node: first) }
            return
        }
        if let item = items[id] {
            if bar.mode == .button {
                showMenuOnce(for: bar, item: item)
            } else {
                item.button?.performClick(nil)
            }
        } else if FloatingBarController.shared.popUpMenu(for: id) || NotchBarController.shared.popUpMenu(for: id) {
            return
        } else if let c = controlItem, shownBars.contains(id) {
            // Collapsed mode: open the combined menu.
            c.button?.performClick(nil)
        }
    }

    /// Opens the full menu of a "click runs the first action" bar.
    private func showMenuOnce(for bar: BarItem, item: NSStatusItem) {
        let menu = BarMenu(title: bar.name)
        menu.barID = bar.id
        rebuild(menu)
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    /// Opens the LagoonBar icon's menu (the collapsed menu in collapsed mode).
    func openControlMenu() {
        controlItem?.button?.performClick(nil)
    }

    /// A ready-to-show menu for a bar (used by the floating bar).
    func makeMenu(for barID: UUID) -> BarMenu {
        let menu = BarMenu(title: ConfigStore.shared.bar(barID)?.name ?? "")
        menu.barID = barID
        rebuild(menu)
        return menu
    }

    /// Screen rectangles of the bar items currently in the menu bar, left to right (keyboard navigation).
    func menuBarTargets() -> [(UUID, NSRect)] {
        var out: [(UUID, NSRect)] = []
        for id in shownBars {
            guard let item = items[id], let button = item.button, let window = button.window else { continue }
            let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
            out.append((id, rect))
        }
        return out.sorted { $0.1.minX < $1.1.minX }
    }

    @objc func buttonClicked(_ sender: NSStatusBarButton) {
        guard let raw = sender.identifier?.rawValue, let id = UUID(uuidString: raw),
              let bar = ConfigStore.shared.bar(id), let item = items[id] else { return }
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || (event?.modifierFlags.contains(.option) ?? false) || (event?.modifierFlags.contains(.control) ?? false)
        if wantsMenu {
            showMenuOnce(for: bar, item: item)
        } else if bar.isAppItem {
            var step = Step(type: .appAction)
            step.appPath = bar.appPath
            step.appAction = .open
            ActionRunner.shared.run(steps: [step], title: bar.name)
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
        buildBarContent(bar, into: menu, footer: true)
    }

    /// Fills a menu with a bar's content: app commands, live lines, the user's actions and the footer.
    func buildBarContent(_ bar: BarItem, into menu: NSMenu, footer: Bool) {
        let id = bar.id
        var hasContent = false
        if bar.isAppItem {
            addAppCommands(bar, to: menu)
            hasContent = true
            if !bar.nodes.filter({ !$0.isHidden }).isEmpty || bar.live.enabled { menu.addItem(.separator()) }
        }
        if bar.live.enabled && SyncEngine.shared.isHeld(id) {
            let wait = NSMenuItem(title: "From another Mac: allow its script in Settings…", action: #selector(openSyncSettings(_:)), keyEquivalent: "")
            wait.target = self
            menu.addItem(wait)
            hasContent = true
        }
        if bar.live.enabled {
            let liveHas = LiveScriptManager.shared.appendMenuItems(for: id, to: menu)
            if liveHas && !bar.nodes.isEmpty { menu.addItem(.separator()) }
            hasContent = hasContent || liveHas
        }
        addNodes(bar.nodes.filter { !$0.isHidden }, to: menu)
        if !bar.nodes.isEmpty { hasContent = true }
        if !hasContent {
            let empty = NSMenuItem(title: "No actions yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        if footer && bar.showFooter {
            menu.addItem(.separator())
            if controlItem == nil && !ConfigStore.shared.config.profiles.isEmpty {
                let profiles = NSMenuItem(title: "Profile", action: nil, keyEquivalent: "")
                profiles.image = SymbolImage.make("square.stack.3d.up")
                let sub = NSMenu(title: "Profile")
                sub.autoenablesItems = false
                ProfileManager.shared.addSwitcher(to: sub, target: self, action: #selector(chooseProfile(_:)))
                profiles.submenu = sub
                menu.addItem(profiles)
            }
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
                let quit = NSMenuItem(title: "Quit LagoonBar", action: #selector(quit(_:)), keyEquivalent: "q")
                quit.target = self
                menu.addItem(quit)
            }
        }
    }

    private func addNodes(_ nodes: [MenuNode], to menu: NSMenu) {
        for n in nodes where !n.isHidden && n.isAvailableHere {
            switch n.kind {
            case .separator:
                menu.addItem(.separator())
            case .header:
                menu.addItem(NSMenuItem.sectionHeader(title: n.title))
            case .submenu:
                let item = NSMenuItem(title: n.title, action: nil, keyEquivalent: "")
                item.image = StatusBarController.nodeImage(n)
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
                item.image = (n.symbol.isEmpty && n.iconImage.isEmpty) ? appIcon(for: n) : StatusBarController.nodeImage(n)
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

    /// The default app commands at the top of an app-centric item's menu.
    private func addAppCommands(_ bar: BarItem, to menu: NSMenu) {
        let path = ScriptRunner.expandPath(bar.appPath)
        let name = AppInfo.displayName(forPath: path)
        let running = AppTracker.runningApp(forPath: path)
        menu.addItem(NSMenuItem.sectionHeader(title: running == nil ? "\(name) — not running" : name))
        for kind in bar.appActions {
            var title = kind.label
            if kind == .open { title = running == nil ? "Open \(name)" : "Show \(name)" }
            let item = NSMenuItem(title: title, action: #selector(runAppCommand(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = AppCommandPayload(bar.id, kind)
            item.image = SymbolImage.make(kind.symbol)
            switch kind {
            case .hide, .quit, .forceQuit, .closeAllWindows:
                item.isEnabled = running != nil
            default:
                item.isEnabled = true
            }
            menu.addItem(item)
        }
    }

    @objc func runAppCommand(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? AppCommandPayload,
              let bar = ConfigStore.shared.bar(payload.barID) else { return }
        let path = bar.appPath
        let kind = payload.kind
        let title = "\(AppInfo.displayName(forPath: ScriptRunner.expandPath(path))) — \(kind.label)"
        var step = Step(type: .appAction)
        step.appPath = path
        step.appAction = kind
        ActionRunner.shared.run(steps: [step], title: title)
    }

    @objc func chooseProfile(_ sender: NSMenuItem) {
        let raw = sender.representedObject as? String ?? ""
        ProfileManager.shared.activate(UUID(uuidString: raw))
    }

    @objc func setDisplayMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = DisplayMode(rawValue: raw) else { return }
        DisplayModes.set(mode)
    }

    @objc func startKeyboardNavigation(_ sender: Any?) {
        KeyNavController.shared.start()
    }

    /// Collapsed mode: every visible item becomes a submenu of the LagoonBar icon.
    private func addCollapsedBars(to menu: NSMenu) {
        let config = ConfigStore.shared.config
        let bars = shownBars.compactMap { id in config.bars.first(where: { $0.id == id }) }
        if bars.isEmpty {
            let none = NSMenuItem(title: "No items in this profile", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        for bar in bars {
            let look = StatusBarController.appearance(bar, iconSize: 16)
            var title = bar.name
            if bar.live.enabled, !look.title.isEmpty { title = "\(bar.name)  ·  \(look.title)" }
            let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            mi.image = look.image
            let sub = NSMenu(title: bar.name)
            sub.autoenablesItems = false
            buildBarContent(bar, into: sub, footer: true)
            mi.submenu = sub
            menu.addItem(mi)
        }
    }

    private func buildControlMenu(_ menu: NSMenu) {
        if !LicenseCenter.shared.isUnlocked {
            for (title, action, key) in [("Enter or Buy a Licence…", #selector(openLicense(_:)), ""), ("Open Editor…", #selector(openEditor(_:)), ","), ("Quit LagoonBar", #selector(quit(_:)), "q")] {
                let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
                i.target = self
                menu.addItem(i)
            }
            return
        }
        let config = ConfigStore.shared.config
        if config.settings.displayMode == .collapsed {
            addCollapsedBars(to: menu)
            menu.addItem(.separator())
        }
        let header = NSMenuItem.sectionHeader(title: "LagoonBar")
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
                mi.image = StatusBarController.barImage(bar, size: 16) ?? SymbolImage.make("bolt.fill")
                let sub = NSMenu(title: bar.name)
                sub.autoenablesItems = false
                addNodes(bar.nodes, to: sub)
                mi.submenu = sub
                menu.addItem(mi)
            }
        }

        if !config.profiles.isEmpty {
            menu.addItem(.separator())
            menu.addItem(NSMenuItem.sectionHeader(title: "Profile"))
            ProfileManager.shared.addSwitcher(to: menu, target: self, action: #selector(chooseProfile(_:)))
        }

        menu.addItem(.separator())
        let display = NSMenuItem(title: "Display", action: nil, keyEquivalent: "")
        display.image = SymbolImage.make("menubar.rectangle")
        let dsub = NSMenu(title: "Display")
        dsub.autoenablesItems = false
        for m in DisplayMode.allCases {
            let it = NSMenuItem(title: m.label, action: #selector(setDisplayMode(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = m.rawValue
            it.state = config.settings.displayMode == m ? .on : .off
            dsub.addItem(it)
        }
        dsub.addItem(.separator())
        let nav = NSMenuItem(title: "Navigate Items with Keyboard", action: #selector(startKeyboardNavigation(_:)), keyEquivalent: "")
        nav.target = self
        if let combo = config.settings.focusBarHotkey, let ke = KeyNames.menuKeyEquivalent(for: combo.keyCode) {
            nav.keyEquivalent = ke
            nav.keyEquivalentModifierMask = combo.modifierFlags
        }
        dsub.addItem(nav)
        display.submenu = dsub
        menu.addItem(display)

        let refresh = NSMenuItem(title: "Refresh Live Items", action: #selector(refreshAll(_:)), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)
        let pause = NSMenuItem(title: "Pause Hotkeys", action: #selector(togglePause(_:)), keyEquivalent: "")
        pause.target = self
        pause.state = HotkeyCenter.shared.isSuspended ? .on : .off
        menu.addItem(pause)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit LagoonBar", action: #selector(quit(_:)), keyEquivalent: "q")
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

    @objc func openLicense(_ sender: Any?) { LicenseCenter.showPage() }

    @objc func openSyncSettings(_ sender: Any?) {
        EditorWindowController.shared.state.selection = .sync
        EditorWindowController.shared.show(selecting: nil)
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
