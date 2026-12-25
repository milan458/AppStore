import Foundation

/// v1.22: the Agents panel is as tall as what is in it, up to its full height; then its list scrolls.
final class PanelFit: ObservableObject {
    static let shared = PanelFit()
    static let width: CGFloat = 420
    static let tallest: CGFloat = 560
    static let shortest: CGFloat = 120
    private static let key = "agentsPanelHeight"

    /// Kept between launches, because where a pulled out panel sits depends on it.
    @Published private(set) var height: CGFloat

    private init() {
        let saved = CGFloat(UserDefaults.standard.double(forKey: PanelFit.key))
        height = saved > 0 ? PanelFit.limit(saved) : PanelFit.tallest
    }

    private static func limit(_ wanted: CGFloat) -> CGFloat { min(tallest, max(shortest, wanted.rounded(.up))) }

    /// Called by the panel's content with the height it would like.
    func ask(_ wanted: CGFloat) {
        // Never in the middle of a layout pass.
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let new = PanelFit.limit(wanted), old = self.height
                guard new != old else { return }
                self.height = new
                UserDefaults.standard.set(Double(new), forKey: PanelFit.key)
                DockFlyout.shared.fitAgents()
                PopoverController.shared.fitAgents()
                PulledWidgets.shared.agentsGrew(by: new - old)
            }
        }
    }
}
