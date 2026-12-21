import AppKit

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    weak var controller: AppController?
    private var item: NSStatusItem?

    func install() {
        guard item == nil else { return }
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        item = statusItem
        refreshIcon()
    }

    func setVisible(_ visible: Bool) {
        item?.isVisible = visible
    }

    func refreshIcon() {
        guard let button = item?.button, let controller = controller else { return }
        let on = controller.store.settings.enabled
        let needsAttention = !controller.permissions.accessibility
        let name = needsAttention ? "exclamationmark.triangle" : (on ? "sparkles" : "moon.zzz")
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Vanish")
        image?.isTemplate = true
        button.image = image
        button.toolTip = on ? "Vanish is on" : "Vanish is paused"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let controller = controller else { return }
        let settings = controller.store.settings

        let header = NSMenuItem(title: settings.enabled ? "Vanish is On" : "Vanish is Paused", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let toggle = NSMenuItem(title: settings.enabled ? "Pause Effects" : "Resume Effects",
                                action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)

        if !controller.permissions.accessibility || !controller.permissions.screenRecording {
            let fix = NSMenuItem(title: "Finish Setup…", action: #selector(openOnboarding), keyEquivalent: "")
            fix.target = self
            fix.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(fix)
        }

        menu.addItem(.separator())

        for trigger in Trigger.allCases {
            let sub = NSMenu()
            let enabledItem = NSMenuItem(title: "Enabled", action: #selector(toggleTrigger(_:)), keyEquivalent: "")
            enabledItem.target = self
            enabledItem.representedObject = trigger.rawValue
            enabledItem.state = settings.isEnabled(trigger) ? .on : .off
            sub.addItem(enabledItem)
            sub.addItem(.separator())
            for choice in EffectChoice.allCases {
                let entry = NSMenuItem(title: choice.title, action: #selector(chooseEffect(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = "\(trigger.rawValue)|\(choice.rawValue)"
                entry.state = settings.choice(for: trigger) == choice ? .on : .off
                entry.image = NSImage(systemSymbolName: choice.symbol, accessibilityDescription: nil)
                sub.addItem(entry)
            }
            let current = settings.isEnabled(trigger) ? settings.choice(for: trigger).title : "Off"
            let parent = NSMenuItem(title: "\(trigger.title): \(current)", action: nil, keyEquivalent: "")
            parent.image = NSImage(systemSymbolName: trigger.symbol, accessibilityDescription: nil)
            parent.submenu = sub
            menu.addItem(parent)
        }

        let open = NSMenuItem(title: "Window Open Effects", action: #selector(toggleOpen), keyEquivalent: "")
        open.target = self
        open.state = settings.openEnabled ? .on : .off
        open.image = NSImage(systemSymbolName: "macwindow.badge.plus", accessibilityDescription: nil)
        menu.addItem(open)

        let preview = NSMenuItem(title: "Preview Close Effect", action: #selector(previewEffect), keyEquivalent: "")
        preview.target = self
        preview.image = NSImage(systemSymbolName: "play.circle", accessibilityDescription: nil)
        menu.addItem(preview)

        let sound = NSMenuItem(title: "Sound Effects", action: #selector(toggleSound), keyEquivalent: "")
        sound.target = self
        sound.state = settings.soundEnabled ? .on : .off
        menu.addItem(sound)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quit = NSMenuItem(title: "Quit Vanish", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func toggleEnabled() {
        controller?.store.settings.enabled.toggle()
        refreshIcon()
    }

    @objc private func toggleOpen() {
        controller?.store.settings.openEnabled.toggle()
    }

    @objc private func toggleSound() {
        controller?.store.settings.soundEnabled.toggle()
    }

    @objc private func toggleTrigger(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let trigger = Trigger(rawValue: raw),
              let store = controller?.store else { return }
        store.settings.setEnabled(!store.settings.isEnabled(trigger), for: trigger)
    }

    @objc private func chooseEffect(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let store = controller?.store else { return }
        let parts = raw.split(separator: "|").map(String.init)
        guard parts.count == 2, let trigger = Trigger(rawValue: parts[0]),
              let choice = EffectChoice(rawValue: parts[1]) else { return }
        store.settings.setChoice(choice, for: trigger)
        store.settings.setEnabled(true, for: trigger)
    }

    @objc private func previewEffect() {
        controller?.previewCurrent()
    }

    @objc private func openSettings() {
        controller?.showSettings()
    }

    @objc private func openOnboarding() {
        controller?.showOnboarding()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
