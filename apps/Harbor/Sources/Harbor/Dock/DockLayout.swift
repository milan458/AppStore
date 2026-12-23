import AppKit

/// One rendered tile: a configured item or a running app that is not pinned.
struct DisplayItem: Identifiable, Equatable {
    let id: String
    let item: DockItem
    /// True for running apps appended by "Show running apps".
    let isRunningExtra: Bool
    /// True for the empty-dock placeholder.
    let isPlaceholder: Bool

    static func == (lhs: DisplayItem, rhs: DisplayItem) -> Bool {
        lhs.id == rhs.id && lhs.item == rhs.item && lhs.isRunningExtra == rhs.isRunningExtra
    }
}

/// Which side of the dock faces the screen edge. Magnified icons grow away from it.
enum AnchorSide {
    case bottom, top, left, right
    var isVertical: Bool { self == .left || self == .right }
}

/// Deterministic geometry for a dock panel. All rects are in the panel's
/// content coordinates with the origin at the TOP-LEFT (SwiftUI convention).
struct DockMetrics: Equatable {
    var tile: CGFloat = 48
    var spacing: CGFloat = 6
    var padding: CGFloat = 8
    var margin: CGFloat = 14
    var headroom: CGFloat = 0
    var length: CGFloat = 0
    var thickness: CGFloat = 0
    var anchor: AnchorSide = .bottom
    var panelSize: CGSize = .zero
    var bandRect: CGRect = .zero
    var itemRects: [String: CGRect] = [:]
    var magnify: CGFloat = 1
    /// v1.3: peak scale of a hovered widget tile (1 = off).
    var widgetMagnify: CGFloat = 1
    /// v1.3: per-widget scales in a magnified copy (empty in the base layout).
    var widgetScales: [String: CGFloat] = [:]
    // v1.2
    /// Height of the notch band a top dock hangs through (0 = not hanging).
    var hangInset: CGFloat = 0
    /// Margin on the screen-edge side of the band (0 while hanging from the notch).
    var edgeMargin: CGFloat = 14
    /// Full length of the item row; larger than `length` when the dock scrolls.
    var contentLength: CGFloat = 0
    /// How far the row can pan (contentLength - length); 0 when everything fits.
    var scrollRange: CGFloat = 0
    /// Current pan along the main axis. `itemRects` are already shifted by it.
    var scrollOffset: CGFloat = 0

    /// v1.10: ids of the items on each island, in order. Empty for a dock with one bar.
    var islands: [[String]] = []

    /// Space between two islands.
    static let islandGap: CGFloat = 10

    /// The surfaces to draw behind an Islands dock, following magnification and panning.
    var islandRects: [CGRect] {
        islands.compactMap { ids -> CGRect? in
            let rects = ids.compactMap { itemRects[$0] }
            guard let first = rects.first else { return nil }
            let all = rects.dropFirst().reduce(first) { $0.union($1) }
            let rect = anchor.isVertical
                ? CGRect(x: bandRect.minX, y: all.minY - padding, width: bandRect.width, height: all.height + padding * 2)
                : CGRect(x: all.minX - padding, y: bandRect.minY, width: all.width + padding * 2, height: bandRect.height)
            // A dock too long for the screen pans inside its band.
            guard scrollRange > 0.5 else { return rect }
            let clipped = rect.intersection(bandRect)
            return clipped.isNull || clipped.width < 6 || clipped.height < 6 ? nil : clipped
        }
    }

    static func extent(of item: DisplayItem, tile: CGFloat, spacing: CGFloat) -> CGFloat {
        if item.isPlaceholder { return tile * 2 + spacing }
        switch item.item.kind {
        case .separator: return 12
        case .spacer: return tile * 0.5
        // v1.2 widgets hook: size variants span 1, 2 or 3–4 tiles.
        case .widget: return tile * CGFloat(item.item.widgetSpan) + spacing * CGFloat(item.item.widgetSpan - 1)
        default: return tile
        }
    }

