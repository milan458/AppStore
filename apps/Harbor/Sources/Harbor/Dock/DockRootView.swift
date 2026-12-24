import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DockRootView: View {
    @ObservedObject var model: DockViewModel
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        let m = model.metrics
        ZStack(alignment: .topLeading) {
            Color.clear
            if model.config.collapse {
                CollapsedPill(config: model.config, vertical: m.anchor.isVertical)
                    .frame(width: m.collapsedPillRect.width, height: m.collapsedPillRect.height)
                    .offset(x: m.collapsedPillRect.minX, y: m.collapsedPillRect.minY)
                    .opacity(model.collapsed ? 1 : 0)
                    .allowsHitTesting(false)
            }
            dockBody(m)
                .opacity(model.collapsed ? 0 : 1)
                .offset(model.collapsed ? DockSlide.collapseOffset(m) : .zero) // v1.2: slide in from the edge
                .allowsHitTesting(!model.collapsed)
        }
        .frame(width: m.panelSize.width, height: m.panelSize.height, alignment: .topLeading)
        // Labels, dots and separators follow the backdrop: dark, unless the dock matches a light theme.
        .environment(\.colorScheme, model.config.colorScheme(store.state.widgets.theme))
        .environment(\.dockLook, model.config.look)
    }

    private func collapseAnchor(_ a: AnchorSide) -> UnitPoint {
        switch a {
        case .bottom: return .bottom
        case .top: return .top
        case .left: return .leading
        case .right: return .trailing
        }
    }

    @ViewBuilder
    private func dockBody(_ base: DockMetrics) -> some View {
        // v1.3 widget magnification: the drawn layout spreads around the pointer; the base
        // layout (hit-testing, popover anchors, panning) is untouched.
        let m = model.widgetMagnifyActive && !model.collapsed
            ? base.magnified(items: model.items, mouseMain: model.mouseMain) : base
        ZStack(alignment: .topLeading) {
            Color.clear
            DockBandBackground(config: model.config, targeted: model.dropTargeted, metrics: m, joined: model.flyoutJoined) // v1.2: notch hang
                .animation(HarborTheme.magnify, value: m.bandRect)
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .onChanged { _ in
                            if model.config.placement == .floating {
                                model.controller?.dragChanged()
                            }
                        }
                        .onEnded { _ in
                            model.controller?.dragEnded()
                        }
                )
                .onDrop(of: [UTType.fileURL, DockDrag.type], isTargeted: Binding(
                    get: { model.dropTargeted },
                    set: { model.dropTargeted = $0 }
                )) { providers in
                    let dockID = model.config.id
                    if DockDrag.handle(providers, toDock: dockID, near: nil) { return true }
                    DropLoader.loadFileURLs(providers) { urls in
                        let items = urls.map { DockItem.fileSystem(url: $0) }
                        HarborStore.shared.addItems(items, toDock: dockID)
                    }
                    return true
                }
            ZStack(alignment: .topLeading) { // v1.2 scrolling wide dock: tiles clipped to the band
            ForEach(model.items) { display in
                if let rect = m.itemRects[display.id] {
                    DockTileView(display: display, model: model, widgetScale: m.widgetScales[display.id] ?? 1)
                        .frame(width: rect.width, height: rect.height)
                        .modifier(WaterBob(water: model.water, place: m.anchor.isVertical
                            ? (rect.midY - m.bandRect.minY) / max(1, m.bandRect.height) : (rect.midX - m.bandRect.minX) / max(1, m.bandRect.width),
                                           side: m.anchor))
                        .offset(x: rect.minX, y: rect.minY)
                        .animation(base.widgetMagnify > 1.001 ? HarborTheme.magnify : nil, value: rect)
                        .zIndex(model.hoveredID == display.id ? 10 : 0)
                }
            }
            }
            .frame(width: m.panelSize.width, height: m.panelSize.height, alignment: .topLeading)
            .mask(alignment: .topLeading) { DockScrollMask(metrics: m) } // v1.2 end
        }
        .frame(width: m.panelSize.width, height: m.panelSize.height, alignment: .topLeading)
    }
}

/// The handle a collapsed dock shrinks to.
struct CollapsedPill: View {
    let config: DockConfig
    let vertical: Bool

