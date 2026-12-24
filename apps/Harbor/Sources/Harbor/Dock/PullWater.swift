import SwiftUI

// v1.14: the water a widget is pulled out of. Everything here is measured from the dock's surface:
// `a` runs along the dock and `o` out of it, so the same water works on every edge of the display.

/// Turns places along and out of a dock into places on its display (origin at the top left).
struct WaterShore: Equatable {
    var side: AnchorSide
    var band: CGRect
    var radius: CGFloat

    var lo: CGFloat { side.isVertical ? band.minY : band.minX }
    var hi: CGFloat { side.isVertical ? band.maxY : band.maxX }
    var depth: CGFloat { side.isVertical ? band.width : band.height }

    var transform: CGAffineTransform {
        switch side {
        case .bottom: return CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: band.minY)
        case .top: return CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: band.maxY)
        case .left: return CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: band.maxX, ty: 0)
        case .right: return CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: band.minX, ty: 0)
        }
    }

    /// `x` is along, `y` is out.
    func inward(_ p: CGPoint) -> CGPoint { p.applying(transform.inverted()) }
    func outward(_ p: CGPoint) -> CGPoint { p.applying(transform) }
    /// Width along the dock, height out of it.
    func turned(_ s: CGSize) -> CGSize { side.isVertical ? CGSize(width: s.height, height: s.width) : s }
}

struct PullWater {
    struct Body {
        var a: CGFloat, o: CGFloat
        var va: CGFloat = 0, vo: CGFloat = 0
        /// Where it is being pulled to.
        var ta: CGFloat, to: CGFloat
        /// Half its size in the dock and out of it.
        var small: CGSize, big: CGSize
        var radius: CGFloat
        /// 0 in the dock, 1 out of it.
        var grown: CGFloat = 0
        /// Stretch, and how fast that changes.
        var q: CGFloat = 0, qv: CGFloat = 0
        /// The shiver on its skin.
        var shiver: CGFloat = 0, phase: CGFloat = 0
        /// Still joined to the dock by water.
        var joined = true
        var held = true
        /// On its way back into the dock.
        var home = false
        /// The tile it came from.
        var rootA: CGFloat, rootO: CGFloat

        var half: CGSize {
            CGSize(width: small.width + (big.width - small.width) * grown, height: small.height + (big.height - small.height) * grown)
        }
        /// From the dock's surface to the nearest side of it.
        var gap: CGFloat { o - half.height * (1 + q) }
    }

    struct Drop {
        var a: CGFloat, o: CGFloat, va: CGFloat, vo: CGFloat, r: CGFloat
        var age: CGFloat = 0
        var small = false
        var size: CGFloat { r * (age > 2.4 ? max(0.05, (3 - age) / 0.6) : 1) }
    }

    /// What is left of the neck after it breaks, springing back to the dock or to the widget.
    struct Tail {
        var onBody: Bool
        var a: CGFloat
        var length: CGFloat
        var lean: CGFloat
        var speed: CGFloat = 0
    }

    private(set) var shore: WaterShore
    private(set) var body: Body?
    private(set) var drops: [Drop] = []
    private(set) var tails: [Tail] = []
    private(set) var heights: [CGFloat]
    private var speeds: [CGFloat]
    private var time: CGFloat = 0
    /// How far the neck stretches before it breaks.
    let reach: CGFloat
    /// The same for the widget in the water now: a tall panel has less room before the edge of the display.
    private(set) var limit: CGFloat
    private let room: CGFloat
    /// Set when the widget has sunk back in.
    private(set) var sunk = false
    /// Counted for the checks.
    private(set) var landings = 0
    private(set) var snaps = 0

    static let catchZone: CGFloat = 44

