import AppKit
import UserNotifications

/// v1.2: system notifications for page changes and Rediscover. Clicking one opens the matching list.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    enum Action: String { case rediscover, changes }

    /// UserNotifications traps when the process isn't a proper app bundle (unit tests).
    private let available = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil

    func start() {
        if available { UNUserNotificationCenter.current().delegate = self }
    }

    /// Asks for permission when a feature that notifies is switched on. `completion` gets false when it is denied.
    func requestPermission(_ completion: @escaping @MainActor (Bool) -> Void = { _ in }) {
        guard available else { completion(false); return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            Task { @MainActor in completion(granted) }
        }
    }

    func post(id: String, title: String, body: String, action: Action) {
        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = ["action": action.rawValue]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil), withCompletionHandler: nil)
    }

    static func openSystemSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(u) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = (response.notification.request.content.userInfo["action"] as? String).flatMap { Action(rawValue: $0) }
        Task { @MainActor in
            AppState.shared.ui.searchText = ""
            AppState.shared.ui.sidebar = action == .changes ? .changes : .rediscover
            AppState.shared.showMain()
        }
        completionHandler()
    }
}
