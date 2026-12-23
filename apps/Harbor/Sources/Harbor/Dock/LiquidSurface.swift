import SwiftUI

// v1.7 liquid panels: the dock's band and the open panel drawn as one body of liquid. Both are
// distance fields; a smooth minimum joins them, which is what makes the surface swell before the
// panel breaks out, curve inwards where the two meet, and close over again when it is pulled back.

/// One value following its target like a mass on a spring. LagoonDock integrates these itself so
/// each side of a panel can move at its own pace, and can change its mind halfway.
struct LiquidSpring {
    var value: CGFloat = 0
    var velocity: CGFloat = 0
    var target: CGFloat = 0
    var response: CGFloat = 0.34
    var damping: CGFloat = 0.8

    mutating func jump(to v: CGFloat) {
        value = v
        target = v
        velocity = 0
    }

    mutating func aim(at v: CGFloat, response r: CGFloat, damping d: CGFloat) {
        target = v
        response = r
        damping = d
    }

    mutating func step(_ dt: CGFloat) {
        let w = 2 * CGFloat.pi / max(0.05, response)
        velocity += (-w * w * (value - target) - 2 * damping * w * velocity) * dt
        value += velocity * dt
    }

    var settled: Bool { abs(value - target) < 0.1 && abs(velocity) < 2 }
}

/// A pair of small swells running along the dock's surface, away from where a panel broke
/// through it or sank back in.
struct LiquidRipple: Equatable {
    /// Where on the band it starts, along the dock.
    var origin: CGFloat
    /// Half the width of whatever disturbed the surface.
    var start: CGFloat
    var age: CGFloat = 0

    static let life: CGFloat = 0.8

    var reach: CGFloat { start + 300 * max(0, age) }

    func height(at along: CGFloat) -> CGFloat {
        guard age > 0 else { return 0 }
        let x = (abs(along - origin) - reach) / 20
        guard abs(x) < 3 else { return 0 }
        return 9 * exp(-age / 0.3) * min(1, age / 0.06) * exp(-x * x)
    }
}

/// Everything needed to draw the surface. Rects have their origin at the display's top-left corner.
struct LiquidState: Equatable {
    /// The panel's own rect: what its content is laid out in.
    var frame: CGRect = .zero
    /// The dock's band, or nil for a panel that floats on its own.
    var band: CGRect?
    var bandRadius: CGFloat = 22
    /// The dock edge the panel grows from.
    var side: AnchorSide = .bottom
    /// How far the two shapes reach for each other.
    var pull: CGFloat = 32
    /// Rounding of the panel's far corners: fast liquid has a domed front.
    var radius: CGFloat = 20
    /// How far the panel's far end trails behind its base when it moves along the dock.
    var lean: CGFloat = 0
    /// The wave across the far end: one side up, the other down.
    var slosh: CGFloat = 0
    /// How far the sides bulge. The far end sinks as they do, so the liquid keeps its volume.
    var belly: CGFloat = 0
    var ripples: [LiquidRipple] = []

    static let cell: CGFloat = 4
    private static let overlap: CGFloat = 16

    /// The panel's rect, carried on into the band so that its base has no corners of its own.
    var body: CGRect {
        guard let band = band else { return frame }
        var x0 = frame.minX, x1 = frame.maxX, y0 = frame.minY, y1 = frame.maxY
        let o = LiquidState.overlap
        switch side {
        case .bottom: y1 = max(y1, band.minY + o)
        case .top: y0 = min(y0, band.maxY - o)
        case .left: x0 = min(x0, band.maxX - o)
        case .right: x1 = max(x1, band.minX + o)
        }
        return CGRect(x: x0, y: y0, width: max(1, x1 - x0), height: max(1, y1 - y0))
    }

    /// The part of the display that has to be drawn, on whole cells so the outline doesn't shimmer.
    var region: CGRect {
        let b = body
        var x0 = b.minX, x1 = b.maxX, y0 = b.minY, y1 = b.maxY
        let along = pull + LiquidState.fade + 4 + abs(lean) + abs(belly)
        let out = 36 + abs(slosh) + abs(belly)
        if let band = band {
            switch side {
            case .bottom: (y0, y1) = (min(y0, band.minY) - out, band.minY + 20)
            case .top: (y0, y1) = (band.maxY - 20, max(y1, band.maxY) + out)
            case .left: (x0, x1) = (band.maxX - 20, max(x1, band.maxX) + out)
            case .right: (x0, x1) = (min(x0, band.minX) - out, band.minX + 20)
            }
            if side.isVertical { y0 -= along; y1 += along } else { x0 -= along; x1 += along }
            for r in ripples where r.age > 0 {
                let low = r.origin - r.reach - 64, high = r.origin + r.reach + 64
                if side.isVertical {
                    y0 = min(y0, max(low, band.minY - 16))
                    y1 = max(y1, min(high, band.maxY + 16))
                } else {
                    x0 = min(x0, max(low, band.minX - 16))
                    x1 = max(x1, min(high, band.maxX + 16))
                }
            }
        } else {
            x0 -= out; x1 += out; y0 -= out; y1 += out
        }
        let c = LiquidState.cell
        x0 = (x0 / c).rounded(.down) * c
        y0 = (y0 / c).rounded(.down) * c
        return CGRect(x: x0, y: y0, width: ((x1 - x0) / c).rounded(.up) * c, height: ((y1 - y0) / c).rounded(.up) * c)
    }

