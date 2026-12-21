import AppKit
import Carbon.HIToolbox

/// A global keyboard shortcut stored with Carbon key code + Carbon modifier mask.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var keyLabel: String

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + keyLabel
    }

    static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        return m
    }

    static func label(for event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_Escape: return "⎋"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default:
            let chars = event.charactersIgnoringModifiers ?? ""
            return chars.uppercased()
        }
    }

    // Defaults: ⌃⌥D saves the current tab, ⌃⌥B opens the launcher.
    static let defaultSave = Shortcut(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(controlKey) | UInt32(optionKey), keyLabel: "D")
    static let defaultLauncher = Shortcut(keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(controlKey) | UInt32(optionKey), keyLabel: "B")
}

enum HotKeyAction: UInt32, CaseIterable {
    case saveTab = 1
    case launcher = 2

    var defaultsKey: String {
        switch self {
        case .saveTab: return "hotkey.saveTab"
        case .launcher: return "hotkey.launcher"
        }
    }

    var defaultShortcut: Shortcut {
        switch self {
        case .saveTab: return .defaultSave
        case .launcher: return .defaultLauncher
        }
    }

    var title: String {
        switch self {
        case .saveTab: return "Save current browser tab"
        case .launcher: return "Open the launcher"
        }
    }
}

/// Registers system-wide hotkeys with Carbon's RegisterEventHotKey (works without Accessibility permission).
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var handlerInstalled = false
    private(set) var failures: [HotKeyAction] = []

    static func fourCC(_ s: String) -> OSType {
        var result: OSType = 0
        for scalar in s.unicodeScalars.prefix(4) { result = (result << 8) + OSType(scalar.value & 0xFF) }
        return result
    }

    func shortcut(for action: HotKeyAction) -> Shortcut? {
        let d = UserDefaults.standard
        if d.bool(forKey: action.defaultsKey + ".disabled") { return nil }
        if let data = d.data(forKey: action.defaultsKey), let s = try? JSONDecoder().decode(Shortcut.self, from: data) {
            return s
        }
        return action.defaultShortcut
    }

    func setShortcut(_ shortcut: Shortcut?, for action: HotKeyAction) {
        let d = UserDefaults.standard
        if let s = shortcut, let data = try? JSONEncoder().encode(s) {
            d.set(data, forKey: action.defaultsKey)
            d.set(false, forKey: action.defaultsKey + ".disabled")
        } else {
            d.removeObject(forKey: action.defaultsKey)
            d.set(true, forKey: action.defaultsKey + ".disabled")
        }
        if let h = handlers[action.rawValue] { register(action, handler: h) }
    }

    func register(_ action: HotKeyAction, handler: @escaping () -> Void) {
        installHandlerIfNeeded()
        handlers[action.rawValue] = handler
        unregister(action)
        failures.removeAll { $0 == action }
        guard let s = shortcut(for: action) else { return }
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: HotKeyCenter.fourCC("DgEr"), id: action.rawValue)
        let status = RegisterEventHotKey(s.keyCode, s.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let r = ref {
            refs[action.rawValue] = r
        } else {
            failures.append(action)
        }
    }

    func unregister(_ action: HotKeyAction) {
        if let r = refs[action.rawValue] {
            UnregisterEventHotKey(r)
            refs[action.rawValue] = nil
        }
    }

    /// Temporarily releases all hotkeys (while the user records a new one).
    func suspend() {
        for (_, r) in refs { UnregisterEventHotKey(r) }
        refs.removeAll()
    }

    func resume() {
        for action in HotKeyAction.allCases {
            if let h = handlers[action.rawValue] { register(action, handler: h) }
        }
    }

    fileprivate func fire(_ id: UInt32) {
        handlers[id]?()
    }

    private func installHandlerIfNeeded() {
        if handlerInstalled { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event = event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            if status != noErr { return status }
            let id = hotKeyID.id
            DispatchQueue.main.async {
                HotKeyCenter.shared.fire(id)
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
