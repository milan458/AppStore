import AppKit
import Carbon.HIToolbox

/// System-wide shortcuts via Carbon hot keys (no Accessibility permission needed).
@MainActor
final class HotkeyCenter {
    static let shared = HotkeyCenter()

    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false

    static let hyper = UInt32(controlKey | optionKey | cmdKey)

    static let descriptions: [(String, String)] = [
        ("⌃⌥⌘D", "Show or hide all docks"),
        ("⌃⌥⌘1 … 9", "Apply macOS Dock preset 1 to 9"),
        ("⌃⌥⌘0", "Restore the Original Dock backup"),
        ("⌃⌥⌘P", "Switch to the next dock profile"),
        ("⌃⌥⌘,", "Open LagoonDock Settings"),
        ("⌃⌥⌘A", "Open Quick Add (when it's on a dock)"),
        ("⌃⌥⌘T", "Give an agent a task (when Agents is on a dock)")
    ]

    func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event = event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            if status == noErr {
                let id = hotKeyID.id
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        HotkeyCenter.shared.fire(id)
                    }
                }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    func fire(_ id: UInt32) {
        actions[id]?()
    }

    func register(keyCode: Int, modifiers: UInt32, id: UInt32, action: @escaping () -> Void) {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4842_5252), id: id)
        let status = RegisterEventHotKey(UInt32(keyCode), modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref = ref {
            refs.append(ref)
            actions[id] = action
        }
    }

    func unregisterAll() {
        for ref in refs {
            UnregisterEventHotKey(ref)
        }
        refs.removeAll()
        actions.removeAll()
    }

    func applySettings() {
        unregisterAll()
        guard HarborStore.shared.settings.hotkeysEnabled, LicenseCenter.shared.isUnlocked else { return }
        installHandler()
        register(keyCode: kVK_ANSI_D, modifiers: HotkeyCenter.hyper, id: 1) {
            HarborStore.shared.state.settings.docksHidden.toggle()
        }
        register(keyCode: kVK_ANSI_P, modifiers: HotkeyCenter.hyper, id: 2) {
            HotkeyCenter.nextProfile()
        }
        register(keyCode: kVK_ANSI_Comma, modifiers: HotkeyCenter.hyper, id: 3) {
            AppDelegate.shared?.showSettings(section: .general, dockID: nil)
        }
        register(keyCode: kVK_ANSI_A, modifiers: HotkeyCenter.hyper, id: 4) {
            if !DockManager.shared.openWidget(.quickAdd) { NSSound.beep() }
        }
        register(keyCode: kVK_ANSI_T, modifiers: HotkeyCenter.hyper, id: 5) {
            if !DockManager.shared.openWidget(.agents) { NSSound.beep() }
        }
        register(keyCode: kVK_ANSI_0, modifiers: HotkeyCenter.hyper, id: 10) {
            if let backup = HarborStore.shared.state.presets.first {
                PresetManager.shared.apply(id: backup.id)
            }
        }
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (index, key) in digits.enumerated() {
            register(keyCode: key, modifiers: HotkeyCenter.hyper, id: UInt32(11 + index)) {
                PresetManager.shared.apply(index: index)
            }
        }
    }

    static func nextProfile() {
        let store = HarborStore.shared
        let profiles = store.state.profiles
        guard !profiles.isEmpty else { return }
        let current = profiles.firstIndex { $0.id == store.state.activeProfileID } ?? -1
        let next = profiles[(current + 1) % profiles.count]
        store.applyProfile(next.id)
    }
}
