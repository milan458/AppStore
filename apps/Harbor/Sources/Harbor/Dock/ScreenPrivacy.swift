import AppKit

/// v1.11: docks and their panels can stay out of screenshots and screen sharing. The Mac's own
/// screen still shows them.
@MainActor
enum ScreenPrivacy {
    static var sharing: NSWindow.SharingType {
        HarborStore.shared.state.settings.hiddenFromCapture ? .none : .readOnly
    }

    /// Every dock, panel and popover that is already open. New ones ask for `sharing` themselves.
    static func apply() {
        for window in NSApp.windows where window is NSPanel || window.className.contains("Popover") {
            window.sharingType = sharing
        }
    }
}
