import AppKit
import SwiftUI

/// Shows one widget/folder popover at a time, anchored to a dock tile.
@MainActor
final class PopoverController: NSObject, NSPopoverDelegate {
    static let shared = PopoverController()

    private var popover: NSPopover?
    private var popoverOwnerID: UUID?
    private var showsAgents = false
    /// The dock whose popover or hover panel is open.
    var ownerDockID: UUID? { DockFlyout.shared.ownerDockID ?? popoverOwnerID }
    private var monitor: Any?
    private var keyMonitors: [Any] = []

    /// True for a popover and for a hover panel (`DockFlyout`).
    var isShown: Bool { isPopoverShown || DockFlyout.shared.isOpen }
    var isPopoverShown: Bool { popover?.isShown ?? false }

    func show<V: View>(_ view: V, size: CGSize, relativeTo rect: NSRect, of anchor: NSView,
                       edge: NSRectEdge, ownerDockID: UUID?, activate: Bool) {
        close()
        let p = NSPopover()
        p.behavior = .transient
        p.animates = true
        // v1.3: popovers use the theme's panel colour (#16171B on Dark Glass) with a 1 px
        // hairline, tabular digits throughout, and the theme's light or dark appearance.
        let theme = HarborStore.shared.state.widgets.theme
        let agents = (view as? WidgetDetailView)?.kind == .agents
        showsAgents = agents
        let host = NSHostingController(rootView: PopoverController.themed(view, size: size, theme: theme, fits: agents))
        p.appearance = HarborTheme.appearance(theme)
        p.contentViewController = host
        p.contentSize = NSSize(width: size.width, height: size.height)
        p.delegate = self
        if activate {
            NSApp.activate()
        }
        p.show(relativeTo: rect, of: anchor, preferredEdge: edge)
        host.view.window?.sharingType = ScreenPrivacy.sharing
        popover = p
        popoverOwnerID = ownerDockID
        // Colour the popover's own frame (and its arrow) to match the content.
        if let frameView = host.view.window?.contentView?.superview {
            let backdrop = NSView(frame: frameView.bounds)
            backdrop.wantsLayer = true
            backdrop.layer?.backgroundColor = HarborTheme.panelBackgroundNS(theme).cgColor
            backdrop.autoresizingMask = [.width, .height]
            frameView.addSubview(backdrop, positioned: .below, relativeTo: frameView.subviews.first)
        }
        installEscapeMonitors()
        // Close when the user clicks in another app (transient popovers only see our own clicks).
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            DispatchQueue.main.async {
                PopoverController.shared.close()
            }
        }
    }

    /// The Agents panel has more or less in it than before.
    func fitAgents() {
        guard showsAgents, let p = popover, p.isShown else { return }
        p.contentSize = NSSize(width: PanelFit.width, height: PanelFit.shared.height)
    }

    /// The panel every popover's content sits on.
    static func themed<V: View>(_ view: V, size: CGSize, theme: HarborThemeID, fits: Bool = false) -> some View {
        view
            .monospacedDigit()
            .modifier(PanelFrame(size: size, fits: fits))
            .background(HarborTheme.panelBackground(theme))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(HarborTheme.panelBorder(theme), lineWidth: 1)
                .allowsHitTesting(false))
            .environment(\.colorScheme, HarborTheme.colorScheme(theme))
    }

    /// v1.2: keeps the open popover above a dock that sits above the menu bar.
    func raise(above level: NSWindow.Level) {
        guard let window = popover?.contentViewController?.view.window else { return }
        if window.level.rawValue <= level.rawValue {
            window.level = NSWindow.Level(rawValue: level.rawValue + 1)
        }
    }

    /// v1.3: Esc always closes the popover. The local monitor covers LagoonDock's own windows;
    /// the global one covers popovers opened without activating LagoonDock (it only receives
    /// keys when Accessibility is granted, and is harmless otherwise).
    func installEscapeMonitors() {
        removeEscapeMonitors()
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { event in
            if event.keyCode == 53 {
                let shown = MainActor.assumeIsolated { () -> Bool in
                    let controller = PopoverController.shared
                    let wasShown = controller.isShown
                    if wasShown { controller.close() }
                    return wasShown
                }
                if shown { return nil }
            }
            return event
        }) {
            keyMonitors.append(local)
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown], handler: { event in
            guard event.keyCode == 53 else { return }
            DispatchQueue.main.async {
                PopoverController.shared.close()
            }
        }) {
            keyMonitors.append(global)
        }
    }

    private func removeEscapeMonitors() {
        for m in keyMonitors { NSEvent.removeMonitor(m) }
        keyMonitors.removeAll()
    }

    func close() {
        removeEscapeMonitors()
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        // Detach first so the old popover's delayed didClose can't clear a newer one.
        popover?.delegate = nil
        popover?.performClose(nil)
        popover = nil
        popoverOwnerID = nil
        DockFlyout.shared.dismiss()
    }

    func popoverDidClose(_ notification: Notification) {
        guard let closed = notification.object as? NSPopover, closed === popover else { return }
        removeEscapeMonitors()
        if let monitor = monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        popover = nil
        popoverOwnerID = nil
    }
}

/// A panel's size: fixed, or that of the Agents panel's content.
private struct PanelFrame: ViewModifier {
    @ObservedObject private var fit = PanelFit.shared
    let size: CGSize
    let fits: Bool

    init(size: CGSize, fits: Bool) {
        self.size = size
        self.fits = fits
    }

    func body(content: Content) -> some View {
        content.frame(width: size.width, height: fits ? fit.height : size.height, alignment: .top)
    }
}
