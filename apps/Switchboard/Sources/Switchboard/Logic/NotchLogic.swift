import Foundation

/// Where things go around the camera housing. Coordinates are AppKit's: origin at the bottom left.
enum NotchLogic {
    /// The notch of a display, from the public screen geometry. nil when the display has none.
    /// `left` and `right` are the usable strips beside it (NSScreen.auxiliaryTopLeftArea / …RightArea).
    static func notch(screen: LayoutRect, safeTop: Double, left: LayoutRect?, right: LayoutRect?) -> LayoutRect? {
        guard safeTop > 0, let l = left, let r = right, r.x - l.maxX > 20 else { return nil }
        return LayoutRect(x: l.maxX, y: screen.maxY - safeTop, width: r.x - l.maxX, height: safeTop)
    }

    struct Tray: Equatable {
        /// The whole opened area, in screen coordinates; its top edge is the top of the screen.
        var panel: LayoutRect
        /// One rectangle per item, relative to the panel.
        var items: [LayoutRect]
    }

    /// Opened state: the first half of the items sits left of the notch, the second half right of it,
    /// both growing outwards. What doesn't fit goes into rows below, centered under the notch.
    static func tray(notch: LayoutRect, screen: LayoutRect, widths: [Double], rowHeight: Double, gap: Double = 4, maxWing: Double = 320) -> Tray {
        let margin = 10.0
        let wing = max(0, min(maxWing, notch.x - screen.x - margin, screen.maxX - notch.maxX - margin))
        let half = (widths.count + 1) / 2

        /// How many of `list` fit into one wing, counted from the notch outwards.
        func fitting(_ list: [Double]) -> Int {
            var used = margin, n = 0
            for w in list {
                used += w + gap
                if used > wing { break }
                n += 1
            }
            return n
        }
        // Items nearest to the notch are the last of the left half and the first of the right half.
        let left = Array(0..<half), right = Array(half..<widths.count)
        let leftIn = Array(left.suffix(fitting(left.reversed().map { widths[$0] })))
        let rightIn = Array(right.prefix(fitting(right.map { widths[$0] })))
        let rest = (0..<widths.count).filter { !leftIn.contains($0) && !rightIn.contains($0) }

        // Rows below.
        let maxRow = min(screen.width - 2 * margin, notch.width + 2 * maxWing) - 2 * margin
        var rows: [[Int]] = []
        var used = Double.infinity
        for i in rest {
            if used + widths[i] > maxRow { rows.append([]); used = 0 }
            rows[rows.count - 1].append(i)
            used += widths[i] + gap
        }
        func total(_ ids: [Int]) -> Double { ids.reduce(0) { $0 + min(widths[$1], maxRow) } + gap * Double(max(0, ids.count - 1)) }

        let wingWidth = max(leftIn.isEmpty ? 0 : total(leftIn) + margin + gap, rightIn.isEmpty ? 0 : total(rightIn) + margin + gap)
        let width = max(notch.width + 2 * wingWidth, (rows.map(total).max() ?? 0) + 2 * margin)
        let rowsHeight = rows.isEmpty ? 0 : Double(rows.count) * (rowHeight + gap) + gap
        let height = notch.height + max(6, rowsHeight)
        let x = min(max(notch.midX - width / 2, screen.x), screen.maxX - width)
        let panel = LayoutRect(x: x, y: screen.maxY - height, width: width, height: height)

        var out = [LayoutRect](repeating: LayoutRect(x: 0, y: 0, width: 0, height: 0), count: widths.count)
        let bandY = height - notch.height
        var cursor = notch.x - panel.x - gap - total(leftIn)
        for i in leftIn { out[i] = LayoutRect(x: cursor, y: bandY, width: widths[i], height: notch.height); cursor += widths[i] + gap }
        cursor = notch.maxX - panel.x + gap
        for i in rightIn { out[i] = LayoutRect(x: cursor, y: bandY, width: widths[i], height: notch.height); cursor += widths[i] + gap }
        for (r, ids) in rows.enumerated() {
            cursor = (width - total(ids)) / 2
            let y = bandY - Double(r + 1) * (rowHeight + gap)
            for i in ids {
                let w = min(widths[i], maxRow)
                out[i] = LayoutRect(x: cursor, y: y, width: w, height: rowHeight)
                cursor += w + gap
            }
        }
        return Tray(panel: panel, items: out)
    }
}
