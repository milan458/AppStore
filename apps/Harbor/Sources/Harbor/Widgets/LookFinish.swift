import AppKit
import SwiftUI

/// The surface texture of a dock. Textures are drawn once into a small seamless picture and
/// repeated, so a dock that is growing or sliding costs nothing extra.
struct LookFinishView: View {
    let finish: LookFinish
    let accent: String
    let light: Bool

    var body: some View {
        Group {
            switch finish {
            case .plain:
                Color.clear
            case .sheen:
                LinearGradient(stops: [
                    Gradient.Stop(color: Color.white.opacity(light ? 0.55 : 0.17), location: 0),
                    Gradient.Stop(color: Color.white.opacity(light ? 0.12 : 0.03), location: 0.42),
                    Gradient.Stop(color: Color.black.opacity(0), location: 0.6),
                    Gradient.Stop(color: Color.black.opacity(light ? 0.05 : 0.16), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            default:
                if let image = FinishPictures.image(finish, accent: accent) {
                    Image(nsImage: image).resizable(resizingMode: .tile)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

@MainActor
enum FinishPictures {
    private static var cache: [String: NSImage] = [:]
    /// Points. Every pattern repeats across this without a seam.
    static let width = 256
    static let height = 128
    private static let scale = 2

    static func image(_ finish: LookFinish, accent: String) -> NSImage? {
        let key = finish.rawValue + accent
        if let hit = cache[key] { return hit }
        guard let made = draw(finish, accent: RGB(hex: accent)) else { return nil }
        cache[key] = made
        return made
    }

    /// The same picture on every run.
    private struct Dice {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double((state >> 33) & 0xFFFFFF) / Double(0x1000000)
        }
    }

    private static func draw(_ finish: LookFinish, accent: RGB) -> NSImage? {
        let w = width * scale
        let h = height * scale
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        switch finish {
        case .water: pixels(context, w, h, tint: RGB.mix(accent, .white, 0.45), alpha: water(w, h))
        case .wood: wood(context, w, h)
        case .sand: sand(context, w, h)
        case .stars: stars(context, w, h)
        case .aurora: paint(context, w, h) { aurora($0, $1, accent) }
        case .rain: rain(context, w, h, RGB.mix(accent, .white, 0.5))
        case .marble: pixels(context, w, h, tint: accent, alpha: marble(w, h))
        case .weave: paint(context, w, h, weave)
        case .brushed: brushed(context, w, h)
        case .grid: grid(context, w, h, accent)
        case .pebbles: pebbles(context, w, h, accent)
        case .plain, .sheen: return nil
        }
        guard let image = context.makeImage() else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: width, height: height))
    }

    /// One colour with a different strength at every pixel.
    private static func pixels(_ context: CGContext, _ w: Int, _ h: Int, tint: RGB, alpha: [Double]) {
        guard let data = context.data else { return }
        let bytes = data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * h)
        let row = context.bytesPerRow
        for y in 0..<h {
            for x in 0..<w {
                let a = max(0, min(1, alpha[y * w + x]))
                let i = y * row + x * 4
                bytes[i] = UInt8(tint.r * a * 255)
                bytes[i + 1] = UInt8(tint.g * a * 255)
                bytes[i + 2] = UInt8(tint.b * a * 255)
                bytes[i + 3] = UInt8(a * 255)
            }
        }
    }

    /// A colour and a strength for every pixel, from its place in the picture (0 to 1).
    private static func paint(_ context: CGContext, _ w: Int, _ h: Int, _ at: (Double, Double) -> (RGB, Double)) {
        guard let data = context.data else { return }
        let row = context.bytesPerRow
        let bytes = data.bindMemory(to: UInt8.self, capacity: row * h)
        for y in 0..<h {
            for x in 0..<w {
                let (c, strength) = at(Double(x) / Double(w), Double(y) / Double(h))
                let a = max(0, min(1, strength))
                let i = y * row + x * 4
                bytes[i] = UInt8(max(0, min(1, c.r)) * a * 255)
                bytes[i + 1] = UInt8(max(0, min(1, c.g)) * a * 255)
                bytes[i + 2] = UInt8(max(0, min(1, c.b)) * a * 255)
                bytes[i + 3] = UInt8(a * 255)
            }
        }
    }

    /// Two soft curtains of light, the accent turning to violet along the way.
    private static func aurora(_ u: Double, _ v: Double, _ accent: RGB) -> (RGB, Double) {
        let turn = 2 * Double.pi
        var strength = 0.0
        for band in 0..<2 {
            let shift = Double(band) * 1.9
            let wave: Double = 0.13 * sin(turn * u + shift)
            let ripple: Double = 0.05 * sin(turn * 3 * u + 2 * shift)
            let centre = 0.22 + 0.36 * Double(band) + wave + ripple
            var d = abs(v - centre)
            d = min(d, 1 - d)
            let falloff = d / 0.17
            let glow: Double = 0.6 + 0.4 * sin(turn * (Double(4 + band) * u) + shift)
            strength += exp(-falloff * falloff) * glow
        }
        let violet = RGB(hex: "#8A6BFF")
        let blend: Double = 0.5 + 0.5 * sin(turn * u + 0.8)
        return (RGB.mix(accent, violet, blend * 0.8), min(0.5, strength * 0.46))
    }

    private static func rain(_ context: CGContext, _ w: Int, _ h: Int, _ tint: RGB) {
        var dice = Dice(state: 33)
        context.setLineCap(.round)
        for _ in 0..<54 {
            let x = CGFloat(dice.next() * Double(w - 4) + 2)
            let y = CGFloat(dice.next() * Double(h))
            let long = CGFloat(14 + dice.next() * 26)
            context.setLineWidth(CGFloat(1.2 + dice.next() * 1.2))
            context.setStrokeColor(CGColor(srgbRed: tint.r, green: tint.g, blue: tint.b, alpha: CGFloat(0.12 + dice.next() * 0.3)))
            // Drawn again one picture lower and higher, so a drop crossing the edge is whole.
            for shift in [CGFloat(-h), 0, CGFloat(h)] {
                context.move(to: CGPoint(x: x, y: y + shift))
                context.addLine(to: CGPoint(x: x, y: y + shift + long))
                context.strokePath()
            }
        }
    }

    /// Thin veins where a bent wave crosses zero.
    private static func marble(_ w: Int, _ h: Int) -> [Double] {
        let turn = 2 * Double.pi
        var out = [Double](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w {
                let u = Double(x) / Double(w)
                let v = Double(y) / Double(h)
                let slow: Double = 0.34 * sin(turn * (u + v)) + 0.18 * sin(turn * (2 * u - v) + 1.3)
                let fine: Double = 0.07 * sin(turn * (5 * u + 3 * v) + 0.6) + 0.04 * sin(turn * (9 * u - 7 * v))
                let main = abs(sin(turn * 0.5 * (2 * u + 2 * v + 2 * (slow + fine))))
                let side = abs(sin(turn * 0.5 * (4 * u - 2 * v + 2 * (fine - slow) + 0.4)))
                let bold = pow(1 - main, 16) * 0.62
                let faint = pow(1 - side, 26) * 0.34
                let cloud: Double = 0.035 * (1 + sin(turn * (u - v) + 2 * slow))
                out[y * w + x] = min(0.7, bold + faint + cloud)
            }
        }
        return out
    }

    /// Threads four points apart, over and under.
    private static func weave(_ u: Double, _ v: Double) -> (RGB, Double) {
        let threads = 64.0
        let x = u * threads
        let y = v * threads / 2
        let over = (Int(x) + Int(y)) % 2 == 0
        let across = over ? y - floor(y) : x - floor(x)
        let round = sin(across * Double.pi)
        return round > 0.55 ? (RGB.white, (round - 0.55) * 0.62) : (RGB(hex: "#3A2E1C"), (0.55 - round) * 0.26)
    }

    private static func brushed(_ context: CGContext, _ w: Int, _ h: Int) {
        var dice = Dice(state: 17)
        for y in 0..<h {
            for _ in 0..<3 {
                let bright = dice.next() < 0.55
                let start = dice.next() * Double(w)
                let long = Double(w) * (0.25 + dice.next() * 0.6)
                let alpha = CGFloat(dice.next() * 0.085)
                context.setFillColor(bright ? CGColor(srgbRed: 1, green: 0.93, blue: 0.86, alpha: alpha) : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: alpha * 1.4))
                context.fill(CGRect(x: start, y: Double(y), width: long, height: 1))
                context.fill(CGRect(x: start - Double(w), y: Double(y), width: long, height: 1))
            }
        }
    }

    private static func grid(_ context: CGContext, _ w: Int, _ h: Int, _ accent: RGB) {
        for (width, alpha) in [(CGFloat(6), CGFloat(0.05)), (CGFloat(1.4), CGFloat(0.26))] {
            context.setFillColor(CGColor(srgbRed: accent.r, green: accent.g, blue: accent.b, alpha: alpha))
            for x in stride(from: 16, to: w, by: 32) { context.fill(CGRect(x: CGFloat(x) - width / 2, y: 0, width: width, height: CGFloat(h))) }
            for y in stride(from: 16, to: h, by: 32) { context.fill(CGRect(x: 0, y: CGFloat(y) - width / 2, width: CGFloat(w), height: width)) }
        }
    }

    /// Light on the floor of a pool: bright lines where the cells of a bent grid meet.
    private static func water(_ w: Int, _ h: Int) -> [Double] {
        let cols = 8
        let rows = 4
        var dice = Dice(state: 11)
        var points: [(Double, Double)] = []
        for _ in 0..<(cols * rows) { points.append((dice.next(), dice.next())) }
        var out = [Double](repeating: 0, count: w * h)
        let turn = 2 * Double.pi
        for y in 0..<h {
            for x in 0..<w {
                let u = Double(x) / Double(w)
                let v = Double(y) / Double(h)
                let bendX: Double = 0.22 * sin(turn * (2 * v + u))
                let wobbleX: Double = 0.10 * sin(turn * (3 * u - 2 * v))
                let bendY: Double = 0.20 * sin(turn * (2 * u - v))
                let wobbleY: Double = 0.10 * cos(turn * (4 * u + v))
                let gx: Double = u * Double(cols) + bendX + wobbleX
                let gy: Double = v * Double(rows) + bendY + wobbleY
                let cx = Int(floor(gx))
                let cy = Int(floor(gy))
                var first = 9.0
                var second = 9.0
                for dy in -1...1 {
                    for dx in -1...1 {
                        let px = ((cx + dx) % cols + cols) % cols
                        let py = ((cy + dy) % rows + rows) % rows
                        let p = points[py * cols + px]
                        let ox = Double(cx + dx) + p.0 - gx
                        let oy = Double(cy + dy) + p.1 - gy
                        let d = (ox * ox + oy * oy).squareRoot()
                        if d < first {
                            second = first
                            first = d
                        } else if d < second {
                            second = d
                        }
                    }
                }
                let edge = max(0, 1 - (second - first) / 0.24)
                let patch: Double = 0.55 + 0.45 * sin(turn * (u + 2 * v)) * cos(turn * (2 * u - v))
                out[y * w + x] = pow(edge, 3) * 0.42 * patch + edge * 0.05
            }
        }
        return out
    }

    private static func wood(_ context: CGContext, _ w: Int, _ h: Int) {
        var dice = Dice(state: 5)
        let turn = 2 * CGFloat.pi
        for _ in 0..<46 {
            let y = CGFloat(dice.next()) * CGFloat(h)
            let swing = 2 + CGFloat(dice.next()) * 7
            let phase = CGFloat(dice.next()) * turn
            let dark = dice.next() < 0.62
            let roll = CGFloat(dice.next())
            context.setStrokeColor(dark ? CGColor(srgbRed: 0.10, green: 0.05, blue: 0.02, alpha: 0.10 + roll * 0.2)
                                        : CGColor(srgbRed: 1, green: 0.82, blue: 0.62, alpha: 0.05 + roll * 0.08))
            context.setLineWidth(1 + CGFloat(dice.next()) * 3)
            // Drawn at both edges too, so the pattern has no seam from top to bottom.
            for shift in [-h, 0, h] {
                context.beginPath()
                for step in 0...64 {
                    let t = CGFloat(step) / 64
                    let bend: CGFloat = sin(t * turn + phase) * swing
                    let ripple: CGFloat = sin(t * turn * 2 + phase) * swing * 0.3
                    let p = CGPoint(x: t * CGFloat(w), y: y + CGFloat(shift) + bend + ripple)
                    if step == 0 { context.move(to: p) } else { context.addLine(to: p) }
                }
                context.strokePath()
            }
        }
    }

    private static func sand(_ context: CGContext, _ w: Int, _ h: Int) {
        var dice = Dice(state: 3)
        for _ in 0..<5200 {
            let dark = dice.next() < 0.6
            let alpha = CGFloat(0.08 + dice.next() * 0.16)
            context.setFillColor(dark ? CGColor(srgbRed: 0.42, green: 0.29, blue: 0.16, alpha: alpha) : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha))
            let size = 1 + dice.next() * 1.4
            context.fillEllipse(in: CGRect(x: dice.next() * Double(w), y: dice.next() * Double(h), width: size, height: size))
        }
    }

    private static func stars(_ context: CGContext, _ w: Int, _ h: Int) {
        var dice = Dice(state: 21)
        for i in 0..<58 {
            let big = i % 9 == 0
            let size = big ? 3.2 + dice.next() * 1.4 : 1.2 + dice.next() * 1.4
            let alpha = big ? 0.85 : 0.25 + dice.next() * 0.5
            context.setFillColor(CGColor(srgbRed: 0.88, green: 0.92, blue: 1, alpha: alpha))
            context.fillEllipse(in: CGRect(x: 4 + dice.next() * Double(w - 8), y: 4 + dice.next() * Double(h - 8), width: size, height: size))
        }
    }

    private static func pebbles(_ context: CGContext, _ w: Int, _ h: Int, _ accent: RGB) {
        var dice = Dice(state: 8)
        let tones = [RGB.mix(accent, .white, 0.5), RGB.white, RGB.mix(accent, .white, 0.7)]
        for i in 0..<64 {
            let c = tones[i % tones.count]
            context.saveGState()
            context.translateBy(x: CGFloat(8 + dice.next() * Double(w - 16)), y: CGFloat(8 + dice.next() * Double(h - 16)))
            context.rotate(by: CGFloat(dice.next()) * .pi)
            context.setFillColor(CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 0.42))
            let long = 5 + dice.next() * 6
            context.fillEllipse(in: CGRect(x: -long / 2, y: -long / 4, width: long, height: long * 0.62))
            context.restoreGState()
        }
    }
}
