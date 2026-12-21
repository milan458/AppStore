import AppKit
import SwiftUI

final class EditorWindowController {
    static let shared = EditorWindowController()
    func show(selecting: UUID?) {
        NSApp.activate(ignoringOtherApps: true)
    }
}

final class LauncherController {
    static let shared = LauncherController()
    func show() {}
    func toggle() {}
}

final class OnboardingWindowController {
    static let shared = OnboardingWindowController()
    func show() {}
}
