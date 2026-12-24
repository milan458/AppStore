import AppKit
import SwiftUI

// v1.19: the Agents spider, how it moves and how it is drawn. Everything here is counted in its own
// square pixels ("cells"): `x` runs along the dock and `y` goes down into it, with the dock's surface at 0.

struct PetWalk {
    enum Act: Equatable { case working, asking, done, home }
    enum Want: Equatable { case rest, work, ask }
    enum Eye { case open, wide, happy, shut }
    /// What it does to the water.
    enum Touch {
        case out(CGFloat), dive(CGFloat), land(CGFloat), tap(CGFloat), step(CGFloat)
    }

    struct Foot {
        var side: CGFloat
        var n: Int
        /// Feet step in two groups, so half of them always hold on.
        var group: Int
        var x: CGFloat = 0
        /// 1 once it is down.
        var t: CGFloat = 1
    }

    private struct Jump {
        var x0: CGFloat, y0: CGFloat, x1: CGFloat
        /// Nil lands on the dock.
        var y1: CGFloat?
        var height: CGFloat, seconds: CGFloat
        var t: CGFloat = 0
    }

    static let reach: [CGFloat] = [6.5, 12.5, 18.5, 24.5]
    /// Knee and foot of each leg in the bubble, from its side.
    private static let folded = [(CGPoint(x: 0.4, y: 4), CGPoint(x: -1.6, y: 6.4)), (CGPoint(x: 2, y: 2), CGPoint(x: 1, y: 5.4)),
                                 (CGPoint(x: 2.6, y: -1), CGPoint(x: 3.4, y: 2.6)), (CGPoint(x: 1.8, y: -4.2), CGPoint(x: 3.8, y: -1.6))]
    static let stand: CGFloat = 9.5
    /// Room it keeps from the dock's ends, so its feet stay on.
    static let margin: CGFloat = 31

    private(set) var act = Act.working
    private(set) var t: CGFloat = 0
    private(set) var clock: CGFloat = 0
    private(set) var x: CGFloat
    private(set) var y: CGFloat
    private(set) var vx: CGFloat = 0
    /// Set when it is back in its bubble.
    private(set) var isHome = false
    private(set) var touches: [Touch] = []
    /// Its bubble, and the stretch of dock it may walk.
    var home: CGPoint
    var range: ClosedRange<CGFloat>
    /// A task has just finished.
    var celebrate = false
    /// Where the pointer is along the dock, while it is in the dock.
    var pointer: CGFloat?
    /// Shown beside it when there is more than one.
    var count = 0

    private(set) var size: CGFloat
    private let small: CGFloat
    private var curl: CGFloat = 0.72
    private var face: CGFloat = 0.3
    private var squash: CGFloat = 0
    private var squashSpeed: CGFloat = 5
    private var wave: CGFloat = 0
    private var blink: CGFloat = 2
    private var look: CGFloat = 0
    private var rest: CGFloat = 0
    private var goal: CGFloat = 0
    private var hop: CGFloat = 0
    private var wasUp = false
    private var hurry = false
    private var tapAt: CGFloat = 0
    private var eye = Eye.open
    private var jump: Jump?
    private var feet: [Foot] = []
    /// Drawn inside its bubble, on the tile.
    private var inside = false

    init(home: CGPoint, range: ClosedRange<CGFloat>, size: CGFloat) {
        self.home = home
        self.range = range
        self.size = size
        small = size
        x = home.x
        y = home.y
        feet = PetWalk.newFeet()
        let to = min(range.upperBound, max(range.lowerBound, home.x + 17))
        jump = Jump(x0: x, y0: y, x1: to, y1: nil, height: 29, seconds: 0.62)
    }

    /// A still one for the tile.
    init(inBubble mode: PetBubble.Mode, clock: CGFloat) {
        home = .zero
        range = 0...0
        size = PetBubble.fit
        small = PetBubble.fit
        x = 12
        y = 12
        self.clock = clock
        inside = true
        squashSpeed = 0
        face = 0
        feet = PetWalk.newFeet()
        curl = mode == .asleep ? 1 : 0.72
        switch mode {
        case .asleep: eye = .shut
        case .asking: eye = .wide
        default: eye = .open
        }
        // Awake, it blinks now and then.
        if mode != .asleep && clock.truncatingRemainder(dividingBy: 3.2) > 3 { eye = .shut }
        busy = mode == .busy
    }

