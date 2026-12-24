import AppKit
import ApplicationServices
import EventKit
import ServiceManagement
import UserNotifications
import CoreServices
import AVFoundation

extension Notification.Name {
    static let harborPermissionsChanged = Notification.Name("HarborPermissionsChanged")
}

enum PermissionKind: String, CaseIterable, Identifiable {
    case accessibility, screenRecording, automation, calendars, reminders, notifications, microphone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accessibility: return "Accessibility"
        case .screenRecording: return "Screen Recording"
        case .automation: return "Automation"
        case .calendars: return "Calendars"
        case .reminders: return "Reminders"
        case .notifications: return "Notifications"
        case .microphone: return "Microphone"
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: return "accessibility"
        case .screenRecording: return "rectangle.dashed.badge.record"
        case .automation: return "gearshape.2"
        case .calendars: return "calendar"
        case .reminders: return "checklist"
        case .notifications: return "bell.badge"
        case .microphone: return "mic"
        }
    }

    var reason: String {
        switch self {
        case .accessibility:
            return "Focus, close and minimize windows from previews, read notification badges from the macOS Dock, and paste from clipboard history."
        case .screenRecording:
            return "Show live thumbnails of an app's windows when you hover its icon. LagoonDock never records or uploads anything."
        case .automation:
            return "Control Music and Spotify in Now Playing, and switch Dark Mode or Dock auto-hide from Quick Toggles."
        case .calendars:
            return "List your upcoming events, and add the ones you type."
        case .reminders:
            return "Show and tick off your reminders, and add the ones you type."
        case .notifications:
            return "Alert you when a Pomodoro ends and remind you to drink water."
        case .microphone:
            return "Record voice memos with the Voice Memo widget. Only used while you are recording."
        }
    }

    var settingsURL: URL? {
        let base = "x-apple.systempreferences:com.apple.preference.security?"
        switch self {
        case .accessibility: return URL(string: base + "Privacy_Accessibility")
        case .screenRecording: return URL(string: base + "Privacy_ScreenCapture")
        case .automation: return URL(string: base + "Privacy_Automation")
        case .calendars: return URL(string: base + "Privacy_Calendars")
        case .reminders: return URL(string: base + "Privacy_Reminders")
        case .notifications: return URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
        case .microphone: return URL(string: base + "Privacy_Microphone")
        }
    }
}

enum PermissionState {
    case granted, denied, notDetermined, unknown

    var label: String {
        switch self {
        case .granted: return "Allowed"
        case .denied: return "Not allowed"
        case .notDetermined: return "Not asked yet"
        case .unknown: return "Unknown"
        }
    }
}

/// Checks and requests each macOS permission LagoonDock can use.
@MainActor
final class PermissionCenter: ObservableObject {
    static let shared = PermissionCenter()

    @Published private(set) var states: [PermissionKind: PermissionState] = [:]
    let eventStore = EKEventStore()
    private var timer: Timer?

    private init() {
        refresh()
    }

    func startPolling() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    func state(_ kind: PermissionKind) -> PermissionState {
        states[kind] ?? .unknown
    }

    func refresh() {
        var s: [PermissionKind: PermissionState] = [:]
        s[.accessibility] = AXIsProcessTrusted() ? .granted : .notDetermined
        s[.screenRecording] = CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
        s[.calendars] = PermissionCenter.map(EKEventStore.authorizationStatus(for: .event))
        s[.reminders] = PermissionCenter.map(EKEventStore.authorizationStatus(for: .reminder))
        s[.microphone] = PermissionCenter.map(AVCaptureDevice.authorizationStatus(for: .audio))
        s[.automation] = states[.automation] ?? .unknown
        s[.notifications] = states[.notifications] ?? .unknown
        if s != states { states = s }

        // Outside an .app (the picture run) macOS has no notification settings and stops the program.
        if Bundle.main.bundleURL.pathExtension == "app" { UNUserNotificationCenter.current().getNotificationSettings { settings in
            let value: PermissionState
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: value = .granted
            case .denied: value = .denied
            case .notDetermined: value = .notDetermined
            @unknown default: value = .unknown
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    PermissionCenter.shared.setState(.notifications, value)
                }
            }
        } }
        DispatchQueue.global(qos: .utility).async {
            let value = PermissionCenter.automationState(ask: false)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    // .unknown means System Events isn't running, so the answer says nothing new:
                    // keep the last known state instead of flipping a granted pill back to grey.
                    let previous = PermissionCenter.shared.states[.automation]
                    if value == .unknown, let previous = previous, previous != .unknown { return }
                    PermissionCenter.shared.setState(.automation, value)
                }
            }
        }
    }

    private func setState(_ kind: PermissionKind, _ value: PermissionState) {
        if states[kind] != value {
            states[kind] = value
        }
    }

    static func map(_ status: EKAuthorizationStatus) -> PermissionState {
        switch status {
        case .fullAccess, .authorized: return .granted
        case .writeOnly: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .unknown
        }
    }

    static func map(_ status: AVAuthorizationStatus) -> PermissionState {
        switch status {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .unknown
        }
    }

    nonisolated static func automationState(ask: Bool) -> PermissionState {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.systemevents")
        guard let desc = target.aeDesc else { return .unknown }
        let status = AEDeterminePermissionToAutomateTarget(desc, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
        switch status {
        case 0: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notDetermined
        case OSStatus(procNotFound): return .unknown
        default: return .notDetermined
        }
    }

    func request(_ kind: PermissionKind) {
        switch kind {
        case .accessibility:
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            open(kind)
        case .screenRecording:
            if !CGRequestScreenCaptureAccess() {
                open(kind)
            }
        case .automation:
            // Launch System Events so the consent prompt can appear, then ask.
            AppleScriptRunner.run("tell application \"System Events\" to get name of first process") { _, _ in
                PermissionCenter.shared.refresh()
            }
            DispatchQueue.global(qos: .userInitiated).async {
                _ = PermissionCenter.automationState(ask: true)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        PermissionCenter.shared.refresh()
                    }
                }
            }
        case .calendars:
            eventStore.requestFullAccessToEvents { _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        PermissionCenter.shared.refresh()
                        NotificationCenter.default.post(name: .harborPermissionsChanged, object: nil)
                    }
                }
            }
        case .reminders:
            eventStore.requestFullAccessToReminders { _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        PermissionCenter.shared.refresh()
                        NotificationCenter.default.post(name: .harborPermissionsChanged, object: nil)
                    }
                }
            }
        case .microphone:
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                AVCaptureDevice.requestAccess(for: .audio) { _ in
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            PermissionCenter.shared.refresh()
                        }
                    }
                }
            } else {
                open(kind)
            }
        case .notifications:
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        PermissionCenter.shared.refresh()
                    }
                }
            }
        }
    }

    func open(_ kind: PermissionKind) {
        if let url = kind.settingsURL {
            NSWorkspace.shared.open(url)
        }
    }
}

enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static var needsApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    @discardableResult
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
