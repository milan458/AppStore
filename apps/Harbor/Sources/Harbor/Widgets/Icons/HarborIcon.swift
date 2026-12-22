import AppKit
import SwiftUI

/// One parsed shape of an icon, in 24 × 24 grid units.
struct HarborIconShape {
    enum Layer { case line, softLine, soft, solid }
    let layer: Layer
    let path: Path
}

/// Parses and caches `HarborIconData`.
@MainActor
enum HarborIcons {
    static let grid: CGFloat = 24
    private static var cache: [WidgetKind: [HarborIconShape]] = [:]

    static func shapes(for kind: WidgetKind) -> [HarborIconShape] {
        if let hit = cache[kind] { return hit }
        let text = HarborIconData.all[kind] ?? "+R 4 4 16 16 4"
        let parsed = text.split(separator: ";").compactMap { parse(String($0)) }
        cache[kind] = parsed
        return parsed
    }

    private static func parse(_ raw: String) -> HarborIconShape? {
        var text = raw
        var layer = HarborIconShape.Layer.line
        let mark: Character = text.first ?? " "
        switch mark {
        case "+": layer = .softLine; text.removeFirst()
        case "~": layer = .soft; text.removeFirst()
        case "*": layer = .solid; text.removeFirst()
        default: break
        }
        let parts = text.split(separator: " ")
        guard let command = parts.first else { return nil }
        let n: [CGFloat] = parts.dropFirst().compactMap { Double(String($0)).map { CGFloat($0) } }
        var path = Path()
        switch command {
        case "L", "P":
            guard n.count >= 4 else { return nil }
            path.move(to: CGPoint(x: n[0], y: n[1]))
            var i = 2
            while i + 1 < n.count {
                path.addLine(to: CGPoint(x: n[i], y: n[i + 1]))
                i += 2
            }
            if command == "P" { path.closeSubpath() }
        case "C":
            guard n.count == 3 else { return nil }
            path.addEllipse(in: CGRect(x: n[0] - n[2], y: n[1] - n[2], width: n[2] * 2, height: n[2] * 2))
        case "R":
            guard n.count == 5 else { return nil }
            path.addRoundedRect(in: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]),
                                cornerSize: CGSize(width: n[4], height: n[4]), style: .continuous)
        case "A":
            // Sampled, so the direction does not depend on the drawing context's orientation.
            guard n.count == 5 else { return nil }
            for step in 0...40 {
                let a = (n[3] + (n[4] - n[3]) * CGFloat(step) / 40) * CGFloat.pi / 180
                let p = CGPoint(x: n[0] + n[2] * cos(a), y: n[1] + n[2] * sin(a))
                if step == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
        case "B", "Z":
            guard n.count >= 8 else { return nil }
            path.move(to: CGPoint(x: n[0], y: n[1]))
            var i = 2
            while i + 5 < n.count {
                path.addCurve(to: CGPoint(x: n[i + 4], y: n[i + 5]),
                              control1: CGPoint(x: n[i], y: n[i + 1]),
                              control2: CGPoint(x: n[i + 2], y: n[i + 3]))
                i += 6
            }
            if command == "Z" { path.closeSubpath() }
        default:
            return nil
        }
        return HarborIconShape(layer: layer, path: path)
    }

    /// Template image for native menus, which cannot host a SwiftUI canvas.
    static func menuImage(_ kind: WidgetKind, side: CGFloat = 16) -> NSImage {
        let shapes = self.shapes(for: kind)
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.scaleBy(x: side / 24, y: side / 24)
            cg.setLineWidth(1.8)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            for shape in shapes {
                let path = shape.path.cgPath
                if shape.layer == .soft || shape.layer == .softLine {
                    cg.setFillColor(CGColor(gray: 0, alpha: 0.22))
                    cg.addPath(path)
                    cg.fillPath()
                }
                if shape.layer == .solid {
                    cg.setFillColor(CGColor(gray: 0, alpha: 1))
                    cg.addPath(path)
                    cg.fillPath()
                }
                if shape.layer == .line || shape.layer == .softLine {
                    cg.setStrokeColor(CGColor(gray: 0, alpha: 1))
                    cg.addPath(path)
                    cg.strokePath()
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// A widget's icon in the current foreground colour. The theme sets the line weight.
struct HarborIcon: View {
    let kind: WidgetKind
    let side: CGFloat
    @Environment(\.tileInk) private var ink

    var body: some View {
        let shapes = HarborIcons.shapes(for: kind)
        let line: CGFloat = ink.symbolWeight == .light ? 1.4 : 1.75
        Canvas { context, size in
            let scale = min(size.width, size.height) / 24
            context.scaleBy(x: scale, y: scale)
            var soft = context
            soft.opacity = 0.22
            let stroke = StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round)
            for shape in shapes {
                switch shape.layer {
                case .soft:
                    soft.fill(shape.path, with: .foreground)
                case .softLine:
                    soft.fill(shape.path, with: .foreground)
                    context.stroke(shape.path, with: .foreground, style: stroke)
                case .line:
                    context.stroke(shape.path, with: .foreground, style: stroke)
                case .solid:
                    context.fill(shape.path, with: .foreground)
                }
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
