import AppKit

/// LagoonBar's menu bar logo: a bar with a menu under it. A template image, so macOS colors it.
enum BrandMark {
    static let menuBar: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            NSBezierPath(roundedRect: NSRect(x: 1.5, y: 2.5, width: 15, height: 4.6), xRadius: 2.3, yRadius: 2.3).fill()
            let menu = NSBezierPath(roundedRect: NSRect(x: 5, y: 9.2, width: 8, height: 6.2), xRadius: 1.8, yRadius: 1.8)
            menu.lineWidth = 1.5
            menu.stroke()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "LagoonBar"
        return img
    }()
}
