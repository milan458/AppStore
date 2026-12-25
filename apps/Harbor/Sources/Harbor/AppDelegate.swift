import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private var menuBar: MenuBarController?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    let settingsModel = SettingsModel()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        MainMenu.install()
        NoticeClicks.shared.start()
        _ = HarborStore.shared
        PresetManager.shared.ensureBackup()

        menuBar = MenuBarController()
        SystemDockSwap.shared.recoverOnLaunch()
        DockManager.shared.start()
        LicenseCenter.shared.$isUnlocked
            .removeDuplicates()
            .sink { [weak self] unlocked in
                // Next turn: isUnlocked still holds its old value while it publishes.
                DispatchQueue.main.async {
                    if unlocked { self?.startServices() }
                    HotkeyCenter.shared.applySettings()
                }
            }
            .store(in: &cancellables)
        LicenseCenter.shared.start()
        Updates.shared.start()

        HarborStore.shared.$state
            .map { $0.settings.hotkeysEnabled }
            .removeDuplicates()
            .dropFirst()
            .sink { _ in
                DispatchQueue.main.async {
                    HotkeyCenter.shared.applySettings()
                }
            }
            .store(in: &cancellables)

        if FormerName.carriedOver {
            // macOS treats the renamed app as a new one, so its permissions start again.
            showOnboarding()
            FormerName.explain()
        } else if !HarborStore.shared.settings.onboardingDone {
            showOnboarding()
        } else if !LicenseCenter.shared.isUnlocked {
            showSettings(section: .license, dockID: nil)
        }
    }

    /// Nothing is watched (clipboard, badges, apps) before there is a licence.
    private var servicesStarted = false
    private func startServices() {
        guard !servicesStarted else { return }
        servicesStarted = true
        BadgeService.shared.start()
        ClipboardStore.shared.start()
        AutomationEngine.shared.start()
        WidgetServices.startAll()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let count = AgentCenter.shared.working.count
        guard count > 0 else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = count == 1 ? "An agent is still working" : "\(count) agents are still working"
        alert.informativeText = "Quitting LagoonDock stops \(count == 1 ? "it" : "them"). What was already changed stays changed."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        sender.activate()
        return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        AgentCenter.shared.quit()
        SystemDockSwap.shared.restoreForQuit()
        HarborStore.shared.saveNow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // A click on a notification can come as this too, just before or after the click itself.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            if !NoticeClicks.isRecent { self?.showSettings(section: .general, dockID: nil) }
        }
        return true
    }

    /// lagoondock://preset?name=Coding · lagoondock://profile?name=Work · lagoondock://toggle-docks · lagoondock://settings
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where ["lagoondock", "harbor"].contains(url.scheme?.lowercased() ?? "") {
            let host = url.host?.lowercased() ?? ""
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            let name = comps?.queryItems?.first(where: { $0.name == "name" })?.value ?? ""
            switch host {
            case "activate":
                LicenseCenter.shared.draftKey = comps?.queryItems?.first(where: { $0.name == "key" })?.value ?? ""
                showSettings(section: .license, dockID: nil)
            case "preset":
                PresetManager.shared.apply(named: name)
            case "profile":
                if let p = HarborStore.shared.state.profiles.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    HarborStore.shared.applyProfile(p.id)
                }
            case "toggle-docks":
                HarborStore.shared.state.settings.docksHidden.toggle()
            case "show-docks":
                HarborStore.shared.state.settings.docksHidden = false
            case "hide-docks":
                HarborStore.shared.state.settings.docksHidden = true
            default:
                showSettings(section: .general, dockID: nil)
            }
        }
    }

    // MARK: Windows

    func showSettings(section: SettingsSection, dockID: UUID?) {
        PopoverController.shared.close()
        settingsModel.section = section
        if let dockID = dockID {
            settingsModel.selectedDockID = dockID
        }
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "LagoonDock Settings"
            window.titlebarAppearsTransparent = true
            window.toolbarStyle = .unified
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 900, height: 600)
            window.contentViewController = NSHostingController(rootView: SettingsView(model: settingsModel))
            window.setContentSize(NSSize(width: 1000, height: 720))
            window.center()
            window.setFrameAutosaveName("HarborSettings")
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func showOnboarding() {
        if onboardingWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 640),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Welcome to LagoonDock"
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.contentViewController = NSHostingController(rootView: OnboardingView(onFinish: { [weak self] in
                self?.finishOnboarding()
            }))
            window.setContentSize(NSSize(width: 640, height: 640))
            window.center()
            onboardingWindow = window
        }
        PermissionCenter.shared.startPolling()
        NSApp.activate()
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    private func finishOnboarding() {
        HarborStore.shared.state.settings.onboardingDone = true
        PermissionCenter.shared.stopPolling()
        onboardingWindow?.close()
        if !LicenseCenter.shared.isUnlocked { showSettings(section: .license, dockID: nil) }
    }
}
