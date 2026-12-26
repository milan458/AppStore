import AppKit
import CoreServices
import Foundation

struct BrowserTab {
    var url: String
    var title: String
    var browserName: String
}

enum CaptureError: Error {
    case notABrowser(String)
    case notAuthorized(String)
    case noWindow(String)
    case scriptFailed(String, String)

    var message: String {
        switch self {
        case .notABrowser(let app):
            return "\(app) isn’t a supported browser. Savelark can read the current tab from Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera and Chromium."
        case .notAuthorized(let app):
            return "Savelark isn’t allowed to control \(app). Open System Settings › Privacy & Security › Automation and turn on \(app) under Savelark."
        case .noWindow(let app):
            return "\(app) has no open window."
        case .scriptFailed(let app, let detail):
            return "Couldn’t read the current tab from \(app): \(detail)"
        }
    }
}

enum BrowserBridge {
    static let safariFamily: [String] = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    static let chromiumFamily: [String] = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.nightly",
        "com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev",
        "company.thebrowser.Browser", "company.thebrowser.dia", "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera", "org.chromium.Chromium", "com.naver.Whale",
    ]

    static func isSupported(_ bundleID: String?) -> Bool {
        guard let id = bundleID else { return false }
        return safariFamily.contains(id) || chromiumFamily.contains(id)
    }

    static func isBrowser(_ app: NSRunningApplication) -> Bool {
        isSupported(app.bundleIdentifier) || app.bundleIdentifier == "org.mozilla.firefox"
    }

    enum AutomationPermission {
        case granted, denied, needsAsking, notRunning, unknown
    }

    /// v1.1: asks macOS whether Savelark may send Apple events to the app, without a timeout.
    /// With `ask` true this can show the system consent dialog and block until the user answers,
    /// so call it off the main thread. (Before v1.1 the dialog raced the script's 4 s timeout.)
    static func automationPermission(bundleID: String, ask: Bool) -> AutomationPermission {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let desc = target.aeDesc else { return .unknown }
        let wildcard = AEEventClass(0x2A2A_2A2A) // '****'
        let status = AEDeterminePermissionToAutomateTarget(desc, wildcard, AEEventID(0x2A2A_2A2A), ask)
        switch Int(status) {
        case 0: return .granted
        case -1743: return .denied          // errAEEventNotPermitted
        case -1744: return .needsAsking     // errAEEventWouldRequireUserConsent
        case -600: return .notRunning       // procNotFound
        default: return .unknown
        }
    }

    /// Captures the front tab without ever blocking the main thread on the consent dialog.
    @MainActor
    static func captureTabAsync(from app: NSRunningApplication, completion: @escaping (Result<BrowserTab, CaptureError>) -> Void) {
        let name = app.localizedName ?? "This app"
        guard let id = app.bundleIdentifier, isSupported(id) else {
            completion(.failure(.notABrowser(name)))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let permission = automationPermission(bundleID: id, ask: true)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if permission == .denied {
                        completion(.failure(.notAuthorized(name)))
                    } else {
                        completion(captureTab(from: app))
                    }
                }
            }
        }
    }

    /// Reads URL and title of the active tab with AppleScript. Must run on the main thread.
    @MainActor
    static func captureTab(from app: NSRunningApplication) -> Result<BrowserTab, CaptureError> {
        let name = app.localizedName ?? "This app"
        guard let id = app.bundleIdentifier, isSupported(id) else { return .failure(.notABrowser(name)) }
        let source: String
        if safariFamily.contains(id) {
            source = """
            with timeout of 5 seconds
                tell application id "\(id)"
                    if (count of windows) is 0 then return {"", ""}
                    set t to current tab of front window
                    return {URL of t, name of t}
                end tell
            end timeout
            """
        } else {
            source = """
            with timeout of 5 seconds
                tell application id "\(id)"
                    if (count of windows) is 0 then return {"", ""}
                    set t to active tab of front window
                    return {URL of t, title of t}
                end tell
            end timeout
            """
        }
        guard let script = NSAppleScript(source: source) else {
            return .failure(.scriptFailed(name, "script could not be created"))
        }
        var errorInfo: NSDictionary?
        let result = script.executeAndReturnError(&errorInfo)
        if let err = errorInfo {
            let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
            if code == -1743 || code == -1744 { return .failure(.notAuthorized(name)) }
            if code == -1712 { return .failure(.scriptFailed(name, "the browser didn’t answer in time")) }
            if code == -600 || code == -609 { return .failure(.noWindow(name)) }
            let msg = (err[NSAppleScript.errorMessage] as? String) ?? "error \(code)"
            return .failure(.scriptFailed(name, msg))
        }
        let url = result.atIndex(1)?.stringValue ?? ""
        let title = result.atIndex(2)?.stringValue ?? ""
        if url.isEmpty { return .failure(.noWindow(name)) }
        return .success(BrowserTab(url: url, title: title, browserName: name))
    }

    /// A URL found on the general pasteboard, if any.
    static func clipboardURL() -> String? {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
           let u = urls.first, let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            return u.absoluteString
        }
        if let s = pb.string(forType: .string) {
            return URLNormalizer.extractURLs(from: s).first
        }
        return nil
    }

    // MARK: Opening

    static func installedBrowsers() -> [URL] {
        guard let probe = URL(string: "https://example.com") else { return [] }
        var seen = Set<String>()
        return NSWorkspace.shared.urlsForApplications(toOpen: probe).filter { url in
            let id = Bundle(url: url)?.bundleIdentifier ?? url.path
            return seen.insert(id).inserted
        }
    }

    static func appName(_ url: URL) -> String {
        FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    /// Opens URLs in the browser chosen in Settings (or the default browser).
    static func open(_ urls: [URL], with appURL: URL? = nil, inBackground: Bool = false) {
        guard !urls.isEmpty else { return }
        var target = appURL
        if target == nil, let path = UserDefaults.standard.string(forKey: Prefs.openWithAppPath), !path.isEmpty,
           FileManager.default.fileExists(atPath: path) {
            target = URL(fileURLWithPath: path)
        }
        let web = urls.filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
        let other = urls.filter { !["http", "https"].contains($0.scheme?.lowercased() ?? "") }
        for u in other { NSWorkspace.shared.open(u) }
        guard !web.isEmpty else { return }
        if let app = target {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = !inBackground
            NSWorkspace.shared.open(web, withApplicationAt: app, configuration: config, completionHandler: nil)
        } else if inBackground, let def = NSWorkspace.shared.urlForApplication(toOpen: web[0]) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            NSWorkspace.shared.open(web, withApplicationAt: def, configuration: config, completionHandler: nil)
        } else {
            for u in web { NSWorkspace.shared.open(u) }
        }
    }

    // MARK: Browser routing (v1.1)

    /// Opens the URLs in a specific browser, optionally in a Chromium profile (Shiori-style routing).
    static func open(_ urls: [URL], target: BrowserTarget, inBackground: Bool = false) {
        let web = urls.filter { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
        guard !web.isEmpty else { return }
        guard FileManager.default.fileExists(atPath: target.appURL.path) else {
            open(web, inBackground: inBackground) // browser was removed: fall back to the default
            return
        }
        if let profile = target.profile, !profile.isEmpty {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            var args = ["-n", "-a", target.appURL.path]
            if inBackground { args.insert("-g", at: 0) }
            args += ["--args", "--profile-directory=\(profile)"]
            args += web.map { $0.absoluteString }
            p.arguments = args
            do {
                try p.run()
            } catch {
                open(web, with: target.appURL, inBackground: inBackground)
            }
            return
        }
        open(web, with: target.appURL, inBackground: inBackground)
    }

    /// Chromium profiles (directory and display name) of a browser, read from its `Local State` file.
    /// Cached for a minute: menus and pickers ask for this on every redraw.
    private static var profileCache: [String: (at: Date, list: [(dir: String, name: String)])] = [:]

    static func profiles(for appURL: URL) -> [(dir: String, name: String)] {
        if let c = profileCache[appURL.path], Date().timeIntervalSince(c.at) < 60 { return c.list }
        let list = readProfiles(for: appURL)
        profileCache[appURL.path] = (Date(), list)
        return list
    }

    private static func readProfiles(for appURL: URL) -> [(dir: String, name: String)] {
        guard let id = Bundle(url: appURL)?.bundleIdentifier, let sub = chromiumSupportDirs[id] else { return [] }
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
            .appendingPathComponent(sub)
            .appendingPathComponent("Local State")
        guard let data = try? Data(contentsOf: file),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any] else { return [] }
        var out: [(String, String)] = []
        for (dir, value) in cache {
            let name = ((value as? [String: Any])?["name"] as? String) ?? dir
            out.append((dir, name))
        }
        return out.sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }

    static let chromiumSupportDirs: [String: String] = [
        "com.google.Chrome": "Google/Chrome",
        "com.google.Chrome.beta": "Google/Chrome Beta",
        "com.google.Chrome.canary": "Google/Chrome Canary",
        "com.brave.Browser": "BraveSoftware/Brave-Browser",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.vivaldi.Vivaldi": "Vivaldi",
        "org.chromium.Chromium": "Chromium",
    ]

    static func copyToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    static func copyLinks(_ bookmarks: [Bookmark], markdown: Bool) {
        let text = bookmarks.map { markdown ? $0.markdownLink : $0.url }.joined(separator: "\n")
        let pb = NSPasteboard.general
        pb.clearContents()
        if !markdown, bookmarks.count == 1, let u = bookmarks[0].urlValue {
            pb.writeObjects([u as NSURL])
        }
        pb.setString(text, forType: .string)
    }

    static func openAutomationSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(u)
        }
    }

    static func openFullDiskAccessSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(u)
        }
    }
}

/// A browser (and optional Chromium profile) a collection or tag routes its links to.
/// Stored as `"<app path>"` or `"<app path>|<profile directory>"`.
struct BrowserTarget: Hashable {
    var appURL: URL
    var profile: String?

    init(appURL: URL, profile: String? = nil) {
        self.appURL = appURL
        self.profile = profile
    }

    init?(encoded: String?) {
        guard let e = encoded, !e.isEmpty else { return nil }
        let parts = e.split(separator: "|", maxSplits: 1).map(String.init)
        appURL = URL(fileURLWithPath: parts[0])
        profile = parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil
    }

    var encoded: String { appURL.path + (profile.map { "|" + $0 } ?? "") }

    var displayName: String {
        let app = BrowserBridge.appName(appURL)
        guard let p = profile else { return app }
        let name = BrowserBridge.profiles(for: appURL).first { $0.dir == p }?.name ?? p
        return "\(app) – \(name)"
    }
}
