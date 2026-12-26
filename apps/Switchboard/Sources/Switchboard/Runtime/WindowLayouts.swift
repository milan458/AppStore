import AppKit
import ApplicationServices

/// Saves and restores the positions of other apps' windows through Accessibility.
/// Layouts describe this Mac's displays, so they live in their own file and are not synced.
final class WindowLayouts: ObservableObject {
    static let shared = WindowLayouts()

    @Published private(set) var layouts: [WindowLayout] = []
    static var fileURL: URL { ConfigStore.supportDirectory.appendingPathComponent("layouts.json") }

    private init() {
        if let d = try? Data(contentsOf: WindowLayouts.fileURL) {
            if let list = try? JSONDecoder().decode([WindowLayout].self, from: d) {
                layouts = list
            } else {
                try? FileManager.default.copyItem(at: WindowLayouts.fileURL, to: ConfigStore.supportDirectory.appendingPathComponent("layouts-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
            }
        }
    }

    func layout(named name: String) -> WindowLayout? {
        layouts.first(where: { $0.name.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespaces)) == .orderedSame })
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(layouts) { PrivateFile.write(d, to: WindowLayouts.fileURL) }
    }

    func rename(_ id: UUID, to name: String) {
        guard let i = layouts.firstIndex(where: { $0.id == id }), !name.isEmpty, layout(named: name).map({ $0.id == id }) ?? true else { return }
        layouts[i].name = name
        persist()
    }

    func delete(_ id: UUID) {
        layouts.removeAll { $0.id == id }
        persist()
    }

