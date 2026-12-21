import AppKit
import SwiftUI

/// Floating panel that can take keyboard focus (for the search field) without activating Harbor.
final class GalleryPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 820, height: 520),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        MainActor.assumeIsolated {
            WidgetGallery.shared.close()
        }
    }
}

/// v1.2 widget gallery: search, categories, live previews of every size, click or drag to add.
@MainActor
final class WidgetGallery: ObservableObject {
    static let shared = WidgetGallery()

    @Published var targetDockID: UUID?
    @Published var query = ""
    @Published var category: WidgetCategory? = nil
    @Published var lastAdded = ""

    private var panel: GalleryPanel?
    private var monitors: [Any] = []
    private var clearTask: DispatchWorkItem?

    static let size = NSSize(width: 820, height: 520)

    var isShown: Bool { panel?.isVisible ?? false }

    func toggle(dockID: UUID?, controller: DockController?) {
        if isShown { close() } else { show(dockID: dockID, controller: controller) }
    }

    func show(dockID: UUID?, controller: DockController?) {
        PopoverController.shared.close()
        targetDockID = dockID ?? defaultDockID()
        lastAdded = ""
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.setFrame(frame(for: controller), display: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        installMonitors()
    }

    func close() {
        removeMonitors()
        panel?.orderOut(nil)
    }

    func add(_ kind: WidgetKind, size: WidgetSize) {
        guard let dockID = targetDockID ?? defaultDockID() else {
            NSSound.beep()
            return
        }
        WidgetActions.insert(kind, size: size, toDock: dockID, near: nil)
        noteAdded(kind, dockID: dockID)
    }

    func noteAdded(_ kind: WidgetKind, dockID: UUID) {
        let name = HarborStore.shared.state.docks.first { $0.id == dockID }?.name ?? "dock"
        lastAdded = "Added \(kind.title) to “\(name)”"
        clearTask?.cancel()
        let task = DispatchWorkItem {
            MainActor.assumeIsolated { WidgetGallery.shared.lastAdded = "" }
        }
        clearTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: task)
    }

    /// First enabled dock that already has widgets, else the first enabled dock.
    func defaultDockID() -> UUID? {
        let docks = HarborStore.shared.state.docks
        if let d = docks.first(where: { $0.enabled && $0.items.contains { $0.kind == .widget } }) { return d.id }
        return docks.first(where: { $0.enabled })?.id ?? docks.first?.id
    }

    // MARK: Window