    init(shore: WaterShore, display: CGSize) {
        self.shore = shore
        let n = min(64, max(16, Int((shore.hi - shore.lo) / 14)))
        heights = [CGFloat](repeating: 0, count: n)
        speeds = heights
        reach = min(185, (shore.side.isVertical ? display.width : display.height) * 0.27)
        limit = reach
        switch shore.side {
        case .bottom: room = shore.band.minY - 30
        case .top: room = display.height - shore.band.maxY
        case .left: room = display.width - shore.band.maxX
        case .right: room = shore.band.minX
        }
    }

    mutating func put(_ body: Body) {
        self.body = body
        limit = max(50, min(reach, (room - body.big.height * 2) * 0.7))
        sunk = false
        tails.removeAll { $0.onBody }
    }

    mutating func removeBody() {
        body = nil
        tails.removeAll { $0.onBody }
    }

    mutating func pull(to p: CGPoint) {
        guard var b = body else { return }
        b.ta = p.x
        b.to = max(b.rootO, p.y)
        body = b
    }

    /// Lets go. Returns false when it falls back into the dock.
    mutating func release(settleAt p: CGPoint) -> Bool {
        guard var b = body else { return false }
        // A quick pull: the pointer is already past where the neck breaks, the widget is on its way.
        if b.joined && b.to - b.half.height > limit {
            snap(b, max(12, b.gap + 6))
            b = body ?? b
        }
        b.held = false
        if b.joined || min(b.gap, b.to - b.half.height) < PullWater.catchZone {
            body = b
            sink()
            return false
        }
        b.ta = p.x
        b.to = p.y
        body = b
        return true
    }

    mutating func sink() {
        guard var b = body else { return }
        b.held = false
        b.home = true
        b.ta = b.rootA
        b.to = b.rootO
        body = b
    }

    /// True when nothing moves any more.
    var calm: Bool {
        guard drops.isEmpty, tails.isEmpty else { return false }
        if let b = body {
            if b.held || b.home { return false }
            if abs(b.va) + abs(b.vo) > 4 || abs(b.a - b.ta) + abs(b.o - b.to) > 0.6 || abs(b.q) > 0.004 { return false }
        }
        return !heights.contains { abs($0) > 0.35 } && !speeds.contains { abs($0) > 8 }
    }

    /// The surface's lift at a place along the dock; nothing at its rounded ends.
    func height(at a: CGFloat) -> CGFloat {
        let n = heights.count
        let x = (a - shore.lo) / max(1, shore.hi - shore.lo) * CGFloat(n - 1)
        guard x > 0, x < CGFloat(n - 1) else { return 0 }
        let i = Int(x), f = x - CGFloat(i)
        let room = min(1, max(0, (min(a - shore.lo, shore.hi - a) - shore.radius * 0.6) / 26))
        return (heights[i] * (1 - f) + heights[min(n - 1, i + 1)] * f) * room
    }

    /// Something small goes through the surface: a dent or a swell, and a few drops.
    mutating func disturb(at a: CGFloat, speed: CGFloat, wide: CGFloat, drops count: Int) {
        splash(a, speed, wide)
        for _ in 0..<count {
            drops.append(Drop(a: a + CGFloat.random(in: -14...14), o: 3, va: CGFloat.random(in: -80...80),
                              vo: CGFloat.random(in: 130...270), r: CGFloat.random(in: 1.8...4), small: true))
        }
    }

    private func cell(_ a: CGFloat) -> Int {
        let n = heights.count
        return max(1, min(n - 2, Int(((a - shore.lo) / max(1, shore.hi - shore.lo) * CGFloat(n - 1)).rounded())))
    }

    private mutating func splash(_ a: CGFloat, _ v: CGFloat, _ wide: CGFloat) {
        let c = cell(a)
        for i in 1..<(heights.count - 1) {
            let x = CGFloat(i - c)
            speeds[i] += v * exp(-x * x / (wide * wide))
        }
    }

