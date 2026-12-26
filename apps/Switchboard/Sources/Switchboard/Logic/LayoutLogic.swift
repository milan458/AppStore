import Foundation

/// A rectangle in global display coordinates (origin at the top left of the main display, as used by
/// the Accessibility API).
struct LayoutRect: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    var maxX: Double { x + width }
    var maxY: Double { y + height }
    var midX: Double { x + width / 2 }
    var midY: Double { y + height / 2 }

    func contains(x px: Double, y py: Double) -> Bool { px >= x && px < maxX && py >= y && py < maxY }

    func overlap(_ o: LayoutRect) -> Double {
        max(0, min(maxX, o.maxX) - max(x, o.x)) * max(0, min(maxY, o.maxY) - max(y, o.y))
    }
}

struct LayoutDisplay: Codable, Equatable {
    /// Stable display identifier (survives reboots and re-plugging).
    var key: String
    var name: String
    /// Usable area: without the menu bar and Dock.
    var area: LayoutRect
    var isMain: Bool = false
}

struct LayoutWindow: Codable, Equatable {
    var bundleID: String
    var appName: String
    var title: String
    /// Position in the app's window list when saved.
    var index: Int
    var frame: LayoutRect
    var displayKey: String
    var minimized: Bool = false
}

struct WindowLayout: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var savedAt: Date
    var displays: [LayoutDisplay]
    var windows: [LayoutWindow]
}

enum LayoutLogic {
    /// The display showing most of a window.
    static func display(for frame: LayoutRect, in displays: [LayoutDisplay]) -> LayoutDisplay? {
        let best = displays.max { $0.area.overlap(frame) < $1.area.overlap(frame) }
        if let b = best, b.area.overlap(frame) > 0 { return b }
        return displays.first(where: { $0.isMain }) ?? displays.first
    }

    /// Where a saved window goes now.
    /// - Same display, same usable area: exactly where it was.
    /// - Same display with another resolution or Dock position: same proportions.
    /// - Display missing: same proportions on the main display, never larger than it.
    static func target(for window: LayoutWindow, saved: [LayoutDisplay], current: [LayoutDisplay]) -> LayoutRect? {
        guard let fallback = current.first(where: { $0.isMain }) ?? current.first else { return nil }
        let old = saved.first(where: { $0.key == window.displayKey })
        let new = current.first(where: { $0.key == window.displayKey }) ?? fallback
        guard let from = old?.area, from.width > 0, from.height > 0 else { return fit(window.frame, into: new.area) }
        if from.width == new.area.width && from.height == new.area.height {
            // Displays may have been rearranged: keep the offset inside the display.
            return fit(LayoutRect(x: new.area.x + window.frame.x - from.x, y: new.area.y + window.frame.y - from.y,
                                  width: window.frame.width, height: window.frame.height), into: new.area)
        }
        let sx = new.area.width / from.width, sy = new.area.height / from.height
        return fit(LayoutRect(x: new.area.x + (window.frame.x - from.x) * sx, y: new.area.y + (window.frame.y - from.y) * sy,
                              width: window.frame.width * sx, height: window.frame.height * sy), into: new.area)
    }

    /// Shrinks and shifts a frame so that its title bar stays reachable inside `area`.
    static func fit(_ r: LayoutRect, into area: LayoutRect) -> LayoutRect {
        let w = min(max(120, r.width), area.width), h = min(max(80, r.height), area.height)
        let x = min(max(r.x, area.x), area.maxX - w)
        let y = min(max(r.y, area.y), area.maxY - h)
        return LayoutRect(x: x.rounded(), y: y.rounded(), width: w.rounded(), height: h.rounded())
    }

    /// Pairs saved windows of one app with its open windows: exact title first, then by order.
    /// Returns (saved index, open index) pairs.
    static func match(saved: [LayoutWindow], openTitles: [String]) -> [(Int, Int)] {
        var pairs: [(Int, Int)] = []
        var usedOpen = Set<Int>()
        var left: [Int] = []
        for (i, w) in saved.enumerated() {
            if !w.title.isEmpty, let j = openTitles.indices.first(where: { !usedOpen.contains($0) && openTitles[$0] == w.title }) {
                usedOpen.insert(j)
                pairs.append((i, j))
            } else {
                left.append(i)
            }
        }
        for i in left {
            guard let j = openTitles.indices.first(where: { !usedOpen.contains($0) }) else { break }
            usedOpen.insert(j)
            pairs.append((i, j))
        }
        return pairs
    }
}
