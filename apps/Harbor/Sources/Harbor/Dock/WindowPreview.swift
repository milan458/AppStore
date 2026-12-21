import AppKit
import SwiftUI
import ScreenCaptureKit

struct PreviewWindow: Identifiable {
    let id: UInt32
    let title: String
    let frame: CGRect
    let image: CGImage?
    let isOnScreen: Bool
}

enum WindowCatalog {
    static func windows(pid: pid_t, onScreenOnly: Bool, thumbnailWidth: CGFloat) async -> [PreviewWindow] {
        if CGPreflightScreenCaptureAccess() {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: onScreenOnly)
                let candidates = content.windows.filter { w in
                    guard let owner = w.owningApplication, owner.processID == pid else { return false }
                    guard w.windowLayer == 0, w.frame.width >= 80, w.frame.height >= 60 else { return false }
                    let title = w.title ?? ""
                    return w.isOnScreen || !title.isEmpty
                }
                var result: [PreviewWindow] = []
                for w in candidates.prefix(12) {
                    var image: CGImage?
                    if w.isOnScreen {
                        let filter = SCContentFilter(desktopIndependentWindow: w)
                        let config = SCStreamConfiguration()
                        let scale = min(1.0, (thumbnailWidth * 2) / max(1, w.frame.width))
                        config.width = max(2, Int(w.frame.width * scale))
                        config.height = max(2, Int(w.frame.height * scale))
                        config.showsCursor = false
                        image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    }
                    result.append(PreviewWindow(id: w.windowID, title: w.title ?? "", frame: w.frame, image: image, isOnScreen: w.isOnScreen))
                }
                return result
            } catch {
                return axWindows(pid: pid)
            }
        }
        return axWindows(pid: pid)
    }

    /// Fallback without Screen Recording: titles only, via Accessibility.
    static func axWindows(pid: pid_t) -> [PreviewWindow] {
        guard WindowAX.isTrusted else { return [] }
        var result: [PreviewWindow] = []
        var index: UInt32 = 1
        for w in WindowAX.windows(pid: pid) {
            let title = WindowAX.string(w, kAXTitleAttribute)
            let frame = WindowAX.frame(w)
            if frame.width < 80 || frame.height < 60 { continue }
            let minimized = WindowAX.bool(w, kAXMinimizedAttribute)
            result.append(PreviewWindow(id: index, title: title, frame: frame, image: nil, isOnScreen: !minimized))
            index += 1
        }
        return result
    }
}

@MainActor
final class PreviewModel: ObservableObject {
    @Published var windows: [PreviewWindow] = []
    @Published var appName = ""
    @Published var appIcon: NSImage?
    @Published var loading = true
    @Published var vertical = false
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
        let width = model.cardWidth
        let onScreenOnly = settings.previewCurrentSpaceOnly
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            let windows = await WindowCatalog.windows(pid: pid, onScreenOnly: onScreenOnly, thumbnailWidth: width)
            guard let self = self, !Task.isCancelled, self.model.pid == pid, self.itemID == itemID else { return }
            self.model.windows = windows
            self.model.loading = false
            if windows.isEmpty {
                self.lastEmptyItemID = itemID
                self.lastEmptyTime = Date()
                self.hide()
            } else {
                self.present()
            }
        }
    }

    private func present() {
        let count = CGFloat(max(1, min(model.windows.count, 6)))
        let card = model.cardWidth
        let cardHeight = card * 0.62 + 34
        let size: NSSize
        if model.vertical {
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
        let overPanel = panel.isVisible && panel.frame.insetBy(dx: -10, dy: -10).contains(mouse)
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
            if model.vertical {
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
                            Text(window.isOnScreen ? "No preview" : "Minimized or on another Space")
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
