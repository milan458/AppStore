import AppKit
import SwiftUI
import Combine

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
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DockViewModel: ObservableObject {
    @Published var config: DockConfig
    @Published var items: [DisplayItem] = []
    @Published var metrics = DockMetrics()
    @Published var hoveredID: String?
    @Published var mouseMain: CGFloat?
    @Published var dropTargeted = false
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

        apply(config: config)
        panel.orderFrontRegardless()
    }

    func update(config: DockConfig, screen: NSScreen) {
        screenFrame = screen.frame
        visibleFrame = screen.visibleFrame
        if config != model.config {
            apply(config: config)
        } else {
            relayout()
        }
    }

    private func apply(config: DockConfig) {
        let wasCollapsible = model.config.collapse
        model.config = config
        if config.desktopLevel {
            // Just above the Finder's desktop icons: behind every app window.
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        } else {
            panel.level = config.alwaysOnTop ? .floating : .normal
        }
        if !config.collapse {
            model.collapsed = false
        } else if !wasCollapsible || isFirstApply {
            model.collapsed = true
        }
        isFirstApply = false
        if config.spaceMode == .allSpaces {
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        } else {
            panel.collectionBehavior = [.stationary, .fullScreenAuxiliary, .ignoresCycle]
        }
        if !config.autoHide || config.collapse {
            revealed = true
        }
        relayout()
    }

    func close() {
        cancellables.removeAll()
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
        if config.showRunningApps {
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
                if !result.isEmpty {
                    var sep = DockItem(kind: .separator)
                    sep.title = "running-separator"
                    result.append(DisplayItem(id: "run-separator", item: sep, isRunningExtra: true, isPlaceholder: false))
                }
                result.append(contentsOf: extras)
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
        let metrics = DockMetrics.compute(config: model.config, items: items)
        if items != model.items { model.items = items }
        if metrics != model.metrics { model.metrics = metrics }
        let size = metrics.panelSize
        let origin = panelOrigin(for: metrics)
        let frame = NSRect(x: origin.x, y: origin.y, width: size.width, height: size.height)
        if dragStartMouse == nil && panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
        hosting.frame = container.bounds
        updateVisibility(animated: false)
    }

    private func panelOrigin(for m: DockMetrics) -> NSPoint {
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
                y = area.maxY - gap - size.height + m.margin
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
        let local = containerRect(for: r)
        return NSRect(x: panel.frame.minX + local.minX, y: panel.frame.minY + local.minY, width: local.width, height: local.height)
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

    func showPopover<V: View>(_ view: V, size: CGSize, forItem id: String, activate: Bool) {
        guard let r = model.metrics.itemRects[id] else { return }
        previewSuppressedID = id
        WindowPreviewController.shared.hide(ifOwner: self)
        PopoverController.shared.show(view, size: size, relativeTo: containerRect(for: r), of: container,
                                      edge: popoverEdge, ownerDockID: dockID, activate: activate)
    }

    // MARK: Mouse tracking (called ~30 times a second)

    func tick(mouse: NSPoint, now: Date) {
        let frame = panel.frame
        let local = CGPoint(x: mouse.x - frame.minX, y: frame.maxY - mouse.y)
        let m = model.metrics

        // Collapse mode: while shrunk, only the pill is live; reaching it expands the dock.
        if model.config.collapse && model.collapsed {
            if model.hoveredID != nil { model.hoveredID = nil }
            if model.mouseMain != nil { model.mouseMain = nil }
            WindowPreviewController.shared.hide(ifOwner: self)
            let overPill = m.collapsedPillRect.insetBy(dx: -10, dy: -10).contains(local)
            let visible = panel.alphaValue > 0.01 && panel.isVisible
            if overPill && visible && !DockManager.shared.menuOpen {
                withAnimation(.easeOut(duration: 0.18)) { model.collapsed = false }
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

        let visible = panel.alphaValue > 0.01 && panel.isVisible
        if inside && visible {
            lastInside = now
            let main = m.anchor.isVertical ? local.y : local.x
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
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
        }

        // Window previews: never while a menu is open or a mouse button is down (dragging, clicking).
        let menuOpen = DockManager.shared.menuOpen
        if model.config.windowPreviews, !menuOpen, NSEvent.pressedMouseButtons == 0,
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

        // Collapse mode: shrink back to the pill shortly after the pointer leaves.
        if model.config.collapse {
            let popoverOpen = PopoverController.shared.isShown && PopoverController.shared.ownerDockID == dockID
            let previewOpen = WindowPreviewController.shared.isShowing(for: self)
            if !inside && !popoverOpen && !previewOpen && !menuOpen && dragStartMouse == nil
                && NSEvent.pressedMouseButtons == 0 && now.timeIntervalSince(lastInside) > 0.6 {
                withAnimation(.easeIn(duration: 0.2)) { model.collapsed = true }
            }
            return
        }

        // Auto-hide
        if model.config.autoHide {
            let popoverOpen = PopoverController.shared.isShown && PopoverController.shared.ownerDockID == dockID
            let previewOpen = WindowPreviewController.shared.isShowing(for: self)
            if revealed {
                if !inside && !popoverOpen && !previewOpen && !menuOpen && now.timeIntervalSince(lastInside) > 0.7 {
                    revealed = false
                    updateVisibility(animated: true)
                }
            } else if shouldReveal(mouse: mouse, local: local) {
                revealed = true
                lastInside = now
                updateVisibility(animated: true)
            }
        }
    }

    private func shouldReveal(mouse: NSPoint, local: CGPoint) -> Bool {
        let m = model.metrics
        if m.bandRect.contains(local) { return true }
        guard model.config.placement == .edge else { return false }
        let frame = panel.frame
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

    private func updateVisibility(animated: Bool) {
        let autoHides = model.config.autoHide && !model.config.collapse
        let shouldShow = !fullscreenHidden && (revealed || !autoHides)
        let target: CGFloat = shouldShow ? 1 : 0
        if !shouldShow {
            panel.ignoresMouseEvents = true
        }
        if panel.alphaValue == target { return }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                panel.animator().alphaValue = target
            }
        } else {
            panel.alphaValue = target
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
