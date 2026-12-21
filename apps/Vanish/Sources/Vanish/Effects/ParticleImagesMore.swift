import AppKit
import CoreGraphics

/// v1.1 procedurally drawn sprites (no bundled art).
extension ParticleImages {
    static let sparkle: CGImage = makeSparkle(size: 64)
    static let confettiPiece: CGImage = makeConfetti()
    static let petal: CGImage = makePetal(size: 64)
    static let bubbleSheen: CGImage = makeBubbleSheen(size: 256)

    static func makeSparkle(size: Int) -> CGImage {
        guard let ctx = context(width: size, height: size) else { return fallback() }
        let s = CGFloat(size)
        let c = CGPoint(x: s / 2, y: s / 2)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        let star = CGMutablePath()
        star.move(to: CGPoint(x: c.x, y: 0))
        star.addQuadCurve(to: CGPoint(x: s, y: c.y), control: c)
        star.addQuadCurve(to: CGPoint(x: c.x, y: s), control: c)
        star.addQuadCurve(to: CGPoint(x: 0, y: c.y), control: c)
        star.addQuadCurve(to: CGPoint(x: c.x, y: 0), control: c)
        star.closeSubpath()
        ctx.addPath(star)
        ctx.fillPath()
        if let g = gradient([CGColor(red: 1, green: 1, blue: 1, alpha: 1), CGColor(red: 1, green: 1, blue: 1, alpha: 0)], [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: s * 0.3, options: [])
        }
        return ctx.makeImage() ?? fallback()
    }

    static func makeConfetti() -> CGImage {
        guard let ctx = context(width: 24, height: 12) else { return fallback() }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.addPath(CGPath(roundedRect: CGRect(x: 1, y: 1, width: 22, height: 10), cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.fillPath()
        return ctx.makeImage() ?? fallback()
    }

    static func makePetal(size: Int) -> CGImage {
        guard let ctx = context(width: size, height: size) else { return fallback() }
        let s = CGFloat(size)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: s * 0.5, y: s * 0.04))
        path.addCurve(to: CGPoint(x: s * 0.5, y: s * 0.96),
                      control1: CGPoint(x: s * 1.02, y: s * 0.3),
                      control2: CGPoint(x: s * 0.8, y: s * 0.86))
        path.addCurve(to: CGPoint(x: s * 0.5, y: s * 0.04),
                      control1: CGPoint(x: s * 0.2, y: s * 0.86),
                      control2: CGPoint(x: -s * 0.02, y: s * 0.3))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
        ctx.fillPath()
        return ctx.makeImage() ?? fallback()
    }

    static func makeBubbleSheen(size: Int) -> CGImage {
        guard let ctx = context(width: size, height: size) else { return fallback() }
        let s = CGFloat(size)
        let c = CGPoint(x: s / 2, y: s / 2)
        // Faint body.
        if let body = gradient([CGColor(red: 0.8, green: 0.9, blue: 1, alpha: 0.05),
                                CGColor(red: 0.8, green: 0.9, blue: 1, alpha: 0.12),
                                CGColor(red: 1, green: 1, blue: 1, alpha: 0.55),
                                CGColor(red: 1, green: 1, blue: 1, alpha: 0)],
                               [0, 0.78, 0.95, 1]) {
            ctx.drawRadialGradient(body, startCenter: c, startRadius: 0, endCenter: c, endRadius: s / 2, options: [])
        }
        // Iridescent rim: coloured arcs.
        let hues: [CGColor] = [CGColor(red: 1, green: 0.5, blue: 0.8, alpha: 0.45),
                               CGColor(red: 0.4, green: 0.9, blue: 1, alpha: 0.45),
                               CGColor(red: 1, green: 0.9, blue: 0.4, alpha: 0.4),
                               CGColor(red: 0.6, green: 0.5, blue: 1, alpha: 0.45)]
        ctx.setLineWidth(s * 0.035)
        ctx.setLineCap(.round)
        for (index, hue) in hues.enumerated() {
            let start = CGFloat(index) * .pi / 2 + 0.2
            ctx.setStrokeColor(hue)
            ctx.addArc(center: c, radius: s * 0.45, startAngle: start, endAngle: start + 1.2, clockwise: false)
            ctx.strokePath()
        }
        // Highlight (top-left in screen space; CG's origin is bottom-left).
        if let shine = gradient([CGColor(red: 1, green: 1, blue: 1, alpha: 0.85), CGColor(red: 1, green: 1, blue: 1, alpha: 0)], [0, 1]) {
            let hc = CGPoint(x: s * 0.32, y: s * 0.7)
            ctx.drawRadialGradient(shine, startCenter: hc, startRadius: 0, endCenter: hc, endRadius: s * 0.14, options: [])
        }
        return ctx.makeImage() ?? fallback()
    }