    var body: some View {
        ZStack {
            if config.background == .theme || config.background == .invisible {
                Capsule().fill(HarborTheme.dockTint(HarborStore.shared.state.widgets.theme).opacity(0.95))
            } else if config.background == .tinted {
                Capsule().fill(Color(hex: config.tintHex).opacity(max(0.5, config.tintOpacity)))
            } else {
                VisualEffectBlur(material: .hudWindow, cornerRadius: 4)
                    .clipShape(Capsule())
                Capsule().fill(Color.white.opacity(0.35))
            }
            Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
        }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }
}

struct DockBackgroundView: View {
    let config: DockConfig
    let targeted: Bool
    /// v1.7: one surface with an open widget panel, so it takes the panel's colour and outline.
    var joined = false
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        let theme = store.state.widgets.theme
        let skin = config.panelSkin(theme)
        let radius = config.effectiveCornerRadius(theme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let glass = config.drawsBar && config.background == .glass
        let glow = joined || !config.drawsBar ? "" : (config.surfaceTone?.glow ?? "")
        ZStack {
            switch config.drawsBar ? config.background : .invisible {
            case .theme:
                // v1.3: the theme's tint over a behind-window blur. Dark Glass is the spec's
                // rgba(18, 19, 23, 0.78); AppKit's blur has no saturation control, so the
                // spec's saturate(160%) is whatever the system material applies.
                VisualEffectBlur(material: .hudWindow, cornerRadius: radius, light: theme.isLight)
                    .clipShape(shape)
                shape.fill(HarborTheme.dockTint(theme))
            case .glass:
                // The glass itself is behind this whole stack; see `glass`.
                // It gives way to the panel's cover when one opens, so the two are the same glass.
                shape.fill(GlassBar.veil(config)).opacity(joined ? 0 : 1)
                    .animation(.easeOut(duration: 0.14), value: joined)
            case .tinted where config.isShelf:
                ShelfBar(config: config).opacity(joined ? 0 : 1)
            case .tinted:
                ColorFill(hex: config.tintHex, hex2: config.tintHex2)
                    .overlay {
                        if let tone = config.surfaceTone, tone.finish != .plain {
                            DockFinish(tone: tone, light: config.lightBackdrop ?? false, moving: config.movingLight)
                        }
                    }
                    .opacity(config.tintOpacity).clipShape(shape)
            case .image:
                PictureFill(path: config.imagePath, dim: config.imageDim).clipShape(shape)
            case .invisible:
                // Nearly transparent so the band still receives drops and drags.
                shape.fill(Color.black.opacity(0.001))
            }
            if config.drawsBar {
                ZStack {
                    shape.fill(skin.background)
                    shape.strokeBorder(skin.border, lineWidth: 1)
                }
                .opacity(joined ? (skin.cover ?? 1) : 0)
                .animation(.easeOut(duration: 0.14), value: joined)
            }
            if targeted {
                shape.strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            } else if config.showBorder && config.background == .theme && config.drawsBar && !joined {
                shape.strokeBorder(HarborTheme.dockBorder(theme), lineWidth: 1)
            } else if !glow.isEmpty {
                shape.strokeBorder(Color(hex: glow).opacity(0.75), lineWidth: 1.2)
            } else if config.showBorder && config.drawsBar && !joined && !glass && !config.isShelf {
                shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
            }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(config.showShadow && config.drawsBar && !glass ? 0.28 : 0), radius: 8, y: 2)
        .shadow(color: glow.isEmpty ? Color.clear : Color(hex: glow).opacity(0.5), radius: glow.isEmpty ? 0 : 7)
        .background {
            // Outside the group above, which would flatten it into a picture.
            if glass { GlassBar(config: config) }
        }
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var cornerRadius: CGFloat = 0
    /// v1.3: a light blur for light themes (`.hudWindow` is always dark).
    var light = false

    private func apply(to view: NSVisualEffectView) {
        view.material = light ? .popover : material
        view.appearance = light ? NSAppearance(named: NSAppearance.Name.aqua) : nil
    }

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        apply(to: view)
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = VisualEffectBlur.mask(radius: cornerRadius)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        apply(to: view)
        view.maskImage = VisualEffectBlur.mask(radius: cornerRadius)
    }