    /// Where the neck leaves the dock: it follows the widget, but not all the way.
    private func foot(_ b: Body) -> CGFloat {
        let low = min(shore.lo + 30, (shore.lo + shore.hi) / 2), high = max(shore.hi - 30, (shore.lo + shore.hi) / 2)
        return min(high, max(low, b.rootA + (b.a - b.rootA) * 0.45))
    }

    // MARK: Moving

    mutating func advance(_ dt: CGFloat) {
        guard dt > 0 else { return }
        let n = max(1, Int((dt * 240).rounded(.up)))
        for _ in 0..<n { step(dt / CGFloat(n)) }
    }

    private mutating func step(_ dt: CGFloat) {
        time += dt
        let n = heights.count
        for i in 1..<(n - 1) {
            speeds[i] += ((heights[i - 1] + heights[i + 1] - 2 * heights[i]) * 2600 - heights[i] * 62 - speeds[i] * 3.4) * dt
        }
        var mean: CGFloat = 0
        for i in 1..<(n - 1) {
            heights[i] = min(20, max(-15, heights[i] + speeds[i] * dt))
            mean += heights[i] / CGFloat(n - 2)
        }
        for i in 1..<(n - 1) { heights[i] -= mean * 0.06 }
        heights[1] *= 0.95
        heights[n - 2] *= 0.95
        moveBody(dt)
        moveTails(dt)
        moveDrops(dt)
    }

    private mutating func moveBody(_ dt: CGFloat) {
        guard var b = body else { return }
        let stiff: CGFloat = b.held ? 260 : (b.home ? 95 : 150)
        let drag: CGFloat = b.held ? 25 : (b.home ? 11 : 16)
        var to = b.to
        if b.joined && b.held {
            // The water holds on: the widget lags behind the pointer at first.
            let u = to - b.rootO
            to = b.rootO + u * (0.72 + 0.28 * min(1, u / 320))
        }
        b.va += ((b.ta - b.a) * stiff - b.va * drag) * dt
        b.vo += ((to - b.o) * stiff - b.vo * drag) * dt
        b.a += b.va * dt
        b.o += b.vo * dt
        let lift = max(0, min(1, (b.o - b.rootO - 14) / 120))
        b.grown += ((b.home && b.o < 60 ? min(lift, 0.6) : lift) - b.grown) * min(1, dt * 13)
        b.qv += ((max(-0.16, min(0.16, b.vo * 0.00022)) - b.q) * 330 - b.qv * 9) * dt
        b.q = max(-0.22, min(0.24, b.q + b.qv * dt))
        b.shiver *= exp(-dt * 2.7)
        b.phase += dt * 17
        body = b

        if !b.joined && (b.home || b.held) && b.gap < -2 {
            body?.joined = true
            body?.shiver = 5
            tails.removeAll { $0.onBody }
            splash(b.a, b.home ? -210 : -90, 6)
            for _ in 0..<5 {
                drops.append(Drop(a: b.a + CGFloat.random(in: -60...60), o: 4, va: CGFloat.random(in: -130...130),
                                  vo: CGFloat.random(in: 150...330), r: CGFloat.random(in: 2.5...5)))
            }
        }
        if b.home && b.joined && b.o < b.rootO + 7 && abs(b.vo) < 330 {
            splash(b.a, -150, 5)
            sunk = true
            removeBody()
            return
        }
        if b.joined {
            let length = b.gap + 6
            if length > 4 {
                speeds[cell(b.a)] += min(14, length * 0.14) * 180 * dt
                // Pulling sideways stretches it as well.
                let lean = (b.a - foot(b)) * 0.8
                if b.held && (length > limit || (length > 30 && hypot(length, lean) > limit)) { snap(b, length) }
            }
        }
    }

