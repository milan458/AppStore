import AppKit
import Combine
import SwiftUI

// v1.14: pulling a widget out of the dock. It stretches a neck of water, breaks free in drops that
// ripple the dock where they land, and stays on the desktop as a small piece of the dock. The dock
// keeps its own copy. Dragged back to a dock, it sinks in again.

/// A window that holds one widget on the desktop.
final class PulledPanel: NSPanel {
    let cardID: UUID

    init(cardID: UUID) {
        self.cardID = cardID
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        sharingType = ScreenPrivacy.sharing
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    // Text fields in a widget's panel work without switching to LagoonDock.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class PulledCardModel: ObservableObject {
    @Published var card: FloatingWidget
    @Published var config = DockConfig()
    @Published var skin = PanelSkin(theme: .darkGlass)
    let motion = PulledCardMotion()

    init(card: FloatingWidget) { self.card = card }
}

/// What changes with every frame, apart from the rest so the widget itself isn't made again each time.
@MainActor
final class PulledCardMotion: ObservableObject {
    @Published private(set) var scale = CGSize(width: 1, height: 1)
    @Published private(set) var opacity: Double = 1
    /// Off while the water draws the widget's body.
    @Published private(set) var dry = true

    func set(scale: CGSize? = nil, opacity: Double? = nil, dry: Bool? = nil) {
        if let scale = scale, scale != self.scale { self.scale = scale }
        if let opacity = opacity, opacity != self.opacity { self.opacity = opacity }
        if let dry = dry, dry != self.dry { self.dry = dry }
    }
}

private struct PulledScale: ViewModifier {
    @ObservedObject var motion: PulledCardMotion
    func body(content: Content) -> some View { content.scaleEffect(x: motion.scale.width, y: motion.scale.height) }
}

private struct PulledFade: ViewModifier {
    @ObservedObject var motion: PulledCardMotion
    let isBody: Bool
    func body(content: Content) -> some View { content.opacity(isBody ? (motion.dry ? 1 : 0) : motion.opacity) }
}

enum PulledSize {
    static let tile: CGFloat = 72
    static let pad: CGFloat = 9
    /// Room around the widget in its window, for its shadow and its stretching.
    static let margin: CGFloat = 40
    /// The part of an open panel that moves it, like a title bar.
    static let handle: CGFloat = 44

    static func size(_ card: FloatingWidget) -> CGSize {
        if card.expanded { return card.item.widget.popoverSize }
        let span = CGFloat(card.item.widgetSpan)
        return CGSize(width: tile * span + 6 * (span - 1) + pad * 2, height: tile + pad * 2)
    }

    static func radius(_ card: FloatingWidget) -> CGFloat { card.expanded ? 20 : 27 }
}

struct PulledCardView: View {
    @ObservedObject var model: PulledCardModel
    @ObservedObject var fit = PanelFit.shared

    var body: some View {
        let card = model.card
        let size = PulledSize.size(card)
        let shape = RoundedRectangle(cornerRadius: PulledSize.radius(card), style: .continuous)
        ZStack {
            background(shape).modifier(PulledFade(motion: model.motion, isBody: true))
            Group {
                if card.expanded {
                    WidgetDetailView(kind: card.item.widget)
                        .frame(width: size.width, height: size.height, alignment: .top)
                        .clipShape(shape)
                } else {
                    WidgetTile(item: card.item, tile: PulledSize.tile, vertical: false)
                        .frame(width: size.width - PulledSize.pad * 2, height: PulledSize.tile)
                        .contentShape(Rectangle())
                        .onTapGesture { PulledWidgets.shared.click(card.id) }
                }
            }
            .modifier(PulledFade(motion: model.motion, isBody: false))
        }
        .frame(width: size.width, height: size.height)
        .contextMenu { menu(card) }
        .modifier(PulledScale(motion: model.motion))
        .padding(PulledSize.margin)
        .monospacedDigit()
        .environment(\.dockLook, model.config.look)
        .environment(\.panelTheme, model.skin.theme)
        .environment(\.colorScheme, card.expanded ? model.skin.colorScheme : model.config.colorScheme(HarborStore.shared.state.widgets.theme))
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func background(_ shape: RoundedRectangle) -> some View {
        ZStack {
            if let cover = model.skin.cover, #available(macOS 26, *) {
                Color.clear.glassEffect(.clear, in: shape).environment(\.colorScheme, .light)
                shape.fill(model.skin.background.opacity(cover))
            } else {
                shape.fill(model.skin.background)
                    .shadow(color: Color.black.opacity(0.3), radius: 11, y: 4)
            }
            shape.strokeBorder(model.skin.border, lineWidth: 1)
        }
    }