    /// Behind-window blur ignores SwiftUI clipping, so round its corners with a stretchable mask.
    static func mask(radius: CGFloat) -> NSImage? {
        guard radius > 0.5 else { return nil }
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// One tile: icon (with magnification), label, running dot, badge, drops, context menu.
struct DockTileView: View {
    let display: DisplayItem
    @ObservedObject var model: DockViewModel
    /// v1.3: this widget's magnification (1 for everything else, and when magnification is off).
    var widgetScale: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var running = RunningAppsMonitor.shared
    @ObservedObject private var badges = BadgeService.shared
    @ObservedObject private var trash = TrashStore.shared
    @State private var dropTargeted = false
    @State private var spring: DispatchWorkItem?

    private var item: DockItem { display.item }

    /// v1.3: this widget's position among the dock's widgets (Contrast alternates by it).
    private var widgetSlot: Int {
        var n = 0
        for other in model.items {
            if other.id == display.id { return n }
            if other.item.kind == .widget { n += 1 }
        }
        return n
    }

    var body: some View {
        let m = model.metrics
        let magnifiable = !model.flyoutJoined && !display.isPlaceholder && item.kind != .widget && item.kind != .separator && item.kind != .spacer
        let scale = m.scale(for: display.id, mouseMain: model.mouseMain, magnifiable: magnifiable)
        let hovered = model.hoveredID == display.id
        let runningApp = running.runningApp(for: item)

        tileContent(runningApp: runningApp, hovered: hovered)
            .overlay(alignment: .bottom) {
                if model.config.isShelf && !model.flyoutJoined { reflection(m.tile) }
            }
            .scaleEffect(scale, anchor: scaleAnchor(m.anchor))
            // With Reduce Motion widgets don't magnify; the hovered one gets a soft highlight.
            .overlay {
                if item.kind == .widget && hovered && reduceMotion && m.widgetMagnify > 1.001 {
                    RoundedRectangle(cornerRadius: HarborTheme.tileCornerRadius(HarborStore.shared.state.widgets.theme, tile: m.tile),
                                     style: .continuous)
                        .fill(Color.primary.opacity(0.10))
                        .padding(1)
                        .allowsHitTesting(false)
                }
            }
            // v1.3 press feedback: 0.97 over 120 ms, cubic-bezier(0.22, 1, 0.36, 1).
            .scaleEffect(model.pressedID == display.id && item.kind != .separator ? HarborTheme.pressScale : 1)
            .animation(HarborTheme.press, value: model.pressedID == display.id)
            .overlay(alignment: indicatorAlignment(m.anchor)) {
                if runningApp != nil && model.config.indicator != .none {
                    RunningIndicator(style: model.config.indicator, vertical: m.anchor.isVertical)
                        .offset(indicatorOffset(m))
                }
            }
            .overlay(alignment: labelAlignment(m.anchor)) {
                // A point at the middle of the tile's open side; the label grows away from it.
                Color.clear
                    .frame(width: 0, height: 0)
                    .overlay(alignment: labelGrowth(m.anchor)) {
                        if hovered && showsLabel { labelView.fixedSize() }
                    }
                    .offset(labelOffset(m.anchor, by: m.tile * (scale - 1) + 8))
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if display.isPlaceholder {
                    DockActions.showSettings(dockID: model.config.id)
                } else {
                    DockActions.primaryClick(display, controller: model.controller)
                }
            }
            .onDrop(of: [UTType.fileURL, DockDrag.type], isTargeted: $dropTargeted) { providers in
                if item.kind == .trash && DockDrag.handleRemove(providers) { return true }
                if !display.isRunningExtra && !display.isPlaceholder,
                   DockDrag.handle(providers, toDock: model.config.id, near: item.id) {
                    return true
                }
                if DockDrag.handle(providers, toDock: model.config.id, near: nil) { return true }
                return handleDrop(providers)
            }
            .onChange(of: dropTargeted) { _, inside in armSpring(inside) }
            .onDrag {
                if display.isRunningExtra || display.isPlaceholder {
                    return NSItemProvider()
                }
                return DockDrag.provider(for: item.id)
            }
            .contextMenu { contextMenu(runningApp: runningApp) }
    }

    // MARK: Content

    /// Only what has a picture or a tile; separators and gaps leave the shelf bare.
    @ViewBuilder
    private func reflection(_ tile: CGFloat) -> some View {
        let depth = max(3, min(14, CGFloat(model.config.padding) - ShelfBar.lip))
        if [.app, .folder, .file].contains(item.kind) && item.customIcon.isEmpty && !display.isPlaceholder {
            ShelfReflection(picture: IconCache.icon(forPath: item.path), hex: "", tile: tile, depth: depth)
        } else if item.kind == .widget {
            ShelfReflection(picture: nil, hex: ShelfReflection.hex(item, plate: model.config.plate.hex, style: item.widget.styleInUse(item.widgetStyle, size: item.widgetSize, look: model.config.look.worn)),
                            tile: tile, depth: depth)
        }
    }

    @ViewBuilder
    private func tileContent(runningApp: NSRunningApplication?, hovered: Bool) -> some View {
        let m = model.metrics
        if display.isPlaceholder {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                .overlay(
                    VStack(spacing: 2) {
                        Image(systemName: "plus")
                        Text("Drop apps").font(.system(size: 9))
                    }
                    .foregroundStyle(.secondary)
                )
        } else {
            switch item.kind {
            case .app, .folder, .file:
                ZStack(alignment: .topTrailing) {
                    Group {
                        if item.customIcon.isEmpty {
                            Image(nsImage: IconCache.icon(forPath: item.path))
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                        } else {
                            CustomIconView(value: item.customIcon, tint: item.iconTint)
                        }
                    }
                    .opacity(item.kind == .app && !FileManager.default.fileExists(atPath: item.path) ? 0.35 : 1)
                    .brightness(dropTargeted ? -0.15 : 0)
                    if model.config.showBadges, item.kind == .app,
                       let badge = badges.badge(for: item, running: runningApp) {
                        BadgeView(text: badge, tile: m.tile)
                    }
                }
            case .link:
                if item.customIcon.isEmpty {
                    LinkTileIcon(item: item)
                } else {
                    CustomIconView(value: item.customIcon, tint: item.iconTint)
                }
            case .group:
                if item.customIcon.isEmpty {
                    IconStack(paths: item.children.map { $0.path }).brightness(dropTargeted ? -0.15 : 0)
                } else {
                    CustomIconView(value: item.customIcon, tint: item.iconTint)
                }
            case .openApps:
                OpenAppsTileIcon().brightness(dropTargeted ? -0.15 : 0)
            case .window:
                MinimizedWindowIcon(item: item)
            case .toolbar:
                ToolbarTile(tile: m.tile, side: m.anchor)
            case .trash:
                Image(nsImage: NSImage(named: trash.isFull ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage())
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .brightness(dropTargeted ? -0.2 : 0)
            case .separator:
                if !m.islands.isEmpty {
                    Color.clear
                } else if m.anchor.isVertical {
                    Capsule().fill(Color.primary.opacity(0.25)).frame(width: m.tile * 0.8, height: 1.5)
                } else {
                    Capsule().fill(Color.primary.opacity(0.25)).frame(width: 1.5, height: m.tile * 0.8)
                }
            case .spacer:
                if display.isAddWidget {
                    AddWidgetTile(tile: m.tile, vertical: m.anchor.isVertical)
                } else {
                    Color.clear
                }
            case .widget:
                MagnifiedWidgetTile(item: item, baseTile: m.tile, vertical: m.anchor.isVertical, slot: widgetSlot,
                                    scale: widgetScale)
            }
        }
    }

    private var labelView: some View {
        Text(item.kind == .app && display.isRunningExtra ? (item.title.isEmpty ? item.displayName : item.title) : item.displayName)
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.15)))
    }