    private var busy = false

    private static func newFeet() -> [Foot] {
        (0..<8).map { i in Foot(side: i < 4 ? -1 : 1, n: i % 4, group: (i % 4 + (i < 4 ? 0 : 1)) % 2) }
    }

    var isJumping: Bool { jump != nil }
    /// The rough outline of its body, for the pointer.
    var body: CGRect { CGRect(x: x - 15, y: y - 15, width: 30, height: 26) }

    private func clamped(_ v: CGFloat) -> CGFloat { min(range.upperBound, max(range.lowerBound, v)) }

    // MARK: Moving

    /// `ground` is the dock's surface at a place along it: 0 when calm, less where the water stands higher.
    mutating func advance(_ dt: CGFloat, want: Want, ground: (CGFloat) -> CGFloat) {
        touches.removeAll()
        guard dt > 0 else { return }
        let n = max(1, Int((dt * 120).rounded(.up)))
        for _ in 0..<n where !isHome { step(dt / CGFloat(n), want, ground) }
    }

    private mutating func begin(_ next: Act) {
        act = next
        t = 0
        switch next {
        case .working:
            eye = .open
            rest = 0.3
        case .asking:
            eye = .wide
            squashSpeed = 4
            tapAt = 0
        case .done:
            eye = .happy
            squashSpeed = 5
            hop = 0.45
            celebrate = false
        case .home:
            eye = .open
        }
    }

    private mutating func decide(_ want: Want) {
        switch act {
        case .working:
            if want == .ask {
                celebrate = false
                begin(.asking)
            } else if celebrate {
                begin(.done)
            } else if want == .rest {
                begin(.home)
            }
        case .asking:
            if want != .ask { begin(.working) }
        case .done:
            if want == .ask { begin(.asking) } else if t > 1.9 { begin(want == .rest ? .home : .working) }
        case .home:
            if want != .rest { begin(.working) }
        }
    }

    private mutating func step(_ dt: CGFloat, _ want: Want, _ ground: (CGFloat) -> CGFloat) {
        t += dt
        clock += dt
        squashSpeed += (-squash * 260 - squashSpeed * 13) * dt
        squash = max(-0.24, min(0.24, squash + squashSpeed * dt))
        blink -= dt
        if blink < -0.13 { blink = CGFloat.random(in: 1.6...4.5) }

        if jump != nil {
            fly(dt, ground)
        } else {
            decide(want)
            size += (1 - size) * min(1, dt * 9)
            curl -= curl * min(1, dt * 12)
            switch act {
            case .working: roam(dt)
            case .asking:
                _ = walk(to: x, speed: 0, dt)
                tapAt -= dt
                if tapAt <= 0 {
                    tapAt = 1.5
                    squashSpeed += 6
                    touches.append(.tap(x))
                }
            case .done:
                _ = walk(to: x, speed: 0, dt)
            case .home:
                let near = clamped(home.x + 15)
                if walk(to: near, speed: 42, dt) && t > 0.3 {
                    jump = Jump(x0: x, y0: y, x1: home.x, y1: home.y, height: 23, seconds: 0.6)
                }
            }
            stand(dt, ground)
        }

        var toward: CGFloat = 0
        if act != .asking && act != .done {
            if abs(vx) > 4 { toward = vx > 0 ? 1 : -1 } else if rest > 0 && jump == nil { toward = look * 0.8 }
        }
        face += (toward - face) * min(1, dt * 7)
        let raised: CGFloat = jump != nil ? 0 : (act == .asking ? 1 : (act == .done ? 0.75 : 0))
        wave += (raised - wave) * min(1, dt * 9)
    }

