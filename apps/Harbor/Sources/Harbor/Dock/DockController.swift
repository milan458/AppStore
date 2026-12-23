import AppKit
import SwiftUI
import Combine
import QuartzCore

final class DockPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 60),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        sharingType = ScreenPrivacy.sharing
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// v1.2: AppKit pushes windows out from under the menu bar. Docks place themselves exactly,
    /// including flush with the top edge and partly off-screen while sliding away.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// v1.2: where a top-edge dock sits relative to the menu bar and notch.
enum TopPlacement {
    case notTop, avoid, flush, belowMenuBar, hang
}

@MainActor
final class DockViewModel: ObservableObject {
    @Published var config: DockConfig
    @Published var items: [DisplayItem] = []
    @Published var metrics = DockMetrics()
    @Published var hoveredID: String?
    @Published var mouseMain: CGFloat?
    @Published var dropTargeted = false
    /// v1.3 press feedback: the tile the primary mouse button went down on, while it is held.
    @Published var pressedID: String?
    /// v1.3 widget magnification: off while a popover, menu or drag is active, and with Reduce Motion.
    @Published var widgetMagnifyActive = true
    /// v1.7: a widget panel is open and part of this dock's surface.
    @Published var flyoutJoined = false
    /// v1.14: the dock's surface while a widget is pulled out of it.
    let water = DockWater()
    /// v1.1 collapse mode: true while the dock is shrunk to its pill.
    @Published var collapsed = false
    let screenID: String
    weak var controller: DockController?

    init(config: DockConfig, screenID: String) {
        self.config = config
        self.screenID = screenID
    }
}

/// Owns one dock panel on one screen.
@MainActor
final class DockController {
    let dockID: UUID
    let screenID: String
    let panel = DockPanel()
    let model: DockViewModel
    private let container = AnchorContainerView()
    private var hosting: FirstMouseHostingView<DockRootView>!
    private var screenFrame: NSRect
    private var visibleFrame: NSRect
    // v1.2 dock behaviour
    private var notchRect: NSRect?
    private var menuBarHeight: CGFloat = 24
    private(set) var topPlacement: TopPlacement = .notTop
    /// Frame while showing, and the frame it slides to while hidden.
    private var shownFrame = NSRect.zero
    private var slidFrame = NSRect.zero
    private var animGeneration = 0
    /// Metrics with the row unpanned; `model.metrics` is this panned by `scrollOffset`.
    private var baseMetrics = DockMetrics()
    private var scrollOffset: CGFloat = 0
    /// Swap mode: true while LagoonDock's dock is away so the macOS Dock can show.
    private var swapHidden = false
    private var lastInSystemDock = Date.distantPast

    private var revealed = true
    private var lastInside = Date()
    private var fullscreenHidden = false
    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var hoverStart = Date()
    private var isFirstApply = true
    /// Item whose preview is suppressed until the pointer leaves it (e.g. right after a click).
    var previewSuppressedID: String?
    private var cancellables = Set<AnyCancellable>()