    // MARK: Drops

    /// A file held over a folder, group or the running apps opens it after a moment.
    private func armSpring(_ inside: Bool) {
        spring?.cancel()
        spring = nil
        guard inside, [.folder, .group, .openApps].contains(item.kind) else { return }
        let display = self.display
        let controller = model.controller
        let work = DispatchWorkItem {
            MainActor.assumeIsolated { DockActions.springOpen(display, controller: controller) }
        }
        spring = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let item = self.item
        let display = self.display
        let controller = model.controller
        switch item.kind {
        case .group:
            let dockID = model.config.id
            DropLoader.loadFileURLs(providers) { urls in
                DockActions.drop(urls, onGroup: display, dockID: dockID, controller: controller)
            }
            return true
        case .openApps:
            DropLoader.loadFileURLs(providers) { urls in
                controller?.showPopover(OpenAppsView(files: urls), size: DockActions.openAppsSize(),
                                        forItem: display.id, activate: true, key: "open-with")
            }
            return true
        case .window:
            return false
        case .app:
            DropLoader.loadFileURLs(providers) { urls in DockActions.open(urls: urls, withApp: item) }
            return true
        case .trash:
            DropLoader.loadFileURLs(providers) { urls in DockActions.moveToTrash(urls) }
            return true
        case .folder:
            DropLoader.loadFileURLs(providers) { urls in DockActions.copy(urls: urls, into: item.path) }
            return true
        case .widget where item.widget == .shelf:
            DropLoader.loadFileURLs(providers) { urls in ShelfStore.shared.add(urls) }
            return true
        default:
            let dockID = model.config.id
            let index = model.config.items.firstIndex { $0.id == item.id }
            DropLoader.loadFileURLs(providers) { urls in
                let items = urls.map { DockItem.fileSystem(url: $0) }
                HarborStore.shared.addItems(items, toDock: dockID, at: index.map { $0 + 1 })
            }
            return true
        }
    }

