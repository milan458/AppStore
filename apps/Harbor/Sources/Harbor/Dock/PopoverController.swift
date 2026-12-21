import AppKit
import SwiftUI

/// Shows one widget/folder popover at a time, anchored to a dock tile.
@MainActor
final class PopoverController: NSObject, NSPopoverDelegate {
    static let shared = PopoverController()

    private var popover: NSPopover?
    private(set) var ownerDockID: UUID?
    private var monitor: Any?

    var isShown: Bool { popover?.isShown ?? false }

    func show<V: View>(_ view: V, size: CGSize, relativeTo rect: NSRect, of anchor: NSView,
                       edge: NSRectEdge, ownerDockID: UUID?, activate: Bool) {
        close()
        let p = NSPopover()
        p.behavior = .transient
        p.animates = true
        let root = view
            .frame(width: size.width, height: size.height)
        let host = NSHostingController(rootView: root)
        p.contentViewController = host
        p.contentSize = NSSize(width: size.width, height: size.height)
        p.delegate = self
        if activate {
            NSApp.activate()
        }
        p.show(relativeTo: rect, of: anchor, preferredEdge: edge)
        popover = p
        self.ownerDockID = ownerDockID
        // Close when the user clicks in another app (transient popovers only see our own clicks).
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            DispatchQueue.main.async {
                PopoverController.shared.close()
            }
        }
    }

    /// v1.2: keeps the open popover above a dock that sits above the menu bar.
    func raise(above level: NSWindow.Level) {
        guard let window = popover?.contentViewController?.view.window else { return }
        if window.level.rawValue <= level.rawValue {
            window.level = NSWindow.Level(rawValue: level.rawValue + 1)
        }
    }

    func close() {
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        // Detach first so the old popover's delayed didClose can't clear a newer one.
        popover?.delegate = nil
        popover?.performClose(nil)
        popover = nil
        ownerDockID = nil
    }

    func popoverDidClose(_ notification: Notification) {
        guard let closed = notification.object as? NSPopover, closed === popover else { return }
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        popover = nil
        ownerDockID = nil
    }
}
