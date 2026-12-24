import SwiftUI

/// One parsed shape of a drawing, in 48 × 48 grid units.
struct ArtShape {
    let path: Path
    let top: Color
    /// Set for a gradient from the top of the shape to its bottom.
    let bottom: Color?
    /// Set for a line, nil for a fill.
    let line: CGFloat?
    let opacity: Double
}

/// Parses and caches the drawings in `WidgetArtData` and `SkyArtData`.
@MainActor
enum ArtLibrary {
    private static var widgets: [WidgetKind: [ArtShape]] = [:]
    private static var skies: [String: [ArtShape]] = [:]

    static func shapes(_ kind: WidgetKind) -> [ArtShape] {
        if let hit = widgets[kind] { return hit }
        let made = parse(WidgetArtData.all[kind] ?? "")
        widgets[kind] = made
        return made
    }

    static func sky(_ name: String) -> [ArtShape] {
        if let hit = skies[name] { return hit }
        let made = parse(SkyArtData.all[name] ?? "")
        skies[name] = made
        return made
    }

    static func parse(_ text: String) -> [ArtShape] {
        text.split(separator: "\n").compactMap { shape(String($0)) }
    }

    static func shape(_ line: String) -> ArtShape? {
        var parts = line.split(separator: " ").map(String.init)
        guard parts.count > 2 else { return nil }
        var turn: CGAffineTransform?
        if parts[0].hasPrefix("r") {
            let bits = parts[0].dropFirst().split(whereSeparator: { $0 == ":" || $0 == "," }).compactMap { Double(String($0)) }
            guard bits.count == 3 else { return nil }
            let x = CGFloat(bits[1])
            let y = CGFloat(bits[2])
            turn = CGAffineTransform(translationX: x, y: y).rotated(by: CGFloat(bits[0]) * .pi / 180).translatedBy(x: -x, y: -y)
            parts.removeFirst()
        }
        var paint = parts[0]
        var opacity = 1.0
        if let at = paint.firstIndex(of: "@") {
            opacity = (Double(String(paint[paint.index(after: at)...])) ?? 100) / 100
            paint = String(paint[..<at])
        }
        var width: CGFloat?
        if paint.hasPrefix("s"), let hash = paint.firstIndex(of: "#") {
            width = CGFloat(Double(String(paint[paint.index(after: paint.startIndex)..<hash])) ?? 1)
            paint = String(paint[hash...])
        }
        let colors = paint.split(separator: ">").map { RGB(hex: String($0)).color }
        guard let first = colors.first, var path = outline(parts[1], Array(parts.dropFirst(2))) else { return nil }
        if let turn = turn { path = path.applying(turn) }
        return ArtShape(path: path, top: first, bottom: colors.count > 1 ? colors[1] : nil, line: width, opacity: opacity)
    }

    private static func outline(_ command: String, _ rest: [String]) -> Path? {
        var path = Path()
        if command == "M" {
            var i = 0
            func point(_ k: Int) -> CGPoint? {
                guard i + k + 1 < rest.count, let x = Double(rest[i + k]), let y = Double(rest[i + k + 1]) else { return nil }
                return CGPoint(x: x, y: y)
            }
            while i < rest.count {
                let verb = rest[i]
                i += 1
                switch verb {
                case "M":
                    guard let p = point(0) else { return nil }
                    path.move(to: p)
                    i += 2
                case "L":
                    guard let p = point(0) else { return nil }
                    path.addLine(to: p)
                    i += 2
                case "Q":
                    guard let c = point(0), let p = point(2) else { return nil }
                    path.addQuadCurve(to: p, control: c)
                    i += 4
                case "C":
                    guard let a = point(0), let b = point(2), let p = point(4) else { return nil }
                    path.addCurve(to: p, control1: a, control2: b)
                    i += 6
                case "Z":
                    path.closeSubpath()
                default:
                    return nil
                }
            }
            return path
        }
        let n = rest.compactMap { Double($0).map { CGFloat($0) } }
        guard n.count == rest.count else { return nil }
        switch command {
        case "C" where n.count == 3:
            path.addEllipse(in: CGRect(x: n[0] - n[2], y: n[1] - n[2], width: n[2] * 2, height: n[2] * 2))
        case "E" where n.count == 4:
            path.addEllipse(in: CGRect(x: n[0] - n[2], y: n[1] - n[3], width: n[2] * 2, height: n[3] * 2))
        case "R" where n.count == 5:
            path.addRoundedRect(in: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), cornerSize: CGSize(width: n[4], height: n[4]), style: .continuous)
        case "A" where n.count == 5:
            for step in 0...40 {
                let a = (n[3] + (n[4] - n[3]) * CGFloat(step) / 40) * CGFloat.pi / 180
                let p = CGPoint(x: n[0] + n[2] * cos(a), y: n[1] + n[2] * sin(a))
                if step == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
        case "P" where n.count >= 6, "L" where n.count >= 4:
            path.move(to: CGPoint(x: n[0], y: n[1]))
            var i = 2
            while i + 1 < n.count {
                path.addLine(to: CGPoint(x: n[i], y: n[i + 1]))
                i += 2
            }
            if command == "P" { path.closeSubpath() }
        default:
            return nil
        }
        return path
    }
}

