import Foundation
import AppKit
import ApplicationServices
import ServiceManagement
import UserNotifications

// MARK: - Frontmost app tracking

/// Remembers the last app that was active other than Switchboard, so "frontmost app" actions
/// still target the right app when triggered from Switchboard's own windows.
final class AppTracker {
    static let shared = AppTracker()
    private(set) var lastExternalApp: NSRunningApplication?
    private var observer: NSObjectProtocol?

    func start() {
        if let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalApp = f
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                self?.lastExternalApp = app
            }
        }
    }

    /// The app actions should act on.
    var targetApp: NSRunningApplication? {
        if let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            return f
        }
        return lastExternalApp
    }

    static func runningApp(forPath path: String) -> NSRunningApplication? {
        guard let bid = AppInfo.bundleID(forPath: path) else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bid).first
    }

    static func isFrontmost(_ app: NSRunningApplication) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    /// Brings an app to the front and waits (up to ~1 s) until macOS reports it frontmost.
    /// Falls back to asking Launch Services to reopen it, which also works when cooperative
    /// activation (macOS 14+) ignores `activate`. Call from a background queue.
    @discardableResult
    static func bringToFront(_ app: NSRunningApplication) -> Bool {
        if isFrontmost(app) { return true }
        if app.isHidden { _ = app.unhide() }
        _ = app.activate(options: [.activateAllWindows])
        for _ in 0..<25 {
            usleep(20_000)
            if isFrontmost(app) { return true }
        }
        if let url = app.bundleURL {
            let sem = DispatchSemaphore(value: 0)
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in sem.signal() }
            _ = sem.wait(timeout: .now() + 3)
            for _ in 0..<25 {
                usleep(20_000)
                if isFrontmost(app) { return true }
            }
        }
        return isFrontmost(app)
    }
}

// MARK: - Keyboard