    static func compute(config: DockConfig, items: [DisplayItem],
                        hangInset: CGFloat = 0, maxLength: CGFloat = .greatestFiniteMagnitude) -> DockMetrics {
        var m = DockMetrics()
        m.tile = CGFloat(max(24, min(128, config.tileSize)))
        m.spacing = CGFloat(max(0, config.spacing))
        m.padding = CGFloat(max(2, config.padding))
        m.magnify = config.magnification ? CGFloat(max(1, min(2.5, config.magnificationScale))) : 1

        if config.placement == .edge {
            switch config.edge {
            case .bottom: m.anchor = .bottom
            case .top: m.anchor = .top
            case .left: m.anchor = .left
            case .right: m.anchor = .right
            }
        } else {
            m.anchor = config.floatVertical ? .left : .bottom
        }

        // Separators split an Islands dock, and so does going from apps to widgets.
        let split = config.shape == .islands && config.drawsBar && !(m.anchor == .top && hangInset > 0)
        var lead = [CGFloat](repeating: 0, count: items.count)
        if split {
            var group: [String] = []
            var lastIsWidget: Bool?
            for (index, item) in items.enumerated() {
                if item.item.kind == .separator {
                    if !group.isEmpty { m.islands.append(group) }
                    group = []
                    lastIsWidget = nil
                    continue
                }
                let isWidget = item.item.kind == .widget || item.isAddWidget
                if let last = lastIsWidget, last != isWidget, item.isAddWidget || item.item.kind != .spacer {
                    m.islands.append(group)
                    group = []
                    lead[index] = max(0, m.padding * 2 + islandGap - m.spacing)
                }
                group.append(item.id)
                if item.item.kind != .spacer || item.isAddWidget { lastIsWidget = isWidget }
            }
            if !group.isEmpty { m.islands.append(group) }
        }

        var extents: [CGFloat] = []
        var widestWidget: CGFloat = 0
        for item in items {
            var e = extent(of: item, tile: m.tile, spacing: m.spacing)
            if split && item.item.kind == .separator { e = max(6, m.padding * 2 + islandGap - m.spacing * 2) }
            extents.append(e)
            if item.item.kind == .widget && !item.isPlaceholder { widestWidget = max(widestWidget, e) }
        }
        // v1.3 widget magnification: only where there are widgets to magnify.
        m.widgetMagnify = widestWidget > 0 ? CGFloat(max(1, min(1.3, config.widgetMagnification))) : 1
        if m.widgetMagnify > 1.001 {
            // Room along the dock for the row to spread while a widget is magnified.
            m.margin = 14 + min(64, (widestWidget * (m.widgetMagnify - 1) * 1.6).rounded(.up) + 4)
        }
        let labelRoom: CGFloat = config.showLabels ? (m.anchor.isVertical ? 170 : 34) : 0
        m.headroom = m.tile * (max(m.magnify, m.widgetMagnify) - 1) + labelRoom + 4
        let totalExtents = extents.reduce(0, +) + lead.reduce(0, +)
        let gaps = m.spacing * CGFloat(max(0, items.count - 1))
        m.contentLength = totalExtents + gaps + m.padding * 2
        // v1.2 scrolling wide dock: never longer than the screen edge allows; the row pans instead.
        let limit = max(m.tile * 3, maxLength)
        m.length = min(m.contentLength, limit)
        m.scrollRange = max(0, m.contentLength - m.length)
        // v1.2 notch hang: the band grows up through the notch and the items sit below it.
        m.hangInset = (m.anchor == .top && hangInset > 0) ? hangInset : 0
        m.edgeMargin = m.hangInset > 0 ? 0 : m.margin
        m.thickness = m.tile + m.padding * 2 + m.hangInset

        let mainSize = m.length + m.margin * 2
        let crossSize = m.thickness + m.headroom + m.margin + m.edgeMargin
        m.panelSize = m.anchor.isVertical ? CGSize(width: crossSize, height: mainSize)
                                          : CGSize(width: mainSize, height: crossSize)

        // Band = the visible dock background.
        switch m.anchor {
        case .bottom:
            m.bandRect = CGRect(x: m.margin, y: m.panelSize.height - m.margin - m.thickness, width: m.length, height: m.thickness)
        case .top:
            m.bandRect = CGRect(x: m.margin, y: m.edgeMargin, width: m.length, height: m.thickness)
        case .left:
            m.bandRect = CGRect(x: m.margin, y: m.margin, width: m.thickness, height: m.length)
        case .right:
            m.bandRect = CGRect(x: m.panelSize.width - m.margin - m.thickness, y: m.margin, width: m.thickness, height: m.length)
        }

        var offset: CGFloat = m.padding
        for (index, item) in items.enumerated() {
            let e = extents[index]
            offset += lead[index]
            let rect: CGRect
            if m.anchor.isVertical {
                rect = CGRect(x: m.bandRect.minX + m.padding, y: m.bandRect.minY + offset, width: m.tile, height: e)
            } else {
                rect = CGRect(x: m.bandRect.minX + offset, y: m.bandRect.minY + m.padding + m.hangInset, width: e, height: m.tile)
            }
            m.itemRects[item.id] = rect
            offset += e + m.spacing
        }
        return m
    }