    private mutating func fly(_ dt: CGFloat, _ ground: (CGFloat) -> CGFloat) {
        guard var j = jump else { return }
        j.t = min(1, j.t + dt / j.seconds)
        jump = j
        let landing = j.y1 == nil
        let end = j.y1 ?? (ground(j.x1) - PetWalk.stand)
        let was = y
        x = j.x0 + (j.x1 - j.x0) * j.t
        y = j.y0 + (end - j.y0) * j.t - 4 * j.height * j.t * (1 - j.t)
        let tucked: CGFloat = landing ? (j.t < 0.8 ? 0.45 : 0) : j.t
        curl += (tucked - curl) * min(1, dt * 12)
        size += ((landing ? 1 : small) - size) * min(1, dt * 9)
        if was >= 0 && y < 0 { touches.append(.out(x)) }
        if was <= 0 && y > 0 { touches.append(.dive(x)) }
        guard j.t >= 1 else { return }
        jump = nil
        vx = 0
        if landing {
            land()
            begin(.working)
            rest = 0.7
        } else {
            isHome = true
        }
    }

    private mutating func land(softly: Bool = false) {
        touches.append(softly ? .tap(x) : .land(x))
        squashSpeed = -7
        for i in feet.indices {
            feet[i].x = x + feet[i].side * PetWalk.reach[feet[i].n]
            feet[i].t = 1
        }
    }

    private mutating func roam(_ dt: CGFloat) {
        // It makes way for the pointer, so it never stands on what you want to click.
        if let p = pointer, abs(p - x) < 34, !hurry {
            let away: CGFloat = x < p ? -1 : 1
            let first = clamped(p + away * 62), other = clamped(p - away * 62)
            goal = abs(first - p) >= 40 ? first : other
            hurry = true
            rest = 0
        }
        if rest > 0 {
            rest -= dt
            _ = walk(to: x, speed: 0, dt)
            if rest <= 0 { goal = clamped(home.x + CGFloat.random(in: -85...85)) }
        } else if walk(to: goal, speed: hurry ? 110 : 32, dt) {
            hurry = false
            rest = CGFloat.random(in: 0.5...1.6)
            look = CGFloat.random(in: -1...1)
        }
    }

    /// True once it is there.
    private mutating func walk(to goal: CGFloat, speed: CGFloat, _ dt: CGFloat) -> Bool {
        let d = goal - x
        let wanted: CGFloat = abs(d) < 1.5 ? 0 : (d > 0 ? 1 : -1) * min(speed, abs(d) * 4 + 5)
        vx += (wanted - vx) * min(1, dt * 7)
        x += vx * dt
        return abs(d) < 2
    }

    private mutating func stand(_ dt: CGFloat, _ ground: (CGFloat) -> CGFloat) {
        x = clamped(x)
        hop = max(0, hop - dt)
        let up: CGFloat = hop > 0 ? sin(hop / 0.45 * .pi) * 10 : 0
        if wasUp && up == 0 { land(softly: true) }
        wasUp = up > 0
        y += (ground(x) - PetWalk.stand - up - y) * min(1, dt * (up > 0 ? 40 : 16))
        for i in feet.indices {
            var foot = feet[i]
            let want = x + foot.side * PetWalk.reach[foot.n] + vx * 0.11
            if foot.t < 1 {
                foot.t = min(1, foot.t + dt / 0.13)
                foot.x += (want - foot.x) * min(1, dt * 22)
                if foot.t == 1 { touches.append(.step(foot.x)) }
            } else if abs(want - foot.x) > 4,
                      !feet.contains(where: { $0.group != foot.group && $0.t < 1 && $0.side == foot.side }) {
                foot.t = 0
            }
            feet[i] = foot
        }
    }

    // MARK: Drawing

