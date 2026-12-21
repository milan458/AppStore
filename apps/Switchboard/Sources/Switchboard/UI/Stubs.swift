import AppKit
import SwiftUI

final class LauncherController {
    static let shared = LauncherController()
    func show() {}
    func toggle() {}
}

final class OnboardingWindowController {
    static let shared = OnboardingWindowController()
    var isVisible: Bool { false }
    func show() {}
}