    /// v1.2: a copy with the item row panned by `offset` (clamped to the scroll range).
    func withScroll(_ offset: CGFloat) -> DockMetrics {
        var m = self
        let clamped = min(max(0, offset), scrollRange)
        let delta = clamped - scrollOffset
        m.scrollOffset = clamped
        if abs(delta) < 0.001 { return m }
        for (id, rect) in itemRects {
            m.itemRects[id] = anchor.isVertical ? rect.offsetBy(dx: 0, dy: -delta) : rect.offsetBy(dx: -delta, dy: 0)
        }
        return m
    }

    /// v1.2: where the row should pan for a pointer at `main` (panel coordinates along the main axis).
    /// The pointer's position across the band maps linearly to the whole scroll range, with a dead zone at each end.
    func scrollTarget(forMouseMain main: CGFloat) -> CGFloat {
        guard scrollRange > 0 else { return 0 }
        let start = anchor.isVertical ? bandRect.minY : bandRect.minX
        let zone = min(tile, length * 0.15)
        let usable = max(1, length - zone * 2)
        let t = min(max((main - start - zone) / usable, 0), 1)
        return t * scrollRange
    }

    /// Band extended toward the open side to cover magnified icons.
    var interactiveRect: CGRect {
        let extra = tile * (max(magnify, widgetMagnify) - 1)
        switch anchor {
        case .bottom: return CGRect(x: bandRect.minX, y: bandRect.minY - extra, width: bandRect.width, height: bandRect.height + extra)
        case .top: return CGRect(x: bandRect.minX, y: bandRect.minY, width: bandRect.width, height: bandRect.height + extra)
        case .left: return CGRect(x: bandRect.minX, y: bandRect.minY, width: bandRect.width + extra, height: bandRect.height)
        case .right: return CGRect(x: bandRect.minX - extra, y: bandRect.minY, width: bandRect.width + extra, height: bandRect.height)
        }
    }

    /// v1.1 collapse mode: the small pill shown instead of the dock, centred on the band's edge side.
    var collapsedPillRect: CGRect {
        let long: CGFloat = min(max(48, length * 0.35), 96)
        let short: CGFloat = 8
        switch anchor {
        case .bottom:
            return CGRect(x: bandRect.midX - long / 2, y: bandRect.maxY - short - 3, width: long, height: short)
        case .top:
            return CGRect(x: bandRect.midX - long / 2, y: bandRect.minY + hangInset + 3, width: long, height: short)
        case .left:
            return CGRect(x: bandRect.minX + 3, y: bandRect.midY - long / 2, width: short, height: long)
        case .right:
            return CGRect(x: bandRect.maxX - short - 3, y: bandRect.midY - long / 2, width: short, height: long)
        }
    }

    // MARK: v1.3 widget magnification

    /// Scale of a widget whose main-axis span is lo...hi, for a pointer at `mouse`. Full scale
    /// anywhere over the tile (widgets are wide), easing to 1 over a tile and a half beyond it.
    func widgetScale(lo: CGFloat, hi: CGFloat, mouse: CGFloat) -> CGFloat {
        let distance = mouse < lo ? lo - mouse : (mouse > hi ? mouse - hi : 0)
        let range = tile * 1.5
        if distance >= range { return 1 }
        let falloff = (cos(distance / range * .pi) + 1) / 2
        return 1 + (widgetMagnify - 1) * falloff
    }

