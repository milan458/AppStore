import AppKit
import Combine

/// Tracks running regular apps and the frontmost app.
@MainActor
final class RunningAppsMonitor: ObservableObject {
    static let shared = RunningAppsMonitor()

    @Published private(set) var apps: [NSRunningApplication] = []
    @Published private(set) var frontmostPID: pid_t = 0
    /// The last app that was in front, other than LagoonDock and system pop-ups. The toolbar's commands are for it.
    @Published private(set) var workingApp: NSRunningApplication?
    /// Fires with the bundle ID of a newly launched app (used by automation).
    let launched = PassthroughSubject<String, Never>()
    let activated = PassthroughSubject<String, Never>()

    private var observers: [NSObjectProtocol] = []

    private init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]
        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let bundleID = app?.bundleIdentifier ?? ""
                MainActor.assumeIsolated {
                    self?.refresh()
                    if name == NSWorkspace.didLaunchApplicationNotification {
                        self?.launched.send(bundleID)
                    } else if name == NSWorkspace.didActivateApplicationNotification {
                        self?.activated.send(bundleID)
                    }
                }
            }
            observers.append(token)
        }
    }

    func refresh() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ownPID
        }
        frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        updateWorkingApp()
    }

    /// Cheap enough to call every second: publishes only when something changed.
    func checkFront() {
        let now = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        guard now != frontmostPID || workingApp == nil else { return }
        frontmostPID = now
        updateWorkingApp()
    }

    private func updateWorkingApp() {
        var next = apps.first { $0.processIdentifier == frontmostPID }
        if next == nil, let old = workingApp, !old.isTerminated { next = old }
        // Nothing seen yet: the app that owns the menu bar, then Finder.
        if next == nil, let owner = NSWorkspace.shared.menuBarOwningApplication {
            next = apps.first { $0.processIdentifier == owner.processIdentifier }
        }
        if next == nil { next = apps.first { $0.bundleIdentifier == "com.apple.finder" } }
        if next?.processIdentifier != workingApp?.processIdentifier { workingApp = next }
    }

    func runningApp(for item: DockItem) -> NSRunningApplication? {
        guard item.kind == .app else { return nil }
        if !item.bundleID.isEmpty, let match = apps.first(where: { $0.bundleIdentifier == item.bundleID }) {
            return match
        }
        let path = URL(fileURLWithPath: item.path).standardizedFileURL.path
        return apps.first { $0.bundleURL?.standardizedFileURL.path == path }
    }
}
