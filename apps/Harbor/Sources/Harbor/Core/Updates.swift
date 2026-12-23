import AppKit
import Sparkle

/// Automatic updates through Sparkle. Only releases have the public key in their Info.plist, so
/// test builds never look for updates or replace themselves.
@MainActor
final class Updates {
    static let shared = Updates()

    private var controller: SPUStandardUpdaterController?

    static var isAvailable: Bool {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        return !key.isEmpty
    }

    /// Call once at launch.
    func start() {
        guard Updates.isAvailable, controller == nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    func check() {
        // A menu-bar app has to come forward itself, or the update window opens behind others.
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }

    var automatic: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }
}