    /// How far from its two ends along the dock the drawing fades out, so its shadow meets the dock's own without a step.
    static let fade: CGFloat = 56

    /// What may be painted: beside the band, plus a two-point rim that hides the dock's own border.
    /// The tiles are in the dock's own window underneath, so the band itself has to stay clear.
    func paintable(in region: CGRect) -> Path {
        let inner = Path(region.insetBy(dx: LiquidState.cell * 2, dy: LiquidState.cell * 2))
        guard let band = band else { return Path(region) }
        let hole = RoundedRectangle(cornerRadius: max(0, bandRadius - 2), style: .continuous).path(in: band.insetBy(dx: 2, dy: 2))
        return inner.subtracting(hole)
    }

    // MARK: The outline

    private static func distance(_ x: CGFloat, _ y: CGFloat, _ r: CGRect, _ radius: CGFloat) -> CGFloat {
        let hw = r.width / 2, hh = r.height / 2
        let c = min(radius, min(hw, hh))
        let qx = abs(x - r.minX - hw) - hw + c
        let qy = abs(y - r.minY - hh) - hh + c
        let ox = max(qx, 0), oy = max(qy, 0)
        return min(max(qx, qy), 0) + (ox * ox + oy * oy).squareRoot() - c
    }

    /// Where a point would be if the panel weren't wobbling: the field is bent instead of the shape.
    private func unbent(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        guard let band = band else { return CGPoint(x: x, y: y) }
        // `out` runs from the dock's surface to the panel's far end, `along` along the dock.
        let out: CGFloat, depth: CGFloat
        switch side {
        case .bottom: (out, depth) = (band.minY - y, band.minY - frame.minY)
        case .top: (out, depth) = (y - band.maxY, frame.maxY - band.maxY)
        case .left: (out, depth) = (x - band.maxX, frame.maxX - band.maxX)
        case .right: (out, depth) = (band.minX - x, band.minX - frame.minX)
        }
        guard out > 0, depth > 1 else { return CGPoint(x: x, y: y) }
        let along = side.isVertical ? y : x
        let mid = side.isVertical ? frame.midY : frame.midX
        let half = max(8, (side.isVertical ? frame.height : frame.width) / 2)
        // A low swell has nothing to wobble yet.
        let strength = min(1, depth / 140)
        let v = min(1, out / depth)
        let u = min(1.2, max(-1.2, (along - mid) / half))
        let rise = strength * v * (slosh * sin(2.2 * u) - 0.9 * belly * (1 - u * u))
        let wide = max(4, half + strength * belly * sin(.pi * v))
        let a = mid + (along - mid - strength * lean * v * v) * half / wide
        switch side {
        case .bottom: return CGPoint(x: a, y: y + rise)
        case .top: return CGPoint(x: a, y: y - rise)
        case .left: return CGPoint(x: x - rise, y: a)
        case .right: return CGPoint(x: x + rise, y: a)
        }
    }

    /// How much the ripples lift the dock's surface at a point; nothing at its rounded ends.
    private func swell(_ x: CGFloat, _ y: CGFloat, _ band: CGRect) -> CGFloat {
        if ripples.isEmpty { return 0 }
        let along = side.isVertical ? y : x
        let end = side.isVertical ? min(y - band.minY, band.maxY - y) : min(x - band.minX, band.maxX - x)
        let room = min(1, max(0, (end - bandRadius) / 30))
        if room == 0 { return 0 }
        return room * ripples.reduce(0) { $0 + $1.height(at: along) }
    }

