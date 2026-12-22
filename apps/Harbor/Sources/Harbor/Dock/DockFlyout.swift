import AppKit
import SwiftUI

// v1.6 hover panels: a widget's panel grows out of its tile, reshapes into the next widget's
// panel as the pointer moves along the dock, and shrinks back into the tile when it leaves.

final class DockFlyoutPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        ignoresMouseEvents = true
    }

    // Text fields work without switching to Harbor.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The panel covers the display exactly, menu bar included.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// What the flyout shows. Rects have their origin at the display's top-left corner.
@MainActor
final class DockFlyoutModel: ObservableObject {
    struct Page: Identifiable {
        let id: Int
        let size: CGSize
        let view: AnyView
    }

    @Published var page: Page?
    @Published var frame: CGRect = .zero
    @Published var visible = false
    @Published var theme: HarborThemeID = .darkGlass
}

struct DockFlyoutView: View {
    @ObservedObject var model: DockFlyoutModel

    var body: some View {
        let f = model.frame
        let shape = RoundedRectangle(cornerRadius: HarborTheme.tileRadius, style: .continuous)
        ZStack(alignment: .topLeading) {
            Color.clear
            ZStack(alignment: .top) {
                Color.clear
                if let page = model.page {
                    page.view
                        .frame(width: page.size.width, height: page.size.height, alignment: .top)
                        .id(page.id)
                        // The old content clears before the new one appears, so they don't overlap.
                        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.07)),
                                                removal: .opacity.animation(.easeOut(duration: 0.09))))
                }
            }
            .frame(width: f.width, height: f.height, alignment: .top)
            .background(HarborTheme.panelBackground(model.theme))
            .clipShape(shape)
            .overlay(shape.strokeBorder(HarborTheme.panelBorder(model.theme), lineWidth: 1).allowsHitTesting(false))
            .background(shape.fill(HarborTheme.panelBackground(model.theme)).shadow(color: .black.opacity(0.35), radius: 14, y: 5))
            .opacity(model.visible ? 1 : 0)
            .offset(x: f.minX, y: f.minY)
        }
        .monospacedDigit()
        .environment(\.colorScheme, HarborTheme.colorScheme(model.theme))
        .ignoresSafeArea()
    }
}

/// Owns the one flyout. `PopoverController` stays the front door: its `isShown`, `ownerDockID`
/// and `close()` cover the flyout too, so widgets close whichever kind of panel they are in.
@MainActor
final class DockFlyout {
    static let shared = DockFlyout()

    private(set) var isOpen = false
    /// Opened with a click: stays until a click elsewhere or Esc, not until the pointer leaves.
    private(set) var pinned = false
    private(set) weak var owner: DockController?
    private(set) var itemID = ""
    private var contentKey = ""

    private var panel: DockFlyoutPanel?
    private let model = DockFlyoutModel()
    private var generation = 0
    private var pageCount = 0
    private var screenFrame = NSRect.zero
    /// The tile it grew from and the size it settles at, in screen coordinates.
    private var tileRect = NSRect.zero
    private var targetRect = NSRect.zero
    private var gap: CGFloat = 8
    private var lastInside = Date()
    private var monitors: [Any] = []

    /// How long the pointer may be away before a hover panel closes.
    private static let closeDelay: TimeInterval = 0.28

    var isHoverOpen: Bool { isOpen && !pinned }
    var ownerDockID: UUID? { isOpen ? owner?.dockID : nil }

    #if DEBUG
    var debugWindowNumber: Int { panel?.windowNumber ?? 0 }
    var debugTarget: NSRect { targetRect }
    #endif

    func isShowing(_ id: String, for controller: DockController) -> Bool {
        isOpen && owner === controller && itemID == id
    }

    /// True while the pointer is over the panel, which sits on top of the dock.
    func covers(_ mouse: NSPoint) -> Bool {
        isOpen && targetRect.contains(mouse)
    }

    // MARK: Opening

