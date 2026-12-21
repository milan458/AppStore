import AppKit
import ApplicationServices

/// Reads notification badges ("3", "•") from the macOS Dock's accessibility tree.
/// Requires Accessibility permission; returns nothing otherwise.
@MainActor
final class BadgeService: ObservableObject {
    static let shared = BadgeService()

    /// Keyed by app display name as shown in the macOS Dock.
    @Published private(set) var badges: [String: String] = [:]
    private var timer: Timer?

    func start() {
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
    }

    func refresh() {
        guard AXIsProcessTrusted() else {
            if !badges.isEmpty { badges = [:] }
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let result = BadgeService.readBadges()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = BadgeService.shared
                    if service.badges != result {
                        service.badges = result
                    }
                }
            }
        }
    }

    func badge(for item: DockItem, running: NSRunningApplication?) -> String? {
        if let name = running?.localizedName, let b = badges[name] { return b }
        let name = item.displayName
        return badges[name]
    }

    nonisolated static func readBadges() -> [String: String] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [:] }
        let axDock = AXUIElementCreateApplication(dock.processIdentifier)
        var result: [String: String] = [:]
        for list in children(of: axDock) where role(of: list) == "AXList" {
            for item in children(of: list) {
                var labelValue: CFTypeRef?
                guard AXUIElementCopyAttributeValue(item, "AXStatusLabel" as CFString, &labelValue) == .success,
                      let label = labelValue as? String, !label.isEmpty else { continue }
                var titleValue: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &titleValue)
                if let title = titleValue as? String {
                    result[title] = label
                }
            }
        }
        return result
    }

    nonisolated private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    nonisolated private static func role(of element: AXUIElement) -> String {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success else { return "" }
        return (value as? String) ?? ""
    }
}
