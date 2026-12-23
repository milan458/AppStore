import AppKit
import Carbon.HIToolbox
import SwiftUI

// v1.8: the Mac's own controls, for the toolbar. Screen brightness, keyboard backlight, Night Shift
// and True Tone have no public API; LagoonDock looks the system frameworks up at run time and leaves
// a control out when this Mac (or this macOS) doesn't have it.

enum DisplayBrightness {
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static let getter: Getter? = {
        guard let h = handle, let p = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(p, to: Getter.self)
    }()

    private static let setter: Setter? = {
        guard let h = handle, let p = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(p, to: Setter.self)
    }()

    /// The display to control: the main one if it can be, else the first that can (the built-in one).
    static func display() -> CGDirectDisplayID? {
        guard getter != nil, setter != nil else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(8, &ids, &count) == .success else { return nil }
        let online = Array(ids.prefix(Int(count)))
        let ordered = online.filter { $0 == CGMainDisplayID() } + online.filter { $0 != CGMainDisplayID() }
        return ordered.first { value($0) != nil }
    }

    static func value(_ id: CGDirectDisplayID) -> Double? {
        var v: Float = 0
        guard let getter = getter, getter(id, &v) == 0 else { return nil }
        return Double(v)
    }

    static func set(_ id: CGDirectDisplayID, _ v: Double) {
        _ = setter?(id, Float(max(0, min(1, v))))
    }
}

/// Objects from CoreBrightness, called by name.
@MainActor
final class BrightnessClient {
    private let object: NSObject

    init?(_ className: String) {
        _ = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)
        guard let type = NSClassFromString(className) as? NSObject.Type else { return nil }
        object = type.init()
    }

    func has(_ name: String) -> Bool { object.responds(to: NSSelectorFromString(name)) }

    func bool(_ name: String) -> Bool {
        let s = NSSelectorFromString(name)
        guard object.responds(to: s), let imp = object.method(for: s) else { return false }
        typealias F = @convention(c) (NSObject, Selector) -> Bool
        return unsafeBitCast(imp, to: F.self)(object, s)
    }

    func set(_ name: String, _ value: Bool) {
        let s = NSSelectorFromString(name)
        guard object.responds(to: s), let imp = object.method(for: s) else { return }
        typealias F = @convention(c) (NSObject, Selector, Bool) -> Bool
        _ = unsafeBitCast(imp, to: F.self)(object, s, value)
    }

    /// Night Shift reports into a C struct whose second byte says whether it is on.
    func nightShiftOn() -> Bool {
        let s = NSSelectorFromString("getBlueLightStatus:")
        guard object.responds(to: s), let imp = object.method(for: s) else { return false }
        typealias F = @convention(c) (NSObject, Selector, UnsafeMutableRawPointer) -> Bool
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 256, alignment: 16)
        buffer.initializeMemory(as: UInt8.self, repeating: 0, count: 256)
        defer { buffer.deallocate() }
        guard unsafeBitCast(imp, to: F.self)(object, s, buffer) else { return false }
        return buffer.load(fromByteOffset: 1, as: UInt8.self) != 0
    }

    // Keyboard backlight

    var keyboardID: UInt64? {
        let s = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard object.responds(to: s), let list = object.perform(s)?.takeRetainedValue() as? [NSNumber] else { return nil }
        return list.first?.uint64Value
    }

    func keyboardBrightness(_ id: UInt64) -> Double {
        let s = NSSelectorFromString("brightnessForKeyboard:")
        guard object.responds(to: s), let imp = object.method(for: s) else { return 0 }
        typealias F = @convention(c) (NSObject, Selector, UInt64) -> Float
        return Double(unsafeBitCast(imp, to: F.self)(object, s, id))
    }

    func setKeyboardBrightness(_ id: UInt64, _ v: Double) {
        let s = NSSelectorFromString("setBrightness:forKeyboard:")
        guard object.responds(to: s), let imp = object.method(for: s) else { return }
        typealias F = @convention(c) (NSObject, Selector, Float, UInt64) -> Bool
        _ = unsafeBitCast(imp, to: F.self)(object, s, Float(max(0, min(1, v))), id)
    }
}