    /// Frost texture covering `size` points: icy edges plus branching crystal lines.
    static func frost(size: CGSize) -> CGImage {
        let longest = max(size.width, size.height, 1)
        let factor = min(1, 900 / longest)
        let w = max(Int(size.width * factor), 8)
        let h = max(Int(size.height * factor), 8)
        guard let ctx = context(width: w, height: h) else { return fallback() }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let radius = hypot(rect.width, rect.height) / 2
        if let edge = gradient([CGColor(red: 0.9, green: 0.97, blue: 1, alpha: 0.15),
                                CGColor(red: 0.9, green: 0.97, blue: 1, alpha: 0.35),
                                CGColor(red: 0.95, green: 0.99, blue: 1, alpha: 0.85)],
                               [0, 0.55, 1]) {
            ctx.drawRadialGradient(edge, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [.drawsAfterEndLocation])
        }
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.7))
        ctx.setLineCap(.round)
        let seeds = max(8, (w + h) / 60)
        for _ in 0..<seeds {
            var p = CGPoint(x: CGFloat.random(in: 0...rect.width), y: CGFloat.random(in: 0...rect.height))
            var angle = CGFloat.random(in: 0...(2 * .pi))
            var length = CGFloat.random(in: 20...70) * (1 / max(factor, 0.3))
            for _ in 0..<5 {
                let q = CGPoint(x: p.x + cos(angle) * length, y: p.y + sin(angle) * length)
                ctx.setLineWidth(CGFloat.random(in: 0.6...1.6))
                ctx.move(to: p)
                ctx.addLine(to: q)
                // Side branches.
                for side in [-1.0, 1.0] {
                    let mid = CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
                    let b = angle + CGFloat(side) * 0.9
                    ctx.move(to: mid)
                    ctx.addLine(to: CGPoint(x: mid.x + cos(b) * length * 0.4, y: mid.y + sin(b) * length * 0.4))
                }
                ctx.strokePath()
                p = q
                angle += CGFloat.random(in: -0.7...0.7)
                length *= 0.8
            }
        }
        return ctx.makeImage() ?? fallback()
    }
}

/// Finds a window's main colours (for confetti).
enum ColorSampler {
    /// Up to `count` vivid colours drawn from the image, topped up with a party palette when
    /// the window is mostly grey/white.
    static func festiveColors(from image: CGImage, count: Int) -> [CGColor] {
        let party: [CGColor] = [CGColor(red: 1, green: 0.32, blue: 0.45, alpha: 1),
                                CGColor(red: 1, green: 0.78, blue: 0.2, alpha: 1),
                                CGColor(red: 0.25, green: 0.75, blue: 1, alpha: 1),
                                CGColor(red: 0.45, green: 0.9, blue: 0.45, alpha: 1),
                                CGColor(red: 0.7, green: 0.45, blue: 1, alpha: 1),
                                CGColor(red: 1, green: 0.55, blue: 0.2, alpha: 1)]
        var result: [CGColor] = []
        for rgb in dominant(image, count: count) {
            let color = NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
            var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
            color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
            if saturation < 0.22 { continue }
            let vivid = NSColor(hue: hue, saturation: min(1, saturation * 1.25 + 0.15),
                                brightness: max(0.65, brightness), alpha: 1)
            result.append(vivid.cgColor)
        }
        var index = 0
        while result.count < count && index < party.count {
            result.append(party[index])
            index += 1
        }
        return result
    }

    /// Most common colours (sRGB 0…1), most frequent first.
    static func dominant(_ image: CGImage, count: Int) -> [(CGFloat, CGFloat, CGFloat)] {
        let side = 16
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = ctx.data else { return [] }
        let pixels = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var buckets: [Int: (n: Int, r: Int, g: Int, b: Int)] = [:]
        for i in 0..<(side * side) {
            let a = Int(pixels[i * 4 + 3])
            if a < 128 { continue }
            let r = Int(pixels[i * 4]) * 255 / a
            let g = Int(pixels[i * 4 + 1]) * 255 / a
            let b = Int(pixels[i * 4 + 2]) * 255 / a
            let key = (min(r, 255) >> 5) << 6 | (min(g, 255) >> 5) << 3 | (min(b, 255) >> 5)
            var entry = buckets[key] ?? (n: 0, r: 0, g: 0, b: 0)
            entry.n += 1
            entry.r += r
            entry.g += g
            entry.b += b
            buckets[key] = entry
        }
        let sorted = buckets.values.sorted { $0.n > $1.n }
        return sorted.prefix(count * 2).map { entry in
            let n = CGFloat(max(entry.n, 1))
            return (min(CGFloat(entry.r) / n / 255, 1), min(CGFloat(entry.g) / n / 255, 1), min(CGFloat(entry.b) / n / 255, 1))
        }
    }
}
