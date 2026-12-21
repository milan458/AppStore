import AppKit

/// Decides which menu bar items are shown: the manually chosen profile, optionally overridden
/// by a profile tied to the frontmost app ("automatic switching").
final class ProfileManager {
    static let shared = ProfileManager()

    /// Runtime-only override chosen by automatic switching (never saved).
    private(set) var autoProfileID: UUID?
    private var observer: NSObjectProtocol?

    func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.frontmostChanged(app)
        }
        if let f = NSWorkspace.shared.frontmostApplication { frontmostChanged(f) }
    }

    func effectiveProfileID(_ config: Config) -> UUID? {
        if config.settings.autoSwitchProfiles, let a = autoProfileID, config.profiles.contains(where: { $0.id == a }) {
            return a
        }
        if let m = config.activeProfileID, config.profiles.contains(where: { $0.id == m }) {
            return m
        }
        return nil
    }

    func effectiveProfile(_ config: Config) -> Profile? {
        guard let id = effectiveProfileID(config) else { return nil }
        return config.profiles.first(where: { $0.id == id })
    }

    /// Bars that should be on screen right now (any display mode).
    func visibleBars(_ config: Config) -> [BarItem] {
        let profile = effectiveProfile(config)
        return config.bars.filter { bar in
            guard bar.isVisible else { return false }
            guard let p = profile else { return true }
            return p.barIDs.contains(bar.id)
        }
    }

    /// Bars whose hotkeys and keyboard triggers are live. Same as the visible set, so a profile
    /// tied to an app also gives that app its own hotkeys.
    func barsForHotkeys(_ config: Config) -> [BarItem] {
        visibleBars(config)
    }

    /// Manual choice from a menu, Settings or a profile hotkey. nil = All Items.
    func activate(_ id: UUID?) {
        autoProfileID = nil
        if ConfigStore.shared.config.activeProfileID != id {
            ConfigStore.shared.config.activeProfileID = id
        } else {
            refresh()
        }
        if let id = id, let p = ConfigStore.shared.config.profiles.first(where: { $0.id == id }) {
            HUD.shared.show(symbol: p.symbol, text: p.name)
        } else {
            HUD.shared.show(symbol: "square.grid.2x2", text: "All Items")
        }
    }

    /// Re-evaluates automatic switching for the current frontmost app (after settings change).
    func recheckFrontmost() {
        // Switchboard's own editor may be frontmost; use the last other app.
        if let app = AppTracker.shared.targetApp { frontmostChanged(app) } else { refresh() }
    }

    private func frontmostChanged(_ app: NSRunningApplication) {
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { return }
        let config = ConfigStore.shared.config
        guard config.settings.autoSwitchProfiles else {
            if autoProfileID != nil { autoProfileID = nil; refresh() }
            return
        }
        let bid = app.bundleIdentifier ?? ""
        let match = bid.isEmpty ? nil : config.profiles.first(where: { $0.autoBundleIDs.contains(bid) })?.id
        if match != autoProfileID {
            autoProfileID = match
            refresh()
        }
    }

    func refresh() {
        StatusBarController.shared.sync(ConfigStore.shared.config)
    }

    /// Hotkeys that switch profiles.
    func hotkeyEntries(_ config: Config) -> [HotkeyCenter.Entry] {
        config.profiles.compactMap { p in
            guard let combo = p.hotkey else { return nil }
            let id = p.id
            return HotkeyCenter.Entry(combo: combo, label: "Profile: \(p.name)", key: "profile." + id.uuidString) {
                ProfileManager.shared.activate(id)
            }
        }
    }

    /// Menu entries for switching profiles (control menu, collapsed menu, item footers).
    func addSwitcher(to menu: NSMenu, target: AnyObject, action: Selector) {
        let config = ConfigStore.shared.config
        guard !config.profiles.isEmpty else { return }
        let current = effectiveProfileID(config)
        let all = NSMenuItem(title: "All Items", action: action, keyEquivalent: "")
        all.target = target
        all.representedObject = ""
        all.state = current == nil ? .on : .off
        all.image = SymbolImage.make("square.grid.2x2")
        menu.addItem(all)
        for p in config.profiles {
            let item = NSMenuItem(title: p.name, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = p.id.uuidString
            item.state = current == p.id ? .on : .off
            item.image = SymbolImage.make(p.symbol)
            if let combo = p.hotkey, let ke = KeyNames.menuKeyEquivalent(for: combo.keyCode) {
                item.keyEquivalent = ke
                item.keyEquivalentModifierMask = combo.modifierFlags
            }
            menu.addItem(item)
        }
        if config.settings.autoSwitchProfiles {
            let note = NSMenuItem(title: autoProfileID != nil ? "Switched automatically for this app" : "Automatic switching is on", action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
        }
    }
}

/// A small, self-dismissing overlay used for profile and mode changes and leader-key hints.
final class HUD {
    static let shared = HUD()
    private var panel: NSPanel?
    private var label: NSTextField?
    private var imageView: NSImageView?
    private var hideWork: DispatchWorkItem?

    func show(symbol: String, text: String, duration: TimeInterval = 1.1) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.show(symbol: symbol, text: text, duration: duration) }
            return
        }
        if panel == nil { build() }
        guard let p = panel, let label = label else { return }
        let lines = text.components(separatedBy: "\n").count
        let multiline = lines > 1
        label.font = multiline ? NSFont.monospacedSystemFont(ofSize: 13, weight: .medium) : NSFont.systemFont(ofSize: 15, weight: .semibold)
        label.alignment = multiline ? .left : .center
        label.stringValue = text
        imageView?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 26, weight: .regular))
        let attrs: [NSAttributedString.Key: Any] = [.font: label.font ?? NSFont.systemFont(ofSize: 15)]
        let textWidth = text.components(separatedBy: "\n").map { ($0 as NSString).size(withAttributes: attrs).width }.max() ?? 100
        let width = max(180, min(560, textWidth + 56))
        let height: CGFloat = multiline ? CGFloat(76 + 19 * lines) : 110
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            p.setFrame(NSRect(x: vf.midX - width / 2, y: vf.minY + vf.height * 0.22, width: width, height: height), display: true)
        }
        layout(width: width, height: height)
        p.alphaValue = 1
        p.orderFrontRegardless()
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        panel?.orderOut(nil)
    }

    private func build() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 110),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        let fx = NSVisualEffectView()
        fx.material = .hudWindow
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 16
        fx.layer?.masksToBounds = true
        let iv = NSImageView()
        iv.contentTintColor = .labelColor
        let tf = NSTextField(labelWithString: "")
        tf.font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        tf.alignment = .center
        tf.maximumNumberOfLines = 0
        fx.addSubview(iv)
        fx.addSubview(tf)
        p.contentView = fx
        panel = p
        label = tf
        imageView = iv
    }

    private func layout(width: CGFloat, height: CGFloat) {
        imageView?.frame = NSRect(x: width / 2 - 20, y: height - 50, width: 40, height: 36)
        label?.frame = NSRect(x: 20, y: 12, width: width - 40, height: height - 64)
    }
}