/// Everything the toolbar can show. The raw values are saved.
enum SystemControl: String, Codable, CaseIterable, Identifiable {
    case volume, brightness, keyboard, media, darkMode, nightShift, trueTone, keepAwake, screenshot, color, emoji, lock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .volume: return "Volume"
        case .brightness: return "Brightness"
        case .keyboard: return "Keyboard light"
        case .media: return "Playback"
        case .darkMode: return "Dark Mode"
        case .nightShift: return "Night Shift"
        case .trueTone: return "True Tone"
        case .keepAwake: return "Keep Awake"
        case .screenshot: return "Screenshot"
        case .color: return "Pick a Colour"
        case .emoji: return "Emoji"
        case .lock: return "Lock Screen"
        }
    }

    /// The short name under its button.
    var label: String {
        switch self {
        case .darkMode: return "Dark"
        case .nightShift: return "Night"
        case .keepAwake: return "Awake"
        case .screenshot: return "Capture"
        case .color: return "Colour"
        case .lock: return "Lock"
        default: return title
        }
    }

    var symbol: String {
        switch self {
        case .volume: return "speaker.wave.2.fill"
        case .brightness: return "sun.max.fill"
        case .keyboard: return "light.max"
        case .media: return "playpause.fill"
        case .darkMode: return "circle.lefthalf.filled"
        case .nightShift: return "moon.stars.fill"
        case .trueTone: return "sun.haze.fill"
        case .keepAwake: return "cup.and.saucer.fill"
        case .screenshot: return "camera.viewfinder"
        case .color: return "eyedropper"
        case .emoji: return "face.smiling"
        case .lock: return "lock.fill"
        }
    }

    var isSlider: Bool { self == .volume || self == .brightness || self == .keyboard }
}

@MainActor
final class SystemControls: ObservableObject {
    static let shared = SystemControls()

    @Published private(set) var levels: [SystemControl: Double] = [:]
    @Published private(set) var on: [SystemControl: Bool] = [:]
    @Published private(set) var muted = false
    /// What this Mac has.
    @Published private(set) var available: [SystemControl] = SystemControl.allCases
    /// Shown when something needs a permission.
    @Published var notice = ""

    private let nightShift = BrightnessClient("CBBlueLightClient")
    private let trueTone = BrightnessClient("CBTrueToneClient")
    private let keyboard = BrightnessClient("KeyboardBrightnessClient")
    private var display: CGDirectDisplayID?
    private var keyboardID: UInt64?

    /// Read again whenever the toolbar opens, and once a second while it is open.
    func refresh(devices: Bool) {
        if devices {
            display = DisplayBrightness.display()
            keyboardID = keyboard?.keyboardID
            available = SystemControl.allCases.filter { c in
                switch c {
                case .brightness: return display != nil
                case .keyboard: return keyboardID != nil
                case .nightShift: return nightShift?.has("setEnabled:") ?? false
                case .trueTone: return (trueTone?.bool("supported") ?? false) && (trueTone?.bool("available") ?? false)
                default: return true
                }
            }
        }
        var l = levels
        let output = AudioControl.defaultOutput()
        l[.volume] = AudioControl.volume(output).map { Double($0) }
        if let id = display { l[.brightness] = DisplayBrightness.value(id) }
        if let id = keyboardID { l[.keyboard] = keyboard?.keyboardBrightness(id) }
        if l != levels { levels = l }
        let m = AudioControl.isMuted(output)
        if m != muted { muted = m }
        TogglesService.shared.refresh()
        var o: [SystemControl: Bool] = [:]
        o[.darkMode] = TogglesService.shared.isOn(.darkMode)
        o[.keepAwake] = TogglesService.shared.isOn(.keepAwake)
        if available.contains(.nightShift) { o[.nightShift] = nightShift?.nightShiftOn() }
        if available.contains(.trueTone) { o[.trueTone] = trueTone?.bool("enabled") }
        if o != on { on = o }
    }

    func setLevel(_ c: SystemControl, _ v: Double) {
        levels[c] = v
        switch c {
        case .volume:
            let output = AudioControl.defaultOutput()
            AudioControl.setVolume(output, Float(v))
            if muted && v > 0 { setMuted(false) }
        case .brightness:
            if let id = display { DisplayBrightness.set(id, v) }
        case .keyboard:
            if let id = keyboardID { keyboard?.setKeyboardBrightness(id, v) }
        default:
            break
        }
    }

    func setMuted(_ value: Bool) {
        AudioControl.setMuted(AudioControl.defaultOutput(), value)
        muted = value
    }

