import AppKit
import SwiftUI
import ScreenCaptureKit

struct PreviewWindow: Identifiable {
    let id: UInt32
    let title: String
    let frame: CGRect
    let image: CGImage?
    let isOnScreen: Bool
    /// Known to be minimized (needs Accessibility to tell minimized from "on another Space").
    var isMinimized = false
}

struct PreviewOptions {
    var onScreenOnly = false
    var thumbnailWidth: CGFloat = 200
    var layout: PreviewLayout = .auto
    var compactThreshold = 6
    var includeMinimized = true
    var sort: PreviewSort = .recent
}

struct PreviewResult {
    var windows: [PreviewWindow] = []
    /// Show the compact list instead of thumbnail cards.
    var compact = false
}

enum WindowCatalog {
    static func windows(pid: pid_t, options: PreviewOptions) async -> PreviewResult {
        if CGPreflightScreenCaptureAccess() {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: options.onScreenOnly)
                let candidates = content.windows.filter { w in
                    guard let owner = w.owningApplication, owner.processID == pid else { return false }
                    guard w.windowLayer == 0, w.frame.width >= 80, w.frame.height >= 60 else { return false }
                    let title = w.title ?? ""
                    return w.isOnScreen || !title.isEmpty
                }
                let minimized = minimizedWindows(pid: pid)
                var listed: [(SCWindow, Bool)] = []
                for w in candidates {
                    let isMin = !w.isOnScreen && minimized.contains { m in
                        (!m.title.isEmpty && m.title == (w.title ?? "")) || near(m.frame, w.frame)
                    }
                    if isMin && !options.includeMinimized { continue }
                    listed.append((w, isMin))
                }
                listed = order(listed, sort: options.sort, title: { $0.0.title ?? "" }, id: { $0.0.windowID }, onScreen: { $0.0.isOnScreen })
                let compact: Bool
                switch options.layout {
                case .list: compact = true
                case .thumbnails: compact = false
                case .auto: compact = listed.count > max(1, options.compactThreshold)
                }
                var result: [PreviewWindow] = []
                for (w, isMin) in listed.prefix(compact ? 30 : 12) {
                    var image: CGImage?
                    if w.isOnScreen && !compact {
                        let filter = SCContentFilter(desktopIndependentWindow: w)
                        let config = SCStreamConfiguration()
                        let scale = min(1.0, (options.thumbnailWidth * 2) / max(1, w.frame.width))
                        config.width = max(2, Int(w.frame.width * scale))
                        config.height = max(2, Int(w.frame.height * scale))
                        config.showsCursor = false
                        image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    }
                    result.append(PreviewWindow(id: w.windowID, title: w.title ?? "", frame: w.frame, image: image,
                                                isOnScreen: w.isOnScreen, isMinimized: isMin))
                }
                return PreviewResult(windows: result, compact: compact)
            } catch {
                return axResult(pid: pid, options: options)
            }
        }
        return axResult(pid: pid, options: options)
    }

    /// Without Screen Recording there are no thumbnails, so the compact list is used.
    static func axResult(pid: pid_t, options: PreviewOptions) -> PreviewResult {
        var list = axWindows(pid: pid)
        if !options.includeMinimized { list.removeAll { $0.isMinimized } }
        if options.onScreenOnly { list.removeAll { !$0.isOnScreen } }
        if options.sort == .title {
            list.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        return PreviewResult(windows: list, compact: true)
    }

    /// Fallback without Screen Recording: titles only, via Accessibility (front-to-back order).
    static func axWindows(pid: pid_t) -> [PreviewWindow] {
        guard WindowAX.isTrusted else { return [] }
        var result: [PreviewWindow] = []
        var index: UInt32 = 1
        for w in WindowAX.windows(pid: pid) {
            let title = WindowAX.string(w, kAXTitleAttribute)
            let frame = WindowAX.frame(w)
            if frame.width < 80 || frame.height < 60 { continue }
            let minimized = WindowAX.bool(w, kAXMinimizedAttribute)
            result.append(PreviewWindow(id: index, title: title, frame: frame, image: nil, isOnScreen: !minimized, isMinimized: minimized))
            index += 1
        }
        return result
    }

    private static func minimizedWindows(pid: pid_t) -> [(title: String, frame: CGRect)] {
        guard WindowAX.isTrusted else { return [] }
        return WindowAX.windows(pid: pid)
            .filter { WindowAX.bool($0, kAXMinimizedAttribute) }
            .map { (title: WindowAX.string($0, kAXTitleAttribute), frame: WindowAX.frame($0)) }
    }

    private static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 4 && abs(a.minY - b.minY) < 4 && abs(a.width - b.width) < 4 && abs(a.height - b.height) < 4
    }

    /// "Recent" = front-to-back stacking order of on-screen windows, then the rest in their original order.
    private static func order<T>(_ items: [T], sort: PreviewSort, title: (T) -> String, id: (T) -> CGWindowID,
                                 onScreen: (T) -> Bool) -> [T] {
        switch sort {
        case .title:
            return items.sorted { title($0).localizedStandardCompare(title($1)) == .orderedAscending }
        case .recent:
            var zIndex: [CGWindowID: Int] = [:]
            if let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
                for (i, entry) in info.enumerated() {
                    if let n = entry[kCGWindowNumber as String] as? NSNumber {
                        zIndex[CGWindowID(n.uint32Value)] = i
                    }
                }
            }
            let indexed = items.enumerated().map { (offset: $0.offset, item: $0.element) }
            return indexed.sorted { a, b in
                let za = onScreen(a.item) ? zIndex[id(a.item)] : nil
                let zb = onScreen(b.item) ? zIndex[id(b.item)] : nil
                switch (za, zb) {
                case let (x?, y?): return x < y
                case (.some, nil): return true
                case (nil, .some): return false
                case (nil, nil): return a.offset < b.offset
                }
            }.map { $0.item }
        }
    }
}

