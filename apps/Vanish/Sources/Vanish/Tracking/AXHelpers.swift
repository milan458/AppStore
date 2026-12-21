import AppKit
import ApplicationServices

/// Private but long-stable HIServices call that maps an AX window to its CGWindowID.
/// Used by many shipping window managers (direct distribution only).
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

enum AX {
    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        if err == .success {
            return value
        }
        return nil
    }

    static func string(_ element: AXUIElement, _ name: String) -> String? {
        return attribute(element, name) as? String
    }

    static func bool(_ element: AXUIElement, _ name: String) -> Bool? {
        if let number = attribute(element, name) as? NSNumber {
            return number.boolValue
        }
        return nil
    }

    static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(element, name) else { return nil }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
        guard let value = attribute(element, name) else { return [] }
        if let array = value as? [AXUIElement] {
            return array
        }
        return []
    }

    static func point(_ element: AXUIElement, _ name: String) -> CGPoint? {
        guard let value = attribute(element, name) else { return nil }
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        if AXValueGetValue(value as! AXValue, .cgPoint, &point) {
            return point
        }
        return nil
    }

    static func size(_ element: AXUIElement, _ name: String) -> CGSize? {
        guard let value = attribute(element, name) else { return nil }
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        if AXValueGetValue(value as! AXValue, .cgSize, &size) {
            return size
        }
        return nil
    }

    /// Frame in global "flipped" coordinates (origin top-left of the primary display).
    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let origin = point(element, kAXPositionAttribute),
              let size = size(element, kAXSizeAttribute) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    static func windowID(_ element: AXUIElement) -> CGWindowID {
        var id: CGWindowID = 0
        let err = _AXUIElementGetWindow(element, &id)
        if err != .success {
            return 0
        }
        return id
    }

    static func pid(_ element: AXUIElement) -> pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        return pid
    }

    static func element(at point: CGPoint) -> AXUIElement? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.25)
        var result: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &result)
        if err == .success {
            return result
        }
        return nil
    }
}

/// Hashable wrapper so AXUIElements can key dictionaries (uses CFEqual / CFHash).
struct AXKey: Hashable {
    let element: AXUIElement

    static func == (lhs: AXKey, rhs: AXKey) -> Bool {
        return CFEqual(lhs.element, rhs.element)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(element))
    }
}

@MainActor
enum ScreenGeometry {
    /// Height used to flip between AX/CG (top-left) and Cocoa (bottom-left) global coordinates.
    static var primaryMaxY: CGFloat {
        return NSScreen.screens.first?.frame.maxY ?? 0
    }

    static func cocoaRect(fromAX rect: CGRect) -> CGRect {
        return CGRect(x: rect.minX, y: primaryMaxY - rect.maxY, width: rect.width, height: rect.height)
    }

    static func cocoaPoint(fromAX point: CGPoint) -> CGPoint {
        return CGPoint(x: point.x, y: primaryMaxY - point.y)
    }

    static func screen(for rect: CGRect) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        for screen in NSScreen.screens where screen.frame.contains(center) {
            return screen
        }
        var best: NSScreen?
        var bestArea: CGFloat = 0
        for screen in NSScreen.screens {
            let inter = screen.frame.intersection(rect)
            let area = inter.isNull ? 0 : inter.width * inter.height
            if area > bestArea {
                bestArea = area
                best = screen
            }
        }
        return best ?? NSScreen.main ?? NSScreen.screens.first
    }
}