    func draw(into g: inout PetGrid, ground: (CGFloat) -> CGFloat) {
        let k = size, q = squash, c = curl
        // Slow breaths asleep, a quick bob while it walks.
        var breath: CGFloat = sin(clock * 3) * 0.25
        if inside && eye == .shut && !busy { breath = sin(clock * 1.7) * 0.35 }
        if abs(vx) > 4 { breath += sin(clock * 24) * 0.5 }
        let cx = x, by = y + (inside ? 0.6 : 0) + breath
        let a = 7.4 * k * (1 + q * 0.7), b = 6.4 * k * (1 - q)
        let aloft = jump != nil || wasUp

        func leg(_ foot: Foot, near: Bool) {
            let s = foot.side, n = CGFloat(foot.n)
            let hx = cx + s * a * (0.62 + 0.1 * n), hy = by + (1.4 - n * 0.9) * k
            var fx = foot.x
            var fy = ground(foot.x) - 1 - (foot.t < 1 ? sin(foot.t * .pi) * 3.2 : 0)
            var up = 9.5 - n * 0.9
            if aloft {
                fx = cx + s * (5 + n * 4.4)
                fy = by + 12 - n * 2.2
            }
            if foot.n == 3 && wave > 0.02 {
                let z = sin(clock * 13 + s) * 2.2
                fx += (cx + s * (14 + z * 0.7) - fx) * wave
                fy += (by - 13 + z - fy) * wave
                up *= 1 - wave * 1.35
            }
            // Tucked in.
            fx += (cx + s * (a * 0.42 + n * 1.05 * k) - fx) * c
            fy += (by + (8 - n * 1.5) * k - fy) * c
            let along: CGFloat = 0.5 + 0.12 * (1 - c), bend: CGFloat = up * (1 - c) * 0.75
            let tuckX: CGFloat = s * c * 0.9 * k, tuckY: CGFloat = c * (2.6 - n * 0.6) * k
            let kx: CGFloat = hx + (fx - hx) * along + tuckX
            let ky: CGFloat = min(hy, fy) - bend + tuckY
            let ink = near ? PetInk.mid : PetInk.dim
            if inside {
                // Folded round it, so it still reads as a spider at this size.
                let fold = PetWalk.folded[foot.n], bend = foot.n == 3 && eye == .wide ? CGPoint(x: 2.6, y: -7.4) : fold.1
                let kick: CGFloat = busy ? sin(clock * 16 + n * 2 + s) * 0.9 : 0
                let mx = cx + s * (a + fold.0.x), my = by + fold.0.y
                g.line(cx + s * a * 0.8, by + fold.0.y * 0.5, mx, my, ink)
                g.line(mx, my, cx + s * (a + bend.x), by + bend.y + kick, near ? PetInk.light : ink)
                return
            }
            g.line(hx, hy, kx, ky, ink)
            g.line(kx, ky, fx, fy, ink)
            if near {
                g.dot(kx, ky, PetInk.light)
                g.dot(fx, fy, PetInk.light)
            }
        }

        for foot in feet where foot.group == 1 { leg(foot, near: false) }
        let ax = cx - face * 5.6 * k * (1 - c), ay = by - 2.6 * k * (1 - c * 0.6)
        g.ball(ax, ay, 7.6 * k * (1 + q * 0.5), 6.9 * k * (1 - q * 0.8), PetInk.dim, PetInk.dark, PetInk.deep)
        g.dot(ax - 2, ay - 4 * k, PetInk.light)
        g.dot(ax + 2, ay - 4 * k, PetInk.light)
        g.dot(ax, ay - 2.5 * k, PetInk.light)
        for foot in feet where foot.group == 0 { leg(foot, near: true) }
        g.ball(cx + face * 1.6, by + 0.6, a, b, PetInk.light, PetInk.mid, PetInk.dim)

        let ex = cx + face * 3.2, ey = by + 0.2
        let shown: Eye = (eye == .open || eye == .wide) && blink < 0 ? .shut : eye
        for s: CGFloat in [-1, 1] {
            let px = (ex + s * 3.3 * k).rounded(), py = ey.rounded()
            switch shown {
            case .shut:
                for i in -1...1 { g.dot(px + CGFloat(i), py + 1, PetInk.ink) }
            case .happy:
                g.dot(px - 1, py + 1, PetInk.ink)
                g.dot(px, py, PetInk.ink)
                g.dot(px + 1, py + 1, PetInk.ink)
            case .open, .wide:
                let h = shown == .wide ? 2 : 1
                let from = h > 1 && s < 0 ? -2 : -1, to = h > 1 && s > 0 ? 2 : 1
                for j in -h...h {
                    for i in from...to { g.dot(px + CGFloat(i), py + CGFloat(j), PetInk.white) }
                }
                let pupil = px + (face * 1.1).rounded()
                g.dot(pupil, py, PetInk.ink)
                g.dot(pupil, py + 1, PetInk.ink)
            }
        }
        if eye == .happy {
            g.dot(ex - 1, ey + 3, PetInk.ink)
            g.dot(ex, ey + 4, PetInk.ink)
            g.dot(ex + 1, ey + 3, PetInk.ink)
        } else if eye == .wide {
            g.dot(ex, ey + 4, PetInk.ink)
        }
        g.dot(ex - 4.4 * k, ey + 3, PetInk.cheek)
        g.dot(ex + 4.4 * k, ey + 3, PetInk.cheek)
    }