    @ViewBuilder
    private func menu(_ card: FloatingWidget) -> some View {
        let all = PulledWidgets.shared
        let kind = card.item.widget
        Button(card.expanded ? "Show the Small Widget" : "Show the Whole Panel") { all.toggleExpanded(card.id) }
        if !card.expanded {
            Menu("Size") {
                ForEach(WidgetSize.allCases) { size in
                    Toggle(size.title, isOn: Binding(get: { card.item.widgetSize == size },
                                                     set: { on in if on { all.change(card.id) { $0.item.widgetSize = size } } }))
                }
            }
            let styles = kind.styleOptions(for: card.item.widgetSize)
            if !styles.isEmpty {
                Menu("Style") {
                    ForEach(styles) { option in
                        Toggle(option.title, isOn: Binding(
                            get: { kind.styleInUse(card.item.widgetStyle, size: card.item.widgetSize, look: WidgetActions.look(card.dockID)) == option.id },
                            set: { on in if on { all.change(card.id) { $0.item.widgetStyle = option.id } } }))
                    }
                }
            }
        }
        Divider()
        Toggle("Keep in Front of Windows", isOn: Binding(get: { card.above }, set: { on in all.change(card.id) { $0.above = on } }))
        Button("Put Back in the Dock") { all.putBack(card.id) }
    }
}

// MARK: - The water on screen

@MainActor
final class WaterStageModel: ObservableObject {
    @Published var path = Path()
    @Published var shore = WaterShore(side: .bottom, band: .zero, radius: 0)
    @Published var skin = PanelSkin(theme: .darkGlass)
}

struct WaterStageView: View {
    @ObservedObject var model: WaterStageModel

