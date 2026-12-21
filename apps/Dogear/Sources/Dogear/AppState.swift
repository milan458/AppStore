import AppKit
import SwiftUI

struct CollectionEditorRequest: Identifiable {
    var id: UUID?            // nil = new collection
    var parentID: UUID?
    var identity: String { (id?.uuidString ?? "new") + (parentID?.uuidString ?? "") }
}

extension CollectionEditorRequest: Equatable {}

enum SettingsTab: String, Hashable {
    case general, shortcuts, sync, importExport, library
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
        sync.restart()
        metadata.enqueue(store.bookmarksNeedingMetadata())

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
            mainWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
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
    func quickSaveFromBrowser() {
        var tab: BrowserTab?
        var problem: String?
        let ownID = Bundle.main.bundleIdentifier
        var candidate = NSWorkspace.shared.frontmostApplication
        if candidate?.bundleIdentifier == ownID { candidate = lastBrowserApp }
        if let app = candidate {
            if BrowserBridge.isSupported(app.bundleIdentifier) {
                switch BrowserBridge.captureTab(from: app) {
                case .success(let t): tab = t
                case .failure(let e): problem = e.message
                }
            } else if app.bundleIdentifier == "org.mozilla.firefox" {
                problem = "Firefox can’t share its current tab with other apps. Copy the address (⌘L, ⌘C) and press the shortcut again, or use the Dogear bookmarklet from Settings › Shortcuts."
            }
        }
        if tab == nil, let clip = BrowserBridge.clipboardURL() {
            tab = BrowserTab(url: clip, title: "", browserName: "Clipboard")
        }
        quickSave.show(url: tab?.url ?? "", title: tab?.title ?? "", source: tab?.browserName, problem: tab == nil ? problem : nil)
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
        guard let app = candidate, BrowserBridge.isSupported(app.bundleIdentifier), !app.isTerminated else { return nil }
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

    func open(_ bookmarks: [Bookmark], with app: URL? = nil) {
        let urls = bookmarks.compactMap { $0.urlValue }
        BrowserBridge.open(urls, with: app)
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
