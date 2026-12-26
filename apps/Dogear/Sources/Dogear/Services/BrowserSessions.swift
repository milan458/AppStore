import AppKit
import Foundation

/// v1.2: reading, closing and reopening all tabs of a browser (see `TabScripts` for the AppleScript).
extension BrowserBridge {
    struct RunningBrowser: Identifiable, Hashable {
        var id: String
        var name: String
    }

    /// Running browsers whose tabs Savelark can read; the one used last comes first.
    @MainActor
    static func runningScriptableBrowsers() -> [RunningBrowser] {
        let last = AppState.shared.lastBrowserApp?.bundleIdentifier
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications.compactMap { a -> RunningBrowser? in
            guard let id = a.bundleIdentifier, isSupported(id), a.activationPolicy == .regular, seen.insert(id).inserted else { return nil }
            return RunningBrowser(id: id, name: a.localizedName ?? id)
        }
        .sorted { a, b in
            if (a.id == last) != (b.id == last) { return a.id == last }
            return a.name < b.name
        }
    }

    private static func problem(_ name: String, _ err: NSDictionary) -> CaptureError {
        let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
        switch code {
        case -1743, -1744: return .notAuthorized(name)
        case -1712: return .scriptFailed(name, "the browser didn’t answer in time")
        case -600, -609: return .noWindow(name)
        default: return .scriptFailed(name, (err[NSAppleScript.errorMessage] as? String) ?? "error \(code)")
        }
    }

    /// Asks for permission off the main thread (macOS may show its dialog), then runs the script on the main thread.
    @MainActor
    private static func run(_ source: String, on browser: RunningBrowser,
                            completion: @escaping @MainActor (Result<NSAppleEventDescriptor, CaptureError>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let permission = automationPermission(bundleID: browser.id, ask: true)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if permission == .denied { completion(.failure(.notAuthorized(browser.name))); return }
                    guard let script = NSAppleScript(source: source) else {
                        completion(.failure(.scriptFailed(browser.name, "script could not be created")))
                        return
                    }
                    var error: NSDictionary?
                    let result = script.executeAndReturnError(&error)
                    if let e = error { completion(.failure(problem(browser.name, e))) } else { completion(.success(result)) }
                }
            }
        }
    }

    /// Every tab of every window, except private windows (Safari doesn't say which ones are private).
    @MainActor
    static func readAllTabs(of browser: RunningBrowser, completion: @escaping @MainActor (Result<[SessionWindow], CaptureError>) -> Void) {
        let source = TabScripts.read(browserID: browser.id, safari: safariFamily.contains(browser.id))
        run(source, on: browser) { r in completion(r.map { TabScripts.windows(from: pairs($0)) }) }
    }

    static func pairs(_ d: NSAppleEventDescriptor) -> [(urls: [String], titles: [String])] {
        func strings(_ l: NSAppleEventDescriptor?) -> [String] {
            guard let l = l, l.numberOfItems > 0 else { return [] }
            // An empty tab has no address ("missing value"): keep its place so addresses and titles stay paired.
            return (1...l.numberOfItems).map { l.atIndex($0)?.stringValue ?? "" }
        }
        guard d.numberOfItems > 0 else { return [] }
        return (1...d.numberOfItems).compactMap { i in
            guard let w = d.atIndex(i) else { return nil }
            return (strings(w.atIndex(1)), strings(w.atIndex(2)))
        }
    }

    @MainActor
    static func closeTabs(_ urls: [String], of browser: RunningBrowser, completion: @escaping @MainActor (Result<Int, CaptureError>) -> Void) {
        let source = TabScripts.close(browserID: browser.id, safari: safariFamily.contains(browser.id), urls: urls)
        run(source, on: browser) { r in completion(r.map { Int($0.int32Value) }) }
    }
}