    private func makePanel() -> GalleryPanel {
        let panel = GalleryPanel()
        let host = NSHostingView(rootView: WidgetGalleryView(gallery: self))
        host.frame = NSRect(origin: .zero, size: WidgetGallery.size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        return panel
    }

    private func frame(for controller: DockController?) -> NSRect {
        let size = WidgetGallery.size
        let mouse = NSEvent.mouseLocation
        let screen = controller?.panel.screen
            ?? NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
        let vis = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var origin = NSPoint(x: vis.midX - size.width / 2, y: vis.midY - size.height / 2)
        if let c = controller {
            let local = c.containerRect(for: c.model.metrics.bandRect)
            let band = NSRect(x: c.panel.frame.minX + local.minX, y: c.panel.frame.minY + local.minY,
                              width: local.width, height: local.height)
            let gap: CGFloat = 12
            switch c.model.metrics.anchor {
            case .bottom: origin = NSPoint(x: band.midX - size.width / 2, y: band.maxY + gap)
            case .top: origin = NSPoint(x: band.midX - size.width / 2, y: band.minY - gap - size.height)
            case .left: origin = NSPoint(x: band.maxX + gap, y: band.midY - size.height / 2)
            case .right: origin = NSPoint(x: band.minX - gap - size.width, y: band.midY - size.height / 2)
            }
        }
        origin.x = min(max(origin.x, vis.minX + 8), vis.maxX - size.width - 8)
        origin.y = min(max(origin.y, vis.minY + 8), vis.maxY - size.height - 8)
        return NSRect(origin: origin, size: size)
    }

    // MARK: Click-outside

    private func installMonitors() {
        removeMonitors()
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { WidgetGallery.shared.close() }
            }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { event in
            MainActor.assumeIsolated {
                let gallery = WidgetGallery.shared
                if let panel = gallery.panel, event.window !== panel {
                    gallery.close()
                }
            }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func removeMonitors() {
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors.removeAll()
    }
}

// MARK: - Gallery content

struct WidgetGalleryView: View {
    @ObservedObject var gallery: WidgetGallery
    @ObservedObject private var store = HarborStore.shared
    @FocusState private var searchFocused: Bool

    private var filtered: [WidgetKind] {
        let q = gallery.query.trimmingCharacters(in: .whitespaces).lowercased()
        return WidgetKind.allCases.filter { kind in
            (gallery.category == nil || kind.galleryCategory == gallery.category)
                && (q.isEmpty || kind.searchText.contains(q))
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HarborTheme.dockRadius, style: .continuous)
        let theme = store.state.widgets.theme
        VStack(spacing: 0) {
            header
            categoryBar
            Rectangle().fill(HarborTheme.panelBorder(theme)).frame(height: 1)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(filtered) { kind in
                        GalleryRow(kind: kind, gallery: gallery)
                    }
                    if filtered.isEmpty {
                        Text("No widgets match “\(gallery.query)”.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }
                }
                .padding(14)
            }
            footer
        }
        .frame(width: WidgetGallery.size.width, height: WidgetGallery.size.height)
        // v1.3: the browser is a solid panel in the theme's colour (#16171B on Dark Glass)
        // with a 1 px hairline, like the popovers.
        .background(shape.fill(HarborTheme.panelBackground(theme)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(HarborTheme.panelBorder(theme), lineWidth: 1))
        .monospacedDigit()
        .environment(\.colorScheme, HarborTheme.colorScheme(theme))
        .onExitCommand { gallery.close() }
        .onAppear { searchFocused = true }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Widgets").font(.system(size: 18, weight: .bold))
            Text("\(filtered.count)")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.1)))
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search widgets", text: $gallery.query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                if !gallery.query.isEmpty {
                    Button { gallery.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
            .overlay(Capsule().strokeBorder(Color.accentColor.opacity(searchFocused ? 0.7 : 0), lineWidth: 1))
            Picker("Add to", selection: Binding(
                get: { gallery.targetDockID ?? store.state.docks.first?.id ?? UUID() },
                set: { gallery.targetDockID = $0 }
            )) {
                ForEach(store.state.docks) { dock in
                    Text(dock.name).tag(dock.id)
                }
            }
            .pickerStyle(.menu)
            .frame(width: 170)
            .help("Clicked widgets are added to this dock")
            Button { gallery.close() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip(nil, title: "All", symbol: "square.grid.2x2", count: WidgetKind.allCases.count)
                ForEach(WidgetCategory.allCases) { cat in
                    chip(cat, title: cat.rawValue, symbol: cat.symbol,
                         count: WidgetKind.allCases.filter { $0.galleryCategory == cat }.count)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    private func chip(_ cat: WidgetCategory?, title: String, symbol: String, count: Int) -> some View {
        let selected = gallery.category == cat
        return Button {
            gallery.category = cat
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                Text(title)
                Text("\(count)").foregroundStyle(selected ? HarborTheme.chipText(store.state.widgets.theme).opacity(0.7) : Color.secondary)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(selected ? HarborTheme.chipText(store.state.widgets.theme) : Color.primary)
            .background(Capsule().fill(selected ? HarborTheme.chipFill(store.state.widgets.theme) : Color.primary.opacity(0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack {
            if gallery.lastAdded.isEmpty {
                Text("Click a preview to add that size · drag it onto any dock · right-click a widget for its options")
            } else {
                Label(gallery.lastAdded, systemImage: "checkmark.circle.fill").foregroundStyle(HarborTheme.accentOK)
            }
            Spacer()
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.05))
    }
}

struct GalleryRow: View {
    let kind: WidgetKind
    @ObservedObject var gallery: WidgetGallery

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    GlyphWell(symbol: kind.symbol, tint: kind.accent, side: 22)
                    Text(kind.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                }
                Text(kind.blurb).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                Text(kind.galleryCategory.rawValue).font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
            }
            .frame(width: 190, alignment: .leading)
            HStack(alignment: .bottom, spacing: 14) {
                ForEach(WidgetSize.allCases) { size in
                    GalleryPreviewCell(kind: kind, size: size, gallery: gallery)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.04)))
    }
}

struct GalleryPreviewCell: View {
    let kind: WidgetKind
    let size: WidgetSize
    @ObservedObject var gallery: WidgetGallery
    @State private var hover = false

    static let tile: CGFloat = 50
    static let spacing: CGFloat = 6

    var body: some View {
        let span = kind.span(for: size)
        let width = GalleryPreviewCell.tile * CGFloat(span) + GalleryPreviewCell.spacing * CGFloat(span - 1)
        VStack(spacing: 4) {
            WidgetTile(kind: kind, size: size, tile: GalleryPreviewCell.tile, isPreview: true,
                       slot: WidgetSize.allCases.firstIndex(of: size) ?? 0)
                .frame(width: width, height: GalleryPreviewCell.tile)
                .allowsHitTesting(false)
                .overlay(
                    RoundedRectangle(cornerRadius: HarborTheme.tileRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(hover ? 0.55 : 0), lineWidth: 1.5)
                )
                .scaleEffect(hover ? 1.03 : 1)
                .animation(.easeOut(duration: 0.12), value: hover)
            Text(span == 1 ? size.title : "\(size.title) · \(span)×")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(hover ? Color.primary : Color.secondary)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { gallery.add(kind, size: size) }
        .onDrag { WidgetDrag.provider(kind: kind, size: size) }
        .help("Click to add \(size.title.lowercased()) \(kind.title) · or drag it onto a dock")
    }
}