    func press(_ c: SystemControl) {
        notice = ""
        switch c {
        case .volume:
            setMuted(!muted)
        case .darkMode:
            TogglesService.shared.toggle(.darkMode)
            on[c] = !(on[c] ?? false)
        case .keepAwake:
            TogglesService.shared.toggle(.keepAwake)
            on[c] = TogglesService.shared.isOn(.keepAwake)
        case .nightShift:
            let next = !(on[c] ?? false)
            nightShift?.set("setEnabled:", next)
            on[c] = next
        case .trueTone:
            let next = !(on[c] ?? false)
            trueTone?.set("setEnabled:", next)
            on[c] = next
        case .screenshot:
            ScreenshotsService.shared.openScreenshotApp()
        case .color:
            ColorStore.shared.pick()
        case .emoji:
            // The system's own shortcut, so the picker belongs to the app being typed in.
            if !KeySender.send(" ", [.maskControl, .maskCommand]) { needAccess() }
        case .lock:
            lock()
        case .brightness, .keyboard, .media:
            break
        }
    }

    func media(_ key: MediaKey) {
        notice = ""
        if WindowAX.isTrusted {
            key.press()
        } else if NowPlayingService.shared.hasPlayer {
            NowPlayingService.shared.command(key.verb)
        } else {
            needAccess()
        }
    }

    func needAccess() {
        notice = "Allow LagoonDock under Accessibility to send keys to other apps."
    }

    private func lock() {
        typealias F = @convention(c) () -> Int32
        guard let h = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY),
              let p = dlsym(h, "SACLockScreenImmediate") else {
            if !KeySender.send("q", [.maskControl, .maskCommand]) { needAccess() }
            return
        }
        _ = unsafeBitCast(p, to: F.self)()
    }
}

/// The play, next and previous keys of a keyboard: they reach whatever is playing.
enum MediaKey {
    case previous, playPause, next

    var symbol: String {
        switch self {
        case .previous: return "backward.fill"
        case .playPause: return "playpause.fill"
        case .next: return "forward.fill"
        }
    }

    var help: String {
        switch self {
        case .previous: return "Previous"
        case .playPause: return "Play or pause"
        case .next: return "Next"
        }
    }

    var verb: String {
        switch self {
        case .previous: return "previous track"
        case .playPause: return "playpause"
        case .next: return "next track"
        }
    }

    /// NX_KEYTYPE_PLAY, NEXT and PREVIOUS.
    private var code: Int {
        switch self {
        case .previous: return 18
        case .playPause: return 16
        case .next: return 17
        }
    }

    func press() {
        for down in [true, false] {
            let state = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                           modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                                           timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                           data1: (code << 16) | (state << 8), data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}

/// Sends a keyboard shortcut to the active app.
@MainActor
enum KeySender {
    /// `key` is a character or one of: return, tab, delete, left, right, up, down, escape.
    /// False without Accessibility permission.
    static func send(_ key: String, _ flags: CGEventFlags, to pid: pid_t? = nil) -> Bool {
        guard WindowAX.isTrusted else { return false }
        guard let code = keyCode(key) else {
            NSSound.beep() // not on this keyboard
            return true
        }
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            event.flags = flags
            if let pid = pid { event.postToPid(pid) } else { event.post(tap: .cghidEventTap) }
        }
        return true
    }

    static func keyCode(_ key: String) -> CGKeyCode? {
        switch key {
        case "return": return CGKeyCode(kVK_Return)
        case "tab": return CGKeyCode(kVK_Tab)
        case "delete": return CGKeyCode(kVK_Delete)
        case "escape": return CGKeyCode(kVK_Escape)
        case "left": return CGKeyCode(kVK_LeftArrow)
        case "right": return CGKeyCode(kVK_RightArrow)
        case "up": return CGKeyCode(kVK_UpArrow)
        case "down": return CGKeyCode(kVK_DownArrow)
        case " ": return CGKeyCode(kVK_Space)
        default:
            let map = layout()
            // ⌘+ is typed as ⌘= where plus needs Shift.
            return map[key.lowercased()] ?? (key == "+" ? map["="] : nil)
        }
    }

    /// Which key types which character on the current keyboard layout (letters move between
    /// QWERTY, AZERTY and QWERTZ).
    private static func layout() -> [String: CGKeyCode] {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return [:] }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var map: [String: CGKeyCode] = [:]
        data.withUnsafeBytes { bytes in
            guard let keys = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            for code in 0..<51 {
                var dead: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(keys, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                            OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &chars)
                guard status == noErr, length == 1 else { continue }
                let text = String(utf16CodeUnits: chars, count: length).lowercased()
                if map[text] == nil { map[text] = CGKeyCode(code) }
            }
        }
        return map
    }
}
