import AppKit
import ApplicationServices

/// v1.8: what a dock does about a window that fills the screen (maximised, not full screen).
enum BigWindowRule: String, Codable, CaseIterable, Identifiable {
    case ignore, hideDock, shrinkWindow
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ignore: return "Stay in front of it"
        case .hideDock: return "Hide until I reach for the dock"
        case .shrinkWindow: return "Shrink it to end at the dock"
        }
    }
}

@MainActor
enum BigWindows {
    /// The tiling in macOS leaves small margins around a filled window.
    nonisolated static let tolerance: CGFloat = 20
    /// Space left between a shrunk window and the dock.
    nonisolated static let gap: CGFloat = 6

    private struct Front {
        let pid: pid_t
        let id: Int
        /// Top-left origin, like all window lists.
        let frame: CGRect
    }

    private static var tries: [Int: (count: Int, last: Date)] = [:]
    /// Windows whose app puts the size back; the dock hides for those.
    private static var stubborn = Set<Int>()

    nonisolated static func fills(_ window: CGRect, _ area: CGRect) -> Bool {
        let t = tolerance
        return window.minX <= area.minX + t && window.maxX >= area.maxX - t
            && window.minY <= area.minY + t && window.maxY >= area.maxY - t
    }

    /// The window's frame cut off before the dock's band (both top-left origin), or nil when it
    /// doesn't reach the dock or would get too small.
    nonisolated static func fitted(_ window: CGRect, band: CGRect, side: AnchorSide) -> CGRect? {
        var f = window
        switch side {
        case .bottom: f.size.height = min(f.maxY, band.minY - gap) - f.minY
        case .top:
            let top = max(f.minY, band.maxY + gap)
            f.size.height = f.maxY - top
            f.origin.y = top
        case .left:
            let left = max(f.minX, band.maxX + gap)
            f.size.width = f.maxX - left
            f.origin.x = left
        case .right: f.size.width = min(f.maxX, band.minX - gap) - f.minX
        }
        guard f != window, f.width >= 300, f.height >= 200 else { return nil }
        return f
    }

    /// Once a second, from the slow tick.
    static func update(_ controllers: [DockController], fullscreen: Set<String>) {
        let wanting = controllers.filter { $0.bigWindowRule != .ignore }
        for controller in controllers where controller.bigWindowRule == .ignore { controller.setBigWindowHidden(false) }
        guard !wanting.isEmpty else { return }
        var fronts: [String: Front] = [:]
        for id in Set(wanting.map { $0.screenID }) where !fullscreen.contains(id) {
            if let screen = NSScreen.screens.first(where: { $0.harborID == id }) { fronts[id] = front(on: screen) }
        }
        for controller in wanting {
            guard let screen = NSScreen.screens.first(where: { $0.harborID == controller.screenID }),
                  let window = fronts[controller.screenID], fills(window.frame, flipped(screen.visibleFrame)) else {
                controller.setBigWindowHidden(false)
                continue
            }
            if controller.bigWindowRule == .shrinkWindow && !stubborn.contains(window.id) {
                controller.setBigWindowHidden(false)
                shrink(window, for: controller)
            } else {
                controller.setBigWindowHidden(true)
            }
        }
    }

    private static func shrink(_ window: Front, for controller: DockController) {
        guard WindowAX.isTrusted, let target = fitted(window.frame, band: flipped(controller.bandOnScreen), side: controller.model.metrics.anchor) else {
            // Can't, or it isn't in the way.
            if !WindowAX.isTrusted { controller.setBigWindowHidden(true) }
            return
        }
        let now = Date()
        let old = tries[window.id]
        let count = (old.map { now.timeIntervalSince($0.last) < 10 ? $0.count : 0 } ?? 0) + 1
        tries[window.id] = (count, now)
        if count > 3 {
            stubborn.insert(window.id)
            return
        }
        guard let element = WindowAX.match(pid: window.pid, title: "", frame: window.frame) else { return }
        var origin = target.origin
        var size = target.size
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
        }
        if target.origin != window.frame.origin, let value = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, value)
        }
    }

    /// The frontmost ordinary window whose middle is on this screen.
    private static func front(on screen: NSScreen) -> Front? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let own = ProcessInfo.processInfo.processIdentifier
        let area = flipped(screen.frame)
        for info in list {
            guard (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict as CFDictionary),
                  rect.width >= 120, rect.height >= 80, area.contains(CGPoint(x: rect.midX, y: rect.midY)) else { continue }
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            guard alpha > 0.05, pid != own || includeOwn else { continue }
            return Front(pid: pid, id: (info[kCGWindowNumber as String] as? NSNumber)?.intValue ?? 0, frame: rect)
        }
        return nil
    }

    #if DEBUG
    /// The snapshot run tests with a window of its own.
    static var includeOwn = false
    #else
    static let includeOwn = false
    #endif

    /// Between AppKit's bottom-left and the window list's top-left origin.
    static func flipped(_ r: NSRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height)
    }
}