@MainActor
final class PreviewModel: ObservableObject {
    @Published var windows: [PreviewWindow] = []
    @Published var appName = ""
    @Published var appIcon: NSImage?
    @Published var loading = true
    @Published var vertical = false
    @Published var compact = false
    var pid: pid_t = 0
    var cardWidth: CGFloat = 200
}

/// Hover previews of an app's windows, shown next to a dock tile.
@MainActor
final class WindowPreviewController {
    static let shared = WindowPreviewController()

    private let panel: DockPanel
    private let model = PreviewModel()
    private weak var owner: DockController?
    private var itemID: String?
    private var lastInside = Date()
    private var loadTask: Task<Void, Never>?
    private var anchorRect: NSRect = .zero
    private var anchorSide: AnchorSide = .bottom
    private var lastEmptyItemID: String?
    private var lastEmptyTime = Date.distantPast

    private init() {
        panel = DockPanel()
        panel.level = .popUpMenu
        let host = FirstMouseHostingView(rootView: WindowPreviewView(model: model))
        panel.contentView = host
    }

    func isShowing(for owner: DockController) -> Bool {
        panel.isVisible && self.owner === owner
    }

    func request(app: NSRunningApplication, itemID: String, anchor: NSRect, edge: AnchorSide, owner: DockController) {
        if self.itemID == itemID && self.owner === owner { return }
        // An app with no windows: don't ask ScreenCaptureKit again on every frame.
        if lastEmptyItemID == itemID && Date().timeIntervalSince(lastEmptyTime) < 2 { return }
        self.itemID = itemID
        self.owner = owner
        anchorRect = anchor
        anchorSide = edge
        lastInside = Date()
        model.pid = app.processIdentifier
        model.appName = app.localizedName ?? ""
        model.appIcon = IconCache.icon(for: app)
        model.loading = true
        model.windows = []
        model.vertical = edge.isVertical
        let settings = HarborStore.shared.settings
        model.cardWidth = CGFloat(max(120, min(360, settings.previewSize)))
        let pid = app.processIdentifier
        var options = PreviewOptions()
        options.onScreenOnly = settings.previewCurrentSpaceOnly
        options.thumbnailWidth = model.cardWidth
        options.layout = settings.previewLayout
        options.compactThreshold = settings.previewCompactThreshold
        options.includeMinimized = settings.previewShowMinimized
        options.sort = settings.previewSort
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            let result = await WindowCatalog.windows(pid: pid, options: options)
            guard let self = self, !Task.isCancelled, self.model.pid == pid, self.itemID == itemID else { return }
            self.model.windows = result.windows
            self.model.compact = result.compact
            self.model.loading = false
            if result.windows.isEmpty {
                self.lastEmptyItemID = itemID
                self.lastEmptyTime = Date()
                self.hide()
            } else {
                self.present()
            }
        }
    }

    /// Per-app exclusions and the "hidden apps" option.
    static func shouldPreview(_ app: NSRunningApplication) -> Bool {
        let settings = HarborStore.shared.settings
        if let bid = app.bundleIdentifier, settings.previewExcludedBundleIDs.contains(bid) { return false }
        if app.isHidden && !settings.previewShowHiddenApps { return false }
        return true
    }

    private func present() {
        let count = CGFloat(max(1, min(model.windows.count, 6)))
        let card = model.cardWidth
        let cardHeight = card * 0.62 + 34
        let size: NSSize
        if model.compact {
            let rows = CGFloat(max(1, min(model.windows.count, 14)))
            size = NSSize(width: 340, height: rows * 30 + 48)
        } else if model.vertical {
            size = NSSize(width: card + 24, height: min(count * (cardHeight + 8) + 40, 800))
        } else {
            size = NSSize(width: min(count * (card + 10) + 14, 1400), height: cardHeight + 46)
        }
        var origin = NSPoint.zero
        let gap: CGFloat = 8
        switch anchorSide {
        case .bottom:
            origin = NSPoint(x: anchorRect.midX - size.width / 2, y: anchorRect.maxY + gap)
        case .top:
            origin = NSPoint(x: anchorRect.midX - size.width / 2, y: anchorRect.minY - gap - size.height)
        case .left:
            origin = NSPoint(x: anchorRect.maxX + gap, y: anchorRect.midY - size.height / 2)
        case .right:
            origin = NSPoint(x: anchorRect.minX - gap - size.width, y: anchorRect.midY - size.height / 2)
        }
        if let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchorRect) }) {
            let f = screen.visibleFrame
            origin.x = min(max(origin.x, f.minX + 4), f.maxX - size.width - 4)
            origin.y = min(max(origin.y, f.minY + 4), f.maxY - size.height - 4)
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
    }

    func trackMouse(_ mouse: NSPoint, owner: DockController, overItemID: String?) {
        guard self.owner === owner, itemID != nil else { return }
        let now = Date()
        // The corridor between the tile and the panel counts as "inside", so moving the pointer
        // slowly from the icon up to the previews doesn't close them on the way.
        let corridor = panel.isVisible ? panel.frame.union(anchorRect).insetBy(dx: -10, dy: -10) : .zero
        let overPanel = panel.isVisible && corridor.contains(mouse)
        if DockManager.shared.menuOpen {
            hide()
            return
        }
        if overPanel || overItemID == itemID {
            lastInside = now
        } else if now.timeIntervalSince(lastInside) > 0.3 {
            hide()
        } else if let over = overItemID, over != itemID {
            hide()
        }
    }

    func hide(ifOwner owner: DockController) {
        if self.owner === owner { hide() }
    }

    func hide() {
        loadTask?.cancel()
        loadTask = nil
        itemID = nil
        owner = nil
        panel.orderOut(nil)
    }

    func focus(_ window: PreviewWindow) {
        let pid = model.pid
        hide()
        WindowAX.focus(pid: pid, title: window.title, frame: window.frame)
    }

    func close(_ window: PreviewWindow) {
        WindowAX.close(pid: model.pid, title: window.title, frame: window.frame)
        model.windows.removeAll { $0.id == window.id }
        if model.windows.isEmpty { hide() }
    }

    func minimize(_ window: PreviewWindow) {
        WindowAX.minimize(pid: model.pid, title: window.title, frame: window.frame)
    }
}