    /// What it holds up, and how far above it. Drawn upright on every edge of the display.
    var sign: (rows: [String], ink: UInt8, above: CGFloat)? {
        guard jump == nil, !inside else { return nil }
        switch act {
        case .asking: return (PetSign.beside(PetSign.ask, count), PetInk.amber, 19 + abs(sin(clock * 5)) * 2)
        case .done: return (PetSign.tick, PetInk.green, 19 + min(1, t * 5) * 2)
        case .working where count > 1: return (PetSign.number(count), PetInk.white, 16)
        default: return nil
        }
    }
}

enum PetSign {
    static let ask = ["##", "##", "##", "##", "##", "..", "##", "##"]
    static let tick = [".......#", "......##", "#....##.", "##..##..", ".####...", "..##...."]
    private static let digits = [["###", "#.#", "#.#", "#.#", "###"], [".#.", "##.", ".#.", ".#.", "###"], ["###", "..#", "###", "#..", "###"],
                                 ["###", "..#", "###", "..#", "###"], ["#.#", "#.#", "###", "..#", "..#"], ["###", "#..", "###", "..#", "###"],
                                 ["###", "#..", "###", "#.#", "###"], ["###", "..#", "..#", ".#.", ".#."], ["###", "#.#", "###", "#.#", "###"],
                                 ["###", "#.#", "###", "..#", "###"]]

    static func number(_ n: Int) -> [String] { digits[min(9, max(0, n))] }

    static func beside(_ rows: [String], _ n: Int) -> [String] {
        guard n > 1 else { return rows }
        let digit = number(n), start = rows.count - digit.count
        return rows.indices.map { rows[$0] + ".." + ($0 >= start ? digit[$0 - start] : "...") }
    }
}

// MARK: - Pixels

/// Places in the spider's little palette. 0 is empty.
enum PetInk {
    static let edge: UInt8 = 1, dark: UInt8 = 2, mid: UInt8 = 3, light: UInt8 = 4, white: UInt8 = 5, ink: UInt8 = 6
    static let deep: UInt8 = 7, dim: UInt8 = 8, amber: UInt8 = 9, green: UInt8 = 10, cheek: UInt8 = 11

    /// All its shades from one colour. Very dark colours are lifted, or its face would be lost.
    static func shades(_ hex: String) -> [RGB] {
        let night = RGB(hex: "#041A26")
        var base = RGB(hex: hex)
        var tries = 0
        while RGB.contrast(base, night) < 4.5 && tries < 12 {
            base = RGB.mix(base, .white, 0.1)
            tries += 1
        }
        return [night, RGB.mix(base, night, 0.9), RGB.mix(base, night, 0.52), base, RGB.mix(base, .white, 0.52), .white, night,
                RGB.mix(base, night, 0.66), RGB.mix(base, night, 0.26), RGB(hex: "#FFC45C"), RGB(hex: "#6FE07A"), RGB(hex: "#F47C6C")]
    }
}

/// A square of cells. `ox` and `oy` are the place of its first one.
struct PetGrid {
    let n: Int
    let ox: Int, oy: Int
    var cells: [UInt8]

