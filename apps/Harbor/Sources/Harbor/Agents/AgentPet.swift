import AppKit
import Combine
import QuartzCore
import SwiftUI

// v1.19: the Agents widget is a spider in an air bubble. Given a task it comes out and roams the
// dock's edge near its widget, stops when an agent needs an answer, and goes home when the last
// task is done. There is one spider, whatever the number of tasks and displays.

/// The strip of display along the dock that the spider is drawn in. The pointer goes through it,
/// except over the spider while it has a question.
private final class PetPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless, .nonactivatingPanel],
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

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class PetView: NSView {
    let spider = CALayer()
    let rings = CALayer()
    let band = CAShapeLayer()
    let ripples: [CAShapeLayer] = (0..<10).map { _ in CAShapeLayer() }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        rings.mask = band
        for ripple in ripples {
            ripple.fillColor = nil
            ripple.strokeColor = NSColor.white.cgColor
            ripple.lineWidth = 1.5
            ripple.opacity = 0
            rings.addSublayer(ripple)
        }
        spider.magnificationFilter = .nearest
        spider.contentsGravity = .resize
        layer?.addSublayer(rings)
        layer?.addSublayer(spider)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("Agents spider")
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { MainActor.assumeIsolated { AgentPet.shared.clicked() } }
    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated { AgentPet.shared.clicked() }
        return true
    }
}

@MainActor
final class AgentPet: ObservableObject {
    static let shared = AgentPet()

    /// The bubble on the tile is empty.
    @Published private(set) var isOut = false

    private struct Ring {
        var a: CGFloat
        var speed: CGFloat, life: CGFloat, strength: CGFloat
        var t: CGFloat = 0
    }

    private var walk: PetWalk?
    private weak var dock: DockController?
    private var itemID = ""
    private var shore = WaterShore(side: .bottom, band: .zero, radius: 0)
    private var display = NSRect.zero
    /// One of its pixels, in points.
    private var cell: CGFloat = 2
    private var rings: [Ring] = []
    private var shown: PetPicture?

    private var workingIDs: Set<UUID> = []
    private var questions = 0
    /// Chats LagoonDock did not start that need an answer.
    private var chats = 0
    private var asks: Int { questions + chats }
    private var cheers: Bool { HarborStore.shared.settings.spiderTellsChats && ChatWatch.shared.wantsCheer }
    private var wakeAt: Date?

    private var panel: PetPanel?
    private let view = PetView(frame: .zero)
    private var water: PullWater?
    private var stage: DockFlyoutPanel?
    private let stageModel = WaterStageModel()
    private lazy var ticker = FrameTicker { [weak self] dt in self?.advance(dt) }
    private var cancellables = Set<AnyCancellable>()

    #if DEBUG
    var debugWalk: PetWalk? { walk }
    var debugWet: Bool { water != nil }
    var debugClicks = 0
    var debugWindow: Int { panel?.windowNumber ?? -1 }
    var debugFrames = 0
    var debugWork: Double = 0
    var debugTakesMouse: Bool { panel.map { !$0.ignoresMouseEvents } ?? false }
    /// The spider's middle on the display.
    var debugSpot: NSPoint? {
        guard let walk = walk else { return nil }
        let p = shore.outward(CGPoint(x: walk.x * cell, y: -walk.y * cell))
        return NSPoint(x: display.minX + p.x, y: display.maxY - p.y)
    }
    #endif

    func start() {
        guard cancellables.isEmpty else { return }
        AgentCenter.shared.$tasks.combineLatest(AgentCenter.shared.$questions)
            .sink { [weak self] tasks, questions in self?.follow(tasks, questions.count) }
            .store(in: &cancellables)
        AgentCenter.shared.$others.combineLatest(ChatWatch.shared.$news, CloudWatch.shared.$chats, HarborStore.shared.$state.map(\.settings.spiderTellsChats).removeDuplicates())
            .sink { [weak self] others, _, _, tells in
                // The published value changes just after this is called.
                DispatchQueue.main.async {
                    self?.chats = tells ? others.filter { $0.state == .waiting }.count + CloudWatch.shared.waiting.count + ChatWatch.shared.asking.count : 0
                }
            }
            .store(in: &cancellables)
    }

    private func follow(_ tasks: [AgentTask], _ questions: Int) {
        let now = Set(tasks.filter { $0.state == .working }.map(\.id))
        if tasks.contains(where: { $0.state == .done && workingIDs.contains($0.id) }) { walk?.celebrate = true }
        workingIDs = now
        self.questions = questions
    }

    private var want: PetWalk.Want {
        guard allowed else { return .rest }
        return asks > 0 ? .ask : (workingIDs.isEmpty && !cheers ? .rest : .work)
    }

