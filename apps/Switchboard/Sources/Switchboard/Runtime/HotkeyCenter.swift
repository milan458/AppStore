import Foundation
import AppKit
import Carbon.HIToolbox

/// Global hotkeys via Carbon RegisterEventHotKey (no Accessibility permission required).
final class HotkeyCenter {
    static let shared = HotkeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var installed = false
    private(set) var failed: [String] = []
    var isSuspended = false {
        didSet {
            if oldValue != isSuspended {
                TriggerCenter.shared.sync(ConfigStore.shared.config)
                sync(ConfigStore.shared.config, force: true)
            }
        }
    }
    /// Set while a shortcut recorder is capturing keys, so existing hotkeys don't fire.
    var isRecording = false {
        didSet {
            if oldValue != isRecording { sync(ConfigStore.shared.config, force: true) }
        }
    }

    private func installHandler() {
        if installed { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { (_, event, _) -> OSStatus in
            guard let event = event else { return OSStatus(eventNotHandledErr) }
            var hk = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            if status == noErr {
                let id = hk.id
                DispatchQueue.main.async { HotkeyCenter.shared.fire(id) }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    fileprivate func fire(_ id: UInt32) {
        handlers[id]?()
    }

    func unregisterAll() {
        for (_, ref) in refs { UnregisterEventHotKey(ref) }
        refs.removeAll()
        handlers.removeAll()
    }

    @discardableResult
    private func register(_ combo: KeyCombo, label: String, _ handler: @escaping () -> Void) -> Bool {
        installHandler()
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x53574244), id: id) // 'SWBD'
        let status = RegisterEventHotKey(UInt32(combo.keyCode), combo.carbonModifiers, hkID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let r = ref {
            refs[id] = r
            handlers[id] = handler
            return true
        }
        failed.append("\(combo.displayString) (\(label))")
        return false
    }

    /// Temporary hotkeys (leader-key follow-up keys). Returns the ids that registered.
    func registerTemporary(_ list: [(KeyCombo, () -> Void)]) -> [UInt32] {
        var ids: [UInt32] = []
        for (combo, action) in list {
            installHandler()
            let id = nextID
            nextID += 1
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: OSType(0x53574244), id: id)
            if RegisterEventHotKey(UInt32(combo.keyCode), combo.carbonModifiers, hkID, GetApplicationEventTarget(), 0, &ref) == noErr, let r = ref {
                refs[id] = r
                handlers[id] = action
                ids.append(id)
            }
        }
        return ids
    }

    func unregisterTemporary(_ ids: [UInt32]) {
        for id in ids {
            if let r = refs[id] { UnregisterEventHotKey(r) }
            refs[id] = nil
            handlers[id] = nil
        }
    }

    struct Entry {
        var combo: KeyCombo
        var label: String
        /// Stable identity used to skip re-registering when nothing changed.
        var key: String
        var action: () -> Void
    }

    /// Extra hotkey providers (profiles, leader key, display modes…) registered by other components.
    var providers: [(Config) -> [Entry]] = []
    private var lastSignature: String?

    /// Re-registers everything from the configuration. Skips the work when the set of hotkeys is unchanged,
    /// because the config changes on every keystroke in the editor.
    func sync(_ saved: Config, force: Bool = false) {
        let config = LicenseCenter.gate(saved)
        var entries: [Entry] = []
        if !(isSuspended || isRecording) {
            if let combo = config.settings.launcherHotkey {
                entries.append(Entry(combo: combo, label: "Search Actions", key: "launcher") { LauncherController.shared.toggle() })
            }
            for bar in ProfileManager.shared.barsForHotkeys(config) {
                if let combo = bar.hotkey {
                    let barID = bar.id
                    entries.append(Entry(combo: combo, label: bar.name, key: "bar." + barID.uuidString) { StatusBarController.shared.activateBar(barID) })
                }
                for node in bar.nodes.allNodes() where node.kind == .action && !node.isHidden {
                    if let combo = node.hotkey {
                        let nodeID = node.id
                        entries.append(Entry(combo: combo, label: node.title, key: "node." + nodeID.uuidString) { ActionRunner.shared.run(nodeID: nodeID) })
                    }
                }
            }
            for p in providers { entries.append(contentsOf: p(config)) }
        }
        let signature = entries.map { "\($0.key)=\($0.combo.keyCode)/\($0.combo.modifiers)" }.joined(separator: ";")
        if !force && signature == lastSignature { return }
        lastSignature = signature

        unregisterAll()
        failed = []
        for e in entries {
            register(e.combo, label: e.label, e.action)
        }
    }
}
