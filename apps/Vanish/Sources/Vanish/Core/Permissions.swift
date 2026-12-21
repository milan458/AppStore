import AppKit
import ApplicationServices
import ServiceManagement

@MainActor
final class PermissionsModel: ObservableObject {
    static let shared = PermissionsModel()

    @Published private(set) var accessibility: Bool = AXIsProcessTrusted()
    @Published private(set) var screenRecording: Bool = CGPreflightScreenCaptureAccess()

    var allGranted: Bool { accessibility && screenRecording }

    private var timer: Timer?
    var onChange: (() -> Void)?

    func startPolling() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
    }

    func refresh() {
        let ax = AXIsProcessTrusted()
        let sr = CGPreflightScreenCaptureAccess()
        var changed = false
        if ax != accessibility {
            accessibility = ax
            changed = true
        }
        if sr != screenRecording {
            screenRecording = sr
            changed = true
        }
        if changed {
            onChange?()
        }
    }

    func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func requestScreenRecording() {
        if !CGRequestScreenCaptureAccess() {
            mainAfter(0.8) {
                PermissionsModel.openPane("Privacy_ScreenCapture")
            }
        }
    }

    static func openPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openAccessibilityPane() {
        openPane("Privacy_Accessibility")
    }

    static func openScreenRecordingPane() {
        openPane("Privacy_ScreenCapture")
    }

    /// Screen Recording grants often only apply after a relaunch.
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.8; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}

enum LoginItem {
    static var isEnabled: Bool {
        return SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            NSLog("Vanish: login item change failed: \(error.localizedDescription)")
            return false
        }
    }
}

/// Finds where things live in the Dock (via the Dock's own accessibility tree).
@MainActor
enum DockLocator {
    /// Returns a Cocoa global point for the app's Dock icon (or the minimized-window slot).
    static func target(forPID pid: pid_t, appName: String? = nil, minimize: Bool) -> CGPoint? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        let dockElement = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(dockElement, 0.2)
        let lists = AX.elements(dockElement, kAXChildrenAttribute).filter {
            AX.string($0, kAXRoleAttribute) == kAXListRole
        }
        guard let list = lists.first else { return nil }
        let items = AX.elements(list, kAXChildrenAttribute)
        var match: AXUIElement?
        if minimize {
            match = items.first { AX.string($0, kAXSubroleAttribute) == "AXTrashDockItem" }
        } else if let name = appName ?? NSRunningApplication(processIdentifier: pid)?.localizedName {
            match = items.first { AX.string($0, kAXTitleAttribute) == name }
        }
        guard let item = match, let frame = AX.frame(item) else { return nil }
        var center = CGPoint(x: frame.midX, y: frame.midY)
        if minimize {
            center.x -= frame.width
        }
        return ScreenGeometry.cocoaPoint(fromAX: center)
    }

    static func fallback(for frame: CGRect) -> CGPoint {
        let screen = ScreenGeometry.screen(for: frame) ?? NSScreen.main
        let visible = screen?.frame ?? frame
        return CGPoint(x: visible.midX, y: visible.minY + 8)
    }
}