    /// The zero line of the joined field (marching squares).
    func outline(in region: CGRect) -> Path {
        let c = LiquidState.cell
        let nx = Int((region.width / c).rounded()), ny = Int((region.height / c).rounded())
        guard nx > 1, ny > 1, nx < 2000, ny < 2000 else { return Path() }
        let w = nx + 1
        let panel = body
        let k = max(1, pull)
        let wobbling = band != nil && abs(lean) + abs(slosh) + abs(belly) > 0.05
        var field = [CGFloat](repeating: 1, count: w * (ny + 1))
        // The outermost points stay "outside", so every line closes.
        for j in 1..<ny {
            let y = region.minY + CGFloat(j) * c
            for i in 1..<nx {
                let x = region.minX + CGFloat(i) * c
                let p = wobbling ? unbent(x, y) : CGPoint(x: x, y: y)
                var d = LiquidState.distance(p.x, p.y, panel, radius)
                if let band = band {
                    let e = LiquidState.distance(x, y, band, bandRadius) - swell(x, y, band)
                    let h = max(k - abs(d - e), 0) / k
                    d = min(d, e) - h * h * k / 4
                }
                field[j * w + i] = d
            }
        }

        return LiquidState.contour(field, nx: nx, ny: ny).applying(CGAffineTransform(translationX: region.minX, y: region.minY))
    }

    /// The zero line of a field of distances, one point every `cell`, with its origin at zero.
    static func contour(_ field: [CGFloat], nx: Int, ny: Int) -> Path {
        let c = LiquidState.cell, w = nx + 1
        // Each cell links the edge where its corners go from inside to outside to the next edge
        // where they come back; following the links walks round the outline.
        var next: [Int: Int] = [:]
        func inside(_ n: Int) -> Bool { field[n] < 0 }
        for j in 0..<ny {
            for i in 0..<nx {
                let a = j * w + i
                let corners = (a, a + 1, a + w + 1, a + w)
                let ia = inside(corners.0), ib = inside(corners.1), ic = inside(corners.2), id = inside(corners.3)
                if ia == ib && ib == ic && ic == id { continue }
                // Even ids are edges going right from a point, odd ids are edges going down.
                let edges = [a * 2, (a + 1) * 2 + 1, (a + w) * 2, a * 2 + 1]
                let states = [ia, ib, ic, id]
                for s in 0..<4 where states[s] && !states[(s + 1) % 4] {
                    for t in 1..<4 {
                        let u = (s + t) % 4
                        if !states[u] && states[(u + 1) % 4] {
                            next[edges[s]] = edges[u]
                            break
                        }
                    }
                }
            }
        }
        func point(_ edge: Int) -> CGPoint {
            let n = edge / 2
            let m = edge % 2 == 0 ? n + 1 : n + w
            let v0 = field[n], v1 = field[m]
            let t = v0 == v1 ? 0.5 : v0 / (v0 - v1)
            let x = CGFloat(n % w) * c, y = CGFloat(n / w) * c
            return edge % 2 == 0 ? CGPoint(x: x + t * c, y: y) : CGPoint(x: x, y: y + t * c)
        }
        var path = Path()
        while let start = next.keys.first {
            var points: [CGPoint] = []
            var edge = start
            while let following = next.removeValue(forKey: edge) {
                points.append(point(edge))
                edge = following
            }
            if points.count > 2 {
                path.addLines(points)
                path.closeSubpath()
            }
        }
        return path
    }
}

struct LiquidSurface: View {
    let state: LiquidState
    let skin: PanelSkin
    /// `state.outline(in: region)`, worked out once per frame and shared with the content's mask.
    let region: CGRect
    let path: Path

    var body: some View {
        let shift = CGAffineTransform(translationX: -region.minX, y: -region.minY)
        let outline = path.applying(shift)
        ZStack(alignment: .topLeading) {
            // The shadow comes from the outline itself, so it bends with it.
            if let cover = skin.cover, #available(macOS 26, *) {
                // v1.13: the same moving outline, cut from glass.
                Color.clear.glassEffect(.clear, in: OutlineShape(path: outline)).environment(\.colorScheme, .light)
                outline.fill(skin.background.opacity(cover))
            } else {
                outline.fill(skin.background)
                    .shadow(color: .black.opacity(0.32), radius: 13, y: 4)
            }
            outline.stroke(skin.border, lineWidth: 1)
        }
        .frame(width: region.width, height: region.height, alignment: .topLeading)
        .mask(alignment: .topLeading) { state.paintable(in: region).applying(shift).fill(Color.black) }
        .mask { ends }
        .offset(x: region.minX, y: region.minY)
        .allowsHitTesting(false)
    }

    /// Clear at both ends along the dock, solid between them. A floating panel isn't faded.
    private var ends: LinearGradient {
        let vertical = state.side.isVertical
        let length = max(1, vertical ? region.height : region.width)
        let start = state.band == nil ? 0 : min(0.5, LiquidState.cell * 2 / length)
        let full = state.band == nil ? 0 : min(0.5, LiquidState.fade / length)
        let clear = state.band == nil ? Color.black : Color.clear
        return LinearGradient(stops: [
            Gradient.Stop(color: clear, location: start),
            Gradient.Stop(color: .black, location: full),
            Gradient.Stop(color: .black, location: 1 - full),
            Gradient.Stop(color: clear, location: 1 - start)
        ], startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing)
    }
}
