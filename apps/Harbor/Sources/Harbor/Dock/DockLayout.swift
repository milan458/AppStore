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

    static func compute(config: DockConfig, items: [DisplayItem]) -> DockMetrics {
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

        let labelRoom: CGFloat = config.showLabels ? (m.anchor.isVertical ? 170 : 34) : 0
        m.headroom = m.tile * (m.magnify - 1) + labelRoom + 4

        var extents: [CGFloat] = []
        for item in items {
            extents.append(extent(of: item, tile: m.tile, spacing: m.spacing))
        }
        let totalExtents = extents.reduce(0, +)
        let gaps = m.spacing * CGFloat(max(0, items.count - 1))
        m.length = totalExtents + gaps + m.padding * 2
        m.thickness = m.tile + m.padding * 2

        let mainSize = m.length + m.margin * 2
        let crossSize = m.thickness + m.headroom + m.margin * 2
        m.panelSize = m.anchor.isVertical ? CGSize(width: crossSize, height: mainSize)
                                          : CGSize(width: mainSize, height: crossSize)

        // Band = the visible dock background.
        switch m.anchor {
        case .bottom:
            m.bandRect = CGRect(x: m.margin, y: m.panelSize.height - m.margin - m.thickness, width: m.length, height: m.thickness)
        case .top:
            m.bandRect = CGRect(x: m.margin, y: m.margin, width: m.length, height: m.thickness)
        case .left:
            m.bandRect = CGRect(x: m.margin, y: m.margin, width: m.thickness, height: m.length)
        case .right:
            m.bandRect = CGRect(x: m.panelSize.width - m.margin - m.thickness, y: m.margin, width: m.thickness, height: m.length)
        }

        var offset: CGFloat = m.padding
        for (index, item) in items.enumerated() {
            let e = extents[index]
            let rect: CGRect
            if m.anchor.isVertical {
                rect = CGRect(x: m.bandRect.minX + m.padding, y: m.bandRect.minY + offset, width: m.tile, height: e)
            } else {
                rect = CGRect(x: m.bandRect.minX + offset, y: m.bandRect.minY + m.padding, width: e, height: m.tile)
            }
            m.itemRects[item.id] = rect
            offset += e + m.spacing
        }
        return m
    }

    /// Band extended toward the open side to cover magnified icons.
    var interactiveRect: CGRect {
        let extra = tile * (magnify - 1)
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
            return CGRect(x: bandRect.midX - long / 2, y: bandRect.minY + 3, width: long, height: short)
        case .left:
            return CGRect(x: bandRect.minX + 3, y: bandRect.midY - long / 2, width: short, height: long)
        case .right:
            return CGRect(x: bandRect.maxX - short - 3, y: bandRect.midY - long / 2, width: short, height: long)
        }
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
