import Foundation
import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A key + modifiers combination stored in UserDefaults.
struct HotKeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let quickSaveDefault = HotKeyCombo(keyCode: UInt32(kVK_ANSI_D), carbonModifiers: UInt32(controlKey | optionKey))
    static let quickFindDefault = HotKeyCombo(keyCode: UInt32(kVK_ANSI_F), carbonModifiers: UInt32(controlKey | optionKey))

    var displayString: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + HotKeyCombo.keyName(keyCode)
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.control) { m |= UInt32(controlKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }

    static func keyName(_ code: UInt32) -> String {
        let names: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F",
            kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
            kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R",
            kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
            kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
            kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_Escape: "⎋",
            kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
            kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
            kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\", kVK_ANSI_Grave: "`",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"
        ]
        return names[Int(code)] ?? "Key \(code)"
    }
}

enum HotKeyAction: UInt32, CaseIterable {
    case quickSave = 1
    case quickFind = 2

    var defaultsKey: String {
        switch self {
        case .quickSave: return "hotkey.quickSave"
        case .quickFind: return "hotkey.quickFind"
        }
    }

    var defaultCombo: HotKeyCombo {
        switch self {
        case .quickSave: return .quickSaveDefault
        case .quickFind: return .quickFindDefault
        }
    }

    var title: String {
        switch self {
        case .quickSave: return "Save current browser tab"
        case .quickFind: return "Quick Find"
        }
    }
}

private func dogearHotKeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event = event else { return OSStatus(eventNotHandledErr) }
    var hkID = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                   nil, MemoryLayout<EventHotKeyID>.size, nil, &hkID)
    if status != noErr { return status }
    let id = hkID.id
    Task { @MainActor in
        HotKeyCenter.shared.fire(id)
    }
    return noErr
}

@MainActor
final class HotKeyCenter: ObservableObject {
    static let shared = HotKeyCenter()

    @Published private(set) var combos: [UInt32: HotKeyCombo] = [:]
    @Published private(set) var registrationErrors: [UInt32: String] = [:]

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlerInstalled = false
    var handlers: [UInt32: () -> Void] = [:]
    /// While recording a new shortcut, global hotkeys are paused.
    var paused = false

    func combo(for action: HotKeyAction) -> HotKeyCombo? {
        if let c = combos[action.rawValue] { return c }
        return nil
    }

    func loadAndRegisterAll() {
        installHandlerIfNeeded()
        for action in HotKeyAction.allCases {
            let combo = storedCombo(action)
            register(action, combo: combo)
        }
    }

    func storedCombo(_ action: HotKeyAction) -> HotKeyCombo? {
        let d = UserDefaults.standard
        if d.bool(forKey: action.defaultsKey + ".disabled") { return nil }
        if let data = d.data(forKey: action.defaultsKey), let c = try? JSONDecoder().decode(HotKeyCombo.self, from: data) {
            return c
        }
        return action.defaultCombo
    }

    func setCombo(_ combo: HotKeyCombo?, for action: HotKeyAction) {
        let d = UserDefaults.standard
        if let c = combo {
            d.set(false, forKey: action.defaultsKey + ".disabled")
            if let data = try? JSONEncoder().encode(c) { d.set(data, forKey: action.defaultsKey) }
        } else {
            d.set(true, forKey: action.defaultsKey + ".disabled")
        }
        register(action, combo: combo)
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), dogearHotKeyHandler, 1, &spec, nil, nil)
        handlerInstalled = (status == noErr)
    }

    private func register(_ action: HotKeyAction, combo: HotKeyCombo?) {
        if let existing = refs[action.rawValue] {
            UnregisterEventHotKey(existing)
            refs[action.rawValue] = nil
        }
        combos[action.rawValue] = combo
        registrationErrors[action.rawValue] = nil
        guard let combo = combo else { return }
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x44474552), id: action.rawValue)   // 'DGER'
        let status = RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, hkID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref = ref {
            refs[action.rawValue] = ref
        } else {
            registrationErrors[action.rawValue] = "That shortcut is taken by another app or by macOS (error \(status))."
        }
    }

    func fire(_ id: UInt32) {
        if paused { return }
        handlers[id]?()
    }
}

/// A button that records a new global shortcut when clicked.
struct HotKeyRecorder: View {
    let action: HotKeyAction
    @ObservedObject var center = HotKeyCenter.shared
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                if recording { stop() } else { start() }
            } label: {
                Text(recording ? "Type shortcut…" : (center.combo(for: action)?.displayString ?? "None"))
                    .frame(minWidth: 110)
                    .monospacedDigit()
            }
            .buttonStyle(.bordered)
            .tint(recording ? .accentColor : nil)
            if center.combo(for: action) != nil {
                Button {
                    center.setCombo(nil, for: action)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove shortcut")
            } else {
                Button("Reset") { center.setCombo(action.defaultCombo, for: action) }
                    .buttonStyle(.link)
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        center.paused = true
        let act = action
        let ctr = center
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                Task { @MainActor in self.stop() }
                return nil
            }
            let mods = HotKeyCombo.carbonModifiers(from: event.modifierFlags)
            // Require at least one of ⌃ ⌥ ⌘ so plain typing never gets captured globally.
            let needed = UInt32(controlKey | optionKey | cmdKey)
            if mods & needed == 0 { NSSound.beep(); return nil }
            let combo = HotKeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
            Task { @MainActor in
                ctr.setCombo(combo, for: act)
                self.stop()
            }
            return nil
        }
    }

    private func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        recording = false
        center.paused = false
    }
}