/// Draws parsed shapes at any size.
struct ArtCanvas: View {
    let shapes: [ArtShape]
    let side: CGFloat

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 48
            context.scaleBy(x: scale, y: scale)
            for shape in shapes {
                var layer = context
                layer.opacity = shape.opacity
                let shading: GraphicsContext.Shading
                if let bottom = shape.bottom {
                    let box = shape.path.boundingRect
                    shading = .linearGradient(Gradient(colors: [shape.top, bottom]), startPoint: CGPoint(x: box.midX, y: box.minY),
                                              endPoint: CGPoint(x: box.midX, y: box.maxY))
                } else {
                    shading = .color(shape.top)
                }
                if let width = shape.line {
                    layer.stroke(shape.path, with: shading, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                } else {
                    layer.fill(shape.path, with: shading)
                }
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// A widget's own full-colour drawing. It keeps its real colours on every look.
struct WidgetArt: View {
    let kind: WidgetKind
    let side: CGFloat

    var body: some View {
        // The Agents spider is made of pixels, not shapes.
        if kind == .agents { PetBubble(side: side) } else { ArtCanvas(shapes: ArtLibrary.shapes(kind), side: side) }
    }
}

// MARK: - Weather

/// Sun, moon, cloud and what falls out of it. Same format as the widget drawings.
enum SkyArtData {
    static let all: [String: String] = [
        "sun": """
        #FFE27A@35 C 24 24 21
        #FFE066>#FFA51F C 24 24 14.5
        """,
        "moon": """
        #FFF6D8@18 C 24 24 21
        #FFF6D8>#DCCB97 M M 27 8 C 17 8 9 15.5 9 24.5 C 9 33.5 17 40.5 26 40.5 C 33 40.5 38 37 40 31.5 C 30 34.5 21 28.5 21 20 C 21 15 23.5 11 27 8 Z
        """,
        "partSun": """
        #FFE27A@35 C 30 18 15
        #FFE066>#FFA51F C 30 18 10.5
        #FFFFFF>#C9DDF6 M M 13 41 C 4 41 3 29 12 28 C 13 18 27 17 29 26 C 39 24 43 41 32 41 Z
        """,
        "partMoon": """
        #FFF6D8>#DCCB97 M M 33 5 C 25 5 19 11 19 18 C 19 25 25 30 32 30 C 37 30 41 27.5 43 23.5 C 36 25.5 29.5 21 29.5 14.5 C 29.5 10.5 31 7.5 33 5 Z
        #F4F7FC>#AFC2DC M M 13 41 C 4 41 3 29 12 28 C 13 18 27 17 29 26 C 39 24 43 41 32 41 Z
        """,
        "cloud": """
        #C6D3E4 M M 22 27 C 21 14 41 12 41 25 C 48 27 46 37 38 37 L 24 37 Z
        #FFFFFF>#C3D2E6 M M 14 39 C 2 39 2 25 13 24.5 C 14 12 29 11 31 21 C 43 19 45 39 33 39 Z
        """,
        "fog": """
        #FFFFFF>#C3D2E6 M M 14 28 C 3 28 3 15 13 14.5 C 14 3 29 3 31 12 C 43 10 45 28 33 28 Z
        s3#B7C6DA L 9 34 37 34
        s3#B7C6DA L 14 41 41 41
        """,
        "rain": """
        #F0F5FC>#A3B8D4 M M 14 28 C 3 28 3 15 13 14.5 C 14 3 29 3 31 12 C 43 10 45 28 33 28 Z
        s3.2#5BB8FF L 15 33 13 38
        s3.2#5BB8FF L 24 33 21 42
        s3.2#5BB8FF L 33 33 31 38
        """,
        "snow": """
        #FFFFFF>#BCCDE4 M M 14 28 C 3 28 3 15 13 14.5 C 14 3 29 3 31 12 C 43 10 45 28 33 28 Z
        #A9D8FF C 14 35 2.3
        #A9D8FF C 24 41 2.3
        #A9D8FF C 33 34.5 2.3
        """,
        "storm": """
        #C9D3E2>#7486A3 M M 14 28 C 3 28 3 15 13 14.5 C 14 3 29 3 31 12 C 43 10 45 28 33 28 Z
        #FFE066>#FFA51F P 26 25 17 36 23 36 20 46 32 33 25.5 33 29 25
        """
    ]

    static func name(_ code: Int, day: Bool) -> String {
        switch code {
        case 0: return day ? "sun" : "moon"
        case 1, 2: return day ? "partSun" : "partMoon"
        case 45, 48: return "fog"
        case 51...67, 80...82: return "rain"
        case 71...77, 85, 86: return "snow"
        case 95...99: return "storm"
        default: return "cloud"
        }
    }
}

struct SkyArt: View {
    let code: Int
    let day: Bool
    let side: CGFloat

    var body: some View {
        ArtCanvas(shapes: ArtLibrary.sky(SkyArtData.name(code, day: day)), side: side)
    }
}

/// The sky behind the weather, dark enough on the left for white text.
struct SkyFill: View {
    let code: Int
    let day: Bool
    /// Dark enough all the way across, for tiles with text on the right too.
    var deep = false

    private var colors: (Int, Int) {
        if !day { return (0x141A45, 0x3D3F86) }
        switch code {
        case 0, 1, 2: return (0x1C64C8, deep ? 0x2A74D6 : 0x69B4FA)
        case 95...99: return (0x2F3A55, 0x5D6B8C)
        case 71...77, 85, 86: return (0x46658F, deep ? 0x56779F : 0x9DBBE0)
        default: return (0x3F5878, deep ? 0x567393 : 0x7F9BBD)
        }
    }

    var body: some View {
        let c = colors
        LinearGradient(stops: [
            Gradient.Stop(color: color(c.0), location: 0),
            Gradient.Stop(color: color(c.0), location: 0.3),
            Gradient.Stop(color: color(c.1), location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func color(_ v: Int) -> Color { HarborTheme.rgb((v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF) }
}
