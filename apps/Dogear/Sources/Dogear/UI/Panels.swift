import AppKit
import SwiftUI

/// A floating, non-activating panel that can still take keyboard focus (Spotlight-style).
final class FloatingPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Places the panel horizontally centred, in the upper part of the screen under the mouse.
    func positionOnActiveScreen(topFraction: CGFloat = 0.22) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { center(); return }
        let size = frame.size
        let x = visible.midX - size.width / 2
        let y = visible.maxY - visible.height * topFraction - size.height
        setFrameOrigin(NSPoint(x: x, y: max(visible.minY, y)))
    }
}

// MARK: - Quick Save

@MainActor
final class QuickSaveModel: ObservableObject {
    @Published var url = ""
    @Published var title = ""
    @Published var note = ""
    @Published var tags: [String] = []
    @Published var collectionID: UUID?
    @Published var readLater = false
    @Published var pinned = false
    @Published var source: String?
    @Published var problem: String?
    @Published var existingID: UUID?
    @Published var previewImage: String?
    @Published var previewIcon: String?
    @Published var summary = ""
    /// v1.1: bumped on every show so the view re-focuses its first field (onAppear runs only once per panel).
    @Published var focusToken = 0

    var lookupTask: Task<Void, Never>?
}

@MainActor
final class QuickSaveController {
    private var panel: FloatingPanel?
    let model = QuickSaveModel()
    private var resignObserver: NSObjectProtocol?

    func show(url: String, title: String, source: String?, problem: String?) {
        guard AppState.shared.canSave() else { return }
        let store = AppState.shared.store
        model.url = url
        model.title = title
        model.note = ""
        model.tags = []
        model.summary = ""
        model.source = source
        model.problem = problem
        model.previewImage = nil
        model.previewIcon = nil
        model.pinned = false
        model.readLater = UserDefaults.standard.bool(forKey: Prefs.defaultReadLater)
        if let s = UserDefaults.standard.string(forKey: Prefs.lastImportFolderID), let id = UUID(uuidString: s), store.collection(id) != nil {
            model.collectionID = id
        } else {
            model.collectionID = nil
        }
        model.existingID = nil
        if let normalized = URLNormalizer.normalizedInput(url), let existing = store.existing(urlKey: URLNormalizer.key(normalized)) {
            model.existingID = existing.id
            model.title = existing.title.isEmpty ? title : existing.title
            model.note = existing.note
            model.tags = existing.tags
            model.collectionID = existing.collectionID
            model.readLater = existing.isReadLater
            model.pinned = existing.isPinned
            model.previewImage = existing.imageURL
            model.previewIcon = existing.faviconCandidate
        } else {
            prefetch()
        }

        if panel == nil {
            let p = FloatingPanel(size: NSSize(width: 520, height: 420))
            let root = QuickSaveView(model: model,
                                     onSave: { [weak self] in self?.save() },
                                     onCancel: { [weak self] in self?.close() })
                .environmentObject(store)
            p.contentViewController = NSHostingController(rootView: root)
            panel = p
            resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { _ in
                MainActor.assumeIsolated { AppState.shared.quickSave.close() }
            }
        }
        panel?.setContentSize(NSSize(width: 520, height: 420))
        panel?.positionOnActiveScreen(topFraction: 0.18)
        panel?.makeKeyAndOrderFront(nil)
        model.focusToken &+= 1
    }

    /// Fetches title/preview while the panel is open so the user sees what they are saving.
    func prefetch() {
        model.lookupTask?.cancel()
        guard let s = URLNormalizer.normalizedInput(model.url), let u = URL(string: s) else { return }
        let model = self.model
        model.lookupTask = Task { @MainActor in
            let meta = await MetadataFetcher.fetch(u)
            if Task.isCancelled { return }
            guard let m = meta else { return }
            if model.title.trimmingCharacters(in: .whitespaces).isEmpty, let t = m.title { model.title = t }
            model.summary = m.summary ?? ""
            model.previewImage = m.imageURL
            model.previewIcon = m.iconURL
        }
    }

    func save() {
        guard let url = URLNormalizer.normalizedInput(model.url) else {
            NSSound.beep()
            return
        }
        let store = AppState.shared.store
        UserDefaults.standard.set(model.collectionID?.uuidString ?? "", forKey: Prefs.lastImportFolderID)
        let result = store.add(url: url, title: model.title, summary: model.summary, note: model.note, tags: model.tags,
                               collectionID: model.collectionID, pinned: model.pinned, readLater: model.readLater)
        let m = model
        if !result.isNew {
            store.update(result.bookmark.id, undo: "Edit") { b in
                if !m.title.isEmpty { b.title = m.title }
                b.note = m.note
                b.tags = store.cleanTags(m.tags)
                b.collectionID = m.collectionID
                b.isPinned = m.pinned
                b.isReadLater = m.readLater
                b.trashedAt = nil
            }
        } else if model.previewImage != nil || model.previewIcon != nil {
            store.update(result.bookmark.id, bumpModified: false) { b in
                if b.imageURL == nil { b.imageURL = m.previewImage }
                if b.faviconURL == nil { b.faviconURL = m.previewIcon }
            }
        }
        close()
        Toast.show(result.isNew ? AppState.shared.savedMessage(result.bookmark, isNew: true) : "Updated in Savelark")
    }

