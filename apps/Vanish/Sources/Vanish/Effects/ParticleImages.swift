import AppKit
import CoreGraphics

/// Procedurally drawn particle sprites (no bundled art).
enum ParticleImages {
    static let softDot: CGImage = makeSoftDot(size: 64)
    static let cloud: CGImage = makeCloud(size: 128)
    static let blackHole: CGImage = makeBlackHole(size: 256)

    static func context(width: Int, height: Int) -> CGContext? {
        return CGContext(data: nil,
                         width: max(1, width),
                         height: max(1, height),
                         bitsPerComponent: 8,
                         bytesPerRow: 0,
                         space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    static func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient? {
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: colors as CFArray,
                          locations: locations)
    }

    static func fallback() -> CGImage {
        let ctx = context(width: 2, height: 2)!
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        return ctx.makeImage()!
    }

    static func makeSoftDot(size: Int) -> CGImage {
        guard let ctx = context(width: size, height: size),
              let g = gradient([CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                                CGColor(red: 1, green: 1, blue: 1, alpha: 0.5),
                                CGColor(red: 1, green: 1, blue: 1, alpha: 0)],
                               [0, 0.35, 1]) else { return fallback() }
        let c = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(size) / 2, options: [])
        return ctx.makeImage() ?? fallback()
    }

    static func makeCloud(size: Int) -> CGImage {
        guard let ctx = context(width: size, height: size),
              let g = gradient([CGColor(red: 1, green: 1, blue: 1, alpha: 0.9),
                                CGColor(red: 1, green: 1, blue: 1, alpha: 0)],
                               [0, 1]) else { return fallback() }
        let s = CGFloat(size)
        let blobs: [(CGFloat, CGFloat, CGFloat)] = [
            (0.5, 0.5, 0.42), (0.35, 0.55, 0.28), (0.65, 0.58, 0.3), (0.5, 0.36, 0.26), (0.42, 0.68, 0.22)
        ]
        for blob in blobs {
            let c = CGPoint(x: blob.0 * s, y: blob.1 * s)
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: blob.2 * s, options: [])
        }
        return ctx.makeImage() ?? fallback()
    }

    static func makeBlackHole(size: Int) -> CGImage {
        guard let ctx = context(width: size, height: size),
              let g = gradient([CGColor(red: 0, green: 0, blue: 0, alpha: 1),
                                CGColor(red: 0, green: 0, blue: 0, alpha: 1),
                                CGColor(red: 0.55, green: 0.3, blue: 1.0, alpha: 0.9),
                                CGColor(red: 1.0, green: 0.55, blue: 0.25, alpha: 0.5),
                                CGColor(red: 0.3, green: 0.2, blue: 0.9, alpha: 0)],
                               [0, 0.38, 0.46, 0.58, 1]) else { return fallback() }
        let c = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(size) / 2, options: [])
        return ctx.makeImage() ?? fallback()
    }

    /// A generic window silhouette used when no real snapshot exists
    /// (e.g. Screen Recording not granted yet).
    static func placeholderWindow(size: CGSize, dark: Bool) -> CGImage {
        let longest = max(size.width, size.height, 1)
        let factor = min(1, 1200 / longest)
        let w = max(Int(size.width * factor), 8)
        let h = max(Int(size.height * factor), 8)
        guard let ctx = context(width: w, height: h) else { return fallback() }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let radius = min(10 * factor, CGFloat(min(w, h)) / 2 - 0.5)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(path)
        ctx.clip()
        let base: CGFloat = dark ? 0.17 : 0.95
        ctx.setFillColor(CGColor(red: base, green: base, blue: base + 0.01, alpha: 1))
        ctx.fill(rect)
        let bar: CGFloat = 28 * factor
        let barShade: CGFloat = dark ? 0.22 : 0.89
        ctx.setFillColor(CGColor(red: barShade, green: barShade, blue: barShade, alpha: 1))
        ctx.fill(CGRect(x: 0, y: CGFloat(h) - bar, width: CGFloat(w), height: bar))
        let lights: [CGColor] = [CGColor(red: 1, green: 0.37, blue: 0.34, alpha: 1),
                                 CGColor(red: 1, green: 0.74, blue: 0.18, alpha: 1),
                                 CGColor(red: 0.16, green: 0.79, blue: 0.25, alpha: 1)]
        for (index, color) in lights.enumerated() {
            ctx.setFillColor(color)
            let d = 12 * factor
            let x = (12 + CGFloat(index) * 20) * factor
            ctx.fillEllipse(in: CGRect(x: x, y: CGFloat(h) - bar / 2 - d / 2, width: d, height: d))
        }
        let line: CGFloat = dark ? 0.3 : 0.84
        ctx.setFillColor(CGColor(red: line, green: line, blue: line, alpha: 1))
        var y = CGFloat(h) - bar - 30 * factor
        var row = 0
        while y > 20 * factor && row < 40 {
            let width = CGFloat(w) * (row % 3 == 2 ? 0.45 : 0.78)
            let lineRect = CGRect(x: 24 * factor, y: y, width: width, height: 9 * factor)
            ctx.addPath(CGPath(roundedRect: lineRect, cornerWidth: 4 * factor, cornerHeight: 4 * factor, transform: nil))
            ctx.fillPath()
            y -= 22 * factor
            row += 1
        }
        return ctx.makeImage() ?? fallback()
    }
}
