import AppKit

/// The plain menu bar logo: three tiles over a dock, the middle one lifted, like the app icon.
enum DockMark {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let dock = NSBezierPath(roundedRect: NSRect(x: 1, y: 11.8, width: 16, height: 4.2), xRadius: 2.1, yRadius: 2.1)
            dock.lineWidth = 1.4
            dock.stroke()
            for tile in [NSPoint(x: 1.6, y: 5.9), NSPoint(x: 6.75, y: 3.7), NSPoint(x: 11.9, y: 5.9)] {
                NSBezierPath(roundedRect: NSRect(x: tile.x, y: tile.y, width: 4.5, height: 4.5), xRadius: 1.3, yRadius: 1.3).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}
