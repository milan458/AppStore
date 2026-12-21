import AppKit
import ApplicationServices

/// Default commands for app-centric items: Open, New Window, Close All Windows, Hide, Quit…
/// New Window / Close All Windows use the Accessibility API (the app's own menu and window
/// close buttons) and fall back to ⌘N / ⌥⌘W.
enum AppCommands {
    /// Runs on a background queue. Returns an error message, or nil on success.
    static func perform(_ kind: AppActionKind, appPath: String, fallbackApp: NSRunningApplication?) -> String? {
        let expanded = appPath.isEmpty ? "" : ScriptRunner.expandPath(appPath)
        let running: NSRunningApplication? = expanded.isEmpty ? fallbackApp : AppTracker.runningApp(forPath: expanded)
        let url: URL? = expanded.isEmpty ? running?.bundleURL : URL(fileURLWithPath: expanded)
        let name = running?.localizedName ?? (expanded.isEmpty ? "the app" : AppInfo.displayName(forPath: expanded))
        if let r = running, r.processIdentifier == ProcessInfo.processInfo.processIdentifier, kind != .revealInFinder {
            return "Switchboard won't run app commands on itself."
        }

        switch kind {
        case .open:
            guard let u = url else { return "No app chosen." }
            return launch(u)

        case .newWindow:
            guard Permissions.accessibilityGranted else { return "New Window needs Accessibility permission." }
            guard let app = running else {
                // Launching an app normally opens its first window.
                guard let u = url else { return "No app chosen." }
                return launch(u)
            }
            AppTracker.bringToFront(app)
            if pressNewWindowMenuItem(app) { return nil }
            KeySender.waitForModifierRelease()
            KeySender.send(KeyCombo(keyCode: 45, modifiers: NSEvent.ModifierFlags.command.rawValue))
            return nil

        case .closeAllWindows:
            guard let app = running else { return nil }   // nothing open
            guard Permissions.accessibilityGranted else { return "Close All Windows needs Accessibility permission." }
            if closeAllWindows(app) > 0 { return nil }
            AppTracker.bringToFront(app)
            KeySender.waitForModifierRelease()
            KeySender.send(KeyCombo(keyCode: 13, modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue))
            return nil

        case .hide:
            guard let app = running else { return "\(name) isn't running." }
            _ = app.hide()
            return nil

        case .quit:
            guard let app = running else { return nil }
            _ = app.terminate()
            return nil

        case .forceQuit:
            guard let app = running else { return nil }
            _ = app.forceTerminate()
            return nil

        case .revealInFinder:
            guard let u = url else { return "No app chosen." }
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([u]) }
            return nil
        }
    }

    private static func launch(_ url: URL) -> String? {
        let sem = DispatchSemaphore(value: 0)
        var err: String?
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, e in
            if let e = e { err = e.localizedDescription }
            sem.signal()
        }
        _ = sem.wait(timeout: .now() + 20)
        return err
    }

    // MARK: Accessibility helpers

    static func attribute(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(el, name as CFString, &value)
        return err == .success ? value : nil
    }

    static func element(_ ref: CFTypeRef?) -> AXUIElement? {
        guard let r = ref, CFGetTypeID(r) == AXUIElementGetTypeID() else { return nil }
        return (r as! AXUIElement)
    }

    static func elements(_ ref: CFTypeRef?) -> [AXUIElement] {
        guard let arr = ref as? [AnyObject] else { return [] }
        return arr.compactMap { element($0 as CFTypeRef) }
    }

    static func string(_ el: AXUIElement, _ name: String) -> String {
        (attribute(el, name) as? String) ?? ""
    }

    static func isEnabled(_ el: AXUIElement) -> Bool {
        (attribute(el, "AXEnabled") as? Bool) ?? true
    }

    static func appElement(_ app: NSRunningApplication) -> AXUIElement {
        let el = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(el, 1.5)
        return el
    }

    /// Menu items of the app's menu bar menus (skipping the Apple menu), one level deep.
    private static func menuItems(_ app: NSRunningApplication) -> [[AXUIElement]] {
        let root = appElement(app)
        guard let bar = element(attribute(root, "AXMenuBar")) else { return [] }
        var out: [[AXUIElement]] = []
        for (i, top) in elements(attribute(bar, "AXChildren")).enumerated() where i > 0 {
            var items: [AXUIElement] = []
            for menu in elements(attribute(top, "AXChildren")) {
                items.append(contentsOf: elements(attribute(menu, "AXChildren")))
            }
            out.append(items)
        }
        return out
    }

    /// Presses "New Window" (or "New <Something> Window"), else the first-menu item bound to plain ⌘N.
    static func pressNewWindowMenuItem(_ app: NSRunningApplication) -> Bool {
        let menus = menuItems(app)
        let all = menus.flatMap { $0 }
        func press(_ el: AXUIElement) -> Bool {
            AXUIElementPerformAction(el, "AXPress" as CFString) == .success
        }
        if let exact = all.first(where: { string($0, "AXTitle").lowercased() == "new window" && isEnabled($0) }) {
            return press(exact)
        }
        if let similar = all.first(where: {
            let t = string($0, "AXTitle").lowercased()
            return t.hasPrefix("new ") && t.hasSuffix(" window") && !t.contains("private") && !t.contains("incognito") && isEnabled($0)
        }) {
            return press(similar)
        }
        // Language-independent fallback: ⌘N in the File menu (the first menu after the app menu).
        if let file = menus.dropFirst().first {
            for item in file where isEnabled(item) {
                let char = string(item, "AXMenuItemCmdChar").uppercased()
                let mods = (attribute(item, "AXMenuItemCmdModifiers") as? Int) ?? -1
                if char == "N" && mods == 0 { return press(item) }
            }
        }
        return false
    }

    /// Presses the close button of every window. Returns how many were closed.
    static func closeAllWindows(_ app: NSRunningApplication) -> Int {
        let root = appElement(app)
        var closed = 0
        for w in elements(attribute(root, "AXWindows")) {
            if let button = element(attribute(w, "AXCloseButton")), AXUIElementPerformAction(button, "AXPress" as CFString) == .success {
                closed += 1
            }
        }
        return closed
    }
}