    var body: some View {
        let region = model.path.isEmpty ? CGRect(x: 0, y: 0, width: 1, height: 1) : model.path.boundingRect.insetBy(dx: -4, dy: -4)
        let shift = CGAffineTransform(translationX: -region.minX, y: -region.minY)
        let outline = model.path.applying(shift)
        // The dock's tiles are in its own window underneath, so the band itself stays clear.
        let hole = RoundedRectangle(cornerRadius: max(0, model.shore.radius - 2), style: .continuous)
            .path(in: model.shore.band.insetBy(dx: 2, dy: 2)).applying(shift)
        let open = Path(CGRect(origin: .zero, size: region.size)).subtracting(hole)
        ZStack(alignment: .topLeading) {
            Color.clear
            ZStack(alignment: .topLeading) {
                if let cover = model.skin.cover, #available(macOS 26, *) {
                    Color.clear.glassEffect(.clear, in: OutlineShape(path: outline)).environment(\.colorScheme, .light)
                    outline.fill(model.skin.background.opacity(cover))
                } else {
                    outline.fill(model.skin.background)
                }
                outline.stroke(model.skin.border, lineWidth: 1)
            }
            .frame(width: region.width, height: region.height, alignment: .topLeading)
            .mask(alignment: .topLeading) { open.fill(Color.black) }
            .offset(x: region.minX, y: region.minY)
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

/// The dock's tiles bob on its surface while something is falling into it.
@MainActor
final class DockWater: ObservableObject {
    @Published var heights: [CGFloat] = []

    /// Only when a tile would really move.
    func show(_ new: [CGFloat]) {
        if new.count == heights.count, !zip(new, heights).contains(where: { abs($0 - $1) > 0.15 }) { return }
        heights = new
    }

    func lift(at t: CGFloat) -> (rise: CGFloat, tilt: CGFloat) {
        guard heights.count > 8 else { return (0, 0) }
        let n = heights.count
        let i = min(n - 2, max(1, Int((t * CGFloat(n - 1)).rounded())))
        return (heights[i] * 0.42, (heights[max(1, i - 3)] - heights[min(n - 2, i + 3)]) * 0.16)
    }
}

struct WaterBob: ViewModifier {
    @ObservedObject var water: DockWater
    /// Where the tile is along the dock, from 0 to 1.
    let place: CGFloat
    let side: AnchorSide

    func body(content: Content) -> some View {
        let (rise, tilt) = water.lift(at: place)
        content
            .rotationEffect(.degrees(Double(side == .top || side == .left ? -tilt : tilt)))
            .offset(x: side == .left ? rise : (side == .right ? -rise : 0), y: side == .bottom ? -rise : (side == .top ? rise : 0))
    }
}

// MARK: - Pulling

@MainActor
final class PulledWidgets {
    static let shared = PulledWidgets()

    @MainActor
    private final class Card {
        let model: PulledCardModel
        let panel: PulledPanel
        /// Its middle, from the display's top left.
        var center = CGPoint.zero

        init(_ card: FloatingWidget) {
            model = PulledCardModel(card: card)
            panel = PulledPanel(cardID: card.id)
            let host = FirstMouseHostingView(rootView: PulledCardView(model: model))
            host.sizingOptions = []
            host.safeAreaRegions = []
            panel.contentView = host
        }
    }

    /// The one being moved.
    private struct Hold {
        var id: UUID
        /// From the pointer to the widget's middle.
        var grip: CGSize
        /// Not saved yet: it is still coming out of the dock.
        var fresh: Bool
        var origin: CGPoint
    }

    private struct Press {
        enum Kind { case tile(DockController, DisplayItem), panel(DockController, String), card(UUID) }
        var kind: Kind
        var start: NSPoint
    }

    /// Moves the pointer by itself, for "Place on Desktop".
    private struct Guide { var from: NSPoint, to: NSPoint, t: CGFloat, seconds: CGFloat }

    private var cards: [UUID: Card] = [:]
    private var hold: Hold?
    private var press: Press?
    private var guide: Guide?
    private var water: PullWater?
    /// The widget the water is holding or drawing.
    private var wetID: UUID?
    private weak var dock: DockController?
    private var display = NSRect.zero
    private var stage: DockFlyoutPanel?
    private let stageModel = WaterStageModel()
    private lazy var ticker = FrameTicker { [weak self] dt in self?.advance(dt) }
    private var monitor: Any?
    private var cancellables = Set<AnyCancellable>()

    var isActive: Bool { hold != nil || water != nil }
    func holds(_ controller: DockController) -> Bool { isActive && dock === controller }

    #if DEBUG
    var debugFrames = 0
    var debugWork: Double = 0
    var debugWater: PullWater? { water }
    func debugFrame(_ id: UUID) -> NSRect? {
        cards[id].map { $0.panel.frame.insetBy(dx: PulledSize.margin, dy: PulledSize.margin) }
    }
    var debugCount: Int { cards.count }
    /// Really on screen, not just saved.
    func debugSeen(_ id: UUID) -> Bool { cards[id].map { $0.panel.isVisible && $0.panel.occlusionState.contains(.visible) && $0.model.motion.dry && $0.model.motion.opacity == 1 } ?? false }
    func debugLevel(_ id: UUID) -> Int { cards[id]?.panel.level.rawValue ?? 0 }
    #endif

    private var wantsWater: Bool { HarborStore.shared.settings.waterEffect && !HarborMotion.reduced }

    // MARK: Keeping the widgets on the desktop

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { event in
            var result: NSEvent? = event
            MainActor.assumeIsolated { result = PulledWidgets.shared.handle(event) }
            return result
        }
        HarborStore.shared.$state
            .map { [$0.floating.hashValueForChanges, $0.widgets.theme.rawValue] }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &cancellables)
    }

    /// Also called whenever the docks change: colours, displays, light and dark.
    func sync() {
        let store = HarborStore.shared
        let hidden = store.settings.docksHidden || !LicenseCenter.shared.isUnlocked
        let wanted = hidden ? [] : store.state.floating.filter { $0.item.kind == .widget }
        for (id, card) in cards where !wanted.contains(where: { $0.id == id }) {
            if (hold?.id == id && hold?.fresh == true) || wetID == id { continue }
            card.panel.orderOut(nil)
            card.panel.close()
            cards[id] = nil
        }
        for saved in wanted {
            guard let screen = NSScreen.screens.first(where: { $0.harborID == saved.displayID }) ?? NSScreen.screens.first else { continue }
            let card = cards[saved.id] ?? Card(saved)
            cards[saved.id] = card
            if card.model.card != saved { card.model.card = saved }
            dress(card)
            guard hold?.id != saved.id, wetID != saved.id else { continue }
            card.center = PulledWidgets.fit(CGPoint(x: saved.x, y: saved.y), PulledSize.size(saved), screen)
            settle(card, on: screen.frame)
            if !card.panel.isVisible { card.panel.orderFrontRegardless() }
        }
    }