struct WindowPreviewView: View {
    @ObservedObject var model: PreviewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let icon = model.appIcon {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                }
                Text(model.appName).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(model.windows.count) window\(model.windows.count == 1 ? "" : "s")")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if model.compact {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(model.windows) { window in
                            PreviewRow(window: window, icon: model.appIcon)
                        }
                    }
                }
            } else if model.vertical {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) { cards }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) { cards }
                }
            }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.15)))
        .padding(2)
    }

    @ViewBuilder
    private var cards: some View {
        ForEach(model.windows) { window in
            PreviewCard(window: window, width: model.cardWidth, icon: model.appIcon)
        }
    }
}

struct PreviewCard: View {
    let window: PreviewWindow
    let width: CGFloat
    let icon: NSImage?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(0.18))
                    if let image = window.image {
                        Image(decorative: image, scale: 2)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(4)
                    } else {
                        VStack(spacing: 4) {
                            if let icon = icon {
                                Image(nsImage: icon).resizable().frame(width: 40, height: 40).opacity(0.8)
                            }
                            Text(window.isMinimized ? "Minimized" : (window.isOnScreen ? "No preview" : "Minimized or on another Space"))
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: width, height: width * 0.62)
                if true {
                    HStack(spacing: 4) {
                        PreviewButton(symbol: "minus") { WindowPreviewController.shared.minimize(window) }
                        PreviewButton(symbol: "xmark") { WindowPreviewController.shared.close(window) }
                    }
                    .padding(6)
                }
            }
            Text(window.title.isEmpty ? "Untitled window" : window.title)
                .font(.system(size: 11))
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? Color.accentColor.opacity(0.25) : Color.clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { WindowPreviewController.shared.focus(window) }
    }
}

struct PreviewButton: View {
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 18, height: 18)
                .background(Circle().fill(.thinMaterial))
        }
        .buttonStyle(.plain)
    }
}

/// One line of the compact list: icon, title, state and the window buttons.
struct PreviewRow: View {
    let window: PreviewWindow
    let icon: NSImage?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            if let icon = icon {
                Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                    .opacity(window.isOnScreen ? 1 : 0.5)
            }
            Text(window.title.isEmpty ? "Untitled window" : window.title)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(window.isOnScreen ? Color.primary : Color.secondary)
            Spacer(minLength: 4)
            if window.isMinimized {
                Text("Minimized").font(.system(size: 10)).foregroundStyle(.secondary)
            } else if !window.isOnScreen {
                Text("Other Space").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            PreviewButton(symbol: "minus") { WindowPreviewController.shared.minimize(window) }
                .opacity(hovering ? 1 : 0.45)
            PreviewButton(symbol: "xmark") { WindowPreviewController.shared.close(window) }
                .opacity(hovering ? 1 : 0.45)
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hovering ? Color.accentColor.opacity(0.25) : Color.clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { WindowPreviewController.shared.focus(window) }
    }
}