enum KeySender {
    /// Waits until the user has let go of ⌘⌥⌃⇧ (e.g. the keys of the hotkey that triggered the
    /// action), so they don't merge with the synthetic keystroke. Gives up after `timeout`.
    static func waitForModifierRelease(timeout: TimeInterval = 1.5) {
        let mask: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let flags = CGEventSource.flagsState(.combinedSessionState)
            if flags.intersection(mask).isEmpty { return }
            usleep(15_000)
        }
    }

    static func send(_ combo: KeyCombo) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(combo.keyCode), keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(combo.keyCode), keyDown: false) else { return }
        down.flags = combo.cgFlags
        up.flags = combo.cgFlags
        down.post(tap: .cghidEventTap)
        usleep(12_000)
        up.post(tap: .cghidEventTap)
    }

    static func snapshot(_ pb: NSPasteboard) -> [NSPasteboardItem] {
        (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for t in item.types {
                if let d = item.data(forType: t) { copy.setData(d, forType: t) }
            }
            return copy
        }
    }

    static func restore(_ items: [NSPasteboardItem], to pb: NSPasteboard) {
        pb.clearContents()
        if !items.isEmpty { pb.writeObjects(items) }
    }

    /// Types text by placing it on the clipboard, pressing ⌘V, then restoring the clipboard.
    static func paste(_ text: String) {
        let pb = NSPasteboard.general
        var saved: [NSPasteboardItem] = []
        var ourChange = -1
        DispatchQueue.main.sync {
            ClipboardHistory.shared.suspend()
            saved = snapshot(pb)
            pb.clearContents()
            pb.setString(text, forType: .string)
            // Asks clipboard managers not to keep this passing copy.
            pb.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
            ourChange = pb.changeCount
        }
        usleep(40_000)
        send(KeyCombo(keyCode: 9, modifiers: NSEvent.ModifierFlags.command.rawValue))
        usleep(600_000)
        DispatchQueue.main.sync {
            // Only restore if nobody else changed the clipboard meanwhile.
            if pb.changeCount == ourChange { restore(saved, to: pb) }
            ClipboardHistory.shared.resume()
        }
    }

    static func copy(_ text: String) {
        DispatchQueue.main.async {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

// MARK: - Permissions

enum Permissions {
    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    static func promptAccessibility() {
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Launch at login

enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    @discardableResult
    static func set(_ on: Bool) -> String? {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

// MARK: - Notifications

final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private var requested = false

    func setUp() {
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorization() {
        requested = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func show(title: String, body: String) {
        if !requested { requestAuthorization() }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(body.prefix(400))
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req) { _ in }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

// MARK: - Keep awake

final class KeepAwake {
    static let shared = KeepAwake()
    private var process: Process?

    var isActive: Bool { process?.isRunning ?? false }

    func set(_ on: Bool) {
        if on {
            if isActive { return }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
            p.arguments = ["-di", "-w", String(ProcessInfo.processInfo.processIdentifier)]
            do {
                try p.run()
                process = p
            } catch {
                process = nil
            }
        } else {
            process?.terminate()
            process = nil
        }
    }
}

// MARK: - System toggles

enum SystemToggles {
    static func boolPref(_ key: String, domain: String, defaultValue: Bool) -> Bool {
        CFPreferencesAppSynchronize(domain as CFString)
        guard let v = CFPreferencesCopyAppValue(key as CFString, domain as CFString) else { return defaultValue }
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String {
            let l = s.lowercased()
            return l == "yes" || l == "true" || l == "1"
        }
        return defaultValue
    }

    /// Cheap state read for checkmarks; nil when unknown or expensive.
    static func currentState(_ t: SystemToggle) -> Bool? {
        switch t {
        case .darkMode:
            CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
            let v = CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String
            return v == "Dark"
        case .hiddenFiles: return boolPref("AppleShowAllFiles", domain: "com.apple.finder", defaultValue: false)
        case .desktopIcons: return boolPref("CreateDesktop", domain: "com.apple.finder", defaultValue: true)
        case .dockAutohide: return boolPref("autohide", domain: "com.apple.dock", defaultValue: false)
        case .keepAwake: return KeepAwake.shared.isActive
        default: return nil
        }
    }

    static func resolve(_ mode: ToggleMode, current: Bool) -> Bool {
        switch mode {
        case .toggle: return !current
        case .on: return true
        case .off: return false
        }
    }

    static func wifiDevice() -> String {
        let r = ScriptRunner.run(ScriptRunner.Invocation(executable: "/usr/sbin/networksetup", arguments: ["-listallhardwareports"]), timeout: 10)
        let lines = r.stdout.components(separatedBy: "\n")
        for (i, line) in lines.enumerated() where line.contains("Wi-Fi") || line.contains("AirPort") {
            if i + 1 < lines.count, lines[i + 1].hasPrefix("Device:") {
                return lines[i + 1].replacingOccurrences(of: "Device:", with: "").trimmingCharacters(in: .whitespaces)
            }
        }
        return "en0"
    }

    /// Performs the toggle. Call from a background queue. Returns an error message on failure.
    static func perform(_ t: SystemToggle, mode: ToggleMode) -> String? {
        switch t {
        case .darkMode:
            let value: String
            switch mode {
            case .toggle: value = "not dark mode"
            case .on: value = "true"
            case .off: value = "false"
            }
            let r = ScriptRunner.osascript("tell application \"System Events\" to tell appearance preferences to set dark mode to \(value)")
            return r.ok ? nil : r.errorMessage
        case .hiddenFiles:
            let newValue = resolve(mode, current: currentState(.hiddenFiles) ?? false)
            let r = ScriptRunner.shell("defaults write com.apple.finder AppleShowAllFiles -bool \(newValue ? "true" : "false") && killall Finder")
            return r.ok ? nil : r.errorMessage
        case .desktopIcons:
            let newValue = resolve(mode, current: currentState(.desktopIcons) ?? true)
            let r = ScriptRunner.shell("defaults write com.apple.finder CreateDesktop -bool \(newValue ? "true" : "false") && killall Finder")
            return r.ok ? nil : r.errorMessage
        case .dockAutohide:
            let value: String
            switch mode {
            case .toggle: value = "not autohide"
            case .on: value = "true"
            case .off: value = "false"
            }
            let r = ScriptRunner.osascript("tell application \"System Events\" to tell dock preferences to set autohide to \(value)")
            return r.ok ? nil : r.errorMessage
        case .mute:
            let src: String
            switch mode {
            case .toggle: src = "set volume output muted (not (output muted of (get volume settings)))"
            case .on: src = "set volume with output muted"
            case .off: src = "set volume without output muted"
            }
            let r = ScriptRunner.osascript(src)
            return r.ok ? nil : r.errorMessage
        case .keepAwake:
            let newValue = resolve(mode, current: KeepAwake.shared.isActive)
            DispatchQueue.main.sync { KeepAwake.shared.set(newValue) }
            return nil
        case .wifi:
            let dev = wifiDevice()
            let state = ScriptRunner.run(ScriptRunner.Invocation(executable: "/usr/sbin/networksetup", arguments: ["-getairportpower", dev]), timeout: 10)
            let isOn = state.stdout.contains(": On")
            let newValue = resolve(mode, current: isOn)
            let r = ScriptRunner.run(ScriptRunner.Invocation(executable: "/usr/sbin/networksetup", arguments: ["-setairportpower", dev, newValue ? "on" : "off"]), timeout: 15)
            return r.ok ? nil : r.errorMessage
        case .sleepDisplay:
            let r = ScriptRunner.run(ScriptRunner.Invocation(executable: "/usr/bin/pmset", arguments: ["displaysleepnow"]), timeout: 10)
            return r.ok ? nil : r.errorMessage
        case .lockScreen:
            if !Permissions.accessibilityGranted { return "Lock Screen needs Accessibility permission." }
            KeySender.send(KeyCombo(keyCode: 12, modifiers: NSEvent.ModifierFlags([.control, .command]).rawValue))
            return nil
        case .screenSaver:
            let url = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
            return nil
        case .emptyTrash:
            let r = ScriptRunner.osascript("tell application \"Finder\" to empty trash", timeout: 120)
            return r.ok ? nil : r.errorMessage
        case .restartFinder:
            _ = ScriptRunner.shell("killall Finder")
            return nil
        case .restartDock:
            _ = ScriptRunner.shell("killall Dock")
            return nil
        }
    }
}
