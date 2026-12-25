import AppKit
import QuartzCore
import SwiftUI

// v1.6 hover panels, v1.7 liquid: the dock's surface swells up into a widget's panel, flows into
// the next widget's panel as the pointer moves along the dock, and is drawn back in when it leaves.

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
        sharingType = ScreenPrivacy.sharing
        ignoresMouseEvents = true
    }

    // Text fields work without switching to LagoonDock.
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
    @Published var surface = LiquidState()
    @Published var visible = false
    /// The surface fades too, instead of only its content: panels that float, and Reduce Motion.
    @Published var surfaceFades = true
    @Published var skin = PanelSkin(theme: .darkGlass)
}

struct DockFlyoutView: View {
    @ObservedObject var model: DockFlyoutModel

    var body: some View {
        let f = model.surface.frame
        let region = model.surface.region
        let outline = model.surface.outline(in: region)
        ZStack(alignment: .topLeading) {
            Color.clear
            LiquidSurface(state: model.surface, skin: model.skin, region: region, path: outline)
                .opacity(model.visible || !model.surfaceFades ? 1 : 0)
            // The content rides on the panel's far edge, so it rises out of the dock with it.
            ZStack(alignment: farEdge) {
                Color.clear
                if let page = model.page {
                    FlyoutPageView(page: page)
                        .equatable()
                        .id(page.id)
                        // The old content clears before the new one appears, so they don't overlap.
                        .transition(.asymmetric(insertion: .opacity.animation(HarborMotion.ease(0.18).delay(0.07 / HarborMotion.speed)),
                                                removal: .opacity.animation(HarborMotion.ease(0.09))))
                }
            }
            .frame(width: max(1, f.width), height: max(1, f.height), alignment: farEdge)
            // Swaying content stays inside the liquid, whatever shape that has right now.
            .offset(drift)
            .mask(alignment: .topLeading) {
                outline.applying(CGAffineTransform(translationX: -f.minX, y: -f.minY)).fill(Color.black)
            }
            .opacity(model.visible ? 1 : 0)
            .offset(x: f.minX, y: f.minY)
        }
        .monospacedDigit()
        .environment(\.colorScheme, model.skin.colorScheme)
        .environment(\.panelTheme, model.skin.theme)
        .ignoresSafeArea()
    }

    /// The content follows the liquid's sway, but less than its far end does.
    private var drift: CGSize {
        let sway = model.surface.lean * 0.5
        return model.surface.side.isVertical ? CGSize(width: 0, height: sway) : CGSize(width: sway, height: 0)
    }

    private var farEdge: Alignment {
        switch model.surface.side {
        case .bottom: return .top
        case .top: return .bottom
        case .left: return .trailing
        case .right: return .leading
        }
    }
}

/// Keeps a page from being rebuilt on every frame of the panel's movement.
private struct FlyoutPageView: View, Equatable {
    let page: DockFlyoutModel.Page
    nonisolated let id: Int
    nonisolated let size: CGSize

    init(page: DockFlyoutModel.Page) {
        self.page = page
        self.id = page.id
        self.size = page.size
    }

    nonisolated static func == (a: FlyoutPageView, b: FlyoutPageView) -> Bool { a.id == b.id && a.size == b.size }

    var body: some View {
        page.view.frame(width: page.size.width, height: page.size.height, alignment: .top)
    }
}