    init(config: DockConfig, screen: NSScreen) {
        dockID = config.id
        screenID = screen.harborID
        screenFrame = screen.frame
        visibleFrame = screen.visibleFrame
        notchRect = screen.notchRect
        menuBarHeight = screen.menuBarHeight
        model = DockViewModel(config: config, screenID: screen.harborID)
        model.controller = self

        hosting = FirstMouseHostingView(rootView: DockRootView(model: model))
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = true
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        panel.contentView = container

        RunningAppsMonitor.shared.$apps
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                if self.model.config.showRunningApps {
                    self.relayout()
                }
            }
            .store(in: &cancellables)
        HarborStore.shared.$state
            .map { $0.settings.toolbarOpen }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncStrip() }
            .store(in: &cancellables)
        MinimizedWindows.shared.$entries
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self, self.model.config.showMinimized else { return }
                self.relayout()
            }
            .store(in: &cancellables)

        apply(config: config)
        panel.orderFrontRegardless()
    }

    func update(config: DockConfig, screen: NSScreen) {
        screenFrame = screen.frame
        visibleFrame = screen.visibleFrame
        notchRect = screen.notchRect
        menuBarHeight = screen.menuBarHeight
        if config != model.config {
            apply(config: config)
        } else {
            relayout()
        }
    }

    private func apply(config: DockConfig) {
        let wasCollapsible = model.config.collapse
        let wasSwapping = model.config.swapsWithSystemDock
        model.config = config
        if !config.collapse || config.swapsWithSystemDock {
            model.collapsed = false
        } else if !wasCollapsible || isFirstApply {
            model.collapsed = true
        }
        if !config.swapsWithSystemDock || !wasSwapping {
            swapHidden = false
        }
        isFirstApply = false
        if config.spaceMode == .allSpaces {
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        } else {
            panel.collectionBehavior = [.stationary, .fullScreenAuxiliary, .ignoresCycle]
        }
        if !autoHideOn {
            revealed = true
        }
        relayout()
    }

    func close() {
        cancellables.removeAll()
        strip.close()
        if PopoverController.shared.ownerDockID == dockID {
            PopoverController.shared.close()
        }
        WindowPreviewController.shared.hide(ifOwner: self)
        panel.orderOut(nil)
        panel.close()
    }

    // MARK: Items and layout

    func buildItems() -> [DisplayItem] {
        let config = model.config
        var result: [DisplayItem] = config.items.map {
            DisplayItem(id: $0.id.uuidString, item: $0, isRunningExtra: false, isPlaceholder: false)
        }
        let separator = { (id: String) -> DisplayItem in
            var item = DockItem(kind: .separator)
            item.title = "running-separator"
            return DisplayItem(id: id, item: item, isRunningExtra: true, isPlaceholder: false)
        }
        if config.showRunningApps && config.runningAppsFolder {
            if !result.isEmpty { result.append(separator("run-separator")) }
            result.append(.openAppsTile())
        } else if config.showRunningApps {
            let pinnedIDs = Set(config.items.filter { $0.kind == .app }.map { $0.bundleID }.filter { !$0.isEmpty })
            let pinnedPaths = Set(config.items.filter { $0.kind == .app }.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path })
            var extras: [DisplayItem] = []
            for app in RunningAppsMonitor.shared.apps {
                guard let url = app.bundleURL else { continue }
                let bid = app.bundleIdentifier ?? ""
                if !bid.isEmpty && pinnedIDs.contains(bid) { continue }
                if pinnedPaths.contains(url.standardizedFileURL.path) { continue }
                var item = DockItem.app(url: url)
                item.title = app.localizedName ?? ""
                extras.append(DisplayItem(id: "run-\(app.processIdentifier)", item: item, isRunningExtra: true, isPlaceholder: false))
            }
            if !extras.isEmpty {
                if !result.isEmpty { result.append(separator("run-separator")) }
                result.append(contentsOf: extras)
            }
        }
        if config.showMinimized {
            let windows = MinimizedWindows.shared.entries.map { $0.display }
            if !windows.isEmpty {
                if !result.isEmpty { result.append(separator("window-separator")) }
                result.append(contentsOf: windows)
            }
        }
        // v1.2 widgets hook: "+" tile that opens the widget gallery.
        if let add = DisplayItem.addWidgetTile(for: config) { result.append(add) }
        if result.isEmpty {
            result.append(DisplayItem(id: "placeholder", item: DockItem(kind: .spacer), isRunningExtra: false, isPlaceholder: true))
        }
        return result
    }

    func relayout() {
        let items = buildItems()
        let c = model.config
        let maxLength = maxRowLength()
        var metrics = DockMetrics.compute(config: c, items: items, maxLength: maxLength)

        // Top docks: flush with the top edge, below the menu bar, or hanging from the notch.
        var top = TopPlacement.notTop
        if c.placement == .edge && metrics.anchor == .top {
            if c.avoidSystemDock {
                top = .avoid
            } else if let notch = notchRect, crossesNotch(origin: panelOrigin(for: metrics, top: .flush), metrics: metrics, notch: notch) {
                if c.notchMode == .hang {
                    top = .hang
                    metrics = DockMetrics.compute(config: c, items: items, hangInset: notch.height, maxLength: maxLength)
                } else {
                    top = .belowMenuBar
                }
            } else {
                top = .flush
            }
        }
        topPlacement = top

        baseMetrics = metrics
        let shown = metrics.withScroll(scrollOffset)
        scrollOffset = shown.scrollOffset
        if items != model.items { model.items = items }
        if shown != model.metrics { model.metrics = shown }
        let origin = clearOfSystemDock(panelOrigin(for: metrics, top: top), metrics: metrics)
        shownFrame = NSRect(origin: origin, size: metrics.panelSize)
        slidFrame = computeSlidFrame(shownFrame, metrics)
        applyLevel()
        updateVisibility(animated: false)
        hosting.frame = container.bounds
    }

    /// Window level: desktop widgets sit on the wallpaper; a top dock over the menu bar must sit above it.
    private func applyLevel() {
        let c = model.config
        let level: NSWindow.Level
        if c.desktopLevel {
            // Just above the Finder's desktop icons: behind every app window.
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        } else if topPlacement == .flush || topPlacement == .hang {
            // Above the menu bar and its status items; menus, popovers and previews still go above.
            level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        } else {
            level = c.alwaysOnTop ? .floating : .normal
        }
        if panel.level != level { panel.level = level }
    }

    /// The longest row that fits along the dock's edge; longer rows pan with the pointer.
    private func maxRowLength() -> CGFloat {
        let c = model.config
        let area = (c.placement == .edge && c.avoidSystemDock) ? visibleFrame : screenFrame
        let along = c.isVertical ? area.height : area.width
        return max(120, along - 24 - 2 * 14)
    }

    private func crossesNotch(origin: NSPoint, metrics m: DockMetrics, notch: NSRect) -> Bool {
        let minX = origin.x + m.bandRect.minX
        let maxX = origin.x + m.bandRect.maxX
        return maxX > notch.minX && minX < notch.maxX
    }

    /// The panel frame pushed off its edge far enough that the band (and its shadow) is out of view.
    private func computeSlidFrame(_ f: NSRect, _ m: DockMetrics) -> NSRect {
        guard model.config.placement == .edge else { return f }
        let h = m.panelSize.height
        let band = m.bandRect
        let extra: CGFloat = 14
        switch m.anchor {
        case .bottom:
            let bandTop = f.minY + (h - band.minY)
            return f.offsetBy(dx: 0, dy: -(bandTop - screenFrame.minY + extra))
        case .top:
            let bandBottom = f.minY + (h - band.maxY)
            return f.offsetBy(dx: 0, dy: screenFrame.maxY - bandBottom + extra)
        case .left:
            let bandRight = f.minX + band.maxX
            return f.offsetBy(dx: -(bandRight - screenFrame.minX + extra), dy: 0)
        case .right:
            let bandLeft = f.minX + band.minX
            return f.offsetBy(dx: screenFrame.maxX - bandLeft + extra, dy: 0)
        }
    }

    private func panelOrigin(for m: DockMetrics, top: TopPlacement) -> NSPoint {
        let c = model.config
        let area = c.avoidSystemDock ? visibleFrame : screenFrame
        let gap = CGFloat(c.edgeGap)
        let along = CGFloat(c.alongOffset)
        let size = m.panelSize

        if c.placement == .floating {
            let x = screenFrame.minX + CGFloat(c.floatX) * screenFrame.width - m.margin
            let y = screenFrame.minY + CGFloat(c.floatY) * screenFrame.height - m.margin
            return clampToScreen(NSPoint(x: x, y: y), m: m)
        }

        switch m.anchor {
        case .bottom, .top:
            if m.anchor == .bottom && c.swapsWithSystemDock {
                // Swap mode: centred in the macOS Dock's slot (the Dock is always centred on its display).
                return NSPoint(x: screenFrame.midX - size.width / 2, y: screenFrame.minY + gap - m.margin)
            }
            var x: CGFloat
            switch c.alignment {
            case .leading: x = area.minX + along - m.margin
            case .center: x = area.midX - size.width / 2 + along
            case .trailing: x = area.maxX - along - size.width + m.margin
            }
            let y: CGFloat
            if m.anchor == .bottom {
                y = area.minY + gap - m.margin
            } else {
                switch top {
                case .hang:
                    // Flush with the very top: the band runs up through the notch.
                    y = screenFrame.maxY - size.height + m.edgeMargin
                case .belowMenuBar:
                    y = min(visibleFrame.maxY, screenFrame.maxY - menuBarHeight) - gap - size.height + m.edgeMargin
                case .avoid:
                    y = visibleFrame.maxY - gap - size.height + m.edgeMargin
                case .flush, .notTop:
                    y = screenFrame.maxY - gap - size.height + m.edgeMargin
                }
            }
            if m.anchor == .bottom && c.besideSystemDock && !c.avoidSystemDock {
                var placed = false
                if let dockFrame = SystemDockGeometry.frame,
                   dockFrame.width > dockFrame.height,
                   dockFrame.intersects(screenFrame),
                   dockFrame.minY < screenFrame.minY + screenFrame.height / 4 {
                    let candidate = dockFrame.minX - 10 - size.width + m.margin
                    if candidate >= screenFrame.minX - m.margin {
                        x = candidate
                        placed = true
                    }
                }
                if !placed {
                    // Can't see the macOS Dock (no Accessibility, or no room beside it):
                    // sit just above it so the two never overlap.
                    return NSPoint(x: min(max(x, screenFrame.minX - m.margin), screenFrame.maxX - size.width + m.margin),
                                   y: visibleFrame.minY + gap - m.margin)
                }
            }
            x = min(max(x, screenFrame.minX - m.margin), screenFrame.maxX - size.width + m.margin)
            return NSPoint(x: x, y: y)
        case .left, .right:
            var y: CGFloat
            switch c.alignment {
            case .leading: y = area.maxY - along - size.height + m.margin
            case .center: y = area.midY - size.height / 2 - along
            case .trailing: y = area.minY + along - m.margin
            }
            let x: CGFloat
            if m.anchor == .left {
                x = area.minX + gap - m.margin
            } else {
                x = area.maxX - gap - size.width + m.margin
            }
            y = min(max(y, screenFrame.minY - m.margin), screenFrame.maxY - size.height + m.margin)
            return NSPoint(x: x, y: y)
        }
    }

    /// v1.3: an edge dock never sits under a macOS Dock that is always visible on the same edge
    /// of this display, whatever "Stay clear of the macOS Dock and menu bar" says. It moves
    /// beside the Dock when asked to and there is room, otherwise just past it (above a bottom
    /// Dock) with the normal edge gap. Swap mode is left alone: it relies on Dock auto-hide.
    private func clearOfSystemDock(_ origin: NSPoint, metrics m: DockMetrics) -> NSPoint {
        let c = model.config
        guard c.placement == .edge, !c.swapsWithSystemDock, c.whenSystemDockVisible != .overlap else { return origin }
        let side = SystemDockPresence.orientation
        let sameEdge = (m.anchor == .bottom && side == "bottom") || (m.anchor == .left && side == "left")
            || (m.anchor == .right && side == "right")
        guard sameEdge, let dock = SystemDockPresence.occupied(screenFrame: screenFrame, visibleFrame: visibleFrame) else {
            return origin
        }
        let size = m.panelSize
        // The band in screen coordinates (the panel is larger than the band it draws).
        func band(at o: NSPoint) -> NSRect {
            NSRect(x: o.x + m.bandRect.minX, y: o.y + (size.height - m.bandRect.maxY),
                   width: m.bandRect.width, height: m.bandRect.height)
        }
        let current = band(at: origin)
        guard current.intersects(dock.rect) else { return origin }
        let gap = max(4, CGFloat(c.edgeGap))
        let space: CGFloat = 10

        if dock.exact && (c.whenSystemDockVisible == .beside || c.besideSystemDock) {
            if m.anchor == .bottom {
                let left = origin.x - (current.maxX - (dock.rect.minX - space))
                if band(at: NSPoint(x: left, y: origin.y)).minX >= screenFrame.minX + 2 {
                    return NSPoint(x: left, y: origin.y)
                }
                let right = origin.x + ((dock.rect.maxX + space) - current.minX)
                if band(at: NSPoint(x: right, y: origin.y)).maxX <= screenFrame.maxX - 2 {
                    return NSPoint(x: right, y: origin.y)
                }
            } else {
                let below = origin.y - (current.maxY - (dock.rect.minY - space))
                if band(at: NSPoint(x: origin.x, y: below)).minY >= screenFrame.minY + 2 {
                    return NSPoint(x: origin.x, y: below)
                }
                let above = origin.y + ((dock.rect.maxY + space) - current.minY)
                if band(at: NSPoint(x: origin.x, y: above)).maxY <= screenFrame.maxY - menuBarHeight - 2 {
                    return NSPoint(x: origin.x, y: above)
                }
            }
        }

        // Stack just past the Dock, away from the edge.
        switch m.anchor {
        case .bottom:
            return NSPoint(x: origin.x, y: origin.y + (dock.rect.maxY + gap - current.minY))
        case .left:
            return NSPoint(x: origin.x + (dock.rect.maxX + gap - current.minX), y: origin.y)
        case .right:
            return NSPoint(x: origin.x - (current.maxX - (dock.rect.minX - gap)), y: origin.y)
        case .top:
            return origin
        }
    }

    /// v1.3: re-read this display's frames (the visible frame changes with the macOS Dock).
    func refreshScreenGeometry() {
        if let screen = NSScreen.screens.first(where: { $0.harborID == screenID }) {
            screenFrame = screen.frame
            visibleFrame = screen.visibleFrame
        }
        relayout()
    }

    private func clampToScreen(_ p: NSPoint, m: DockMetrics) -> NSPoint {
        var point = p
        let size = m.panelSize
        point.x = min(max(point.x, screenFrame.minX - m.margin), screenFrame.maxX - size.width + m.margin)
        point.y = min(max(point.y, screenFrame.minY - m.margin), screenFrame.maxY - size.height + m.margin)
        return point
    }

    // MARK: Geometry helpers

    /// Converts a SwiftUI (top-left origin) rect in the panel into the container's AppKit coordinates.
    func containerRect(for swiftUIRect: CGRect) -> NSRect {
        let h = container.bounds.height
        return NSRect(x: swiftUIRect.minX, y: h - swiftUIRect.maxY, width: swiftUIRect.width, height: swiftUIRect.height)
    }

    /// Screen-space rect of an item (AppKit, bottom-left origin).
    func screenRect(forItem id: String) -> NSRect? {
        guard let r = model.metrics.itemRects[id] else { return nil }
        return screenRect(r)
    }

    private func screenRect(_ r: CGRect) -> NSRect {
        let local = containerRect(for: r)
        let frame = trackingFrame
        return NSRect(x: frame.minX + local.minX, y: frame.minY + local.minY, width: local.width, height: local.height)
    }

    var popoverEdge: NSRectEdge {
        switch model.metrics.anchor {
        case .bottom: return .maxY
        case .top: return .minY
        case .left: return .maxX
        case .right: return .minX
        }
    }

    func suppressPreview(for id: String) {
        previewSuppressedID = id
        WindowPreviewController.shared.hide(ifOwner: self)
    }

    func showPopover<V: View>(_ view: V, size: CGSize, forItem id: String, activate: Bool, key: String = "other", pin: Bool = true) {
        guard let r = model.metrics.itemRects[id] else { return }
        previewSuppressedID = id
        WindowPreviewController.shared.hide(ifOwner: self)
        if HarborStore.shared.settings.widgetHoverPanels {
            openFlyout(view, size: size, forItem: id, key: key, pin: pin, activate: activate)
            return
        }
        PopoverController.shared.show(view, size: size, relativeTo: containerRect(for: r), of: container,
                                      edge: popoverEdge, ownerDockID: dockID, activate: activate)
        // v1.2: a dock above the menu bar must not cover its own popover.
        PopoverController.shared.raise(above: panel.level)
    }

    // MARK: Hover panels (v1.6)

    /// Brings the dock out if it is hidden or collapsed, then opens the widget's panel to type in.
    func openWidget(_ kind: WidgetKind) -> Bool {
        guard !fullscreenHidden, !swapHidden,
              let display = model.items.first(where: { $0.item.kind == .widget && $0.item.widget == kind }) else { return false }
        if collapseOn { model.collapsed = false }
        if autoHideOn && !revealed {
            revealed = true
            updateVisibility(animated: true)
        }
        lastInside = Date()
        DockActions.openDetail(display, controller: self)
        return true
    }

    /// The hovered item, and whether its panel has been open since the pointer arrived. A panel
    /// closed with Esc or a click stays closed until the pointer comes back.
    private var flyoutHoverID: String?
    private var flyoutSeen = false

    private func openFlyout<V: View>(_ view: V, size: CGSize, forItem id: String, key: String, pin: Bool, activate: Bool) {
        guard let tile = screenRect(forItem: id) else { return }
        if PopoverController.shared.isPopoverShown { PopoverController.shared.close() }
        let m = model.metrics
        // Clear the band, and the hovered tile where magnification makes it taller than the band.
        let overflow = max(m.padding, m.tile * (m.widgetMagnify - 1))
        DockFlyout.shared.open(view, size: size, itemID: id, key: key, controller: self,
                               screen: screenFrame, visible: visibleFrame, tile: tile,
                               band: !model.config.drawsBar ? nil : screenRect(m.bandRect),
                               bandRadius: model.config.effectiveCornerRadius(HarborStore.shared.state.widgets.theme),
                               side: m.anchor, overflow: overflow, pin: pin, activate: activate)
    }

    private func tickHoverPanel(mouse: NSPoint, now: Date, visible: Bool, busy: Bool) {
        let hovered = model.hoveredID
        if hovered != flyoutHoverID {
            flyoutHoverID = hovered
            flyoutSeen = false
        }
        let settings = HarborStore.shared.settings
        guard settings.widgetHoverPanels, let id = hovered else { return }
        let flyout = DockFlyout.shared
        if flyout.isShowing(id, for: self) {
            flyoutSeen = true
            return
        }
        guard visible, !busy, !flyoutSeen, NSEvent.pressedMouseButtons == 0,
              !(flyout.isOpen && flyout.pinned), !PopoverController.shared.isPopoverShown, !WidgetGallery.shared.isShown,
              let display = model.items.first(where: { $0.id == id }),
              display.item.kind == .widget, !display.isPlaceholder, !display.isAddWidget else { return }
        // Moving between widgets with a panel open is quicker than opening the first one.
        let delay = flyout.isHoverOpen && flyout.owner === self ? 0.12 : settings.widgetHoverDelay
        guard now.timeIntervalSince(hoverStart) >= delay else { return }
        // A dock that sits behind other windows only reacts where it can be seen.
        if panel.level.rawValue < NSWindow.Level.floating.rawValue,
           NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0) != panel.windowNumber { return }
        WindowPreviewController.shared.hide(ifOwner: self)
        let kind = display.item.widget
        openFlyout(WidgetDetailView(kind: kind), size: kind.popoverSize, forItem: id, key: "detail", pin: false, activate: false)
    }

    /// The frame the dock occupies while shown (the live frame while it is being dragged).
    var trackingFrame: NSRect {
        if dragStartMouse != nil || shownFrame == .zero { return panel.frame }
        return shownFrame
    }

    // MARK: Mouse tracking (called ~30 times a second)

    private var pressWasDown = false
    private var pressLocation = NSPoint.zero
    private var collapseOn: Bool { model.config.collapse && !model.config.swapsWithSystemDock }
    private var autoHideOn: Bool {
        (model.config.autoHide || bigWindowHidden) && !model.config.collapse && !model.config.swapsWithSystemDock
    }

    // MARK: Windows that fill the screen (v1.8)

    /// The dock behaves as if it auto-hides while such a window is in front.
    private var bigWindowHidden = false

    /// Docks that already keep out of the way have nothing to do.
    var bigWindowRule: BigWindowRule {
        let c = model.config
        guard c.placement == .edge, !c.desktopLevel, !c.autoHide, !c.collapse, !c.swapsWithSystemDock else { return .ignore }
        return c.bigWindows
    }

    // MARK: Toolbar (v1.8)

    private lazy var strip = ToolbarStrip(owner: self)

    func syncStrip() {
        let c = model.config
        let m = model.metrics
        strip.sync(band: bandOnScreen, side: m.anchor, overflow: m.tile * (max(m.magnify, m.widgetMagnify) - 1) - m.padding,
                   screen: screenFrame, visible: visibleFrame,
                   wanted: HarborStore.shared.settings.toolbarOpen && c.items.contains { $0.kind == .toolbar }
                       && !isHidden && !model.collapsed && shownFrame != .zero)
    }

    #if DEBUG
    var debugStrip: NSRect? { strip.debugFrame }
    #endif

    var bandOnScreen: NSRect { screenRect(model.metrics.bandRect) }

    func setBigWindowHidden(_ hidden: Bool) {
        guard hidden != bigWindowHidden else { return }
        bigWindowHidden = hidden
        if !autoHideOn && !revealed {
            revealed = true
            updateVisibility(animated: true)
        }
    }

    func tick(mouse: NSPoint, now: Date) {
        let frame = trackingFrame
        let local = CGPoint(x: mouse.x - frame.minX, y: frame.maxY - mouse.y)
        var m = model.metrics
        if PulledWidgets.shared.holds(self) { lastInside = now }

        // Collapse mode: while shrunk, only the pill is live; reaching it expands the dock.
        if collapseOn && model.collapsed {
            if model.hoveredID != nil { model.hoveredID = nil }
            if model.mouseMain != nil { model.mouseMain = nil }
            WindowPreviewController.shared.hide(ifOwner: self)
            let overPill = m.collapsedPillRect.insetBy(dx: -10, dy: -10).contains(local)
            let visible = panel.alphaValue > 0.01 && panel.isVisible
            if overPill && visible && !DockManager.shared.menuOpen {
                withAnimation(.easeOut(duration: 0.22)) { model.collapsed = false }
                syncStrip()
                lastInside = now
                if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
            } else if !panel.ignoresMouseEvents {
                panel.ignoresMouseEvents = true
            }
            return
        }

        let band = m.bandRect.insetBy(dx: -2, dy: -2)
        var inside = band.contains(local)
        if !inside, model.hoveredID != nil, m.interactiveRect.contains(local) {
            inside = true
        }
        if dragStartMouse != nil { inside = true }
        if strip.contains(mouse) { lastInside = now }
        // v1.6: an open hover panel lies on top of the dock.
        if DockFlyout.shared.covers(mouse) && dragStartMouse == nil { inside = false }

        let visible = panel.alphaValue > 0.01 && panel.isVisible && !isHidden
        let popoverOpen = PopoverController.shared.isShown && PopoverController.shared.ownerDockID == dockID
        if inside && visible {
            lastInside = now
            let main = m.anchor.isVertical ? local.y : local.x
            // v1.2 scrolling wide dock: pan the row toward the pointer, eased.
            if baseMetrics.scrollRange > 0 && (!popoverOpen || DockFlyout.shared.isHoverOpen) && dragStartMouse == nil {
                let target = baseMetrics.scrollTarget(forMouseMain: main)
                var next = scrollOffset + (target - scrollOffset) * 0.28
                if abs(target - next) < 0.5 { next = target }
                if abs(next - scrollOffset) > 0.01 {
                    scrollOffset = next
                    let panned = baseMetrics.withScroll(next)
                    model.metrics = panned
                    m = panned
                }
            }
            if model.mouseMain != main { model.mouseMain = main }
            var hovered: String?
            for item in model.items {
                guard let r = m.itemRects[item.id] else { continue }
                let hit: Bool
                if m.anchor.isVertical {
                    hit = local.y >= r.minY - m.spacing / 2 && local.y <= r.maxY + m.spacing / 2
                } else {
                    hit = local.x >= r.minX - m.spacing / 2 && local.x <= r.maxX + m.spacing / 2
                }
                if hit {
                    hovered = item.id
                    break
                }
            }
            if model.hoveredID != hovered {
                model.hoveredID = hovered
                hoverStart = now
                previewSuppressedID = nil
            }
            if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
        } else {
            if model.mouseMain != nil { model.mouseMain = nil }
            if model.hoveredID != nil { model.hoveredID = nil }
            previewSuppressedID = nil
            // A widget being pulled out still gets its mouse events from this window.
            if !panel.ignoresMouseEvents && !PulledWidgets.shared.holds(self) { panel.ignoresMouseEvents = true }
        }

        // v1.3 press feedback: latch the tile under the pointer when the button goes down.
        let buttonDown = NSEvent.pressedMouseButtons & 1 != 0
        var pressed: String? = nil
        if buttonDown && model.hoveredID != nil {
            pressed = pressWasDown ? model.pressedID : model.hoveredID
        }
        if buttonDown && !pressWasDown { pressLocation = mouse }
        pressWasDown = buttonDown
        if model.pressedID != pressed { model.pressedID = pressed }

        // v1.3 widget magnification: a held button that has moved is a drag.
        let dragging = dragStartMouse != nil || PulledWidgets.shared.isActive
            || (buttonDown && (abs(mouse.x - pressLocation.x) > 4 || abs(mouse.y - pressLocation.y) > 4))
        let magnify = (!popoverOpen || DockFlyout.shared.isHoverOpen) && !DockManager.shared.menuOpen && !dragging
            && !HarborMotion.reduced && !model.flyoutJoined // v1.7: tiles lie flat under a joined panel
        if model.widgetMagnifyActive != magnify { model.widgetMagnifyActive = magnify }

        tickHoverPanel(mouse: mouse, now: now, visible: visible, busy: DockManager.shared.menuOpen || dragging)

        // Window previews: never while a menu is open or a mouse button is down (dragging, clicking).
        let menuOpen = DockManager.shared.menuOpen
        if model.config.windowPreviews, visible, !menuOpen, NSEvent.pressedMouseButtons == 0,
           let hovered = model.hoveredID, hovered != previewSuppressedID,
           let display = model.items.first(where: { $0.id == hovered }), display.item.kind == .app,
           now.timeIntervalSince(hoverStart) >= HarborStore.shared.settings.previewHoverDelay,
           !PopoverController.shared.isShown,
           let app = RunningAppsMonitor.shared.runningApp(for: display.item),
           WindowPreviewController.shouldPreview(app),
           let rect = screenRect(forItem: hovered) {
            WindowPreviewController.shared.request(app: app, itemID: hovered, anchor: rect, edge: m.anchor, owner: self)
        }
        WindowPreviewController.shared.trackMouse(mouse, owner: self, overItemID: model.hoveredID)
        let previewOpen = WindowPreviewController.shared.isShowing(for: self)

        // v1.2 swap mode: step aside when the macOS Dock rises, come back once it has gone.
        if model.config.swapsWithSystemDock {
            tickSwap(mouse: mouse, now: now, busy: popoverOpen || previewOpen || menuOpen)
            return
        }

        // A dock trying on a look from Settings stays in sight.
        let trying = DockManager.shared.trial?.id == model.config.id
        if trying && model.collapsed { model.collapsed = false }

        // Collapse mode: shrink back to the pill shortly after the pointer leaves.
        if collapseOn {
            if !inside && !trying && !popoverOpen && !previewOpen && !menuOpen && dragStartMouse == nil
                && NSEvent.pressedMouseButtons == 0 && now.timeIntervalSince(lastInside) > 0.6 {
                withAnimation(.easeIn(duration: 0.2)) { model.collapsed = true }
                syncStrip()
            }
            return
        }

        // Auto-hide
        if autoHideOn {
            if revealed {
                if !inside && !trying && !popoverOpen && !previewOpen && !menuOpen && now.timeIntervalSince(lastInside) > 0.5 {
                    revealed = false
                    updateVisibility(animated: true)
                }
            } else if trying || shouldReveal(mouse: mouse, local: local) {
                revealed = true
                lastInside = now
                updateVisibility(animated: true)
            }
        }
    }

    private func tickSwap(mouse: NSPoint, now: Date, busy: Bool) {
        let swap = SystemDockSwap.shared
        guard swap.isActive, swap.systemDockIsAtBottom, !fullscreenHidden else {
            if swapHidden {
                swapHidden = false
                updateVisibility(animated: true)
            }
            return
        }
        let region = swap.systemDockRegion(on: screenFrame)
        if !swapHidden {
            // The pointer touched the bottom edge where the macOS Dock reveals itself.
            let atEdge = mouse.y <= screenFrame.minY + 2 && mouse.x >= screenFrame.minX && mouse.x < screenFrame.maxX
            if atEdge && mouse.x >= region.minX && mouse.x <= region.maxX && !busy && dragStartMouse == nil {
                swapHidden = true
                lastInSystemDock = now
                WindowPreviewController.shared.hide(ifOwner: self)
                if model.hoveredID != nil { model.hoveredID = nil }
                if model.mouseMain != nil { model.mouseMain = nil }
                updateVisibility(animated: true)
            }
        } else {
            // Stay away while the pointer is over the Dock (or dragging something to it); come back
            // a moment after it leaves, which is when the macOS Dock hides itself again.
            if region.contains(mouse) || NSEvent.pressedMouseButtons != 0 || DockManager.shared.menuOpen {
                lastInSystemDock = now
            } else if now.timeIntervalSince(lastInSystemDock) > 0.45 {
                swapHidden = false
                updateVisibility(animated: true)
            }
        }
    }

    private func shouldReveal(mouse: NSPoint, local: CGPoint) -> Bool {
        let m = model.metrics
        if m.bandRect.contains(local) { return true }
        guard model.config.placement == .edge else { return false }
        let frame = trackingFrame
        let threshold: CGFloat = 3
        switch m.anchor {
        case .bottom:
            return mouse.y <= screenFrame.minY + threshold && mouse.x >= frame.minX + m.margin && mouse.x <= frame.maxX - m.margin
        case .top:
            return mouse.y >= screenFrame.maxY - threshold && mouse.x >= frame.minX + m.margin && mouse.x <= frame.maxX - m.margin
        case .left:
            return mouse.x <= screenFrame.minX + threshold && mouse.y >= frame.minY + m.margin && mouse.y <= frame.maxY - m.margin
        case .right:
            return mouse.x >= screenFrame.maxX - threshold && mouse.y >= frame.minY + m.margin && mouse.y <= frame.maxY - m.margin
        }
    }

    func setFullscreenHidden(_ hidden: Bool) {
        let effective = hidden && model.config.hideInFullScreen
        if effective != fullscreenHidden {
            fullscreenHidden = effective
            updateVisibility(animated: true)
        }
    }

    // MARK: Showing and hiding (v1.2: slide along the edge normal, Dock-like timing)

    /// True while the dock is hidden (faded or slid away).
    private(set) var isHidden = false

    private func desiredHidden() -> (hidden: Bool, slide: Bool) {
        if fullscreenHidden { return (true, false) }
        let c = model.config
        if c.swapsWithSystemDock { return (swapHidden, true) }
        if autoHideOn && !revealed { return (true, c.placement == .edge) }
        return (false, false)
    }

    private func updateVisibility(animated: Bool) {
        let (hidden, slide) = desiredHidden()
        isHidden = hidden
        syncStrip()
        if hidden {
            panel.ignoresMouseEvents = true
        }
        let useSlide = hidden && slide
        let targetFrame = useSlide ? slidFrame : shownFrame
        let canMove = dragStartMouse == nil && shownFrame != .zero
        animGeneration += 1
        let generation = animGeneration

        guard animated else {
            if canMove && panel.frame != targetFrame { panel.setFrame(targetFrame, display: true) }
            let alpha: CGFloat = hidden ? 0 : 1
            if panel.alphaValue != alpha { panel.alphaValue = alpha }
            return
        }

        // A neighbouring display along the slide path would show the dock passing by: fade it as well.
        let crossesOtherScreen = NSScreen.screens.contains { $0.frame != screenFrame && $0.frame.intersects(slidFrame) }

        if hidden && useSlide {
            guard canMove else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.26
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().setFrame(targetFrame, display: true)
                if crossesOtherScreen { panel.animator().alphaValue = 0 }
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    // Alpha only at the very end, and only if nothing re-showed the dock meanwhile.
                    guard let self = self, self.animGeneration == generation else { return }
                    self.panel.alphaValue = 0
                }
            })
        } else if hidden {
            if panel.alphaValue < 0.01 {
                if canMove && panel.frame != shownFrame { panel.setFrame(shownFrame, display: false) }
                return
            }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                panel.animator().alphaValue = 0
            }
        } else if canMove && panel.frame != shownFrame {
            // Coming back from a slide: visible first, then slide in.
            if crossesOtherScreen {
                panel.alphaValue = 0
            } else {
                panel.alphaValue = 1
            }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(shownFrame, display: true)
                if crossesOtherScreen { panel.animator().alphaValue = 1 }
            }
        } else {
            if canMove && panel.frame != shownFrame { panel.setFrame(shownFrame, display: true) }
            if panel.alphaValue > 0.99 { return }
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                panel.animator().alphaValue = 1
            }
        }
    }

    // MARK: Dragging floating docks by their rim

    func dragChanged() {
        let mouse = NSEvent.mouseLocation
        if dragStartMouse == nil {
            dragStartMouse = mouse
            dragStartOrigin = panel.frame.origin
        }
        guard let start = dragStartMouse, let origin = dragStartOrigin else { return }
        panel.setFrameOrigin(NSPoint(x: origin.x + mouse.x - start.x, y: origin.y + mouse.y - start.y))
    }

    func dragEnded() {
        defer {
            dragStartMouse = nil
            dragStartOrigin = nil
        }
        guard dragStartMouse != nil, model.config.placement == .floating else { return }
        let m = model.metrics
        let fx = (panel.frame.minX + m.margin - screenFrame.minX) / max(1, screenFrame.width)
        let fy = (panel.frame.minY + m.margin - screenFrame.minY) / max(1, screenFrame.height)
        HarborStore.shared.updateDock(dockID) { dock in
            dock.floatX = Double(min(max(fx, 0), 1))
            dock.floatY = Double(min(max(fy, 0), 1))
        }
    }
}