    // MARK: Context menu

    @ViewBuilder
    private func contextMenu(runningApp: NSRunningApplication?) -> some View {
        let dockID = model.config.id
        if display.isPlaceholder {
            Button("Dock Settings…") { DockActions.showSettings(dockID: dockID) }
        } else {
            switch item.kind {
            case .app:
                Button(runningApp == nil ? "Open" : "Show") { DockActions.openApp(item) }
                if runningApp != nil {
                    Button("Hide") { DockActions.hide(item) }
                    Button("Quit") { DockActions.quit(item) }
                    Button("Quit All Apps…") { DockActions.quitAll() }
                }
                Divider()
                Button("Show in Finder") { DockActions.revealInFinder(item.path) }
                if model.config.windowPreviews, let bid = runningApp?.bundleIdentifier ?? (item.bundleID.isEmpty ? nil : item.bundleID) {
                    let excluded = HarborStore.shared.settings.previewExcludedBundleIDs.contains(bid)
                    Button(excluded ? "Show Window Previews for This App" : "Don't Preview This App's Windows") {
                        if excluded {
                            HarborStore.shared.state.settings.previewExcludedBundleIDs.removeAll { $0 == bid }
                        } else {
                            HarborStore.shared.state.settings.previewExcludedBundleIDs.append(bid)
                        }
                    }
                }
            case .folder, .file:
                if item.kind == .file {
                    Button("Quick Look") { QuickLook.shared.show([URL(fileURLWithPath: item.path)], index: 0) }
                }
                Button("Open") { NSWorkspace.shared.open(URL(fileURLWithPath: item.path)) }
                Button("Show in Finder") { DockActions.revealInFinder(item.path) }
            case .trash:
                Button("Show What's Inside") { DockActions.primaryClick(display, controller: model.controller) }
                Button("Open in Finder") { DockActions.openTrash() }
                Divider()
                Button("Empty Trash…") { TrashStore.shared.empty() }
                    .disabled(!trash.isFull)
            case .openApps:
                Button("Quit All Apps…") { DockActions.quitAll() }
            case .window:
                Button("Bring Back") { MinimizedWindows.shared.restore(display.id) }
                Button("Close Window") { MinimizedWindows.shared.close(display.id) }
            case .toolbar:
                Button(HarborStore.shared.settings.toolbarOpen ? "Close Toolbar" : "Open Toolbar") {
                    DockActions.primaryClick(display, controller: model.controller)
                }
            case .link:
                Button("Open Link") { DockActions.primaryClick(display, controller: model.controller) }
            case .widget:
                WidgetContextMenuItems(item: item, dockID: dockID, display: display, controller: model.controller)
            case .spacer where display.isAddWidget:
                Button("Widget Gallery…") { WidgetGallery.shared.show(dockID: dockID, controller: model.controller) }
            default:
                EmptyView()
            }
            if !display.isRunningExtra && CustomIcons.canCustomize(item.kind) {
                Menu("Change Icon") {
                    IconMenuItems(item: item) { value, tint in
                        CustomIcons.setIcon(value, tint: tint, forItem: item.id, inDock: dockID)
                    }
                }
            }
            Divider()
            if display.isRunningExtra {
                if item.kind == .app {
                    Button("Keep in Dock") {
                        var pinned = item
                        pinned.id = UUID()
                        pinned.title = ""
                        HarborStore.shared.addItems([pinned], toDock: dockID)
                    }
                }
            } else {
                Button("Remove from Dock") { HarborStore.shared.removeItem(item.id, fromDock: dockID) }
            }
            Divider()
            Button("Dock Settings…") { DockActions.showSettings(dockID: dockID) }
        }
    }