    /// `key` tells apart the different panels one tile can open (its widget, its settings).
    func open<V: View>(_ view: V, size: CGSize, itemID id: String, key: String, controller: DockController,
                       screen: NSRect, visible: NSRect, tile: NSRect, side: AnchorSide, overflow: CGFloat,
                       pin: Bool, activate: Bool) {
        if isShowing(id, for: controller) && contentKey == key {
            // A click on the tile of an open panel keeps it open; the next click closes it.
            if pin && pinned {
                PopoverController.shared.close()
            } else if pin {
                pinned = true
                takeKeyboard(activate: activate)
            }
            return
        }

        let theme = HarborStore.shared.state.widgets.theme
        let morph = isOpen && screenFrame == screen
        generation += 1
        let current = generation
        pageCount += 1

        gap = 8 + overflow
        let target = DockFlyout.place(size: size, tile: tile, side: side, gap: gap, screen: screen, visible: visible)
        owner = controller
        itemID = id
        contentKey = key
        pinned = pin
        screenFrame = screen
        tileRect = tile
        targetRect = target
        lastInside = Date()

        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.appearance = HarborTheme.appearance(theme)
        panel.collectionBehavior = controller.panel.collectionBehavior
        let level = max(controller.panel.level.rawValue, NSWindow.Level.floating.rawValue) + 1
        panel.level = NSWindow.Level(rawValue: level)
        if panel.frame != screen { panel.setFrame(screen, display: false) }

        let page = DockFlyoutModel.Page(id: pageCount, size: target.size, view: AnyView(view))
        let calm = HarborMotion.reduced
        model.theme = theme

        if morph {
            // Reduce Motion swaps at once: fading the old content would leave it out of place.
            if calm { model.page = page } else { withAnimation(DockFlyout.spring) { model.page = page } }
            move(to: target, calm: calm)
        } else {
            isOpen = true
            model.page = page
            model.visible = false
            model.frame = local(calm ? target : tile)
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.orderFrontRegardless()
            // Let the starting frame reach the screen before growing from it.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self = self, self.generation == current, self.isOpen else { return }
                    withAnimation(.easeOut(duration: 0.12)) { self.model.visible = true }
                    self.move(to: target, calm: calm)
                }
            }
        }
        installMonitors()
        PopoverController.shared.installEscapeMonitors()
        if pin { takeKeyboard(activate: activate) }
    }

    private static let spring = Animation.spring(response: 0.34, dampingFraction: 0.80)

    private func move(to target: NSRect, calm: Bool) {
        if calm {
            model.frame = local(target)
        } else {
            withAnimation(DockFlyout.spring) { model.frame = local(target) }
        }
    }

    private func takeKeyboard(activate: Bool) {
        if activate { NSApp.activate() }
        panel?.makeKeyAndOrderFront(nil)
    }

    private func makePanel() -> DockFlyoutPanel {
        let p = DockFlyoutPanel()
        let host = FirstMouseHostingView(rootView: DockFlyoutView(model: model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        p.contentView = host
        return p
    }

    private func local(_ r: NSRect) -> CGRect {
        CGRect(x: r.minX - screenFrame.minX, y: screenFrame.maxY - r.maxY, width: r.width, height: r.height)
    }

    /// Beside the tile on the dock's open side, kept on the display; the other side if there's no room.
    static func place(size: CGSize, tile: NSRect, side: AnchorSide, gap: CGFloat, screen: NSRect, visible: NSRect) -> NSRect {
        let edge: CGFloat = 8
        // Stay below the menu bar, but don't avoid the macOS Dock: Harbor's dock may be beside it.
        let area = NSRect(x: screen.minX + edge, y: screen.minY + edge, width: screen.width - edge * 2,
                          height: max(100, visible.maxY - screen.minY - edge * 2))
        var w = min(size.width, area.width)
        var h = min(size.height, area.height)
        var x: CGFloat
        var y: CGFloat
        if side.isVertical {
            let right = area.maxX - (tile.maxX + gap)
            let left = (tile.minX - gap) - area.minX
            let toRight = side == .left ? (right >= w || right >= left) : !(left >= w || left >= right)
            w = min(w, max(120, toRight ? right : left))
            x = toRight ? tile.maxX + gap : tile.minX - gap - w
            y = tile.midY - h / 2
        } else {
            let above = area.maxY - (tile.maxY + gap)
            let below = (tile.minY - gap) - area.minY
            let goUp = side == .bottom ? (above >= h || above >= below) : !(below >= h || below >= above)
            h = min(h, max(120, goUp ? above : below))
            y = goUp ? tile.maxY + gap : tile.minY - gap - h
            x = tile.midX - w / 2
        }
        x = min(max(x, area.minX), area.maxX - w)
        y = min(max(y, area.minY), area.maxY - h)
        return NSRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
    }

    // MARK: Closing

    /// Called by `PopoverController.close()`, which everything else uses.
    func dismiss() {
        guard isOpen else { return }
        isOpen = false
        pinned = false
        generation += 1
        let current = generation
        removeMonitors()
        panel?.ignoresMouseEvents = true
        let calm = HarborMotion.reduced
        withAnimation(.easeOut(duration: 0.18)) {
            model.visible = false
            if !calm { model.frame = local(tileRect) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self = self, self.generation == current else { return }
                self.panel?.orderOut(nil)
                self.model.page = nil
            }
        }
    }

    /// Called ~30 times a second by `DockManager`.
    func tick(mouse: NSPoint, now: Date) {
        guard isOpen, let panel = panel else { return }
        guard let owner = owner, !owner.isHidden else {
            PopoverController.shared.close()
            return
        }
        // Everything around the panel stays click-through.
        let over = targetRect.contains(mouse)
        if panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }
        if pinned { return }

        // The margin bridges the gap between the tile and the panel.
        let reach = targetRect.insetBy(dx: -(gap + 8), dy: -(gap + 8)).contains(mouse)
        if reach || owner.model.hoveredID == itemID || isBusy {
            lastInside = now
        } else if now.timeIntervalSince(lastInside) > DockFlyout.closeDelay {
            PopoverController.shared.close()
        }
    }

    /// Typing, dragging, or using a menu or a dialog that belongs to the panel.
    private var isBusy: Bool {
        guard let panel = panel else { return false }
        if DockManager.shared.menuOpen || NSEvent.pressedMouseButtons != 0 { return true }
        if NSApp.modalWindow != nil || !(panel.childWindows ?? []).isEmpty || panel.attachedSheet != nil { return true }
        return panel.isKeyWindow && panel.firstResponder is NSText
    }

    // MARK: Clicks elsewhere

    private func installMonitors() {
        guard monitors.isEmpty else { return }
        let downs: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: downs, handler: { _ in
            DispatchQueue.main.async { PopoverController.shared.close() }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: downs, handler: { event in
            MainActor.assumeIsolated { DockFlyout.shared.noteClick(event) }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func removeMonitors() {
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors.removeAll()
    }

    private func noteClick(_ event: NSEvent) {
        guard isOpen, let panel = panel else { return }
        var window = event.window
        while let w = window {
            if w === panel { return }
            window = w.parent
        }
        // A left click on a tile decides for itself what happens to the panel.
        if event.type == .leftMouseDown && event.window is DockPanel { return }
        PopoverController.shared.close()
    }
}