    init(n: Int, ox: Int, oy: Int) {
        self.n = n
        self.ox = ox
        self.oy = oy
        cells = [UInt8](repeating: 0, count: n * n)
    }

    mutating func dot(_ x: CGFloat, _ y: CGFloat, _ ink: UInt8) {
        let i = Int(x.rounded()) - ox, j = Int(y.rounded()) - oy
        if i >= 0 && j >= 0 && i < n && j < n { cells[j * n + i] = ink }
    }

    mutating func line(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ ink: UInt8) {
        let steps = max(1, Int(max(abs(x1 - x0), abs(y1 - y0)).rounded(.up)))
        for i in 0...steps {
            let f = CGFloat(i) / CGFloat(steps)
            dot(x0 + (x1 - x0) * f, y0 + (y1 - y0) * f, ink)
        }
    }

    /// Lit from above and a little from the left.
    mutating func ball(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ lit: UInt8, _ plain: UInt8, _ shade: UInt8) {
        guard a > 0, b > 0 else { return }
        for j in Int((y - b).rounded(.down))...Int((y + b).rounded(.up)) {
            for i in Int((x - a).rounded(.down))...Int((x + a).rounded(.up)) {
                let u = (CGFloat(i) - x) / a, v = (CGFloat(j) - y) / b
                guard u * u + v * v <= 1 else { continue }
                let light = -u * 0.45 - v * 0.9
                dot(CGFloat(i), CGFloat(j), light > 0.62 ? lit : (light < -0.42 ? shade : plain))
            }
        }
    }

    /// Turned to stand on another edge of the display.
    func turned(_ side: AnchorSide) -> PetGrid {
        guard side != .bottom else { return self }
        var out = PetGrid(n: n, ox: ox, oy: oy)
        for v in 0..<n {
            for u in 0..<n {
                let ink = cells[v * n + u]
                guard ink != 0 else { continue }
                let p = PetGrid.place(u, v, n, side)
                out.cells[p.1 * n + p.0] = ink
            }
        }
        return out
    }

    static func place(_ u: Int, _ v: Int, _ n: Int, _ side: AnchorSide) -> (Int, Int) {
        switch side {
        case .bottom: return (u, v)
        case .top: return (u, n - 1 - v)
        case .left: return (n - 1 - v, u)
        case .right: return (v, u)
        }
    }

    /// Rows of "#" around a place in the picture itself, whichever way the spider stands.
    mutating func stamp(_ rows: [String], at x: Int, _ y: Int, _ ink: UInt8) {
        let w = rows.first?.count ?? 0
        for (j, row) in rows.enumerated() {
            for (i, mark) in row.enumerated() where mark == "#" {
                let px = x - w / 2 + i, py = y - rows.count / 2 + j
                if px >= 0 && py >= 0 && px < n && py < n { cells[py * n + px] = ink }
            }
        }
    }

    /// A dark edge all round keeps it clear on any wallpaper.
    func paint(on picture: inout PetPicture, _ shades: [RGB]) {
        for j in 0..<n {
            for i in 0..<n {
                var ink = cells[j * n + i]
                if ink == 0 {
                    let near = (i > 0 && cells[j * n + i - 1] != 0) || (i < n - 1 && cells[j * n + i + 1] != 0)
                        || (j > 0 && cells[(j - 1) * n + i] != 0) || (j < n - 1 && cells[(j + 1) * n + i] != 0)
                    guard near else { continue }
                    ink = PetInk.edge
                }
                picture.set(i, j, shades[Int(ink)], 1)
            }
        }
    }
}

/// Real pixels, one for each cell.
struct PetPicture: Equatable {
    let n: Int
    private(set) var bytes: [UInt8]

    init(n: Int) {
        self.n = n
        bytes = [UInt8](repeating: 0, count: n * n * 4)
    }

