import SwiftUI

/// v1.3 Drink Water: a liquid fill whose level is the progress toward the daily goal.
///
/// Two wave layers drift at different speeds (parallax), with a thin meniscus highlight on the
/// front crest and a few small bubbles rising. Amplitude stays between 3 and 5 pt so the label
/// on top stays readable. Level changes ease over 720 ms (damped ease-out). With Reduce Motion,
/// or in previews, the fill is a still surface and level changes are instant.
///
/// The view draws edge to edge; the tile clips it to its rounded shape.
struct LiquidFill: View {
    /// 0...1
    let level: Double
    var animated = true
    /// When the last glass was logged; gives the surface a short extra swell.
    var splashAt = Date.distantPast
    /// Paler water with a darker crest, for light tiles.
    var onLight = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fromLevel: Double
    @State private var toLevel: Double
    @State private var changedAt = Date.distantPast

    init(level: Double, animated: Bool = true, splashAt: Date = Date.distantPast, onLight: Bool = false) {
        self.level = level
        self.animated = animated
        self.splashAt = splashAt
        self.onLight = onLight
        _fromLevel = State(initialValue: level)
        _toLevel = State(initialValue: level)
    }

    var body: some View {
        Group {
            if animated && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let now = timeline.date
                    let shown = currentLevel(at: now)
                    let splash = splashAt
                    let light = onLight
                    Canvas { context, size in
                        LiquidFill.draw(&context, size: size, level: shown,
                                        time: now.timeIntervalSinceReferenceDate,
                                        sinceSplash: now.timeIntervalSince(splash), moving: true, onLight: light)
                    }
                }
            } else {
                let shown = level
                let light = onLight
                Canvas { context, size in
                    LiquidFill.draw(&context, size: size, level: shown, time: 0, sinceSplash: 100, moving: false, onLight: light)
                }
            }
        }
        .onChange(of: level) { _, newValue in
            fromLevel = currentLevel(at: Date())
            toLevel = newValue
            changedAt = Date()
        }
        .accessibilityHidden(true)
    }

    private func currentLevel(at date: Date) -> Double {
        let t = date.timeIntervalSince(changedAt) / HarborTheme.waterDuration
        if t >= 1 { return toLevel }
        return fromLevel + (toLevel - fromLevel) * HarborTheme.dampedEaseOut(t)
    }

    /// Repeatable pseudo-random number in 0..<1 for bubble `i`.
    private static func noise(_ i: Int, _ salt: Double) -> Double {
        let v = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return v - floor(v)
    }

    static func draw(_ context: inout GraphicsContext, size: CGSize, level: Double, time: Double,
                     sinceSplash: Double, moving: Bool, onLight: Bool) {
        let fill = onLight ? HarborTheme.waterFillOnLight : HarborTheme.waterFill
        let crest = onLight ? HarborTheme.waterCrestOnLight : HarborTheme.waterCrest
        let bubble = onLight ? Color.white : HarborTheme.waterLabel
        let w = size.width
        let h = size.height
        let clamped = max(0, min(1, level))
        guard w > 1, h > 1, clamped > 0.001 else { return }

        // Amplitude: 7% of the height, kept inside the spec's 3–5 pt. A fresh glass adds a
        // swell that decays in about half a second, still capped at 5 pt.
        var amp = min(HarborTheme.waveAmplitudeMax, max(HarborTheme.waveAmplitudeMin, h * 0.07))
        if moving && sinceSplash >= 0 && sinceSplash < 1.2 {
            amp = min(HarborTheme.waveAmplitudeMax, amp * CGFloat(1 + 0.6 * exp(-4 * sinceSplash)))
        }
        if !moving { amp = 0 }
        // Keep the crest inside the tile when the glass is full.
        let surface = max(amp + 1, h * CGFloat(1 - clamped))
        let t = time.truncatingRemainder(dividingBy: 3600)

        func wave(length: CGFloat, speed: Double, scale: CGFloat, offset: Double) -> Path {
            var p = Path()
            let step: CGFloat = 2
            var x: CGFloat = 0
            var first = true
            while x <= w + step {
                let angle = Double(x / length) * 2 * Double.pi + t * speed + offset
                let y = surface + CGFloat(sin(angle)) * amp * scale
                if first {
                    p.move(to: CGPoint(x: x, y: y))
                    first = false
                } else {
                    p.addLine(to: CGPoint(x: x, y: y))
                }
                x += step
            }
            return p
        }

        func closed(_ line: Path) -> Path {
            var p = line
            p.addLine(to: CGPoint(x: w + 2, y: h))
            p.addLine(to: CGPoint(x: 0, y: h))
            p.closeSubpath()
            return p
        }

        let span = max(w, 48)
        // Back layer: longer, slower. Front layer: shorter, faster (parallax).
        let back = wave(length: span * 1.15, speed: 0.9, scale: 0.8, offset: 1.7)
        let front = wave(length: span * 0.72, speed: 1.6, scale: 1.0, offset: 0)
        context.fill(closed(back), with: .color(fill.opacity(HarborTheme.waterFillBackOpacity)))
        context.fill(closed(front), with: .color(fill.opacity(HarborTheme.waterFillFrontOpacity)))

        // Meniscus: a soft glow under a thin crest line.
        context.stroke(front, with: .color(crest.opacity(0.16)), lineWidth: 3)
        context.stroke(front, with: .color(crest.opacity(0.7)), lineWidth: 1)

        // Micro-bubbles rising from the bottom to the surface.
        guard moving else { return }
        let depth = h - surface
        guard depth > 8 else { return }
        let count = min(7, max(3, Int(w / 22)))
        for i in 0..<count {
            let period = 3.0 + 2.2 * noise(i, 1)
            let phase = (t / period + noise(i, 2)).truncatingRemainder(dividingBy: 1)
            let radius = CGFloat(0.8 + 1.1 * noise(i, 3))
            let x = CGFloat(0.08 + 0.84 * noise(i, 4)) * w + CGFloat(sin(t * 1.3 + Double(i))) * 1.5
            let y = h - CGFloat(phase) * depth
            guard y > surface + radius + 1 else { continue }
            let alpha = 0.5 * sin(Double.pi * phase)
            let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .color(bubble.opacity(alpha)))
        }
    }
}
