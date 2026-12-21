import AppKit
import SwiftUI

struct CollectionEditorRequest: Identifiable {
    var id: UUID?            // nil = new collection
    var parentID: UUID?
    var identity: String { (id?.uuidString ?? "new") + (parentID?.uuidString ?? "") }
}

extension CollectionEditorRequest: Equatable {}

enum SettingsTab: String, Hashable {
    case general, shortcuts, sync, reading, importExport, library
}

/// UI state of the main window.
@MainActor
final class UIState: ObservableObject {
    @Published var sidebar: SidebarItem? = .all {
        didSet { if oldValue != sidebar { selection = [] } }
    }
    @Published var searchText = ""
    @Published var viewMode: ViewMode {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: Prefs.viewMode) }
    }
    @Published var sortOrder: SortOrder {
        didSet { UserDefaults.standard.set(sortOrder.rawValue, forKey: Prefs.sortOrder) }
    }
    @Published var selection: Set<UUID> = []
    @Published var showInspector = true
    @Published var showNewBookmark = false
    @Published var newBookmarkURL = ""
    @Published var collectionEditor: CollectionEditorRequest?
    @Published var filterEditor: SavedFilter?
    @Published var renamingTag: String?
    @Published var showSearchHelp = false
    @Published var settingsTab: SettingsTab = .general
    /// v1.1: set when the window has no SwiftUI-bridged toolbar; the content header then shows its own controls.
    @Published var toolbarMissing = false

    init() {
        let d = UserDefaults.standard
        viewMode = ViewMode(rawValue: d.string(forKey: Prefs.viewMode) ?? "") ?? .grid
        sortOrder = SortOrder(rawValue: d.string(forKey: Prefs.sortOrder) ?? "") ?? .newest
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    let store = LibraryStore()
    let sync = SyncEngine()
    let ui = UIState()
    let checker = LinkChecker()
    let metadata = MetadataQueue()
    let quickSave = QuickSaveController()
    let launcher = LauncherController()

    @Published var hotKeyWarning: String?

    private let mainWindowDelegate = MainWindowDelegate()
    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private(set) var lastBrowserApp: NSRunningApplication?
    private var started = false

    // MARK: Startup

    func start() {
        if started { return }
        started = true
        metadata.store = store
        sync.store = store
        store.onSaved = { [weak self] lib in
            self?.sync.localDidSave(lib)
        }
        store.onNeedsMetadata = { [weak self] ids in
            self?.metadata.enqueue(ids)
        }
        // v1.1 hooks
        store.onSavedNew = { ids in
            PageArchive.shared.enqueue(ids)
            AIAssistant.shared.requestAfterSave(ids)
        }
        store.onRemoteAdded = { ids in
            PageArchive.shared.enqueue(ids)
        }
        store.onChanged = {
            SpotlightIndexer.shared.scheduleUpdate()
        }
        sync.restart()
        metadata.enqueue(store.bookmarksNeedingMetadata())
        let keepArchives = Set(store.library.bookmarks.filter { !$0.deleted }.map { $0.id })
        PageArchive.shared.removeOrphans(liveIDs: keepArchives)
        PageTextIndex.shared.loadAll(from: PageArchive.shared.baseURL) {}
        SpotlightIndexer.shared.scheduleUpdate(delay: 8)

        if let front = NSWorkspace.shared.frontmostApplication, BrowserBridge.isBrowser(front) {
            lastBrowserApp = front
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app = app, BrowserBridge.isBrowser(app) {
                    AppState.shared.lastBrowserApp = app
                }
            }
        }

        registerHotKeys()
        applyDockPolicy()

        if UserDefaults.standard.bool(forKey: Prefs.didOnboard) {
            showMain()
        } else {
            showOnboarding()
        }
    }

    func registerHotKeys() {
        HotKeyCenter.shared.register(.saveTab) {
            MainActor.assumeIsolated { AppState.shared.quickSaveFromBrowser() }
        }
        HotKeyCenter.shared.register(.launcher) {
            MainActor.assumeIsolated { AppState.shared.toggleLauncher() }
        }
        let failed = HotKeyCenter.shared.failures
        if failed.isEmpty {
            hotKeyWarning = nil
        } else {
            hotKeyWarning = "Another app already uses the shortcut for: " + failed.map { $0.title }.joined(separator: ", ") + ". Pick a different one in Settings › Shortcuts."
        }
    }

    func applyDockPolicy() {
        let hide = UserDefaults.standard.bool(forKey: Prefs.hideDockIcon)
        NSApp.setActivationPolicy(hide ? .accessory : .regular)
    }

    // MARK: Windows

    private func makeWindow<V: View>(_ view: V, title: String, size: NSSize, autosave: String, resizable: Bool) -> NSWindow {
        let hosting = NSHostingController(rootView: view)
        hosting.sceneBridgingOptions = [.toolbars, .title]
        var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        if resizable { style.insert(.resizable); style.insert(.fullSizeContentView) }
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style, backing: .buffered, defer: false)
        w.contentViewController = hosting
        w.title = title
        w.isReleasedWhenClosed = false
        w.setContentSize(size)
        if !w.setFrameUsingName(autosave) { w.center() }
        w.setFrameAutosaveName(autosave)
        return w
    }

    func showMain() {
        if mainWindow == nil {
            let root = MainView()
                .environmentObject(self)
                .environmentObject(store)
                .environmentObject(ui)
                .environmentObject(sync)
                .environmentObject(checker)
                .environmentObject(metadata)
            let w = makeWindow(root, title: "Dogear", size: NSSize(width: 1180, height: 740), autosave: "DogearMainWindow", resizable: true)
            w.minSize = NSSize(width: 760, height: 460)
            w.toolbarStyle = .unified
            w.titlebarSeparatorStyle = .automatic
            // v1.1: Edit › Undo/Redo act on the library's undo manager.
            w.delegate = mainWindowDelegate
            mainWindow = w
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            // v1.1 robustness: if SwiftUI did not attach its toolbar to this AppKit window, the search field,
            // view switcher and buttons would be unreachable. Detect that and show them in the content header.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                MainActor.assumeIsolated { self?.checkToolbar() }
            }
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    private func checkToolbar() {
        guard let w = mainWindow else { return }
        let items = w.toolbar?.items.count ?? 0
        ui.toolbarMissing = w.toolbar == nil || items == 0 || !(w.toolbar?.isVisible ?? false)
    }

    /// v1.1 reader window.
    func openReader(_ id: UUID, mode: ReaderModel.Mode = .reader, highlight: UUID? = nil) {
        ReaderWindows.shared.open(id, mode: mode, highlight: highlight)
    }

    func openReaderSelection() {
        if let id = ui.selection.first, ui.selection.count == 1 { openReader(id) }
    }

    func showSettings(tab: SettingsTab? = nil) {
        if let t = tab { ui.settingsTab = t }
        if settingsWindow == nil {
            let root = SettingsView()
                .environmentObject(self)
                .environmentObject(store)
                .environmentObject(ui)
                .environmentObject(sync)
                .environmentObject(checker)
            let w = makeWindow(root, title: "Dogear Settings", size: NSSize(width: 640, height: 520), autosave: "DogearSettingsWindow", resizable: false)
            w.toolbarStyle = .preference
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func showOnboarding() {
        if onboardingWindow == nil {
            let root = OnboardingView()
                .environmentObject(self)
                .environmentObject(store)
                .environmentObject(sync)
            let w = makeWindow(root, title: "Welcome to Dogear", size: NSSize(width: 620, height: 520), autosave: "DogearOnboardingWindow", resizable: false)
            w.titlebarAppearsTransparent = true
            onboardingWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.center()
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    func finishOnboarding() {
        UserDefaults.standard.set(true, forKey: Prefs.didOnboard)
        onboardingWindow?.close()
        showMain()
    }

    // MARK: Capture

    /// Global hotkey: grab the frontmost browser tab (or a clipboard URL) and show the Quick Save panel.
    private var capturing = false

    func quickSaveFromBrowser() {
        if capturing { return }
        let ownID = Bundle.main.bundleIdentifier
        var candidate = NSWorkspace.shared.frontmostApplication
        if candidate?.bundleIdentifier == ownID { candidate = lastBrowserApp }
        func finish(_ tab: BrowserTab?, _ problem: String?) {
            var t = tab
            if t == nil, let clip = BrowserBridge.clipboardURL() {
                t = BrowserTab(url: clip, title: "", browserName: "Clipboard")
            }
            quickSave.show(url: t?.url ?? "", title: t?.title ?? "", source: t?.browserName, problem: t == nil ? problem : nil)
        }
        guard let app = candidate else { finish(nil, nil); return }
        if BrowserBridge.isSupported(app.bundleIdentifier) {
            // v1.1: the permission check (and the first-time consent dialog) runs off the main thread.
            capturing = true
            BrowserBridge.captureTabAsync(from: app) { [weak self] result in
                self?.capturing = false
                switch result {
                case .success(let t): finish(t, nil)
                case .failure(let e): finish(nil, e.message)
                }
            }
        } else if app.bundleIdentifier == "org.mozilla.firefox" {
            finish(nil, "Firefox can’t share its current tab with other apps. Copy the address (⌘L, ⌘C) and press the shortcut again, or use the Dogear bookmarklet from Settings › Capture.")
        } else {
            finish(nil, nil)
        }
    }

    func toggleLauncher() {
        launcher.toggle()
    }

    func captureForMenuBar() -> BrowserTab? {
        let ownID = Bundle.main.bundleIdentifier
        var candidate = NSWorkspace.shared.frontmostApplication
        if candidate?.bundleIdentifier == ownID || candidate.map({ !BrowserBridge.isSupported($0.bundleIdentifier) }) ?? true {
            candidate = lastBrowserApp
        }
        guard let app = candidate, let id = app.bundleIdentifier, BrowserBridge.isSupported(id), !app.isTerminated else { return nil }
        // v1.1: never trigger (and block on) the consent dialog from the menu-bar popover; only read when already allowed.
        guard BrowserBridge.automationPermission(bundleID: id, ask: false) == .granted else { return nil }
        if case .success(let t) = BrowserBridge.captureTab(from: app) { return t }
        return nil
    }

    func handleURLScheme(_ url: URL) {
        guard url.scheme?.lowercased() == "dogear" else { return }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var params: [String: String] = [:]
        for item in comps?.queryItems ?? [] { params[item.name.lowercased()] = item.value ?? "" }
        let action = (url.host ?? "").lowercased()
        switch action {
        case "add", "save":
            let link = params["url"] ?? ""
            let title = params["title"] ?? ""
            if params["silent"] == "1", let u = URLNormalizer.normalizedInput(link) {
                let tags = (params["tags"] ?? "").split(separator: ",").map { String($0) }
                let r = store.add(url: u, title: title, tags: tags, readLater: params["later"] == "1")
                Toast.show(r.isNew ? "Saved to Dogear" : "Already in Dogear")
            } else {
                quickSave.show(url: link, title: title, source: "Link", problem: nil)
            }
        case "search", "find":
            launcher.show(query: params["q"] ?? "")
        default:
            showMain()
        }
    }

    // MARK: Main-window actions

    func newBookmark() {
        ui.newBookmarkURL = BrowserBridge.clipboardURL() ?? ""
        ui.showNewBookmark = true
        showMain()
    }

    func addFromClipboard() {
        let pb = NSPasteboard.general
        var urls: [String] = []
        if let objs = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            urls = objs.filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }.map { $0.absoluteString }
        }
        if urls.isEmpty, let s = pb.string(forType: .string) {
            urls = URLNormalizer.extractURLs(from: s)
        }
        if urls.isEmpty {
            Toast.show("No link on the clipboard")
            return
        }
        let n = store.addURLs(urls, collectionID: currentCollectionID(), readLater: ui.sidebar == .readLater)
        Toast.show(n == 0 ? "Already in Dogear" : (n == 1 ? "Added 1 link" : "Added \(n) links"))
    }

    /// The collection to put new links in, based on the sidebar selection.
    func currentCollectionID() -> UUID? {
        if case .collection(let id) = ui.sidebar { return id }
        return nil
    }

    func selectedBookmarks() -> [Bookmark] {
        ui.selection.compactMap { store.bookmark($0) }
    }

    /// Opens links. Without an explicit app, v1.1 browser rules (collection, then tag) pick the browser.
    func open(_ bookmarks: [Bookmark], with app: URL? = nil, inBackground: Bool = false) {
        if let app = app {
            BrowserBridge.open(bookmarks.compactMap { $0.urlValue }, with: app, inBackground: inBackground)
        } else {
            var routed: [BrowserTarget: [URL]] = [:]
            var plain: [URL] = []
            for b in bookmarks {
                guard let u = b.urlValue else { continue }
                if let t = BrowserTarget(encoded: store.openWithRule(for: b)) {
                    routed[t, default: []].append(u)
                } else {
                    plain.append(u)
                }
            }
            if !plain.isEmpty { BrowserBridge.open(plain, inBackground: inBackground) }
            for (t, urls) in routed { BrowserBridge.open(urls, target: t, inBackground: inBackground) }
        }
        store.markOpened(bookmarks.map { $0.id })
    }

    func openSelection() { open(selectedBookmarks()) }

    func copySelection(markdown: Bool) {
        let items = selectedBookmarks()
        if items.isEmpty { return }
        BrowserBridge.copyLinks(items, markdown: markdown)
    }

    func togglePinSelection() {
        let items = selectedBookmarks()
        let newValue = !items.allSatisfy { $0.isPinned }
        store.setPinned(newValue, items.map { $0.id })
    }

    func toggleReadLaterSelection() {
        let items = selectedBookmarks()
        let newValue = !items.allSatisfy { $0.isReadLater }
        store.setReadLater(newValue, items.map { $0.id })
    }

    func refreshMetadataSelection() {
        let ids = Array(ui.selection)
        metadata.enqueue(ids, front: true)
    }

    func trashSelection() {
        let ids = Array(ui.selection)
        if ids.isEmpty { return }
        if ui.sidebar == .trash {
            store.deletePermanently(ids)
        } else {
            store.trash(ids)
        }
        ui.selection = []
    }

    func reveal(_ id: UUID) {
        ui.searchText = ""
        if let b = store.bookmark(id), let c = b.collectionID, store.collection(c) != nil {
            ui.sidebar = .collection(c)
        } else {
            ui.sidebar = .all
        }
        ui.selection = [id]
        ui.showInspector = true
        showMain()
    }
}

/// Hands the library's undo manager to the main window, so Edit › Undo/Redo (⌘Z/⇧⌘Z) undo library changes.
final class MainWindowDelegate: NSObject, NSWindowDelegate {
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        MainActor.assumeIsolated { AppState.shared.store.undoManager }
    }
}