    /// The neck breaks: both ends spring back and what was between them falls as drops.
    private mutating func snap(_ b: Body, _ length: CGFloat) {
        let from = foot(b)
        let middle = from + (b.a - from) * 0.56
        let height = -4 + (length + 4) * 0.56
        snaps += 1
        tails.append(Tail(onBody: false, a: from, length: height + 4, lean: middle - from))
        tails.append(Tail(onBody: true, a: 0, length: length - height, lean: middle - b.a))
        for i in 0..<9 {
            let f = CGFloat.random(in: -0.32...0.32)
            drops.append(Drop(a: middle + (b.a - from) * f + CGFloat.random(in: -3...3), o: height + length * f,
                              va: CGFloat.random(in: -95...95) + b.va * 0.12, vo: CGFloat.random(in: -60...210) + b.vo * 0.1,
                              r: i < 2 ? CGFloat.random(in: 6...8.5) : CGFloat.random(in: 2.2...5)))
        }
        body?.joined = false
        body?.qv -= 5
        body?.shiver = 7
        body?.vo += 60
        splash(from, 170, 3)
    }

    private mutating func moveTails(_ dt: CGFloat) {
        var kept: [Tail] = []
        for var t in tails {
            t.speed += (-t.length * 150 - t.speed * 15) * dt
            t.length += t.speed * dt
            t.lean *= exp(-dt * 7)
            if t.length >= 2 {
                kept.append(t)
            } else if t.onBody {
                if var b = body {
                    b.qv += 2.4
                    b.shiver = max(b.shiver, 4)
                    body = b
                }
            } else {
                splash(t.a, -260, 4)
            }
        }
        tails = kept
    }

    /// Every drop that lands on the dock sets off its own ripple, and the bigger ones throw up two more.
    private mutating func moveDrops(_ dt: CGFloat) {
        var kept: [Drop] = []
        for var d in drops {
            d.age += dt
            d.vo -= 1050 * dt
            d.a += d.va * dt
            d.o += d.vo * dt
            if d.a > shore.lo + 14 && d.a < shore.hi - 14 && d.o < -3 && d.vo < 0 {
                landings += 1
                splash(d.a, -d.r * 46, 2.2)
                if d.r > 3.4 && !d.small {
                    for side: CGFloat in [-1, 1] {
                        kept.append(Drop(a: d.a + side * 5, o: 3, va: side * CGFloat.random(in: 35...90),
                                         vo: CGFloat.random(in: 150...240), r: d.r * 0.42, small: true))
                    }
                }
            } else if d.o > -shore.depth - 80 && d.age < 3 {
                kept.append(d)
            }
        }
        drops = Array(kept.prefix(28))
    }

    // MARK: Drawing

    /// The widget is drawn as part of the water while it is near enough to touch it.
    var wetBody: Bool {
        guard let b = body else { return false }
        return b.joined || b.gap < 60 || b.shiver > 0.6 || tails.contains { $0.onBody }
    }

    /// A neck or a tail: where it is, and how far a place is from it.
    private struct Strand {
        var bounds: CGRect
        var distance: (CGFloat, CGFloat) -> CGFloat
    }

    private static func waist(_ t: CGFloat, _ s: CGFloat) -> CGFloat {
        let m: CGFloat = 0.56
        let u = t < m ? t / m : (1 - t) / (1 - m)
        let e = pow(max(0, 1 - sin(u * .pi / 2)), 1.5)
        return e * (1 - s * 0.35) + 0.16 * (1 - s) * (1 - s) + 0.035
    }

    private func strands() -> [Strand] {
        var out: [Strand] = []
        if let b = body, b.joined, b.gap + 16 > 2 { out.append(neck(b)) }
        for t in tails {
            if t.onBody {
                guard let b = body else { continue }
                let y = b.gap + 6
                out.append(PullWater.tail(CGPoint(x: b.a, y: y), CGPoint(x: b.a + t.lean, y: y - t.length), min(26, 10 + 900 / (t.length + 30)), 2.6))
            } else {
                out.append(PullWater.tail(CGPoint(x: t.a, y: -6), CGPoint(x: t.a + t.lean, y: t.length), min(28, 11 + 900 / (t.length + 30)), 2.6))
            }
        }
        return out
    }

