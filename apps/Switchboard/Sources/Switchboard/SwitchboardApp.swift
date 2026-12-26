import AppKit

@main
enum LagoonBarMain {
    static func main() {
        // Started by an AI assistant as a stdio server: only passes messages to the running app.
        if CommandLine.arguments.contains("--mcp-stdio") { AssistantBridge.run() }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // A script that exits before reading its stdin must not kill LagoonBar with SIGPIPE.
        signal(SIGPIPE, SIG_IGN)
        AppTracker.shared.start()
        Notifier.shared.setUp()
        _ = ConfigStore.shared
        HotkeyCenter.shared.providers = [
            { ProfileManager.shared.hotkeyEntries($0) },
            { DisplayModes.hotkeyEntries($0) },
            { TriggerCenter.shared.hotkeyEntries($0) }
        ]
        ProfileManager.shared.start()
        TriggerCenter.shared.start()
        LicenseCenter.shared.start()
        StatusBarController.shared.start()
        MainMenu.install()

        if !ConfigStore.shared.config.settings.onboardingDone {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                OnboardingWindowController.shared.show()
            }
        } else if !LicenseCenter.shared.isUnlocked {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { LicenseCenter.showPage() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        EditorWindowController.shared.show(selecting: nil)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        ConfigStore.shared.saveNow()
        ClipboardHistory.shared.saveNow()
        KeepAwake.shared.set(false)
    }

    /// lagoonbar://run/<uuid>, lagoonbar://run?name=Title, lagoonbar://open, lagoonbar://search
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { URLRouter.handle(url) }
    }
}

enum URLRouter {
    static func handle(_ url: URL) {
        // Links made before the app was renamed keep working.
        guard ["lagoonbar", "switchboard"].contains(url.scheme?.lowercased() ?? "") else { return }
        let host = (url.host ?? "").lowercased()
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = comps?.queryItems ?? []
        switch host {
        case "run":
            let idString = url.pathComponents.filter { $0 != "/" }.first ?? query.first(where: { $0.name == "id" })?.value ?? ""
            if let id = UUID(uuidString: idString), ConfigStore.shared.node(id) != nil {
                ActionRunner.shared.run(nodeID: id)
            } else if let name = query.first(where: { $0.name == "name" })?.value, let node = ConfigStore.shared.node(named: name) {
                ActionRunner.shared.run(node: node)
            } else {
                Notifier.shared.show(title: "LagoonBar", body: "No action matches \(url.absoluteString)")
            }
        case "activate":
            // Fills the key in; the person still presses Activate.
            LicenseCenter.shared.draftKey = query.first(where: { $0.name == "key" })?.value ?? ""
            LicenseCenter.showPage()
        case "search", "launcher":
            LauncherController.shared.show()
        case "refresh":
            LiveScriptManager.shared.refreshAll()
        default:
            EditorWindowController.shared.show(selecting: nil)
        }
    }

    static func link(for node: MenuNode) -> String {
        "lagoonbar://run/\(node.id.uuidString)"
    }
}

/// A minimal main menu so ⌘C/⌘V/⌘A/⌘W/⌘Q work in LagoonBar's windows.
enum MainMenu {
    static func install() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "LagoonBar")
        appMenu.addItem(withTitle: "About LagoonBar", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide LagoonBar", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit LagoonBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = window
        main.addItem(windowItem)

        NSApp.mainMenu = main
    }
}
