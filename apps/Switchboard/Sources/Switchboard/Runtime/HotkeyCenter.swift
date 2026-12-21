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
            if oldValue != isSuspended { sync(ConfigStore.shared.config) }
        }
    }
    /// Set while a shortcut recorder is capturing keys, so existing hotkeys don't fire.
    var isRecording = false {
        didSet {
            if oldValue != isRecording { sync(ConfigStore.shared.config) }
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

    /// Re-registers everything from the configuration.
    func sync(_ config: Config) {
        unregisterAll()
        failed = []
        if isSuspended || isRecording { return }
        if let combo = config.settings.launcherHotkey {
            register(combo, label: "Search Actions") { LauncherController.shared.toggle() }
        }
        for bar in config.bars where bar.isVisible {
            if let combo = bar.hotkey {
                let barID = bar.id
                register(combo, label: bar.name) { StatusBarController.shared.activateBar(barID) }
            }
            for node in bar.nodes.allNodes() where node.kind == .action && !node.isHidden {
                if let combo = node.hotkey {
                    let nodeID = node.id
                    register(combo, label: node.title) { ActionRunner.shared.run(nodeID: nodeID) }
                }
            }
        }
    }
}