    /// A copy of the layout with widgets magnified around the pointer, Dock-style: the widget
    /// under the pointer grows, nearby widgets grow less, and everything else is pushed outward
    /// so nothing overlaps. The point under the pointer stays put, so hover hit-testing on the
    /// base layout always agrees with what is drawn. Tiles grow away from the screen edge and
    /// the band lengthens to hold the row.
    func magnified(items: [DisplayItem], mouseMain: CGFloat?) -> DockMetrics {
        guard widgetMagnify > 1.001, let mouse = mouseMain else { return self }
        let vertical = anchor.isVertical
        var ids: [String] = []
        var los: [CGFloat] = []
        var his: [CGFloat] = []
        var scales: [CGFloat] = []
        var any = false
        for item in items {
            guard let r = itemRects[item.id] else { continue }
            let lo = vertical ? r.minY : r.minX
            let hi = vertical ? r.maxY : r.maxX
            var s: CGFloat = 1
            if item.item.kind == .widget && !item.isPlaceholder {
                s = widgetScale(lo: lo, hi: hi, mouse: mouse)
                if s > 1.0005 { any = true }
            }
            ids.append(item.id)
            los.append(lo)
            his.append(hi)
            scales.append(s)
        }
        guard any else { return self }
        let n = ids.count
        var newLo = los
        var before: CGFloat = 0
        var after: CGFloat = 0
        var leftStart = -1
        var rightStart = n
        if let k = (0..<n).first(where: { mouse >= los[$0] && mouse <= his[$0] }) {
            let length = his[k] - los[k]
            let fraction = length > 0 ? (mouse - los[k]) / length : 0.5
            let extra = length * (scales[k] - 1)
            before = fraction * extra
            after = (1 - fraction) * extra
            newLo[k] = los[k] - before
            leftStart = k - 1
            rightStart = k + 1
        } else {
            let firstAfter = (0..<n).first(where: { los[$0] > mouse }) ?? n
            leftStart = firstAfter - 1
            rightStart = firstAfter
        }
        var i = leftStart
        while i >= 0 {
            let extra = (his[i] - los[i]) * (scales[i] - 1)
            newLo[i] = los[i] - before - extra
            before += extra
            i -= 1
        }
        i = rightStart
        while i < n {
            let extra = (his[i] - los[i]) * (scales[i] - 1)
            newLo[i] = los[i] + after
            after += extra
            i += 1
        }
        var m = self
        for index in 0..<n {
            guard let r = itemRects[ids[index]] else { continue }
            let s = scales[index]
            var out = r
            if vertical {
                out.origin.y = newLo[index]
                out.size.height = r.height * s
                out.size.width = r.width * s
                if anchor == .right { out.origin.x = r.maxX - out.size.width }
            } else {
                out.origin.x = newLo[index]
                out.size.width = r.width * s
                out.size.height = r.height * s
                if anchor == .bottom { out.origin.y = r.maxY - out.size.height }
            }
            m.itemRects[ids[index]] = out
            if s > 1.0005 { m.widgetScales[ids[index]] = s }
        }
        if vertical {
            m.bandRect = CGRect(x: bandRect.minX, y: bandRect.minY - before, width: bandRect.width, height: bandRect.height + before + after)
        } else {
            m.bandRect = CGRect(x: bandRect.minX - before, y: bandRect.minY, width: bandRect.width + before + after, height: bandRect.height)
        }
        return m
    }

    /// Magnification factor for an item given the pointer position along the main axis.
    func scale(for id: String, mouseMain: CGFloat?, magnifiable: Bool) -> CGFloat {
        guard magnifiable, magnify > 1.001, let mouse = mouseMain, let rect = itemRects[id] else { return 1 }
        let center = anchor.isVertical ? rect.midY : rect.midX
        let distance = abs(mouse - center)
        let range = tile * 2.4
        if distance >= range { return 1 }
        let x = distance / range
        let falloff = (cos(x * .pi) + 1) / 2
        return 1 + (magnify - 1) * falloff
    }
}