    /// Saves the current windows under a name, replacing a layout of the same name. Background queue.
    func save(name raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Give the layout a name." }
        if !Permissions.accessibilityGranted { return "Window layouts need Accessibility permission." }
        let displays = DispatchQueue.main.sync { WindowLayouts.currentDisplays() }
        let windows = WindowLayouts.captureWindows(displays)
        if windows.isEmpty { return "No windows found on this desktop." }
        DispatchQueue.main.sync {
            var l = WindowLayout(name: name, savedAt: Date(), displays: displays, windows: windows)
            if let i = self.layouts.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                l.id = self.layouts[i].id
                self.layouts[i] = l
            } else {
                self.layouts.append(l)
            }
            self.persist()
        }
        HUD.shared.show(symbol: "rectangle.3.group", text: "Saved “\(name)” (\(windows.count) windows)")
        return nil
    }

    /// Background queue. Returns an error message, or nil.
    func restore(name: String, opensApps: Bool) -> String? {
        if !Permissions.accessibilityGranted { return "Window layouts need Accessibility permission." }
        let (found, displays) = DispatchQueue.main.sync { (self.layout(named: name), WindowLayouts.currentDisplays()) }
        guard let layout = found else { return "There is no layout named “\(name)” on this Mac. Save one first." }
        let byApp = Dictionary(grouping: layout.windows, by: { $0.bundleID })

        if opensApps {
            var opened = false
            for id in byApp.keys where NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
                opened = true
            }
            if opened { usleep(2_500_000) }   // time for first windows to appear
        }

        var placed = 0, missing = 0
        for (bundleID, saved) in byApp {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { missing += saved.count; continue }
            let open = WindowLayouts.standardWindows(app)
            let pairs = LayoutLogic.match(saved: saved, openTitles: open.map { AppCommands.string($0, "AXTitle") })
            missing += saved.count - pairs.count
            for (i, j) in pairs {
                guard let target = LayoutLogic.target(for: saved[i], saved: layout.displays, current: displays) else { continue }
                if WindowLayouts.place(open[j], at: target, minimized: saved[i].minimized) { placed += 1 } else { missing += 1 }
            }
        }
        let gone = layout.displays.filter { d in !displays.contains { $0.key == d.key } }
        var text = "“\(layout.name)”: \(placed) windows placed"
        if missing > 0 { text += ", \(missing) not found" }
        if !gone.isEmpty { text += "\n\(gone.map { $0.name }.joined(separator: ", ")) not connected: using the main display" }
        HUD.shared.show(symbol: "rectangle.3.group", text: text, duration: gone.isEmpty ? 1.4 : 3)
        return placed == 0 ? "None of the layout’s windows are open." : nil
    }

    // MARK: Displays

    static func displayKey(_ screen: NSScreen) -> String {
        guard let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return screen.localizedName }
        if let u = CGDisplayCreateUUIDFromDisplayID(CGDirectDisplayID(n.uint32Value))?.takeRetainedValue(), let s = CFUUIDCreateString(nil, u) { return s as String }
        return String(n.uint32Value)
    }

    /// Main thread. Converts AppKit's bottom-left coordinates to Accessibility's top-left ones.
    static func currentDisplays() -> [LayoutDisplay] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        return screens.enumerated().map { i, s in
            let v = s.visibleFrame
            return LayoutDisplay(key: displayKey(s), name: s.localizedName,
                                 area: LayoutRect(x: Double(v.minX), y: Double(primary.frame.maxY - v.maxY), width: Double(v.width), height: Double(v.height)),
                                 isMain: i == 0)
        }
    }

    // MARK: Windows

    static func standardWindows(_ app: NSRunningApplication) -> [AXUIElement] {
        AppCommands.elements(AppCommands.attribute(AppCommands.appElement(app), "AXWindows")).filter {
            AppCommands.string($0, "AXSubrole") == "AXStandardWindow" && (AppCommands.attribute($0, "AXFullScreen") as? Bool) != true
        }
    }

    private static func captureWindows(_ displays: [LayoutDisplay]) -> [LayoutWindow] {
        var out: [LayoutWindow] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != getpid() {
            guard let id = app.bundleIdentifier else { continue }
            for (i, w) in standardWindows(app).enumerated() {
                guard let f = frame(w), let d = LayoutLogic.display(for: f, in: displays) else { continue }
                out.append(LayoutWindow(bundleID: id, appName: app.localizedName ?? id, title: AppCommands.string(w, "AXTitle"), index: i, frame: f,
                                        displayKey: d.key, minimized: (AppCommands.attribute(w, "AXMinimized") as? Bool) ?? false))
            }
        }
        return out
    }

    private static func axValue(_ ref: CFTypeRef?) -> AXValue? {
        guard let r = ref, CFGetTypeID(r) == AXValueGetTypeID() else { return nil }
        return (r as! AXValue)
    }

    private static func frame(_ w: AXUIElement) -> LayoutRect? {
        var p = CGPoint.zero, s = CGSize.zero
        guard let pv = axValue(AppCommands.attribute(w, "AXPosition")), AXValueGetValue(pv, .cgPoint, &p),
              let sv = axValue(AppCommands.attribute(w, "AXSize")), AXValueGetValue(sv, .cgSize, &s) else { return nil }
        return LayoutRect(x: Double(p.x), y: Double(p.y), width: Double(s.width), height: Double(s.height))
    }

    private static func place(_ w: AXUIElement, at r: LayoutRect, minimized: Bool) -> Bool {
        var p = CGPoint(x: r.x, y: r.y), s = CGSize(width: r.width, height: r.height)
        guard let pv = AXValueCreate(.cgPoint, &p), let sv = AXValueCreate(.cgSize, &s) else { return false }
        if (AppCommands.attribute(w, "AXMinimized") as? Bool) == true && !minimized {
            AXUIElementSetAttributeValue(w, "AXMinimized" as CFString, kCFBooleanFalse)
        }
        // Twice around: macOS limits a window's size to the display it is on, so it has to move first,
        // and resizing can shift it again.
        AXUIElementSetAttributeValue(w, "AXPosition" as CFString, pv)
        AXUIElementSetAttributeValue(w, "AXSize" as CFString, sv)
        let ok = AXUIElementSetAttributeValue(w, "AXPosition" as CFString, pv) == .success
        if minimized { AXUIElementSetAttributeValue(w, "AXMinimized" as CFString, kCFBooleanTrue) }
        return ok
    }
}
