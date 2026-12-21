import AppKit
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
            return "\(app) isn’t a supported browser. Dogear can read the current tab from Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera and Chromium."
        case .notAuthorized(let app):
            return "Dogear isn’t allowed to control \(app). Open System Settings › Privacy & Security › Automation and turn on \(app) under Dogear."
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

    /// Reads URL and title of the active tab with AppleScript. Must run on the main thread.
    @MainActor
    static func captureTab(from app: NSRunningApplication) -> Result<BrowserTab, CaptureError> {
        let name = app.localizedName ?? "This app"
        guard let id = app.bundleIdentifier, isSupported(id) else { return .failure(.notABrowser(name)) }
        let source: String
        if safariFamily.contains(id) {
            source = """
            with timeout of 4 seconds
                tell application id "\(id)"
                    if (count of windows) is 0 then return {"", ""}
                    set t to current tab of front window
                    return {URL of t, name of t}
                end tell
            end timeout
            """
        } else {
            source = """
            with timeout of 4 seconds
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