    // MARK: Geometry helpers

    private func scaleAnchor(_ a: AnchorSide) -> UnitPoint {
        switch a {
        case .bottom: return .bottom
        case .top: return .top
        case .left: return .leading
        case .right: return .trailing
        }
    }

    private func indicatorAlignment(_ a: AnchorSide) -> Alignment {
        switch a {
        case .bottom: return .bottom
        case .top: return .top
        case .left: return .leading
        case .right: return .trailing
        }
    }

    private func indicatorOffset(_ m: DockMetrics) -> CGSize {
        let d = m.padding * 0.55
        switch m.anchor {
        case .bottom: return CGSize(width: 0, height: d)
        case .top: return CGSize(width: 0, height: -d)
        case .left: return CGSize(width: -d, height: 0)
        case .right: return CGSize(width: d, height: 0)
        }
    }

    private func labelAlignment(_ a: AnchorSide) -> Alignment {
        switch a {
        case .bottom: return .top
        case .top: return .bottom
        case .left: return .trailing
        case .right: return .leading
        }
    }

    private func labelGrowth(_ a: AnchorSide) -> Alignment {
        switch a {
        case .bottom: return .bottom
        case .top: return .top
        case .left: return .leading
        case .right: return .trailing
        }
    }

    private func labelOffset(_ a: AnchorSide, by distance: CGFloat) -> CGSize {
        switch a {
        case .bottom: return CGSize(width: 0, height: -distance)
        case .top: return CGSize(width: 0, height: distance)
        case .left: return CGSize(width: distance, height: 0)
        case .right: return CGSize(width: -distance, height: 0)
        }
    }

    /// Widgets that open on hover show their name in the panel instead.
    private var showsLabel: Bool {
        guard model.config.showLabels, item.kind != .separator, item.kind != .spacer, !display.isPlaceholder else { return false }
        return !(item.kind == .widget && !display.isAddWidget && HarborStore.shared.settings.widgetHoverPanels)
    }
}

struct RunningIndicator: View {
    let style: IndicatorStyle
    let vertical: Bool

    var body: some View {
        switch style {
        case .dot:
            Circle().fill(Color.primary.opacity(0.75)).frame(width: 4, height: 4)
        case .line:
            if vertical {
                Capsule().fill(Color.accentColor).frame(width: 3, height: 14)
            } else {
                Capsule().fill(Color.accentColor).frame(width: 14, height: 3)
            }
        case .none:
            EmptyView()
        }
    }
}

struct BadgeView: View {
    let text: String
    let tile: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: max(9, tile * 0.22), weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: tile * 0.36, minHeight: tile * 0.36)
            .background(Capsule().fill(Color.red))
            .offset(x: tile * 0.08, y: -tile * 0.06)
    }
}

struct LinkTileIcon: View {
    let item: DockItem

    var body: some View {
        let host = URL(string: item.link.contains("://") ? item.link : "https://" + item.link)?.host ?? item.link
        let hue = Double(host.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 360 }) / 360
        let letter = String(host.replacingOccurrences(of: "www.", with: "").prefix(1)).uppercased()
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(LinearGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.85),
                                              Color(hue: hue, saturation: 0.7, brightness: 0.6)],
                                     startPoint: .top, endPoint: .bottom))
            VStack(spacing: 0) {
                Text(letter.isEmpty ? "?" : letter)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Image(systemName: "link")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(3)
    }
}