/// Calls back once per display refresh.
@MainActor
final class FrameTicker: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private let action: (CGFloat) -> Void

    init(action: @escaping (CGFloat) -> Void) {
        self.action = action
        super.init()
    }

    func start(in view: NSView) {
        guard link == nil else { return }
        last = CACurrentMediaTime()
        let link = view.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0, now - last))
        last = now
        action(CGFloat(dt))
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
    /// Where a panel of another size would go; set while the Agents panel is open, which changes size.
    private var place: ((CGFloat) -> NSRect)?
    /// Where the panel was before it shrank away from under the pointer.
    private var held: NSRect?
    /// The dock whose surface the panel is part of; nil while it floats.
    private weak var joinedDock: DockViewModel?
    private var minX = LiquidSpring(), maxX = LiquidSpring(), minY = LiquidSpring(), maxY = LiquidSpring()
    /// Loose springs that trail the panel's movement and ring on after it stops.
    private var lean = LiquidSpring(), slosh = LiquidSpring(), belly = LiquidSpring()
    private var ripples: [LiquidRipple] = []
    private lazy var ticker = FrameTicker { [weak self] dt in self?.advance(dt) }
    private var lastInside = Date()
    private var monitors: [Any] = []

    /// How long the pointer may be away before a hover panel closes.
    private static let closeDelay: TimeInterval = 0.28

    var isHoverOpen: Bool { isOpen && !pinned }
    var ownerDockID: UUID? { isOpen ? owner?.dockID : nil }

    #if DEBUG
    var debugWindowNumber: Int { panel?.windowNumber ?? 0 }
    var debugTarget: NSRect { targetRect }
    var debugJoined: Bool { joinedDock != nil }
    #endif

    func isShowing(_ id: String, for controller: DockController) -> Bool {
        isOpen && owner === controller && itemID == id
    }

    /// Where the panel is, and whether it is a widget's own (not its settings).
    var frame: NSRect { targetRect }
    var showsWidget: Bool { isOpen && contentKey == "detail" }

    /// Gone at once, when the panel has been pulled out and is drawn by the water instead.
    func vanish() {
        generation += 1
        ticker.stop()
        panel?.orderOut(nil)
        model.page = nil
        join(nil)
    }

    /// True while the pointer is over the panel, which sits on top of the dock.
    func covers(_ mouse: NSPoint) -> Bool {
        isOpen && targetRect.contains(mouse)
    }

    // MARK: Opening

    /// `key` tells apart the different panels one tile can open (its widget, its settings).
    func open<V: View>(_ view: V, size: CGSize, itemID id: String, key: String, controller: DockController,
                       screen: NSRect, visible: NSRect, tile: NSRect, band: NSRect?, bandRadius: CGFloat,
                       side: AnchorSide, overflow: CGFloat,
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

        let skin = controller.model.config.panelSkin(HarborStore.shared.state.widgets.theme)
        generation += 1
        let current = generation
        pageCount += 1

        // Joined to the band where the panel can sit against it, floating beside it otherwise.
        var target = NSRect.zero
        var pull: CGFloat = 32
        var joins = false
        if let band = band {
            pull = min(32, max(8, (side.isVertical ? band.width : band.height) / 2 - 4))
            gap = DockFlyout.margin(of: tile, in: band, side: side)
            target = DockFlyout.place(size: size, tile: tile, side: side, gap: gap, screen: screen, visible: visible)
            target = DockFlyout.along(band, target, side: side, inset: pull + bandRadius * 0.6)
            joins = DockFlyout.touches(target, band, side: side) && screen.insetBy(dx: 7, dy: 7).contains(target)
        }
        if !joins {
            gap = 8 + overflow
            target = DockFlyout.place(size: size, tile: tile, side: side, gap: gap, screen: screen, visible: visible)
        }
        let settledGap = gap, inset = pull + bandRadius * 0.6
        place = nil
        held = nil
        if key == "detail", (view as? WidgetDetailView)?.kind == .agents {
            place = { height in
                let r = DockFlyout.place(size: CGSize(width: size.width, height: height), tile: tile, side: side, gap: settledGap, screen: screen, visible: visible)
                guard joins, let band = band else { return r }
                return DockFlyout.along(band, r, side: side, inset: inset)
            }
        }
        // Carry on from wherever the liquid is now, even if it was on its way back in.
        let morph = model.page != nil && screenFrame == screen && owner === controller
            && (joinedDock != nil) == joins && (isOpen || joins)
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
        panel.appearance = HarborTheme.appearance(skin.theme)
        panel.collectionBehavior = controller.panel.collectionBehavior
        let level = max(controller.panel.level.rawValue, NSWindow.Level.floating.rawValue) + 1
        panel.level = NSWindow.Level(rawValue: level)
        if panel.frame != screen { panel.setFrame(screen, display: false) }

        let page = DockFlyoutModel.Page(id: pageCount, size: target.size, view: AnyView(view))
        let calm = HarborMotion.reduced
        model.skin = skin

        join(joins ? controller.model : nil)
        model.surfaceFades = calm || !joins
        var surface = model.surface
        surface.band = joins ? band.map { local($0) } : nil
        surface.bandRadius = bandRadius
        surface.side = side
        surface.pull = pull
        restingPull = pull
        model.surface = surface

        if morph {
            isOpen = true
            // Reduce Motion swaps at once: fading the old content would leave it out of place.
            if calm { model.page = page } else { withAnimation(HarborMotion.ease(0.2)) { model.page = page } }
            withAnimation(HarborMotion.ease(0.12)) { model.visible = true }
            flow(to: target, opening: false, calm: calm)
        } else {
            isOpen = true
            model.page = page
            model.visible = false
            jump(to: calm ? target : seed(tile, side: side))
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.orderFrontRegardless()
            // Let the starting frame reach the screen before growing from it.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self = self, self.generation == current, self.isOpen else { return }
                    withAnimation(HarborMotion.ease(joins && !calm ? 0.2 : 0.12)) { self.model.visible = true }
                    // Not `target`: the content may have asked for another height since.
                    self.flow(to: self.targetRect, opening: true, calm: calm)
                }
            }
        }
        installMonitors()
        PopoverController.shared.installEscapeMonitors()
        if pin { takeKeyboard(activate: activate) }
    }

    /// The Agents panel has more or less in it than before.
    func fitAgents() {
        guard isOpen, let place = place, let page = model.page else { return }
        let new = place(PanelFit.shared.height)
        guard new != targetRect else { return }
        if targetRect.contains(NSEvent.mouseLocation), !new.contains(NSEvent.mouseLocation) { held = targetRect }
        targetRect = new
        model.page = DockFlyoutModel.Page(id: page.id, size: new.size, view: page.view)
        // Still waiting to open: it opens at the new size.
        guard model.visible else {
            if HarborMotion.reduced { jump(to: new) }
            return
        }
        if HarborMotion.reduced {
            jump(to: new)
            return
        }
        let r = local(new)
        minX.aim(at: r.minX, response: 0.3, damping: 1)
        maxX.aim(at: r.maxX, response: 0.3, damping: 1)
        minY.aim(at: r.minY, response: 0.3, damping: 1)
        maxY.aim(at: r.maxY, response: 0.3, damping: 1)
        if let view = panel?.contentView { ticker.start(in: view) }
    }

    // MARK: Liquid

    private var restingPull: CGFloat = 32

    /// The dock takes on the panel's colour while they are one surface.
    private func join(_ dock: DockViewModel?) {
        if let old = joinedDock, old !== dock { old.flyoutJoined = false }
        joinedDock = dock
        if let dock = dock, !dock.flyoutJoined { dock.flyoutJoined = true }
    }

    /// Where the liquid starts and ends: a sliver in the middle of the tile, deep enough inside
    /// the band that nothing shows on its surface.
    private func seed(_ tile: NSRect, side: AnchorSide) -> NSRect {
        guard joinedDock != nil else { return tile }
        return side.isVertical
            ? NSRect(x: tile.midX - 2, y: tile.minY + tile.height * 0.2, width: 4, height: tile.height * 0.6)
            : NSRect(x: tile.minX + tile.width * 0.2, y: tile.midY - 2, width: tile.width * 0.6, height: 4)
    }

    private func jump(to rect: NSRect) {
        let r = local(rect)
        minX.jump(to: r.minX)
        maxX.jump(to: r.maxX)
        minY.jump(to: r.minY)
        maxY.jump(to: r.maxY)
        lean.jump(to: 0)
        slosh.jump(to: 0)
        belly.jump(to: 0)
        ripples = []
        ticker.stop()
        publish()
    }

    private func flow(to rect: NSRect, opening: Bool, calm: Bool) {
        if calm {
            jump(to: rect)
            return
        }
        let r = local(rect)
        let vertical = model.surface.side.isVertical
        // Along the dock: rising, the column spreads after it has broken out; moving sideways,
        // the leading side runs ahead and the other one is dragged after it.
        let ahead = vertical ? r.midY > (minY.value + maxY.value) / 2 : r.midX > (minX.value + maxX.value) / 2
        let low: CGFloat = opening ? 0.50 : (ahead ? 0.52 : 0.32)
        let high: CGFloat = opening ? 0.50 : (ahead ? 0.32 : 0.52)
        let away: CGFloat = 0.42
        // The surface is disturbed a moment later, once the panel has broken through it.
        if opening { ripple(delay: 0.05) }
        if vertical {
            minY.aim(at: r.minY, response: low, damping: 0.68)
            maxY.aim(at: r.maxY, response: high, damping: 0.68)
            minX.aim(at: r.minX, response: away, damping: model.surface.side == .left ? 1 : 0.62)
            maxX.aim(at: r.maxX, response: away, damping: model.surface.side == .left ? 0.62 : 1)
        } else {
            minX.aim(at: r.minX, response: low, damping: 0.68)
            maxX.aim(at: r.maxX, response: high, damping: 0.68)
            minY.aim(at: r.minY, response: away, damping: model.surface.side == .bottom ? 0.62 : 1)
            maxY.aim(at: r.maxY, response: away, damping: model.surface.side == .bottom ? 1 : 0.62)
        }
        if let view = panel?.contentView { ticker.start(in: view) }
    }

    private func drain(to rect: NSRect) {
        let r = local(rect)
        minX.aim(at: r.minX, response: 0.28, damping: 1)
        maxX.aim(at: r.maxX, response: 0.28, damping: 1)
        minY.aim(at: r.minY, response: 0.28, damping: 1)
        maxY.aim(at: r.maxY, response: 0.28, damping: 1)
        ripple(delay: 0.17)
        if let view = panel?.contentView { ticker.start(in: view) }
    }

    private func ripple(delay: CGFloat) {
        guard joinedDock != nil else { return }
        let r = local(tileRect)
        let vertical = model.surface.side.isVertical
        ripples.append(LiquidRipple(origin: vertical ? r.midY : r.midX, start: (vertical ? r.height : r.width) * 0.3, age: -delay))
    }

    /// How fast the panel moves along the dock, and away from it.
    private var flowSpeed: (along: CGFloat, away: CGFloat) {
        switch model.surface.side {
        case .bottom: return ((minX.velocity + maxX.velocity) / 2, -minY.velocity)
        case .top: return ((minX.velocity + maxX.velocity) / 2, maxY.velocity)
        case .left: return ((minY.velocity + maxY.velocity) / 2, maxX.velocity)
        case .right: return ((minY.velocity + maxY.velocity) / 2, -minX.velocity)
        }
    }

    private func advance(_ dt: CGFloat) {
        let joined = joinedDock != nil
        var left = dt * CGFloat(HarborMotion.speed)
        while left > 0 {
            let step = min(left, 1 / 240)
            minX.step(step)
            maxX.step(step)
            minY.step(step)
            maxY.step(step)
            if joined {
                let speed = flowSpeed
                lean.aim(at: min(24, max(-24, -speed.along * 0.026)), response: 0.44, damping: 0.22)
                slosh.aim(at: min(18, max(-18, -speed.along * 0.020)), response: 0.56, damping: 0.18)
                belly.aim(at: min(20, max(-12, -speed.away * 0.009)), response: 0.38, damping: 0.2)
                lean.step(step)
                slosh.step(step)
                belly.step(step)
                for i in ripples.indices { ripples[i].age += step }
            }
            left -= step
        }
        ripples.removeAll { $0.age > LiquidRipple.life }
        if minX.settled && maxX.settled && minY.settled && maxY.settled
            && lean.settled && slosh.settled && belly.settled && ripples.isEmpty {
            lean.jump(to: 0)
            slosh.jump(to: 0)
            belly.jump(to: 0)
            minX.jump(to: minX.target)
            maxX.jump(to: maxX.target)
            minY.jump(to: minY.target)
            maxY.jump(to: maxY.target)
            ticker.stop()
        }
        publish()
    }

    private func publish() {
        var s = model.surface
        s.frame = CGRect(x: minX.value, y: minY.value, width: max(1, maxX.value - minX.value), height: max(1, maxY.value - minY.value))
        // Fast liquid clings to the dock more than still liquid does.
        let speed = abs(flowSpeed.away)
        s.lean = lean.value
        s.slosh = slosh.value
        s.belly = belly.value
        s.ripples = ripples
        s.pull = restingPull + min(34, speed * 0.014)
        // Its front is a dome that flattens out as it comes to rest.
        s.radius = 20 + (s.band == nil ? 0 : min(110, speed * 0.045))
        if s != model.surface { model.surface = s }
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
        // Stay below the menu bar, but don't avoid the macOS Dock: LagoonDock's dock may be beside it.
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

    /// From the tile's edge to the band's, on the dock's open side.
    private static func margin(of tile: NSRect, in band: NSRect, side: AnchorSide) -> CGFloat {
        switch side {
        case .bottom: return band.maxY - tile.maxY
        case .top: return tile.minY - band.minY
        case .left: return band.maxX - tile.maxX
        case .right: return tile.minX - band.minX
        }
    }

    private static func touches(_ r: NSRect, _ band: NSRect, side: AnchorSide) -> Bool {
        switch side {
        case .bottom: return abs(r.minY - band.maxY) < 1.5
        case .top: return abs(r.maxY - band.minY) < 1.5
        case .left: return abs(r.minX - band.maxX) < 1.5
        case .right: return abs(r.maxX - band.minX) < 1.5
        }
    }

    /// Keeps the panel's base on the straight part of the band when the band is long enough.
    private static func along(_ band: NSRect, _ r: NSRect, side: AnchorSide, inset: CGFloat) -> NSRect {
        var out = r
        if side.isVertical {
            guard band.height >= r.height + inset * 2 else { return r }
            out.origin.y = min(max(r.minY, band.minY + inset), band.maxY - inset - r.height).rounded()
        } else {
            guard band.width >= r.width + inset * 2 else { return r }
            out.origin.x = min(max(r.minX, band.minX + inset), band.maxX - inset - r.width).rounded()
        }
        return out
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
        withAnimation(HarborMotion.ease(model.surfaceFades ? 0.18 : 0.08)) { model.visible = false }
        if !calm { drain(to: seed(tileRect, side: model.surface.side)) }
        DispatchQueue.main.asyncAfter(deadline: .now() + (model.surfaceFades ? 0.2 : 0.95) / HarborMotion.speed) { [weak self] in
            MainActor.assumeIsolated {
                guard let self = self, self.generation == current else { return }
                self.ticker.stop()
                self.panel?.orderOut(nil)
                self.model.page = nil
                self.join(nil)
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
        if let old = held, over || !old.contains(mouse) { held = nil }
        if reach || held != nil || owner.model.hoveredID == itemID || isBusy {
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
