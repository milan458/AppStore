import AppKit

/// The menu bar item: quick access to docks, profiles, presets and settings.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let spider = MenuSpider()

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        statusItem.button?.imagePosition = .imageLeading
        spider.onChange = { [weak self] in self?.drawIcon() }
        spider.start()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
    }

    private func drawIcon() {
        guard let button = statusItem.button else { return }
        button.image = spider.image
        let title = spider.waiting > 0 ? "\(spider.waiting)" : ""
        if button.title != title { button.title = title }
        if button.toolTip != spider.words {
            button.toolTip = spider.words
            button.setAccessibilityLabel(spider.words)
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
    }

    private func rebuild() {
        menu.removeAllItems()
        let store = HarborStore.shared

        let header = NSMenuItem(title: "LagoonDock", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        if !LicenseCenter.shared.isUnlocked {
            menu.addItem(item("Enter Licence or Buy…", #selector(openLicense)))
            menu.addItem(.separator())
            let undo = item("Undo Last Dock Switch", #selector(undoPreset))
            undo.isEnabled = DockBackups.latest() != nil
            menu.addItem(undo)
            menu.addItem(item("Settings…", #selector(openSettings), key: ","))
            addUpdateItem()
            menu.addItem(.separator())
            menu.addItem(item("Quit LagoonDock", #selector(quit), key: "q"))
            return
        }

        // What the spider is waving about
        for question in AgentCenter.shared.questions.prefix(3) {
            let i = item("\(question.agent.title) wants to \(question.wants)…", #selector(openAgents(_:)))
            i.representedObject = question.task
            i.image = NSImage(systemSymbolName: "hand.raised.fill", accessibilityDescription: nil)
            menu.addItem(i)
        }
        menu.addItem(item("Give an Agent a Task…", #selector(openAgents(_:)), key: "t", mods: [.control, .option, .command]))
        menu.addItem(.separator())

        let hidden = store.settings.docksHidden
        menu.addItem(item(hidden ? "Show Docks" : "Hide Docks", #selector(toggleDocks), key: "d", mods: [.control, .option, .command]))

        // Docks
        let docksItem = NSMenuItem(title: "Docks", action: nil, keyEquivalent: "")
        let docksMenu = NSMenu()
        for dock in store.state.docks {
            let i = item(dock.name, #selector(toggleDock(_:)))
            i.state = dock.enabled ? .on : .off
            i.representedObject = dock.id
            docksMenu.addItem(i)
        }
        docksMenu.addItem(.separator())
        docksMenu.addItem(item("New Dock", #selector(newDock)))
        docksItem.submenu = docksMenu
        menu.addItem(docksItem)

        // Profiles
        let profilesItem = NSMenuItem(title: "Dock Profiles", action: nil, keyEquivalent: "")
        let profilesMenu = NSMenu()
        for profile in store.state.profiles {
            let i = item(profile.name, #selector(applyProfile(_:)))
            i.state = store.state.activeProfileID == profile.id ? .on : .off
            i.representedObject = profile.id
            i.image = NSImage(systemSymbolName: profile.symbol, accessibilityDescription: nil)
            profilesMenu.addItem(i)
        }
        profilesMenu.addItem(.separator())
        profilesMenu.addItem(item("Save Current Docks as Profile…", #selector(saveProfile)))
        profilesItem.submenu = profilesMenu
        menu.addItem(profilesItem)

        menu.addItem(.separator())

        // macOS Dock presets
        let presetsHeader = NSMenuItem(title: "macOS Dock Presets", action: nil, keyEquivalent: "")
        presetsHeader.isEnabled = false
        menu.addItem(presetsHeader)
        for (index, preset) in store.state.presets.enumerated() {
            let key = index < 9 ? String(index + 1) : ""
            let i = item(preset.name, #selector(applyPreset(_:)), key: key, mods: [.control, .option, .command])
            i.state = PresetManager.shared.activePresetID == preset.id ? .on : .off
            i.representedObject = preset.id
            i.image = NSImage(systemSymbolName: preset.symbol, accessibilityDescription: nil)
            i.indentationLevel = 1
            menu.addItem(i)
        }
        let save = item("Save Current macOS Dock as Preset…", #selector(savePreset))
        save.indentationLevel = 1
        menu.addItem(save)
        let undo = item("Undo Last Dock Switch", #selector(undoPreset))
        undo.indentationLevel = 1
        undo.isEnabled = DockBackups.latest() != nil
        menu.addItem(undo)

        menu.addItem(.separator())
        menu.addItem(item("Widget Gallery…", #selector(openWidgetGallery)))
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(item("Permissions & Welcome…", #selector(openOnboarding)))
        addUpdateItem()
        menu.addItem(.separator())
        menu.addItem(item("Quit LagoonDock", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "", mods: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty { i.keyEquivalentModifierMask = mods }
        i.target = self
        return i
    }

    private func addUpdateItem() {
        if Updates.isAvailable { menu.addItem(item("Check for Updates…", #selector(checkForUpdates))) }
    }

    @objc private func checkForUpdates() {
        Updates.shared.check()
    }

    @objc private func openLicense() {
        AppDelegate.shared?.showSettings(section: .license, dockID: nil)
    }

    @objc private func openAgents(_ sender: NSMenuItem) {
        if let task = sender.representedObject as? UUID { AgentCenter.shared.open = task }
        // The menu has to be gone before the panel opens.
        DispatchQueue.main.async {
            if DockManager.shared.openWidget(.agents) { return }
            // No dock on screen has the Agents widget yet.
            AppDelegate.shared?.showSettings(section: .widgets, dockID: nil)
        }
    }

    @objc private func toggleDocks() {
        HarborStore.shared.state.settings.docksHidden.toggle()
    }

    @objc private func toggleDock(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        HarborStore.shared.updateDock(id) { $0.enabled.toggle() }
        HarborStore.shared.state.settings.docksHidden = false
    }

    @objc private func newDock() {
        var dock = DockConfig()
        dock.name = "Dock \(HarborStore.shared.state.docks.count + 1)"
        dock.placement = .floating
        HarborStore.shared.state.docks.append(dock)
        AppDelegate.shared?.showSettings(section: .docks, dockID: dock.id)
    }

    @objc private func applyProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        HarborStore.shared.applyProfile(id)
    }

    @objc private func saveProfile() {
        if let name = Prompt.text(title: "Save Dock Profile", message: "Remembers which docks are turned on.", placeholder: "Profile name") {
            HarborStore.shared.saveCurrentAsProfile(named: name)
        }
    }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        PresetManager.shared.apply(id: id)
    }

    @objc private func undoPreset() {
        PresetManager.shared.undoLastSwitch()
    }

    @objc private func savePreset() {
        if let name = Prompt.text(title: "Save macOS Dock Preset", message: "Saves the apps and folders in your Dock right now.", placeholder: "e.g. Coding, Design, Meetings") {
            _ = PresetManager.shared.saveCurrentDock(named: name)
        }
    }

    @objc private func openWidgetGallery() {
        WidgetGallery.shared.show(dockID: nil, controller: nil)
    }

    @objc private func openSettings() {
        AppDelegate.shared?.showSettings(section: .general, dockID: nil)
    }

    @objc private func openOnboarding() {
        AppDelegate.shared?.showOnboarding()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

/// Small modal text prompt.
@MainActor
enum Prompt {
    static func text(title: String, message: String, placeholder: String, initial: String = "") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = placeholder
        field.stringValue = initial
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func confirm(title: String, message: String, confirm: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
