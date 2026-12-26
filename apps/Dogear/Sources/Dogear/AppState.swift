import AppKit
import SwiftUI

struct CollectionEditorRequest: Identifiable {
    var id: UUID?            // nil = new collection
    var parentID: UUID?
    var identity: String { (id?.uuidString ?? "new") + (parentID?.uuidString ?? "") }
}

extension CollectionEditorRequest: Equatable {}

enum SettingsTab: String, Hashable {
    case general, shortcuts, automation, sync, reading, importExport, library, licence
}

/// v1.2: the "What changed" sheet for a watched page.
struct ChangesRequest: Identifiable {
    var id: UUID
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
    /// v1.2
    @Published var showSaveSession = false
    @Published var ruleEditor: FilingRule?
    @Published var showingChanges: ChangesRequest?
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
        // v1.2
        Notifier.shared.start()
        PageWatcher.shared.start(store: store)
        // v1.3
        BridgeServer.shared.start(store: store)
        BrowserConnection.refresh()
        // v1.4
        LicenseCenter.shared.onUnlock = { BridgeServer.shared.process() }
        LicenseCenter.shared.start()
        Updates.shared.start()
        refreshWeekly()
        let hourly = Timer(timeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in AppState.shared.refreshWeekly() }
        }
        hourly.tolerance = 300
        RunLoop.main.add(hourly, forMode: .common)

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

        // v1.2: links that started Savelark arrive before it is ready; a silent save shouldn't open the window.
        let waiting = pendingURLs
        pendingURLs = []
        let onlySaves = !waiting.isEmpty && waiting.allSatisfy {
            switch DeepLink($0) {
            case .save(let s)?: return s.silent
            case .wake?: return true
            default: return false
            }
        }
        if !UserDefaults.standard.bool(forKey: Prefs.didOnboard) {
            showOnboarding()
        } else if !onlySaves {
            showMain()
        }
        for u in waiting { handleURLScheme(u) }
    }

    private var pendingURLs: [URL] = []

    func refreshWeekly() {
        Rediscover.shared.refresh(store: store)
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
            let w = makeWindow(root, title: "Savelark", size: NSSize(width: 1180, height: 740), autosave: "DogearMainWindow", resizable: true)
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
        guard let b = store.bookmark(id) else { return }
        if b.isBook { showHighlights(of: b); return }
        // v1.2: reading it here counts as opening it (Rediscover looks for links that never were).
        store.markOpened([id])
        ReaderWindows.shared.open(id, mode: mode, highlight: highlight)
    }

    func openReaderSelection() {
        if let id = ui.selection.first, ui.selection.count == 1 { openReader(id) }
    }

    func listenSelection() {
        if let id = ui.selection.first, ui.selection.count == 1, let b = store.bookmark(id) { Listener.shared.listen(to: b) }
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
            let w = makeWindow(root, title: "Savelark Settings", size: NSSize(width: 640, height: 520), autosave: "DogearSettingsWindow", resizable: false)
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
            let w = makeWindow(root, title: "Welcome to Savelark", size: NSSize(width: 620, height: 520), autosave: "DogearOnboardingWindow", resizable: false)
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

    // MARK: Licence

    /// Ask before anything that adds to the library. Without a licence it says why and opens Settings › Licence.
    func canSave() -> Bool {
        if LicenseCenter.shared.isUnlocked { return true }
        showSettings(tab: .licence)
        Toast.show("Not saved: Savelark needs a licence", symbol: "key.fill")
        return false
    }

    // MARK: Capture

    /// Global hotkey: grab the frontmost browser tab (or a clipboard URL) and show the Quick Save panel.
    private var capturing = false

    func quickSaveFromBrowser() {
        if capturing || !canSave() { return }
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
            finish(nil, "Firefox can’t share its current tab with other apps. Copy the address (⌘L, ⌘C) and press the shortcut again, or use the Savelark bookmarklet from Settings › Capture.")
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
        if !started { pendingURLs.append(url); return }
        guard let link = DeepLink(url) else { return }
        switch link {
        case .save(let s):
            guard canSave() else { return }
            if s.silent, let u = URLNormalizer.normalizedInput(s.url) {
                let r = store.add(url: u, title: s.title, tags: s.tags, readLater: s.readLater)
                Toast.show(savedMessage(r.bookmark, isNew: r.isNew))
            } else {
                quickSave.show(url: s.url, title: s.title, source: "Link", problem: nil)
            }
        case .search(let q):
            launcher.show(query: q)
        case .showCollection(let id):
            guard store.collection(id) != nil else { missingCollection(); return }
            ui.searchText = ""
            ui.sidebar = .collection(id)
            showMain()
        case .openCollection(let id):
            guard let c = store.collection(id) else { missingCollection(); return }
            let items = store.items(for: .collection(id))
            if items.isEmpty { Toast.show("“\(c.name)” has no links", symbol: "tray"); return }
            openAll(items, from: c.name)
        case .book(let key):
            if let b = store.live.first(where: { $0.url == "dogear://book/" + key }) { showHighlights(of: b) } else { showMain() }
        case .wake:
            BridgeServer.shared.process()
        case .browserSettings:
            showSettings(tab: .shortcuts)
        case .licence(let key):
            // Filled in only; the person still presses Activate.
            if !key.isEmpty { LicenseCenter.shared.draftKey = key }
            showSettings(tab: .licence)
        case .unknown:
            showMain()
        }
    }

    private func missingCollection() {
        showMain()
        Toast.show("That collection no longer exists", symbol: "questionmark.folder.fill")
    }

    func savedMessage(_ b: Bookmark, isNew: Bool) -> String {
        if !isNew { return "Already in Savelark" }
        guard let c = store.collection(b.collectionID) else { return "Saved to Savelark" }
        return "Saved to \(c.name)"
    }

    // MARK: v1.2 actions

    /// Opens several links with the usual browser rules, asking first when there are many.
    func openAll(_ items: [Bookmark], from name: String) {
        if items.isEmpty || !confirmOpening(items.count, from: name) { return }
        open(items)
    }

    func confirmOpening(_ count: Int, from name: String) -> Bool {
        if count <= DeepLink.confirmOpenAbove { return true }
        let alert = NSAlert()
        alert.messageText = "Open \(count) links from “\(name)”?"
        alert.informativeText = "Each one opens in its own browser tab."
        alert.addButton(withTitle: "Open \(count) Links")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Imported books have no page: their highlights are what there is to see.
    func showHighlights(of b: Bookmark) {
        ui.sidebar = .highlights
        ui.searchText = b.displayTitle
        showMain()
    }

    func saveSession() {
        guard canSave() else { return }
        showMain()
        ui.showSaveSession = true
    }

    func reopen(_ s: TabSession) {
        let urls = s.tabs.compactMap { URL(string: $0.url) }
        guard !urls.isEmpty, confirmOpening(urls.count, from: s.name) else { return }
        // Back in the browser it came from; if that one is gone, the usual browser.
        BrowserBridge.open(urls, with: NSWorkspace.shared.urlForApplication(withBundleIdentifier: s.browserID))
    }

    func choosePDFs() {
        guard canSave() else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Savelark keeps its own copy, so it can still be read when the file moves."
        if panel.runModal() == .OK { addPDFs(panel.urls) }
    }

    /// PDF files dropped or chosen. Returns how many were PDFs.
    @discardableResult
    func addPDFs(_ urls: [URL], collectionID: UUID? = nil, tags: [String] = []) -> Int {
        let files = urls.filter { $0.isFileURL && PDFText.looksLikePDF($0) }
        guard !files.isEmpty, canSave() else { return 0 }
        var added: [UUID] = []
        for f in files {
            let r = store.add(url: f.absoluteString, title: f.deletingPathExtension().lastPathComponent, tags: tags,
                              collectionID: collectionID ?? currentCollectionID())
            if r.isNew { added.append(r.bookmark.id) }
        }
        // A file can disappear, so its copy is kept even when web pages aren't archived.
        PageArchive.shared.enqueue(added, force: true)
        if !files.isEmpty {
            Toast.show(added.isEmpty ? "Already in Savelark" : (added.count == 1 ? "Added 1 PDF" : "Added \(added.count) PDFs"))
        }
        return files.count
    }

    // MARK: Main-window actions

    func newBookmark() {
        guard canSave() else { return }
        ui.newBookmarkURL = BrowserBridge.clipboardURL() ?? ""
        ui.showNewBookmark = true
        showMain()
    }

    func addFromClipboard() {
        guard canSave() else { return }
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
        Toast.show(n == 0 ? "Already in Savelark" : (n == 1 ? "Added 1 link" : "Added \(n) links"))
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
    func open(_ all: [Bookmark], with app: URL? = nil, inBackground: Bool = false) {
        // v1.2: books and files on this Mac aren't web pages.
        var bookmarks: [Bookmark] = []
        for b in all {
            if b.isBook {
                if all.count == 1 { showHighlights(of: b) }
            } else if b.isFile, let u = b.urlValue {
                if FileManager.default.fileExists(atPath: u.path) {
                    NSWorkspace.shared.open(u)
                    store.markOpened([b.id])
                } else {
                    openReader(b.id)
                }
            } else {
                bookmarks.append(b)
            }
        }
        if bookmarks.isEmpty { return }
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