    mutating func set(_ x: Int, _ y: Int, _ color: RGB, _ alpha: Double) {
        guard x >= 0, y >= 0, x < n, y < n else { return }
        let i = (y * n + x) * 4
        let keep = 1 - alpha
        let parts = [color.r, color.g, color.b, 1]
        for c in 0..<4 {
            let v = parts[c] * alpha * 255 + Double(bytes[i + c]) * keep
            bytes[i + c] = UInt8(max(0, min(255, v.rounded())))
        }
    }

    func enlarged(_ times: Int) -> PetPicture {
        var out = PetPicture(n: n * times)
        for y in 0..<out.n {
            for x in 0..<out.n {
                let from = ((y / times) * n + x / times) * 4, to = (y * out.n + x) * 4
                for c in 0..<4 { out.bytes[to + c] = bytes[from + c] }
            }
        }
        return out
    }

    var image: CGImage? {
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }
}

// MARK: - Its bubble

/// The air bubble it lives in, on the Agents tile.
struct PetBubble: View {
    enum Mode { case asleep, busy, asking, empty }

    var mode = Mode.asleep
    let side: CGFloat
    var moving = false
    /// Nil uses the colour from Settings.
    var hex: String?
    @ObservedObject private var store = HarborStore.shared

    static let cells = 25
    /// Its size in the bubble.
    static let fit: CGFloat = 0.72

    static func cell(_ side: CGFloat) -> CGFloat { side / CGFloat(cells) }

    private var pause: Double {
        switch mode {
        case .asleep: return 0.5
        case .empty: return 0.16
        case .busy, .asking: return 0.09
        }
    }

    var body: some View {
        Group {
            if moving && !HarborMotion.reduced {
                TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: pause)) { time in
                    picture(CGFloat(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)))
                }
            } else {
                picture(0)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func picture(_ clock: CGFloat) -> some View {
        // Drawn larger and made smaller, so its squares come out even at any size.
        if let image = PetBubble.pixels(mode, clock: clock, hex: hex ?? store.state.settings.spiderHex).enlarged(6).image {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
        }
    }

    static func pixels(_ mode: Mode, clock: CGFloat, hex: String) -> PetPicture {
        var picture = PetPicture(n: cells)
        let middle = CGFloat(cells / 2), r: CGFloat = 10.5
        let water = RGB(hex: "#0B4663")
        for j in 0..<cells {
            for i in 0..<cells where hypot(CGFloat(i) - middle, CGFloat(j) - middle) <= r - 0.3 {
                picture.set(i, j, water, 0.72)
            }
        }
        if mode == .empty {
            // Air where it was.
            for i in 0..<5 {
                let start = CGFloat(i) / 5
                let p = (start + clock * 0.35).truncatingRemainder(dividingBy: 1)
                let across = sin(CGFloat(i) * 2.4) * r * 0.5 + sin(clock * 3 + start * 9)
                picture.set(Int((middle + across).rounded()), Int((middle + (1 - 2 * p) * r * 0.75).rounded()), RGB(hex: "#D9FBFF"), 0.7)
            }
        } else {
            var grid = PetGrid(n: cells, ox: 0, oy: 0)
            PetWalk(inBubble: mode, clock: clock).draw(into: &grid) { _ in 0 }
            grid.paint(on: &picture, PetInk.shades(hex))
        }
        let edge: CGFloat = 10.3, wobble = sin(clock * 2) * 0.15
        var last = (-1, -1)
        for step in 0..<128 {
            let angle = CGFloat(step) / 128 * 2 * .pi
            let x = Int((middle + cos(angle) * (edge + wobble)).rounded()), y = Int((middle + sin(angle) * (edge - wobble)).rounded())
            if last == (x, y) { continue }
            last = (x, y)
            let up = -sin(angle) * 0.8 - cos(angle) * 0.5
            picture.set(x, y, RGB(hex: up > 0.2 ? "#EBFFFF" : "#8CE1F0"), Double(0.55 + 0.45 * max(0, up)))
        }
        for (x, y) in [(-6, -6), (-5, -6), (-4, -6), (-7, -5), (-7, -4)] {
            picture.set(cells / 2 + x, cells / 2 + y, .white, 0.85)
        }
        return picture
    }
}