    /// One smooth curve from the dock to the widget, wide at both ends and thin where it will break.
    private func neck(_ b: Body) -> Strand {
        let top = b.gap + 8, bottom: CGFloat = -8
        let length = top - bottom, from = foot(b), across = b.a - from, now = time
        let s = min(1, max(0, length / limit))
        let wide = min(b.half.width * 0.8, 20 + min(b.half.width, 110) * 0.45 * (1 - s * 0.55))
        let bounds = CGRect(x: min(from, b.a), y: bottom, width: abs(across), height: length).insetBy(dx: -wide, dy: 0)
        return Strand(bounds: bounds) { x, y in
            let t = min(1, max(0, (y - bottom) / length))
            let slope = across * 6 * t * (1 - t) / length
            let slant = min(4, (1 + slope * slope).squareRoot())
            var r = wide * PullWater.waist(t, s)
            if s > 0.8 { r += sin(t * 26 + now * 9) * (s - 0.8) * 7 * sin(t * .pi) }
            // Never thinner than the grid can show.
            let side = abs(x - from - across * t * t * (3 - 2 * t)) / slant - max(2.4, r)
            let past = max(bottom - y, y - top)
            let ox = max(side, 0), oy = max(past, 0)
            return min(max(side, past), 0) + (ox * ox + oy * oy).squareRoot()
        }
    }