    func close() {
        model.lookupTask?.cancel()
        panel?.orderOut(nil)
    }
}

// MARK: - Launcher

@MainActor
final class LauncherModel: ObservableObject {
    @Published var query = "" {
        didSet { refresh() }
    }
    @Published private(set) var results: [Bookmark] = []
    @Published var selectedIndex = 0
    @Published var focusToken = 0

    func refresh() {
        let store = AppState.shared.store
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            let pinned = store.live.filter { $0.isPinned }.sorted { $0.displayTitle < $1.displayTitle }
            let recent = SortOrder.recentlyOpened.sort(store.live.filter { !$0.isPinned && $0.lastOpenedAt != nil })
            let added = SortOrder.newest.sort(store.live.filter { !$0.isPinned && $0.lastOpenedAt == nil })
            results = Array((pinned + recent + added).prefix(40))
        } else {
            results = Array(store.search(q, in: store.live).prefix(60))
        }
        if selectedIndex >= results.count { selectedIndex = max(0, results.count - 1) }
        if q.isEmpty || selectedIndex < 0 { selectedIndex = 0 }
    }

    var selected: Bookmark? {
        results.indices.contains(selectedIndex) ? results[selectedIndex] : nil
    }
}

@MainActor
final class LauncherController {
    private var panel: FloatingPanel?
    let model = LauncherModel()
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle() {
        if isVisible { close() } else { show(query: "") }
    }

    func show(query: String) {
        model.query = query
        model.selectedIndex = 0
        model.refresh()
        if panel == nil {
            let p = FloatingPanel(size: NSSize(width: 640, height: 440))
            let root = LauncherView(model: model,
                                    onOpen: { [weak self] b in self?.open(b) },
                                    onClose: { [weak self] in self?.close() })
                .environmentObject(AppState.shared.store)
            p.contentViewController = NSHostingController(rootView: root)
            panel = p
            resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { _ in
                MainActor.assumeIsolated { AppState.shared.launcher.close() }
            }
        }
        panel?.setContentSize(NSSize(width: 640, height: 440))
        panel?.positionOnActiveScreen(topFraction: 0.2)
        panel?.makeKeyAndOrderFront(nil)
        model.focusToken &+= 1
        installMonitor()
    }

    func close() {
        removeMonitor()
        panel?.orderOut(nil)
    }

    func open(_ b: Bookmark, inBackground: Bool = false) {
        close()
        // v1.1: goes through AppState so per-collection/tag browser rules apply.
        AppState.shared.open([b], inBackground: inBackground)
    }

    private func installMonitor() {
        removeMonitor()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let handled = MainActor.assumeIsolated { AppState.shared.launcher.handle(event) }
            return handled ? nil : event
        }
    }

    private func removeMonitor() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }

    /// Arrow keys, Return, Escape and ⌘-shortcuts for the launcher.
    func handle(_ event: NSEvent) -> Bool {
        guard let panel = panel, event.window === panel else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let cmd = flags.contains(.command)
        switch Int(event.keyCode) {
        case 125: // down
            if model.selectedIndex < model.results.count - 1 { model.selectedIndex += 1 }
            return true
        case 126: // up
            if model.selectedIndex > 0 { model.selectedIndex -= 1 }
            return true
        case 36, 76: // return
            guard let b = model.selected else { return true }
            if cmd {
                close()
                AppState.shared.reveal(b.id)
            } else if flags.contains(.shift) {
                close()
                AppState.shared.openReader(b.id)
            } else {
                open(b, inBackground: flags.contains(.option))
            }
            return true
        case 53: // escape
            if model.query.isEmpty { close() } else { model.query = "" }
            return true
        default:
            break
        }
        if cmd, let chars = event.charactersIgnoringModifiers?.lowercased() {
            if let n = Int(chars), n >= 1, n <= 9 {
                if model.results.indices.contains(n - 1) { open(model.results[n - 1]) }
                return true
            }
            if chars == "c", let b = model.selected {
                BrowserBridge.copyLinks([b], markdown: flags.contains(.shift))
                close()
                Toast.show(flags.contains(.shift) ? "Copied as Markdown" : "Link copied")
                return true
            }
            if chars == "o", let b = model.selected {
                close()
                AppState.shared.reveal(b.id)
                return true
            }
        }
        return false
    }
}

// MARK: - Toast

/// A short HUD message ("Saved to Savelark") that fades by itself.
@MainActor
enum Toast {
    private static var panel: NSPanel?
    private static var hideWork: DispatchWorkItem?

    static func show(_ text: String, symbol: String = "checkmark.circle.fill") {
        let p: NSPanel
        if let existing = panel {
            p = existing
        } else {
            p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 260, height: 54),
                        styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = .statusBar
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isReleasedWhenClosed = false
            panel = p
        }
        let view = ToastView(text: text, symbol: symbol)
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        p.contentView = hosting
        p.setContentSize(size)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.minY + vf.height * 0.14))
        }
        p.alphaValue = 1
        p.orderFrontRegardless()
        hideWork?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.35
                    Toast.panel?.animator().alphaValue = 0
                }, completionHandler: {
                    MainActor.assumeIsolated { Toast.panel?.orderOut(nil) }
                })
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }
}

struct ToastView: View {
    let text: String
    let symbol: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.green)
            Text(text)
                .font(.headline)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .padding(8)
    }
}