    /// The colours of the dock it came from.
    private func dress(_ card: Card) {
        let docks = HarborStore.shared.state.docks
        let config = (docks.first { $0.id == card.model.card.dockID } ?? docks.first ?? DockConfig()).resolved(dark: SystemLook.isDark)
        let skin = config.panelSkin(HarborStore.shared.state.widgets.theme)
        if card.model.config != config { card.model.config = config }
        card.model.skin = skin
        card.panel.appearance = HarborTheme.appearance(skin.theme)
    }

    private static func fit(_ p: CGPoint, _ size: CGSize, _ screen: NSScreen) -> CGPoint {
        let w = screen.frame.width, h = screen.frame.height
        let top = screen.frame.maxY - screen.visibleFrame.maxY + 6
        return CGPoint(x: min(max(p.x, size.width / 2 + 6), max(size.width / 2 + 6, w - size.width / 2 - 6)),
                       y: min(max(p.y, top + size.height / 2), max(top + size.height / 2, h - size.height / 2 - 6)))
    }

    private func settle(_ card: Card, on frame: NSRect) {
        card.model.motion.set(scale: CGSize(width: 1, height: 1), opacity: 1, dry: true)
        let level: NSWindow.Level = card.model.card.above ? .floating
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        if card.panel.level != level { card.panel.level = level }
        place(card, on: frame)
    }

    private func place(_ card: Card, on frame: NSRect) {
        let size = PulledSize.size(card.model.card)
        let m = PulledSize.margin
        let rect = NSRect(x: frame.minX + card.center.x - size.width / 2 - m, y: frame.maxY - card.center.y - size.height / 2 - m,
                          width: size.width + m * 2, height: size.height + m * 2)
        if card.panel.frame.size != rect.size { card.panel.setFrame(rect, display: true) } else { card.panel.setFrameOrigin(rect.origin) }
    }

    func change(_ id: UUID, _ edit: (inout FloatingWidget) -> Void) {
        guard let i = HarborStore.shared.state.floating.firstIndex(where: { $0.id == id }) else { return }
        edit(&HarborStore.shared.state.floating[i])
    }

    func click(_ id: UUID) {
        guard let card = cards[id]?.model.card, hold == nil else { return }
        // The same as in the dock: a click on Drink Water logs a glass.
        if card.item.widget == .water { WaterStore.shared.add(1) } else { toggleExpanded(id) }
    }

    /// Grows and shrinks from its top edge.
    func toggleExpanded(_ id: UUID) {
        change(id) { card in
            let before = PulledSize.size(card).height
            card.expanded.toggle()
            card.y += Double((PulledSize.size(card).height - before) / 2)
        }
    }

    /// An open Agents panel keeps its top edge where it is.
    func agentsGrew(by amount: CGFloat) {
        let open = HarborStore.shared.state.floating.filter { $0.expanded && $0.item.widget == .agents }
        for saved in open { change(saved.id) { $0.y += Double(amount / 2) } }
    }

    func putBack(_ id: UUID) {
        guard hold == nil, let card = cards[id] else { return }
        finishWater()
        let near = controllers(on: screen(of: card)).filter { $0.dockID == card.model.card.dockID }.first ?? controllers(on: screen(of: card)).first
        guard wantsWater, let controller = near, let screen = screen(of: card), let shore = shore(of: controller, on: screen.frame) else {
            HarborStore.shared.state.floating.removeAll { $0.id == id }
            return
        }
        fill(controller, shore: shore, on: screen.frame)
        water?.put(body(of: card, shore: shore, controller: controller))
        water?.sink()
        wetID = id
        raise(card)
        HarborStore.shared.state.floating.removeAll { $0.id == id }
        run()
    }

    // MARK: The pointer

