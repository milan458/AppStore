import Foundation
import AppKit
import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

enum Prefs {
    static let viewMode = "viewMode"
    static let sortOrder = "sortOrder"
    static let openMarksRead = "openMarksRead"
    static let linkCheckMode = "linkCheckMode"
    static let showDockIcon = "showDockIcon"
    static let hasOnboarded = "hasOnboarded"
    static let fetchMetadata = "fetchMetadata"
    static let defaultFolderForQuickSave = "quickSave.defaultFolder"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            viewMode: "list",
            sortOrder: "newest",
            openMarksRead: true,
            linkCheckMode: LinkCheckMode.standard.rawValue,
            showDockIcon: true,
            hasOnboarded: false,
            fetchMetadata: true
        ])
    }

    static var linkMode: LinkCheckMode {
        LinkCheckMode(rawValue: UserDefaults.standard.string(forKey: linkCheckMode) ?? "") ?? .standard
    }
}

struct AppAlert: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    var showFullDiskAccessButton: Bool = false
}

enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

enum LinkChecker {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        config.httpAdditionalHeaders = ["User-Agent": MetadataFetcher.userAgent]
        return URLSession(configuration: config)
    }()

    static func check(_ urlString: String) async -> (LinkStatus, String?) {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return (.ok, nil)
        }
        var result = await request(url, method: "HEAD")
        if case .some(let code) = result.code, [400, 403, 404, 405, 429, 500, 501, 503].contains(code) {
            // Many servers reject HEAD; confirm with GET before flagging.
            result = await request(url, method: "GET")
        }
        if let err = result.error {
            let ns = err as NSError
            if ns.domain == NSURLErrorDomain {
                switch ns.code {
                case NSURLErrorTimedOut: return (.timeout, nil)
                case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed, NSURLErrorCannotConnectToHost,
                     NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted,
                     NSURLErrorServerCertificateHasBadDate, NSURLErrorServerCertificateNotYetValid:
                    return (.unreachable, nil)
                case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                    return (.timeout, nil)
                case NSURLErrorHTTPTooManyRedirects: return (.serverError, nil)
                default: return (.unreachable, nil)
                }
            }
            return (.unreachable, nil)
        }
        let code = result.code ?? 0
        if code == 404 || code == 410 { return (.notFound, nil) }
        if code == 401 || code == 403 || code == 429 || code == 999 { return (.blocked, nil) }
        if code >= 500 { return (.serverError, nil) }
        if let final = result.finalURL, differs(final, urlString) { return (.moved, final) }
        return (.ok, nil)
    }

    private static func differs(_ a: String, _ b: String) -> Bool {
        func strip(_ s: String) -> String {
            var t = s.lowercased()
            if t.hasPrefix("https://") { t.removeFirst(8) } else if t.hasPrefix("http://") { t.removeFirst(7) }
            if t.hasPrefix("www.") { t.removeFirst(4) }
            while t.hasSuffix("/") { t.removeLast() }
            if let hash = t.firstIndex(of: "#") { t = String(t[..<hash]) }
            return t
        }
        return strip(a) != strip(b)
    }

    private struct Outcome {
        var code: Int?
        var finalURL: String?
        var error: Error?
    }

    private static func request(_ url: URL, method: String) async -> Outcome {
        var req = URLRequest(url: url)
        req.httpMethod = method
        if method == "GET" { req.setValue("bytes=0-2048", forHTTPHeaderField: "Range") }
        do {
            let (_, response) = try await session.data(for: req)
            let http = response as? HTTPURLResponse
            return Outcome(code: http?.statusCode, finalURL: response.url?.absoluteString, error: nil)
        } catch {
            return Outcome(code: nil, finalURL: nil, error: error)
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    let store = LibraryStore.shared

    @Published var alert: AppAlert?
    @Published var showNewBookmarkSheet = false
    @Published var newBookmarkPrefillURL: String = ""
    @Published var showOnboarding = false
    @Published var requestedSidebarItem: SidebarItem?
    @Published var requestedSelection: UUID?
    @Published var focusSearchToken = 0

    @Published private(set) var isCheckingLinks = false
    @Published private(set) var linkCheckProgress: Double = 0
    @Published private(set) var isRefreshingMetadata = false
    @Published private(set) var fetchingIDs: Set<UUID> = []

    /// The last app that was active before Dogear (used to find the browser).
    private(set) var lastExternalApp: NSRunningApplication?
    var openMainWindowAction: (() -> Void)?
    private var linkCheckTask: Task<Void, Never>?

    let quickSavePanel = FloatingPanelController(size: NSSize(width: 520, height: 420), closesOnResign: false)
    let quickFindPanel = FloatingPanelController(size: NSSize(width: 640, height: 440), closesOnResign: true)

    func startTrackingFrontApp() {
        lastExternalApp = NSWorkspace.shared.frontmostApplication
        if lastExternalApp?.bundleIdentifier == Bundle.main.bundleIdentifier { lastExternalApp = nil }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Task { @MainActor in
                AppModel.shared.noteActivated(app)
            }
        }
    }

    private func noteActivated(_ app: NSRunningApplication?) {
        guard let app = app, app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        lastExternalApp = app
    }

    /// The browser to read from: the front app if it's not Dogear, otherwise the last app used.
    func targetApp() -> NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier != Bundle.main.bundleIdentifier {
            return front
        }
        return lastExternalApp
    }

    // MARK: Windows

    func openMainWindow() {
        NSApp.activate()
        if let w = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true && $0.canBecomeMain }) {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
            return
        }
        openMainWindowAction?()
    }

    func openSettings() {
        NSApp.activate()
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    func applyDockIconPreference() {
        let show = UserDefaults.standard.bool(forKey: Prefs.showDockIcon)
        NSApp.setActivationPolicy(show ? .regular : .accessory)
    }

    // MARK: Quick Save

    func quickSaveFromFrontBrowser() {
        let app = targetApp()
        var tab: BrowserTab?
        var problem: String?
        switch BrowserBridge.frontTab(of: app) {
        case .success(let t): tab = t
        case .failure(let e): problem = e.message
        }
        if tab == nil, let clip = BrowserBridge.clipboardURL() {
            tab = BrowserTab(url: clip, title: "", browserName: "Clipboard")
            problem = (problem ?? "") + " Using the link on your clipboard instead."
        }
        showQuickSave(url: tab?.url ?? "", title: tab?.title ?? "", source: tab?.browserName, problem: problem, returnTo: app)
    }

    func showQuickSave(url: String, title: String, source: String?, problem: String?, returnTo app: NSRunningApplication?) {
        let model = QuickSaveModel(url: url, title: title, source: source, problem: problem)
        model.onFinish = { [weak self] saved in
            guard let self = self else { return }
            self.quickSavePanel.close(returnFocusTo: app)
            if let saved = saved { self.afterSave(saved) }
        }
        quickSavePanel.keyHandler = { [weak model] event in
            if event.keyCode == 53 {
                model?.onFinish?(nil)
                return true
            }
            return false
        }
        quickSavePanel.show(QuickSaveView(model: model).environmentObject(store))
    }

    /// Called after any new bookmark is saved: fetch metadata in the background.
    func afterSave(_ result: AddResult) {
        if case .added(let b) = result, UserDefaults.standard.bool(forKey: Prefs.fetchMetadata) {
            refreshMetadata([b.id], overwriteTitle: b.title.isEmpty)
        }
    }

    // MARK: Quick Find

    func showQuickFind() {
        let app = targetApp()
        let model = QuickFindModel(store: store)
        model.onClose = { [weak self] in
            self?.quickFindPanel.close(returnFocusTo: nil)
        }
        model.onOpenInApp = { [weak self] id in
            guard let self = self else { return }
            self.quickFindPanel.close(returnFocusTo: nil)
            self.requestedSidebarItem = .all
            self.requestedSelection = id
            self.openMainWindow()
        }
        model.returnApp = app
        quickFindPanel.keyHandler = { [weak model] event in
            model?.handleKey(event) ?? false
        }
        quickFindPanel.show(QuickFindView(model: model).environmentObject(store))
    }

    // MARK: Adding

    @discardableResult
    func addFromClipboard(folderID: UUID?) -> Int {
        let pb = NSPasteboard.general
        var urls: [String] = []
        if let items = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            urls = items.filter { !$0.isFileURL }.map { $0.absoluteString }
        }
        if urls.isEmpty, let s = pb.string(forType: .string) {
            urls = URLTools.extractURLs(from: s)
        }
        return addURLs(urls, folderID: folderID)
    }

    @discardableResult
    func addURLs(_ urls: [String], folderID: UUID?, tags: [String] = []) -> Int {
        var added = 0
        var lastID: UUID?
        for u in urls {
            if let r = store.addBookmark(url: u, folderID: folderID, tags: tags) {
                if !r.wasExisting { added += 1 }
                lastID = r.bookmark.id
                afterSave(r)
            }
        }
        if urls.isEmpty {
            NSSound.beep()
        } else if let id = lastID {
            requestedSelection = id
        }
        return added
    }

    // MARK: Opening & copying

    func open(_ ids: [UUID], withApplicationAt appURL: URL? = nil) {
        let clear = UserDefaults.standard.bool(forKey: Prefs.openMarksRead)
        var urls: [URL] = []
        for id in ids {
            guard let b = store.bookmark(id), let u = b.urlValue else { continue }
            urls.append(u)
            store.markOpened(id, clearReadLater: clear)
        }
        BrowserBridge.openURLs(urls, withApplicationAt: appURL)
    }

    func copyURLs(_ ids: [UUID]) {
        let text = ids.compactMap { store.bookmark($0)?.url }.joined(separator: "\n")
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func copyMarkdown(_ ids: [UUID]) {
        let text = ids.compactMap { store.bookmark($0)?.markdownLink }.joined(separator: "\n")
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Metadata

    func refreshMetadata(_ ids: [UUID], overwriteTitle: Bool) {
        let pending = ids.filter { !fetchingIDs.contains($0) }
        guard !pending.isEmpty else { return }
        for id in pending { fetchingIDs.insert(id) }
        isRefreshingMetadata = true
        Task {
            var index = 0
            while index < pending.count {
                let batch = Array(pending[index..<min(index + 4, pending.count)])
                index += 4
                var urls: [(UUID, String)] = []
                for id in batch { if let b = store.bookmark(id) { urls.append((id, b.url)) } }
                let results = await AppModel.fetchAll(urls)
                for (id, meta) in results {
                    if let meta = meta {
                        store.applyMetadata(id, meta, overwriteTitle: overwriteTitle)
                    } else {
                        store.update(id) { $0.metadataFetchedAt = Date() }
                    }
                    fetchingIDs.remove(id)
                }
                for id in batch { fetchingIDs.remove(id) }
            }
            isRefreshingMetadata = !fetchingIDs.isEmpty
        }
    }

    nonisolated static func fetchAll(_ items: [(UUID, String)]) async -> [(UUID, PageMetadata?)] {
        await withTaskGroup(of: (UUID, PageMetadata?).self) { group in
            for (id, url) in items {
                group.addTask {
                    let meta = await MetadataFetcher.fetch(url)
                    return (id, meta)
                }
            }
            var out: [(UUID, PageMetadata?)] = []
            for await r in group { out.append(r) }
            return out
        }
    }

    // MARK: Link checking

    func checkLinks(_ ids: [UUID]) {
        guard !isCheckingLinks, !ids.isEmpty else { return }
        isCheckingLinks = true
        linkCheckProgress = 0
        let total = Double(ids.count)
        linkCheckTask = Task {
            var done = 0
            var index = 0
            while index < ids.count {
                if Task.isCancelled { break }
                let batch = Array(ids[index..<min(index + 8, ids.count)])
                index += 8
                var urls: [(UUID, String)] = []
                for id in batch { if let b = store.bookmark(id) { urls.append((id, b.url)) } }
                let results = await AppModel.checkAll(urls)
                for (id, status, final) in results {
                    store.update(id) { b in
                        b.linkStatus = status
                        b.linkCheckedAt = Date()
                        b.finalURL = final
                    }
                }
                done += batch.count
                linkCheckProgress = Double(done) / total
            }
            isCheckingLinks = false
            linkCheckTask = nil
        }
    }

    func cancelLinkCheck() {
        linkCheckTask?.cancel()
    }

    nonisolated static func checkAll(_ items: [(UUID, String)]) async -> [(UUID, LinkStatus, String?)] {
        await withTaskGroup(of: (UUID, LinkStatus, String?).self) { group in
            for (id, url) in items {
                group.addTask {
                    let (status, final) = await LinkChecker.check(url)
                    return (id, status, final)
                }
            }
            var out: [(UUID, LinkStatus, String?)] = []
            for await r in group { out.append(r) }
            return out
        }
    }

    // MARK: Import

    func runImport(_ name: String, _ load: () throws -> [ImportNode]) {
        do {
            let nodes = try load()
            let (added, skipped) = Importer.apply(nodes, rootName: name, store: store, skipDuplicates: true)
            var msg = "Added \(added) bookmark\(added == 1 ? "" : "s") to the “\(name)” collection."
            if skipped > 0 { msg += " Skipped \(skipped) already in your library." }
            alert = AppAlert(title: "Import finished", message: msg)
            requestedSidebarItem = .all
        } catch let e as ImportError {
            if case .permissionDenied(let m) = e {
                alert = AppAlert(title: "Full Disk Access needed", message: m + "\n\nSystem Settings › Privacy & Security › Full Disk Access › turn on Dogear (use + to add it if it's not listed), then quit and reopen Dogear. Dogear only reads Safari's Bookmarks.plist.", showFullDiskAccessButton: true)
            } else {
                alert = AppAlert(title: "Import failed", message: e.message)
            }
        } catch {
            alert = AppAlert(title: "Import failed", message: error.localizedDescription)
        }
    }

    func importSafari() {
        runImport("Safari") { try Importer.safari() }
    }

    func importChromium(_ profile: ChromiumProfile) {
        runImport(profile.displayName) { try Importer.chromium(from: profile.bookmarksFile) }
    }

    func importArcSidebar() {
        runImport("Arc Sidebar") { try Importer.arcSidebar() }
    }

    func importFile() {
        let panel = NSOpenPanel()
        panel.title = "Import Bookmarks"
        panel.message = "Choose a bookmarks file: HTML (any browser, Raindrop, Pinboard, Pocket), JSON (Dogear backup or Chrome “Bookmarks”), CSV, or Safari’s Bookmarks.plist."
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        importFile(at: url)
    }

    func importFile(at url: URL) {
        let ext = url.pathExtension.lowercased()
        let baseName = url.deletingPathExtension().lastPathComponent
        let name = "Imported — \(baseName)"
        if ext == "plist" {
            runImport("Safari") { try Importer.safari(from: url) }
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            alert = AppAlert(title: "Import failed", message: "Couldn't read \(url.lastPathComponent).")
            return
        }
        if ext == "json" || url.lastPathComponent == "Bookmarks" {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if json["roots"] != nil {
                    runImport(name) { try Importer.chromium(data: data) }
                    return
                }
                if json["bookmarks"] != nil, let lib = try? Library.makeDecoder().decode(Library.self, from: data) {
                    let before = store.activeBookmarks.count
                    let (merged, _) = LibraryMerger.merge(store.library, with: lib)
                    store.applySynced(merged)
                    SyncEngine.shared.writeOwnFile()
                    let added = store.activeBookmarks.count - before
                    alert = AppAlert(title: "Backup restored", message: "Merged the Dogear backup. \(max(added, 0)) new bookmark\(added == 1 ? "" : "s") added; newer edits were kept.")
                    return
                }
            }
            alert = AppAlert(title: "Import failed", message: "That JSON file isn't a Dogear backup or a Chromium bookmarks file.")
            return
        }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        if ext == "csv" {
            runImport(name) { try Importer.csv(text) }
        } else {
            runImport(name) { try Importer.netscapeHTML(text) }
        }
    }

    // MARK: Export

    enum ExportFormat { case html, json, csv }

    func export(_ format: ExportFormat) {
        let panel = NSSavePanel()
        let stamp: String = {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            return f.string(from: Date())
        }()
        switch format {
        case .html:
            panel.nameFieldStringValue = "Dogear Bookmarks \(stamp).html"
            panel.allowedContentTypes = [.html]
        case .json:
            panel.nameFieldStringValue = "Dogear Backup \(stamp).json"
            panel.allowedContentTypes = [.json]
        case .csv:
            panel.nameFieldStringValue = "Dogear Bookmarks \(stamp).csv"
            panel.allowedContentTypes = [.commaSeparatedText]
        }
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            switch format {
            case .html: try Exporter.netscapeHTML(store: store).data(using: .utf8)?.write(to: url, options: .atomic)
            case .json: try Exporter.json(store: store).write(to: url, options: .atomic)
            case .csv: try Exporter.csv(store: store).data(using: .utf8)?.write(to: url, options: .atomic)
            }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            alert = AppAlert(title: "Export failed", message: error.localizedDescription)
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Floating panel

final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingPanelController: NSObject, NSWindowDelegate {
    private var panel: KeyablePanel?
    private let size: NSSize
    private let closesOnResign: Bool
    private var keyMonitor: Any?
    var keyHandler: ((NSEvent) -> Bool)?

    init(size: NSSize, closesOnResign: Bool) {
        self.size = size
        self.closesOnResign = closesOnResign
        super.init()
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func show<Content: View>(_ content: Content) {
        let p: KeyablePanel
        if let existing = panel {
            p = existing
        } else {
            p = KeyablePanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.titled, .fullSizeContentView, .closable],
                             backing: .buffered, defer: false)
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.isMovableByWindowBackground = true
            p.level = .floating
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.standardWindowButton(.miniaturizeButton)?.isHidden = true
            p.standardWindowButton(.zoomButton)?.isHidden = true
            p.delegate = self
            panel = p
        }
        let hosting = NSHostingView(rootView: AnyView(content.frame(minWidth: size.width, minHeight: 200)))
        p.contentView = hosting
        p.setContentSize(NSSize(width: size.width, height: max(hosting.fittingSize.height, 200)))
        positionPanel(p)
        NSApp.activate()
        p.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    private func positionPanel(_ p: NSPanel) {
        let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { p.center(); return }
        let w = p.frame.width
        let h = p.frame.height
        let x = frame.midX - w / 2
        let y = frame.minY + frame.height * 0.62 - h / 2
        p.setFrameOrigin(NSPoint(x: x, y: max(frame.minY + 20, y)))
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            let consumed: Bool = MainActor.assumeIsolated { self.handleKey(event) }
            return consumed ? nil : event
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard let p = panel, event.window === p else { return false }
        if let handler = keyHandler, handler(event) { return true }
        if event.keyCode == 53 {   // Escape
            close(returnFocusTo: nil)
            return true
        }
        return false
    }

    private func removeKeyMonitor() {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
    }

    func close(returnFocusTo app: NSRunningApplication?) {
        removeKeyMonitor()
        keyHandler = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        if let app = app, app.bundleIdentifier != Bundle.main.bundleIdentifier {
            app.activate()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if closesOnResign, panel?.isVisible == true {
            close(returnFocusTo: nil)
        }
    }

    func windowWillClose(_ notification: Notification) {
        removeKeyMonitor()
    }
}
