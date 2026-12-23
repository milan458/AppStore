import AppKit
import ApplicationServices

/// Accessibility helpers for focusing, closing and minimizing other apps' windows.
enum WindowAX {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func windows(pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return "" }
        return (value as? String) ?? ""
    }

    static func bool(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return false }
        return (value as? Bool) ?? false
    }

    static func frame(_ element: AXUIElement) -> CGRect {
        var point = CGPoint.zero
        var size = CGSize.zero
        var posValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posValue) == .success,
           let v = posValue, CFGetTypeID(v) == AXValueGetTypeID() {
            let ax = v as! AXValue
            AXValueGetValue(ax, .cgPoint, &point)
        }
        if AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
           let v = sizeValue, CFGetTypeID(v) == AXValueGetTypeID() {
            let ax = v as! AXValue
            AXValueGetValue(ax, .cgSize, &size)
        }
        return CGRect(origin: point, size: size)
    }

    /// Finds the AX window that best matches a title and frame (CG coordinates).
    /// Frame distance decides; an equal title only breaks near-ties. Returns nil rather than a wrong
    /// window when nothing is close (e.g. the window is on another Space, where AX can't see it).
    static func match(pid: pid_t, title: String, frame: CGRect) -> AXUIElement? {
        let list = windows(pid: pid)
        if list.isEmpty { return nil }
        var best: AXUIElement?
        var bestScore = Double.greatestFiniteMagnitude
        var bestDistance = Double.greatestFiniteMagnitude
        var bestTitleMatches = false
        for w in list {
            let f = self.frame(w)
            let distance = Double(abs(f.minX - frame.minX) + abs(f.minY - frame.minY) + abs(f.width - frame.width) + abs(f.height - frame.height))
            let titleMatches = !title.isEmpty && string(w, kAXTitleAttribute) == title
            let score = distance - (titleMatches ? 60 : 0)
            if score < bestScore {
                bestScore = score
                bestDistance = distance
                bestTitleMatches = titleMatches
                best = w
            }
        }
        if list.count == 1 { return best }
        if bestDistance <= 80 || bestTitleMatches { return best }
        return nil
    }

    static func focus(pid: pid_t, title: String, frame: CGRect) {
        guard isTrusted else {
            activateApp(pid: pid)
            return
        }
        let running = NSRunningApplication(processIdentifier: pid)
        if running?.isHidden == true { running?.unhide() }
        let appElement = AXUIElementCreateApplication(pid)
        guard let w = match(pid: pid, title: title, frame: frame) else {
            // Window not visible to AX (another Space): let macOS bring the app forward.
            activateApp(pid: pid)
            return
        }
        if bool(w, kAXMinimizedAttribute) {
            AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        // Making the app frontmost through AX works even though LagoonDock itself is never the active app
        // (macOS 14's cooperative activation ignores activate() calls from background apps).
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(w, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if let app = NSRunningApplication(processIdentifier: pid), !app.isActive {
                // AX didn't take: fall back to a normal activation, then raise the window again.
                _ = app.activate(options: [])
                AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            }
        }
    }

    static func activateApp(pid: pid_t) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        app.unhide()
        if let url = app.bundleURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        } else {
            _ = app.activate(options: [])
        }
    }

    static func close(pid: pid_t, title: String, frame: CGRect) {
        guard let w = match(pid: pid, title: title, frame: frame) else { return }
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(w, kAXCloseButtonAttribute as CFString, &value) == .success, let v = value {
            let button = v as! AXUIElement
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
    }

    static func minimize(pid: pid_t, title: String, frame: CGRect) {
        guard let w = match(pid: pid, title: title, frame: frame) else { return }
        AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }
}

/// Finds the macOS Dock's on-screen frame through Accessibility (AppKit coordinates).
@MainActor
enum SystemDockGeometry {
    private static var cached: NSRect?
    private static var cachedAt = Date.distantPast

    static var frame: NSRect? {
        if Date().timeIntervalSince(cachedAt) > 2 {
            cached = read()
            cachedAt = Date()
        }
        return cached
    }

    static func invalidate() {
        cachedAt = .distantPast
    }

    private static func read() -> NSRect? {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else { return nil }
        for child in children where WindowAX.string(child, kAXRoleAttribute) == "AXList" {
            let f = WindowAX.frame(child)
            guard f.width > 0, f.height > 0 else { continue }
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            return NSRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
        }
        return nil
    }
}