    private static func tail(_ p: CGPoint, _ q: CGPoint, _ r0: CGFloat, _ r1: CGFloat) -> Strand {
        let dx = q.x - p.x, dy = q.y - p.y, wide = max(r0, r1)
        let len = max(0.001, dx * dx + dy * dy)
        let bounds = CGRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(dx), height: abs(dy)).insetBy(dx: -wide, dy: -wide)
        return Strand(bounds: bounds) { x, y in
            let t = min(1, max(0, ((x - p.x) * dx + (y - p.y) * dy) / len))
            let ex = x - p.x - dx * t, ey = y - p.y - dy * t
            return (ex * ex + ey * ey).squareRoot() - r0 - (r1 - r0) * t
        }
    }

    /// Far enough from everything to be a drop of its own.
    private func isFree(_ d: Drop, _ strands: [Strand], _ wet: Body?) -> Bool {
        let clear = d.size * 1.2 + 3
        if d.o - height(at: d.a) < clear { return d.a < shore.lo - clear || d.a > shore.hi + clear }
        if let b = wet, PullWater.box(d.a - b.a, d.o - b.o, b.half.width, b.half.height * (1 + b.q), b.radius) < clear { return false }
        return !strands.contains { $0.distance(d.a, d.o) < clear }
    }

    private static let grid: CGFloat = 4

    private static func box(_ x: CGFloat, _ y: CGFloat, _ hw: CGFloat, _ hh: CGFloat, _ radius: CGFloat) -> CGFloat {
        let c = min(radius, min(hw, hh))
        let qx = abs(x) - hw + c, qy = abs(y) - hh + c
        let ox = max(qx, 0), oy = max(qy, 0)
        return min(max(qx, qy), 0) + (ox * ox + oy * oy).squareRoot() - c
    }

    /// The outline of all the water, on the display.
    func outline() -> Path {
        let c = PullWater.grid
        let strands = strands()
        let wet = wetBody ? body : nil
        var x0 = shore.lo - 24, x1 = shore.hi + 24, y0: CGFloat = -12, y1: CGFloat = 32
        for strand in strands {
            let r = strand.bounds.insetBy(dx: -12, dy: -12)
            x0 = min(x0, r.minX); x1 = max(x1, r.maxX)
            y1 = max(y1, r.maxY)
        }
        // Free drops are smaller than the grid can show, so they are drawn as what they are.
        var alone = Path(), touching: [Drop] = []
        for d in drops {
            guard isFree(d, strands, wet) else { touching.append(d); continue }
            let long = 1 + min(0.45, abs(d.vo) * 0.0007), r = d.size
            alone = alone.union(Path(ellipseIn: CGRect(x: d.a - r / long, y: d.o - r * long, width: r * 2 / long, height: r * 2 * long)))
        }
        for d in touching {
            x0 = min(x0, d.a - 20); x1 = max(x1, d.a + 20)
            y0 = min(y0, d.o - 20); y1 = max(y1, d.o + 20)
        }
        if let b = wet {
            x0 = min(x0, b.a - b.half.width - 40); x1 = max(x1, b.a + b.half.width + 40)
            y1 = max(y1, b.o + b.half.height * (1 + b.q) + 40)
        }
        x0 = (x0 / c).rounded(.down) * c
        y0 = (y0 / c).rounded(.down) * c
        let nx = min(1500, Int(((x1 - x0) / c).rounded(.up))), ny = min(1000, Int(((y1 - y0) / c).rounded(.up)))
        guard nx > 2, ny > 2 else { return Path() }
        let w = nx + 1
        var field = [CGFloat](repeating: 200, count: w * (ny + 1))

        // Each shape only touches the points near it.
        func add(_ rect: CGRect, _ k: CGFloat, _ distance: (CGFloat, CGFloat) -> CGFloat) {
            let i0 = max(1, Int((rect.minX - k - c - x0) / c)), i1 = min(nx - 1, Int((rect.maxX + k + c - x0) / c) + 1)
            let j0 = max(1, Int((rect.minY - k - c - y0) / c)), j1 = min(ny - 1, Int((rect.maxY + k + c - y0) / c) + 1)
            guard i0 <= i1, j0 <= j1 else { return }
            for j in j0...j1 {
                let y = y0 + CGFloat(j) * c
                for i in i0...i1 {
                    let d = field[j * w + i], e = distance(x0 + CGFloat(i) * c, y)
                    let h = max(k - abs(d - e), 0) / k
                    field[j * w + i] = min(d, e) - h * h * k / 4
                }
            }
        }

        let middle = (shore.lo + shore.hi) / 2, half = (shore.hi - shore.lo) / 2, deep = shore.depth / 2
        add(CGRect(x: shore.lo, y: -shore.depth, width: half * 2, height: shore.depth + 20), 0.001) { x, y in
            PullWater.box(x - middle, y + deep, half, deep, shore.radius) - height(at: x)
        }
        for strand in strands { add(strand.bounds, 14, strand.distance) }
        if let b = wet {
            let hw = b.half.width * (1 - b.q * 0.8), hh = b.half.height * (1 + b.q)
            let k: CGFloat = b.joined ? 26 : max(8, min(30, 40 - b.gap * 0.4))
            let radius = min(b.radius, min(b.half.width, b.half.height))
            add(CGRect(x: b.a - hw, y: b.o - hh, width: hw * 2, height: hh * 2).insetBy(dx: -8, dy: -8), k) { x, y in
                let d = PullWater.box(x - b.a, y - b.o, hw, hh, radius)
                return b.shiver < 0.15 ? d : d + b.shiver * 0.45 * sin(x * 0.055 + b.phase) * cos(y * 0.07 - b.phase * 0.7)
            }
        }
        for d in touching {
            let r = d.size
            // Drops lengthen as they fall.
            let long = 1 + min(0.45, abs(d.vo) * 0.0007)
            add(CGRect(x: d.a - r * 1.5, y: d.o - r * 1.5, width: r * 3, height: r * 3), 10) { x, y in
                let ex = (x - d.a) * long, ey = (y - d.o) / long
                return (ex * ex + ey * ey).squareRoot() - r
            }
        }
        var all = LiquidState.contour(field, nx: nx, ny: ny).applying(CGAffineTransform(translationX: x0, y: y0))
        all.addPath(alone)
        return all.applying(shore.transform)
    }
}
