import AppKit
import Foundation

/// v1.3: lets the extension in a Chromium browser start Savelark's helper. Browsers look for a small file in their own support
/// folder; it is written only when the user connects that browser, and removed when they disconnect it.
struct ConnectableBrowser: Identifiable, Hashable {
    var id: String
    var name: String
    /// In ~/Library/Application Support.
    var folder: String

    static let all = [
        ConnectableBrowser(id: "com.google.Chrome", name: "Google Chrome", folder: "Google/Chrome"),
        ConnectableBrowser(id: "com.microsoft.edgemac", name: "Microsoft Edge", folder: "Microsoft Edge"),
        ConnectableBrowser(id: "com.brave.Browser", name: "Brave", folder: "BraveSoftware/Brave-Browser"),
        // Arc doesn't document its folder; this is where its Chromium part keeps everything else.
        ConnectableBrowser(id: "company.thebrowser.Browser", name: "Arc", folder: "Arc/User Data"),
        ConnectableBrowser(id: "com.vivaldi.Vivaldi", name: "Vivaldi", folder: "Vivaldi"),
        ConnectableBrowser(id: "org.chromium.Chromium", name: "Chromium", folder: "Chromium"),
    ]
}

enum BrowserConnection {
    enum Problem: Error {
        case notInApplications, noHelper, failed(String)

        var message: String {
            switch self {
            case .notInApplications: return "Move Savelark to the Applications folder and open it from there first. Browsers need to find it in a fixed place."
            case .noHelper: return "This copy of Savelark has no browser helper. Download it again."
            case .failed(let e): return e
            }
        }
    }

    static var support: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true) }
    static var helper: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/DogearBridge") }

    static func file(_ b: ConnectableBrowser, support: URL = support) -> URL {
        support.appendingPathComponent(b.folder).appendingPathComponent("NativeMessagingHosts/\(Bridge.hostName).json")
    }

    static func manifest(helper: URL) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "name": Bridge.hostName, "description": "Savelark", "path": helper.path, "type": "stdio", "allowed_origins": Bridge.allowedOrigins,
        ], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    @MainActor
    static func installed() -> [ConnectableBrowser] {
        ConnectableBrowser.all.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.id) != nil }
    }

    static var connected: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Prefs.connectedBrowsers) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: Prefs.connectedBrowsers) }
    }

    static func connect(_ b: ConnectableBrowser, helper: URL = helper, support: URL = support) throws {
        // macOS runs a freshly downloaded app from a random read-only place that is gone after quitting.
        if helper.path.contains("/AppTranslocation/") { throw Problem.notInApplications }
        guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw Problem.noHelper }
        let f = file(b, support: support)
        do {
            try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manifest(helper: helper).write(to: f, options: .atomic)
        } catch { throw Problem.failed(error.localizedDescription) }
        connected.insert(b.id)
    }

    static func disconnect(_ b: ConnectableBrowser, support: URL = support) throws {
        let f = file(b, support: support)
        if FileManager.default.fileExists(atPath: f.path) {
            do { try FileManager.default.removeItem(at: f) } catch { throw Problem.failed(error.localizedDescription) }
        }
        connected.remove(b.id)
    }

    /// At launch: the app may have been moved or updated since the browsers were connected.
    static func refresh() {
        for b in ConnectableBrowser.all where connected.contains(b.id) {
            guard let new = try? manifest(helper: helper), (try? Data(contentsOf: file(b))) != new else { continue }
            try? connect(b)
        }
    }
}