    /// With Reduce Motion it stays in its bubble too.
    private var allowed: Bool {
        HarborStore.shared.settings.spiderComesOut && !HarborMotion.reduced && LicenseCenter.shared.isUnlocked
    }

    /// Called about 30 times a second with the docks' own clock.
    func tick(mouse: NSPoint) {
        guard var w = walk else {
            wait(mouse)
            return
        }
        guard let dock = dock else { return }
        // Only the body takes a click, only with a question, and never over the dock itself.
        let r = w.body
        let p = shore.inward(CGPoint(x: mouse.x - display.minX, y: display.maxY - mouse.y))
        let along = p.x / cell, down = -p.y / cell
        let over = w.act == .asking && down < 0 && r.contains(CGPoint(x: along, y: down)) && dock.model.hoveredID == nil
        if panel?.ignoresMouseEvents == over { panel?.ignoresMouseEvents = !over }
        w.pointer = dock.model.hoveredID == nil ? nil : along
        walk = w
    }

    private func wait(_ mouse: NSPoint) {
        guard want != .rest, let (controller, item) = findHome(mouse) else {
            wakeAt = nil
            return
        }
        // A moment to wake up. An open panel covers the way out, so it waits for that to close.
        guard let at = wakeAt else {
            wakeAt = Date().addingTimeInterval(0.75)
            return
        }
        guard Date() >= at, !isCovered(controller) else { return }
        wakeAt = nil
        comeOut(controller, item)
    }

    private func isCovered(_ controller: DockController) -> Bool {
        (PopoverController.shared.isShown && PopoverController.shared.ownerDockID == controller.dockID) || PulledWidgets.shared.holds(controller)
    }

    /// Closes the panel after a task is given or a question answered, when there is something to see.
    func clearTheWay() {
        guard walk != nil || (allowed && findHome(NSEvent.mouseLocation) != nil) else { return }
        PopoverController.shared.close()
    }

    /// The dock with an Agents widget it can stand on: the one on the pointer's display first.
    private func findHome(_ mouse: NSPoint) -> (DockController, DisplayItem)? {
        let here = NSScreen.screens.first { $0.frame.contains(mouse) }?.harborID
        let docks = DockManager.shared.allControllers.sorted {
            ($0.screenID == here ? 0 : 1, $0.dockID.uuidString + $0.screenID) < ($1.screenID == here ? 0 : 1, $1.dockID.uuidString + $1.screenID)
        }
        for controller in docks {
            guard let item = controller.model.items.first(where: { $0.item.kind == .widget && $0.item.widget == .agents }),
                  canStand(on: controller, item.id) else { continue }
            return (controller, item)
        }
        return nil
    }

    private func canStand(on controller: DockController, _ item: String) -> Bool {
        guard controller.model.config.drawsBar, !controller.isHidden, !controller.model.collapsed,
              controller.panel.isVisible, let tile = controller.screenRect(forItem: item) else { return false }
        let band = controller.bandOnScreen
        let size = AgentPet.cell(controller.model.metrics.tile)
        return max(band.width, band.height) >= PetWalk.margin * 2.4 * size && band.contains(NSPoint(x: tile.midX, y: tile.midY))
    }

    /// It grows with the dock's tiles, in half points so its pixels stay square.
    static func cell(_ tile: CGFloat) -> CGFloat { min(3, max(1.5, (tile / 26 * 2).rounded() / 2)) }

    // MARK: Out and home

    private func comeOut(_ controller: DockController, _ item: DisplayItem) {
        dock = controller
        itemID = item.id
        guard let place = measure() else { return }
        let side = AgentsTile.figureSide(item.item.widgetSize, tile: controller.model.metrics.tile)
        walk = PetWalk(home: place.home, range: place.range, size: PetBubble.fit * PetBubble.cell(side) / cell)
        walk?.count = max(asks, workingIDs.count)
        rings = []
        shown = nil
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.collectionBehavior = controller.panel.collectionBehavior
        panel.level = NSWindow.Level(rawValue: controller.panel.level.rawValue + 1)
        panel.alphaValue = 1
        panel.ignoresMouseEvents = true
        draw()
        panel.orderFrontRegardless()
        isOut = true
        ticker.start(in: view)
    }

    private func makePanel() -> PetPanel {
        let p = PetPanel()
        p.contentView = view
        return p
    }

    /// Back in the bubble, or gone with the dock.
    private func goIn() {
        ticker.stop()
        dryOff()
        walk = nil
        shown = nil
        rings = []
        panel?.ignoresMouseEvents = true
        panel?.orderOut(nil)
        isOut = false
        wakeAt = nil
    }