    private func handle(_ event: NSEvent) -> NSEvent? {
        let mouse = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown:
            press = event.window.flatMap { found($0, mouse) }
            return event
        case .leftMouseDragged:
            if hold != nil {
                if guide == nil { move(to: mouse) }
                return nil
            }
            guard let p = press else { return event }
            let dx = mouse.x - p.start.x, dy = mouse.y - p.start.y
            guard hypot(dx, dy) > 7 else { return nil }
            press = nil
            switch p.kind {
            case .tile(let controller, let item):
                // Out of the dock pulls; along it still changes the order.
                let side = controller.model.metrics.anchor
                let out = side == .bottom ? dy : (side == .top ? -dy : (side == .left ? dx : -dx))
                guard out > 0.8 * abs(side.isVertical ? dy : dx) else { return event }
                grab(item, from: controller, at: p.start, panel: nil)
            case .panel(let controller, let id):
                guard let item = controller.model.items.first(where: { $0.id == id }) else { return event }
                grab(item, from: controller, at: p.start, panel: DockFlyout.shared.frame)
            case .card(let id):
                lift(id, at: p.start)
            }
            guard hold != nil else { return event }
            move(to: mouse)
            return nil
        case .leftMouseUp:
            press = nil
            guard hold != nil, guide == nil else { return event }
            move(to: mouse)
            drop()
            // The tile under the pointer must not take this for a click.
            return NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -5000, y: -5000), modifierFlags: event.modifierFlags,
                                      timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil,
                                      eventNumber: event.eventNumber, clickCount: 1, pressure: 0)
        default:
            return event
        }
    }

    /// Called ~30 times a second: the window the drag began in may be gone, and its events with it.
    func tick(mouse: NSPoint) {
        guard hold != nil, guide == nil else { return }
        #if DEBUG
        if DockManager.debugMouse != nil { return }
        #endif
        move(to: mouse)
        if NSEvent.pressedMouseButtons & 1 == 0 { drop() }
    }

    private func found(_ window: NSWindow, _ mouse: NSPoint) -> Press? {
        guard hold == nil else { return nil }
        if let window = window as? PulledPanel, let card = cards[window.cardID] {
            let r = window.frame.insetBy(dx: PulledSize.margin, dy: PulledSize.margin)
            guard r.contains(mouse), !card.model.card.expanded || mouse.y > r.maxY - PulledSize.handle else { return nil }
            return Press(kind: .card(window.cardID), start: mouse)
        }
        if window is DockPanel, let controller = DockManager.shared.allControllers.first(where: { $0.panel === window }) {
            guard let item = controller.model.items.first(where: { controller.screenRect(forItem: $0.id)?.contains(mouse) == true }),
                  item.item.kind == .widget, !item.isPlaceholder, !item.isAddWidget else { return nil }
            return Press(kind: .tile(controller, item), start: mouse)
        }
        let flyout = DockFlyout.shared
        if window is DockFlyoutPanel, flyout.showsWidget, let owner = flyout.owner,
           flyout.frame.contains(mouse), mouse.y > flyout.frame.maxY - PulledSize.handle {
            return Press(kind: .panel(owner, flyout.itemID), start: mouse)
        }
        return nil
    }

    // MARK: Out of the dock

    /// `panel` is the frame of the open panel, when that is what is being pulled.
    func grab(_ item: DisplayItem, from controller: DockController, at mouse: NSPoint, panel: NSRect?) {
        guard hold == nil, let tile = controller.screenRect(forItem: item.id),
              let screen = NSScreen.screens.first(where: { $0.harborID == controller.screenID }) else { return }
        finishWater()
        let frame = screen.frame
        var saved = FloatingWidget(item: item.item, dockID: controller.dockID, displayID: controller.screenID, x: 0, y: 0)
        saved.expanded = panel != nil
        let card = Card(saved)
        cards[saved.id] = card
        dress(card)
        let from = panel ?? tile
        card.center = CGPoint(x: from.midX - frame.minX, y: frame.maxY - from.midY)
        let p = local(mouse, frame)
        hold = Hold(id: saved.id, grip: CGSize(width: card.center.x - p.x, height: card.center.y - p.y), fresh: true, origin: card.center)
        display = frame
        dock = controller
        // At once: a panel still flowing back would let go of the dock's surface in the middle of this.
        if panel == nil {
            PopoverController.shared.close()
            DockFlyout.shared.vanish()
        }
        if wantsWater, let shore = shore(of: controller, on: frame) {
            fill(controller, shore: shore, on: frame)
            var b = body(of: card, shore: shore, controller: controller)
            let t = shore.turned(tile.size)
            b.small = CGSize(width: t.width / 2, height: t.height / 2)
            b.rootA = shore.inward(CGPoint(x: tile.midX - frame.minX, y: frame.maxY - tile.midY)).x
            b.grown = panel == nil ? 0 : 1
            b.joined = true
            water?.put(b)
            wetID = saved.id
            card.model.motion.set(opacity: panel == nil ? 0 : 1, dry: false)
        } else {
            card.model.motion.set(opacity: 0.9)
        }
        raise(card)
        draw()
        card.panel.orderFrontRegardless()
        run()
        guard panel != nil else { return }
        // The open panel goes once its copy is on screen in the same place, so nothing blinks.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self, weak controller] in
            PopoverController.shared.close()
            DockFlyout.shared.vanish()
            guard let self = self, let controller = controller else { return }
            controller.model.flyoutJoined = self.water != nil && self.dock === controller
        }
    }

    /// Picks up a widget that is already on the desktop.
    private func lift(_ id: UUID, at mouse: NSPoint) {
        guard let card = cards[id], let screen = screen(of: card) else { return }
        finishWater()
        display = screen.frame
        let p = local(mouse, display)
        hold = Hold(id: id, grip: CGSize(width: card.center.x - p.x, height: card.center.y - p.y), fresh: false, origin: card.center)
        raise(card)
    }

    func move(to mouse: NSPoint) {
        guard let h = hold, let card = cards[h.id] else { return }
        // Onto another display.
        if !display.contains(mouse), let next = NSScreen.screens.first(where: { $0.frame.contains(mouse) }), water?.body?.joined != true {
            card.center.x += display.minX - next.frame.minX
            card.center.y += next.frame.maxY - display.maxY
            finishWater()
            display = next.frame
        }
        let p = local(mouse, display)
        let target = CGPoint(x: p.x + h.grip.width, y: p.y + h.grip.height)
        if water?.body?.joined == false, let other = nearest(to: card, within: 130), other !== dock { finishWater() }
        if water != nil && wetID == h.id, let shore = water?.shore {
            water?.pull(to: shore.inward(target))
            run()
            return
        }
        card.center = target
        place(card, on: display)
        // Near a dock the water reaches for it.
        guard wantsWater, let near = nearest(to: card, within: 130), let shore = shore(of: near, on: display) else { return }
        if dock !== near { finishWater() }
        if water == nil { fill(near, shore: shore, on: display) }
        var b = body(of: card, shore: shore, controller: near)
        b.held = true
        water?.put(b)
        water?.pull(to: shore.inward(target))
        wetID = h.id
        run()
    }

    func drop() {
        guard let h = hold, let card = cards[h.id] else { return }
        hold = nil
        guide = nil
        guard let screen = NSScreen.screens.first(where: { $0.frame == display }) ?? NSScreen.screens.first else { return }
        let size = PulledSize.size(card.model.card)
        if wetID == h.id, let shore = water?.shore, let b = water?.body {
            let aim = shore.outward(CGPoint(x: b.ta, y: b.to))
            let rest = PulledWidgets.fit(aim, size, screen)
            if water?.release(settleAt: shore.inward(rest)) == true {
                save(card, at: rest, on: screen)
            } else {
                HarborStore.shared.state.floating.removeAll { $0.id == h.id }
            }
            run()
            return
        }
        if near(card, PullWater.catchZone) {
            HarborStore.shared.state.floating.removeAll { $0.id == h.id }
            if h.fresh { sync() }
            return
        }
        card.center = PulledWidgets.fit(card.center, size, screen)
        settle(card, on: screen.frame)
        save(card, at: card.center, on: screen)
    }

    /// "Place on Desktop": the same pull, without a hand on it.
    func placeOnDesktop(_ item: DisplayItem, from controller: DockController?) {
        guard hold == nil, let controller = controller, let tile = controller.screenRect(forItem: item.id),
              let screen = NSScreen.screens.first(where: { $0.harborID == controller.screenID }) else { return }
        let start = NSPoint(x: tile.midX, y: tile.midY)
        grab(item, from: controller, at: start, panel: nil)
        let area = screen.visibleFrame
        // Each one a little further along, so they don't pile up.
        let n = CGFloat(HarborStore.shared.state.floating.count % 5)
        var end = NSPoint(x: area.midX + (n - 2) * 130, y: area.midY + 40)
        if controller.model.metrics.anchor.isVertical { end = NSPoint(x: area.midX, y: area.midY + (2 - n) * 110) }
        guard wantsWater else {
            move(to: end)
            drop()
            return
        }
        guide = Guide(from: start, to: end, t: 0, seconds: 1.9)
        run()
    }

    private func save(_ card: Card, at p: CGPoint, on screen: NSScreen) {
        var saved = card.model.card
        saved.x = Double(p.x)
        saved.y = Double(p.y)
        saved.displayID = screen.harborID
        card.model.card = saved
        let store = HarborStore.shared
        if let i = store.state.floating.firstIndex(where: { $0.id == saved.id }) {
            store.state.floating[i] = saved
        } else {
            store.state.floating.append(saved)
        }
    }

    // MARK: Water

    private func fill(_ controller: DockController, shore: WaterShore, on frame: NSRect) {
        dock = controller
        display = frame
        water = PullWater(shore: shore, display: frame.size)
        stageModel.shore = shore
        stageModel.skin = controller.model.config.panelSkin(HarborStore.shared.state.widgets.theme)
        let panel = stage ?? makeStage()
        stage = panel
        panel.collectionBehavior = controller.panel.collectionBehavior
        panel.level = NSWindow.Level(rawValue: max(controller.panel.level.rawValue, NSWindow.Level.floating.rawValue) + 1)
        panel.setFrame(frame, display: false)
        controller.model.flyoutJoined = true
        draw()
        panel.orderFrontRegardless()
    }

    private func makeStage() -> DockFlyoutPanel {
        let p = DockFlyoutPanel()
        let host = NSHostingView(rootView: WaterStageView(model: stageModel))
        host.sizingOptions = []
        host.safeAreaRegions = []
        p.contentView = host
        return p
    }

    /// Everything still in the water ends up where it was going.
    private func finishWater() {
        guard water != nil else { return }
        let id = wetID
        water = nil
        wetID = nil
        stage?.orderOut(nil)
        stageModel.path = Path()
        dock?.model.water.heights = []
        dock?.model.flyoutJoined = false
        ticker.stop()
        guard let id = id, hold?.id != id else {
            if let id = id { cards[id]?.model.motion.set(scale: CGSize(width: 1, height: 1), opacity: 1, dry: true) }
            return
        }
        sync()
    }

    private func run() {
        if let view = stage?.contentView, water != nil { ticker.start(in: view) }
    }

    private func advance(_ dt: CGFloat) {
        #if DEBUG
        let began = CACurrentMediaTime()
        debugFrames += 1
        defer { debugWork += CACurrentMediaTime() - began }
        #endif
        let dt = dt * CGFloat(HarborMotion.speed)
        if var g = guide {
            g.t = min(1, g.t + dt / g.seconds)
            let e = g.t < 0.5 ? 2 * g.t * g.t : 1 - 2 * (1 - g.t) * (1 - g.t)
            guide = g
            move(to: NSPoint(x: g.from.x + (g.to.x - g.from.x) * e * e, y: g.from.y + (g.to.y - g.from.y) * e))
            if g.t >= 1 { drop() }
        }
        water?.advance(dt)
        if water?.sunk == true, let id = wetID, let card = cards[id] {
            card.panel.orderOut(nil)
            card.panel.close()
            cards[id] = nil
            wetID = nil
        }
        draw()
        if hold == nil, water?.calm == true { finishWater() }
    }

    private func draw() {
        guard let water = water else { return }
        stageModel.path = water.outline()
        dock?.model.water.show(water.heights)
        guard let b = water.body, let id = wetID, let card = cards[id] else { return }
        card.center = water.shore.outward(CGPoint(x: b.a, y: b.o))
        let z = max(0.3, min(b.half.width / max(1, b.big.width), b.half.height / max(1, b.big.height)))
        let wide = z * (1 - b.q * 0.5), tall = z * (1 + b.q * 0.5)
        card.model.motion.set(scale: water.shore.side.isVertical ? CGSize(width: tall, height: wide) : CGSize(width: wide, height: tall),
                              opacity: Double(max(0, min(1, (b.grown - 0.15) / 0.4))), dry: !water.wetBody)
        place(card, on: display)
    }

    private func body(of card: Card, shore: WaterShore, controller: DockController) -> PullWater.Body {
        let size = shore.turned(PulledSize.size(card.model.card))
        let big = CGSize(width: size.width / 2, height: size.height / 2)
        let p = shore.inward(card.center)
        let tile = controller.model.metrics.tile / 2
        // Home is its own tile if the dock still has it, otherwise straight down.
        var root = CGPoint(x: min(max(p.x, shore.lo + 30), max(shore.lo + 30, shore.hi - 30)), y: -shore.depth / 2)
        if let r = controller.screenRect(forItem: card.model.card.item.id.uuidString) {
            root.x = shore.inward(CGPoint(x: r.midX - display.minX, y: display.maxY - r.midY)).x
        }
        return PullWater.Body(a: p.x, o: p.y, ta: p.x, to: p.y, small: CGSize(width: tile * big.width / max(1, big.height), height: tile),
                              big: big, radius: PulledSize.radius(card.model.card), grown: 1, joined: false,
                              rootA: root.x, rootO: root.y)
    }

    /// Docks without a bar have no surface to pull anything out of.
    private func shore(of controller: DockController, on frame: NSRect) -> WaterShore? {
        guard controller.model.config.drawsBar, !controller.isHidden, !controller.model.collapsed else { return nil }
        let r = controller.bandOnScreen
        return WaterShore(side: controller.model.metrics.anchor,
                          band: CGRect(x: r.minX - frame.minX, y: frame.maxY - r.maxY, width: r.width, height: r.height),
                          radius: min(r.height / 2, r.width / 2, controller.model.config.effectiveCornerRadius(HarborStore.shared.state.widgets.theme)))
    }

    // MARK: Around

    private func local(_ p: NSPoint, _ frame: NSRect) -> CGPoint { CGPoint(x: p.x - frame.minX, y: frame.maxY - p.y) }

    private func raise(_ card: Card) {
        let over = max(stage?.level.rawValue ?? 0, NSWindow.Level.floating.rawValue + 1)
        card.panel.level = NSWindow.Level(rawValue: over + 1)
    }

    private func screen(of card: Card) -> NSScreen? {
        NSScreen.screens.first { $0.harborID == card.model.card.displayID } ?? NSScreen.screens.first
    }

    private func controllers(on screen: NSScreen?) -> [DockController] {
        DockManager.shared.allControllers.filter { $0.screenID == screen?.harborID && !$0.isHidden && !$0.model.collapsed }
    }

    private func rect(of card: Card) -> NSRect {
        let size = PulledSize.size(card.model.card)
        return NSRect(x: display.minX + card.center.x - size.width / 2, y: display.maxY - card.center.y - size.height / 2,
                      width: size.width, height: size.height)
    }

    private static func distance(_ a: NSRect, _ b: NSRect) -> CGFloat {
        hypot(max(0, a.minX - b.maxX, b.minX - a.maxX), max(0, a.minY - b.maxY, b.minY - a.maxY))
    }

    private func nearest(to card: Card, within limit: CGFloat) -> DockController? {
        let r = rect(of: card)
        return DockManager.shared.allControllers
            .filter { !$0.isHidden && !$0.model.collapsed && display.intersects($0.bandOnScreen) && $0.model.config.drawsBar }
            .map { ($0, PulledWidgets.distance(r, $0.bandOnScreen)) }
            .filter { $0.1 < limit }
            .min { $0.1 < $1.1 }?.0
    }

    private func near(_ card: Card, _ limit: CGFloat) -> Bool {
        let r = rect(of: card)
        return DockManager.shared.allControllers.contains {
            !$0.isHidden && !$0.model.collapsed && PulledWidgets.distance(r, $0.bandOnScreen) < limit
        }
    }
}

private extension Array where Element == FloatingWidget {
    /// Enough to notice any change.
    var hashValueForChanges: String {
        map { "\($0.id)|\($0.item.hashValue)|\($0.dockID)|\($0.displayID)|\($0.x)|\($0.y)|\($0.expanded)|\($0.above)" }.joined(separator: ";")
    }
}
