import AppKit
import Foundation
import ServiceManagement

enum Prefs {
    static let deviceID = "deviceID"
    static let syncEnabled = "sync.enabled"
    static let syncFolder = "sync.folder"
    static let didOnboard = "didOnboard"
    static let viewMode = "viewMode"
    static let sortOrder = "sortOrder"
    static let showMenuBarIcon = "showMenuBarIcon"
    static let hideDockIcon = "hideDockIcon"
    static let openWithAppPath = "openWithAppPath"
    static let defaultReadLater = "defaultReadLater"
    static let quickSaveShowsPanel = "quickSaveShowsPanel"
    static let lastImportFolderID = "lastQuickSaveCollection"
    static let showPreviews = "showPreviews"
    // v1.1
    static let archivePages = "archive.enabled"
    static let searchPageText = "search.pageText"
    static let aiEnabled = "ai.enabled"
    static let aiAutoTags = "ai.autoApplyTags"
    static let spotlightEnabled = "spotlight.enabled"
    static let readerFontSize = "reader.fontSize"
    static let readerTheme = "reader.theme"
    static let readerFont = "reader.font"
    static let readerWidth = "reader.width"
    static let hardwareID = "deviceHardwareID"
    static let lastPrune = "sync.lastPrune"
    // v1.2
    static let rediscoverPicks = "rediscover.picks"
    static let rediscoverNotify = "rediscover.notify"
    static let watchNotify = "watch.notify"
    static let listenSpeed = "listen.speed"
    /// v1.3: bundle IDs of the browsers whose extension may talk to Savelark.
    static let connectedBrowsers = "bridge.browsers"
    static let listenVoicePrefix = "listen.voice."

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            showMenuBarIcon: true,
            hideDockIcon: false,
            viewMode: ViewMode.grid.rawValue,
            sortOrder: SortOrder.newest.rawValue,
            defaultReadLater: false,
            quickSaveShowsPanel: true,
            showPreviews: true,
            syncEnabled: false,
            archivePages: true,
            searchPageText: true,
            aiEnabled: false,
            aiAutoTags: false,
            spotlightEnabled: true,
            readerFontSize: 19.0,
            readerTheme: "auto",
            readerFont: "serif",
            readerWidth: 680.0,
            rediscoverNotify: false,
            watchNotify: true,
            listenSpeed: 1.0,
        ])
    }
}

enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    /// Returns an error message, or nil on success.
    @discardableResult
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else {
                if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

/// Checks links for 404/410 and unresolvable hosts (like Raindrop's "Default" mode).
@MainActor
final class LinkChecker: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var checked = 0
    @Published private(set) var total = 0
    @Published private(set) var brokenFound = 0
    private var task: Task<Void, Never>?

    var progress: Double { total == 0 ? 0 : Double(checked) / Double(total) }

    func check(_ bookmarks: [Bookmark], store: LibraryStore) {
        cancel()
        let targets = bookmarks.compactMap { b -> (UUID, URL)? in
            guard let u = b.urlValue, let s = u.scheme?.lowercased(), s == "http" || s == "https" else { return nil }
            return (b.id, u)
        }
        total = targets.count
        checked = 0
        brokenFound = 0
        isRunning = !targets.isEmpty
        if targets.isEmpty { return }
        task = Task { @MainActor in
            var index = 0
            await withTaskGroup(of: (UUID, LinkStatus?).self) { group in
                let width = 6
                while index < targets.count && index < width {
                    let t = targets[index]
                    group.addTask { (t.0, await LinkChecker.status(of: t.1)) }
                    index += 1
                }
                while let r = await group.next() {
                    let id = r.0
                    let status = r.1
                    if Task.isCancelled { group.cancelAll(); break }
                    self.checked += 1
                    if let s = status {
                        store.setLinkStatus(id, s)
                        if s == .broken { self.brokenFound += 1 }
                    }
                    if index < targets.count {
                        let t = targets[index]
                        group.addTask { (t.0, await LinkChecker.status(of: t.1)) }
                        index += 1
                    }
                }
            }
            self.isRunning = false
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isRunning = false
    }

    /// nil means "couldn't tell" (timeouts, 5xx, bot walls) and leaves the previous status alone.
    nonisolated static func status(of url: URL) async -> LinkStatus? {
        func request(_ method: String) async -> (Int?, URLError?) {
            var r = URLRequest(url: url)
            r.httpMethod = method
            r.timeoutInterval = 15
            if method == "GET" { r.setValue("bytes=0-1024", forHTTPHeaderField: "Range") }
            do {
                let (_, response) = try await HTTP.session.data(for: r)
                return ((response as? HTTPURLResponse)?.statusCode, nil)
            } catch let e as URLError {
                return (nil, e)
            } catch {
                return (nil, nil)
            }
        }
        var (code, err) = await request("HEAD")
        if let c = code, c == 405 || c == 403 || c == 501 || c == 400 || c == 404 {
            // Some servers reject HEAD or answer it wrongly; confirm with GET.
            (code, err) = await request("GET")
        }
        if let c = code {
            if c == 404 || c == 410 { return .broken }
            if c < 400 { return .ok }
            return nil
        }
        if let e = err {
            switch e.code {
            case .cannotFindHost, .dnsLookupFailed:
                return .broken
            default:
                return nil
            }
        }
        return nil
    }
}

extension Date {
    var relativeDescription: String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: self, relativeTo: Date())
    }

    var shortDescription: String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f.string(from: self)
    }
}
