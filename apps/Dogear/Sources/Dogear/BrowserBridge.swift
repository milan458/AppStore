import Foundation
import AppKit

struct BrowserTab {
    var url: String
    var title: String
    var browserName: String
}

enum BrowserCaptureError: Error {
    case notABrowser(String)
    case notAuthorized(String)
    case noWindow(String)
    case scriptFailed(String)

    var message: String {
        switch self {
        case .notABrowser(let app):
            return "\(app) isn't a supported browser. Copy a link and use Paste, or switch to Safari, Chrome, Arc, Brave, Edge or Vivaldi."
        case .notAuthorized(let app):
            return "Dogear isn't allowed to ask \(app) for its current tab. Turn it on in System Settings › Privacy & Security › Automation › Dogear."
        case .noWindow(let app):
            return "\(app) has no open window."
        case .scriptFailed(let detail):
            return "Couldn't read the current tab (\(detail))."
        }
    }
}

enum BrowserKind {
    case safariLike
    case chromiumLike
}

enum BrowserBridge {
    /// Bundle IDs of browsers Dogear can read the front tab from.
    static let browsers: [String: (name: String, kind: BrowserKind)] = [
        "com.apple.Safari": ("Safari", .safariLike),
        "com.apple.SafariTechnologyPreview": ("Safari Technology Preview", .safariLike),
        "com.kagi.kagimacOS": ("Orion", .safariLike),
        "com.google.Chrome": ("Google Chrome", .chromiumLike),
        "com.google.Chrome.beta": ("Chrome Beta", .chromiumLike),
        "com.google.Chrome.dev": ("Chrome Dev", .chromiumLike),
        "com.google.Chrome.canary": ("Chrome Canary", .chromiumLike),
        "org.chromium.Chromium": ("Chromium", .chromiumLike),
        "com.brave.Browser": ("Brave", .chromiumLike),
        "com.brave.Browser.beta": ("Brave Beta", .chromiumLike),
        "com.microsoft.edgemac": ("Microsoft Edge", .chromiumLike),
        "com.microsoft.edgemac.Beta": ("Edge Beta", .chromiumLike),
        "company.thebrowser.Browser": ("Arc", .chromiumLike),
        "com.vivaldi.Vivaldi": ("Vivaldi", .chromiumLike),
        "com.operasoftware.Opera": ("Opera", .chromiumLike),
        "ai.perplexity.comet": ("Comet", .chromiumLike),
        "com.openai.atlas": ("ChatGPT Atlas", .chromiumLike)
    ]

    static func isSupported(_ bundleID: String?) -> Bool {
        guard let id = bundleID else { return false }
        return browsers[id] != nil
    }

    /// Reads URL + title of the front tab of the given app. Must run on the main thread
    /// (NSAppleScript is not thread-safe). The first call per browser triggers macOS's Automation prompt.
    static func frontTab(of app: NSRunningApplication?) -> Result<BrowserTab, BrowserCaptureError> {
        guard let app = app, let bundleID = app.bundleIdentifier else {
            return .failure(.notABrowser("The front app"))
        }
        let appName = app.localizedName ?? bundleID
        guard let info = browsers[bundleID] else {
            return .failure(.notABrowser(appName))
        }
        let source: String
        switch info.kind {
        case .safariLike:
            source = """
            tell application id "\(bundleID)"
                if (count of windows) is 0 then return "DOGEAR_NO_WINDOW"
                set t to current tab of front window
                return (URL of t) & linefeed & (name of t)
            end tell
            """
        case .chromiumLike:
            source = """
            tell application id "\(bundleID)"
                if (count of windows) is 0 then return "DOGEAR_NO_WINDOW"
                set t to active tab of front window
                return (URL of t) & linefeed & (title of t)
            end tell
            """
        }
        guard let script = NSAppleScript(source: source) else {
            return .failure(.scriptFailed("could not build script"))
        }
        var errorInfo: NSDictionary?
        let output = script.executeAndReturnError(&errorInfo)
        if let err = errorInfo {
            let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
            if code == -1743 || code == -1744 {
                return .failure(.notAuthorized(appName))
            }
            let msg = (err[NSAppleScript.errorMessage] as? String) ?? "error \(code)"
            return .failure(.scriptFailed(msg))
        }
        let text = output.stringValue ?? ""
        if text == "DOGEAR_NO_WINDOW" { return .failure(.noWindow(appName)) }
        let parts = text.components(separatedBy: "\n")
        let url = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = parts.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if url.isEmpty || url == "missing value" {
            return .failure(.noWindow(appName))
        }
        return .success(BrowserTab(url: url, title: title == "missing value" ? "" : title, browserName: info.name))
    }

    /// A URL currently on the clipboard, if any.
    static func clipboardURL() -> String? {
        let pb = NSPasteboard.general
        if let s = pb.string(forType: .URL), let clean = URLTools.cleanURLString(s) { return clean }
        if let s = pb.string(forType: .string) {
            let urls = URLTools.extractURLs(from: s)
            if urls.count == 1 { return urls[0] }
            if let clean = URLTools.cleanURLString(s), clean.hasPrefix("http") { return clean }
        }
        return nil
    }

    /// Installed browsers (for "Open With").
    static func installedBrowsers(for url: URL) -> [URL] {
        guard let probe = URL(string: "https://example.com") else { return [] }
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: probe)
        var seen = Set<String>()
        return apps.filter { seen.insert($0.lastPathComponent).inserted }
    }

    static func openURLs(_ urls: [URL], withApplicationAt appURL: URL?) {
        guard !urls.isEmpty else { return }
        if let app = appURL {
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: config, completionHandler: nil)
        } else {
            for u in urls { NSWorkspace.shared.open(u) }
        }
    }
}