    /// Where the dock and its tile are now, in the spider's cells.
    private func measure() -> (home: CGPoint, range: ClosedRange<CGFloat>)? {
        guard let dock = dock, canStand(on: dock, itemID), let tile = dock.screenRect(forItem: itemID),
              let item = dock.model.items.first(where: { $0.id == itemID }),
              let screen = NSScreen.screens.first(where: { $0.harborID == dock.screenID }) else { return nil }
        display = screen.frame
        let r = dock.bandOnScreen
        let config = dock.model.config
        shore = WaterShore(side: dock.model.metrics.anchor,
                           band: CGRect(x: r.minX - display.minX, y: display.maxY - r.maxY, width: r.width, height: r.height),
                           radius: min(r.height / 2, r.width / 2, config.effectiveCornerRadius(HarborStore.shared.state.widgets.theme)))
        let size = dock.model.metrics.tile
        cell = AgentPet.cell(size)
        // The bubble is at the front of a wide tile and in the upper part of a small one.
        var bubble = NSPoint(x: tile.midX, y: tile.midY + size * 0.09)
        if item.item.widgetSize != .small && tile.width > tile.height * 1.3 {
            bubble = NSPoint(x: tile.minX + size * 0.14 + AgentsTile.figureSide(item.item.widgetSize, tile: size) / 2, y: tile.midY)
        }
        let p = shore.inward(CGPoint(x: bubble.x - display.minX, y: display.maxY - bubble.y))
        let middle = (shore.lo + shore.hi) / 2 / cell
        let lo = min(middle, shore.lo / cell + PetWalk.margin), hi = max(middle, shore.hi / cell - PetWalk.margin)
        return (CGPoint(x: p.x / cell, y: -p.y / cell), lo...hi)
    }

    fileprivate func clicked() {
        #if DEBUG
        debugClicks += 1
        #endif
        // With one chat asking, straight to it.
        if questions == 0, chats == 1 {
            if let session = AgentCenter.shared.others.first(where: { $0.state == .waiting }) { return AgentCenter.shared.show(session) }
            if let item = ChatWatch.shared.asking.first { return ChatWatch.shared.open(item) }
            if !CloudWatch.shared.waiting.isEmpty { return ChatWatch.shared.openCloud() }
        }
        _ = dock?.openWidget(.agents)
    }

    // MARK: Every frame

    private func advance(_ dt: CGFloat) {
        #if DEBUG
        let began = CACurrentMediaTime()
        defer {
            debugFrames += 1
            debugWork += CACurrentMediaTime() - began
        }
        #endif
        guard var w = walk, let place = measure() else {
            goIn()
            return
        }
        let dt = dt * CGFloat(HarborMotion.speed)
        w.home = place.home
        w.range = place.range
        w.count = asks > 0 ? asks : workingIDs.count
        if cheers, w.act == .working, !w.isJumping, w.t > 0.5 {
            w.celebrate = true
            ChatWatch.shared.cheered()
        }
        if let dock = dock, isCovered(dock) { dryOff() }
        water?.advance(dt)
        let pool = water, size = cell
        w.advance(dt, want: want) { x in -(pool?.height(at: x * size) ?? 0) * 0.9 / size }
        walk = w
        for touch in w.touches { feel(touch) }
        for i in rings.indices { rings[i].t += dt }
        rings.removeAll { $0.t >= $0.life }
        if w.isHome {
            // The last drops still fall.
            isOut = false
            if water == nil || water?.calm == true {
                goIn()
                return
            }
        }
        if water?.calm == true { dryOff() }
        draw()
    }

    private func feel(_ touch: PetWalk.Touch) {
        guard HarborStore.shared.settings.waterEffect else { return }
        switch touch {
        case .out(let x):
            fill()
            water?.disturb(at: x * cell, speed: 170, wide: 3, drops: 8)
            ring(x, 270, 1.4, 0.55)
        case .dive(let x):
            fill()
            water?.disturb(at: x * cell, speed: -240, wide: 3, drops: 8)
            ring(x, 270, 1.4, 0.55)
        case .land(let x):
            fill()
            water?.disturb(at: x * cell, speed: -190, wide: 3, drops: 7)
            ring(x, 240, 1.3, 0.45)
        case .tap(let x):
            ring(x, 90, 1.1, 0.4)
        case .step(let x):
            if Int.random(in: 0..<3) == 0 { ring(x, 60, 0.8, 0.3) }
        }
    }

    private func ring(_ x: CGFloat, _ speed: CGFloat, _ life: CGFloat, _ strength: CGFloat) {
        rings.append(Ring(a: x * cell, speed: speed, life: life, strength: strength))
        if rings.count > view.ripples.count { rings.removeFirst() }
    }

    // MARK: The dock's water

    /// The dock's surface turns to water for a splash and is itself again when it is calm.
    /// Islands stay islands: they only get the rings.
    private func fill() {
        guard water == nil, let dock = dock, !isCovered(dock), !PulledWidgets.shared.isActive, !dock.model.flyoutJoined,
              dock.model.metrics.islands.isEmpty else { return }
        water = PullWater(shore: shore, display: display.size)
        stageModel.shore = shore
        stageModel.skin = dock.model.config.panelSkin(HarborStore.shared.state.widgets.theme)
        let p = stage ?? makeStage()
        stage = p
        p.collectionBehavior = dock.panel.collectionBehavior
        p.level = dock.panel.level
        p.setFrame(display, display: false)
        dock.model.flyoutJoined = true
        drawWater()
        p.order(.above, relativeTo: dock.panel.windowNumber)
    }

    private func makeStage() -> DockFlyoutPanel {
        let p = DockFlyoutPanel()
        let host = NSHostingView(rootView: WaterStageView(model: stageModel))
        host.sizingOptions = []
        host.safeAreaRegions = []
        p.contentView = host
        return p
    }

    private func dryOff() {
        guard water != nil else { return }
        water = nil
        stage?.orderOut(nil)
        stageModel.path = Path()
        guard let dock = dock else { return }
        dock.model.water.heights = []
        // A panel that has just opened is one surface with the dock and keeps it that way.
        if !isCovered(dock) { dock.model.flyoutJoined = false }
    }

    private func drawWater() {
        guard let water = water else { return }
        stageModel.path = water.outline()
        dock?.model.water.show(water.heights)
    }

    // MARK: Drawing

    private func draw() {
        drawWater()
        guard let walk = walk, let panel = panel else { return }
        // Room for it to jump and wave, on the side it stands.
        let above = 70 * cell, beside = 40 * cell
        let area = CGRect(x: shore.lo - beside, y: -shore.depth, width: shore.hi - shore.lo + beside * 2, height: shore.depth + above)
            .applying(shore.transform).standardized
        let frame = NSRect(x: display.minX + area.minX, y: display.maxY - area.maxY, width: area.width, height: area.height)
        if panel.frame != frame { panel.setFrame(frame, display: false) }
        /// From the display's top left to this view's bottom left.
        func local(_ r: CGRect) -> CGRect { CGRect(x: r.minX - area.minX, y: area.maxY - r.maxY, width: r.width, height: r.height) }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let bounds = CGRect(origin: .zero, size: area.size)
        let scale = panel.backingScaleFactor
        view.rings.frame = bounds
        view.band.frame = bounds
        view.band.path = CGPath(roundedRect: local(shore.band), cornerWidth: shore.radius, cornerHeight: shore.radius, transform: nil)
        for (i, ripple) in view.ripples.enumerated() {
            guard i < rings.count else {
                if ripple.opacity != 0 { ripple.opacity = 0 }
                continue
            }
            let one = rings[i], r = 2 + one.speed * one.t
            let round = CGRect(x: one.a - r, y: -r, width: r * 2, height: r * 2).applying(shore.transform).standardized
            ripple.path = CGPath(ellipseIn: local(round), transform: nil)
            ripple.contentsScale = scale
            ripple.opacity = Float(one.strength * pow(1 - one.t / one.life, 1.6))
        }

        view.spider.isHidden = walk.isHome
        guard !walk.isHome else { return }
        let n = AgentPet.span
        let ox = Int(walk.x.rounded()) - n / 2, oy = Int(walk.y.rounded()) - n / 2
        let next = AgentPet.picture(walk, ox: ox, oy: oy, side: shore.side, hex: HarborStore.shared.settings.spiderHex) { [water, cell] x in
            -(water?.height(at: x * cell) ?? 0) * 0.9 / cell
        }
        if next != shown {
            shown = next
            view.spider.contents = next.image
        }
        let square = CGRect(x: CGFloat(ox) * cell, y: -CGFloat(oy + n) * cell, width: CGFloat(n) * cell, height: CGFloat(n) * cell)
            .applying(shore.transform).standardized
        var spot = local(square)
        // On the display's own pixels, or its squares come out uneven.
        spot.origin.x = (spot.origin.x * scale).rounded() / scale
        spot.origin.y = (spot.origin.y * scale).rounded() / scale
        view.spider.frame = spot
    }

    static let span = 80

    static func picture(_ walk: PetWalk, ox: Int, oy: Int, side: AnchorSide, hex: String, ground: (CGFloat) -> CGFloat) -> PetPicture {
        var grid = PetGrid(n: span, ox: ox, oy: oy)
        walk.draw(into: &grid, ground: ground)
        grid = grid.turned(side)
        if let sign = walk.sign {
            let u = Int(walk.x.rounded()) - ox, v = Int((walk.y - sign.above).rounded()) - oy
            let p = PetGrid.place(u, v, span, side)
            grid.stamp(sign.rows, at: p.0, p.1, sign.ink)
        }
        var picture = PetPicture(n: span)
        grid.paint(on: &picture, PetInk.shades(hex))
        return picture
    }
}
