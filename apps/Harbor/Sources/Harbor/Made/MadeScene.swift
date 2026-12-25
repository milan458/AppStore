import Foundation

// v1.20: works out what a made style looks like for the values it has right now. No SwiftUI here, so
// the same code draws the tile, checks the answer and can be tested on its own.

// MARK: - Outlines

/// A path. Written as one command for a simple shape, or as M/L/Q/C/Z steps:
/// `C x y r` circle · `E x y rx ry` · `R x y w h corner` · `A x y r from to` arc in degrees ·
/// `P x y x y …` closed · `L x y x y …` open · `M x y L x y Q cx cy x y C ax ay bx by x y Z`
struct MadeOutline: Equatable {
    enum Step: Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, CGPoint, CGPoint)
        case close
    }

    var steps: [Step] = []

    static func read(_ text: String) -> MadeOutline? {
        let marks = text.replacingOccurrences(of: ",", with: " ").split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
        guard let first = marks.first, marks.count <= 400 else { return nil }
        if first == "M" { return steps(marks) }
        var n: [Double] = []
        for mark in marks.dropFirst() {
            guard let v = Double(mark), v.isFinite, abs(v) < 5000 else { return nil }
            n.append(v)
        }
        switch first {
        case "C" where n.count == 3 && n[2] > 0: return ellipse(n[0], n[1], n[2], n[2])
        case "E" where n.count == 4 && n[2] > 0 && n[3] > 0: return ellipse(n[0], n[1], n[2], n[3])
        case "R" where (n.count == 4 || n.count == 5) && n[2] > 0 && n[3] > 0: return rect(n[0], n[1], n[2], n[3], n.count == 5 ? n[4] : 0)
        case "A" where n.count == 5 && n[2] > 0:
            let count = max(2, min(72, Int(abs(n[4] - n[3]) / 6) + 1))
            var out = MadeOutline()
            for i in 0...count {
                let a = (n[3] + (n[4] - n[3]) * Double(i) / Double(count)) * Double.pi / 180
                let p = CGPoint(x: n[0] + n[2] * cos(a), y: n[1] + n[2] * sin(a))
                out.steps.append(i == 0 ? .move(p) : .line(p))
            }
            return out
        case "P" where n.count >= 6 && n.count % 2 == 0, "L" where n.count >= 4 && n.count % 2 == 0:
            var out = MadeOutline()
            for i in stride(from: 0, to: n.count, by: 2) {
                let p = CGPoint(x: n[i], y: n[i + 1])
                out.steps.append(i == 0 ? .move(p) : .line(p))
            }
            if first == "P" { out.steps.append(.close) }
            return out
        default: return nil
        }
    }

    private static func steps(_ marks: [String]) -> MadeOutline? {
        var out = MadeOutline(), i = 0, at = CGPoint.zero, verb = ""
        func point(_ k: Int) -> CGPoint? {
            guard k + 1 < marks.count, let x = Double(marks[k]), let y = Double(marks[k + 1]), x.isFinite, y.isFinite, abs(x) < 5000, abs(y) < 5000 else { return nil }
            return CGPoint(x: x, y: y)
        }
        while i < marks.count {
            // A command may be left out when it repeats.
            if Double(marks[i]) == nil { verb = marks[i]; i += 1 } else if verb == "Z" || verb.isEmpty { return nil }
            switch verb {
            case "M", "L":
                guard let p = point(i) else { return nil }
                out.steps.append(verb == "M" ? .move(p) : .line(p))
                at = p
                i += 2
                if verb == "M" { verb = "L" }
            case "Q":
                guard let c = point(i), let p = point(i + 2) else { return nil }
                let a = CGPoint(x: at.x + (c.x - at.x) * 2 / 3, y: at.y + (c.y - at.y) * 2 / 3)
                let b = CGPoint(x: p.x + (c.x - p.x) * 2 / 3, y: p.y + (c.y - p.y) * 2 / 3)
                out.steps.append(.curve(a, b, p))
                at = p
                i += 4
            case "C":
                guard let a = point(i), let b = point(i + 2), let p = point(i + 4) else { return nil }
                out.steps.append(.curve(a, b, p))
                at = p
                i += 6
            case "Z": out.steps.append(.close)
            default: return nil
            }
        }
        return out.steps.count > 1 ? out : nil
    }

    static func ellipse(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double) -> MadeOutline {
        let k = 0.5523
        func p(_ a: Double, _ b: Double) -> CGPoint { CGPoint(x: x + a * rx, y: y + b * ry) }
        // Starts at the top and goes clockwise, so a traced ring fills the way a clock does.
        return MadeOutline(steps: [.move(p(0, -1)), .curve(p(k, -1), p(1, -k), p(1, 0)), .curve(p(1, k), p(k, 1), p(0, 1)),
                                   .curve(p(-k, 1), p(-1, k), p(-1, 0)), .curve(p(-1, -k), p(-k, -1), p(0, -1)), .close])
    }

    static func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ corner: Double = 0) -> MadeOutline {
        let r = max(0, min(corner, w / 2, h / 2)), k = r * 0.4477
        func p(_ a: Double, _ b: Double) -> CGPoint { CGPoint(x: x + a, y: y + b) }
        if r == 0 { return MadeOutline(steps: [.move(p(0, 0)), .line(p(w, 0)), .line(p(w, h)), .line(p(0, h)), .close]) }
        return MadeOutline(steps: [.move(p(r, 0)), .line(p(w - r, 0)), .curve(p(w - k, 0), p(w, k), p(w, r)), .line(p(w, h - r)), .curve(p(w, h - k), p(w - k, h), p(w - r, h)),
                                   .line(p(r, h)), .curve(p(k, h), p(0, h - k), p(0, h - r)), .line(p(0, r)), .curve(p(0, k), p(k, 0), p(r, 0)), .close])
    }

    func mapped(_ f: (CGPoint) -> CGPoint) -> MadeOutline {
        MadeOutline(steps: steps.map { step in
            switch step {
            case .move(let p): return .move(f(p))
            case .line(let p): return .line(f(p))
            case .curve(let a, let b, let p): return .curve(f(a), f(b), f(p))
            case .close: return .close
            }
        })
    }

    func moved(_ x: Double, _ y: Double) -> MadeOutline {
        x == 0 && y == 0 ? self : mapped { CGPoint(x: $0.x + x, y: $0.y + y) }
    }

    func turned(_ degrees: Double, about c: CGPoint) -> MadeOutline {
        degrees == 0 ? self : mapped { MadeOutline.turn($0, degrees, about: c) }
    }

    static func turn(_ p: CGPoint, _ degrees: Double, about c: CGPoint) -> CGPoint {
        let a = degrees * Double.pi / 180, x = p.x - c.x, y = p.y - c.y
        return CGPoint(x: c.x + x * cos(a) - y * sin(a), y: c.y + x * sin(a) + y * cos(a))
    }

    /// Straight pieces, close enough for measuring.
    var corners: [CGPoint] {
        var out: [CGPoint] = [], at = CGPoint.zero
        for step in steps {
            switch step {
            case .move(let p), .line(let p):
                out.append(p)
                at = p
            case .curve(let a, let b, let p):
                for i in 1...6 {
                    let t = Double(i) / 6, u = 1 - t
                    let x = u * u * u * at.x + 3 * u * u * t * a.x + 3 * u * t * t * b.x + t * t * t * p.x
                    let y = u * u * u * at.y + 3 * u * u * t * a.y + 3 * u * t * t * b.y + t * t * t * p.y
                    out.append(CGPoint(x: x, y: y))
                }
                at = p
            case .close: break
            }
        }
        return out
    }

    var bounds: CGRect {
        let c = corners
        guard let first = c.first else { return .zero }
        var a = first, b = first
        for p in c {
            a = CGPoint(x: min(a.x, p.x), y: min(a.y, p.y))
            b = CGPoint(x: max(b.x, p.x), y: max(b.y, p.y))
        }
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    func contains(_ p: CGPoint) -> Bool {
        let c = corners
        guard c.count > 2 else { return false }
        var inside = false, j = c.count - 1
        for i in 0..<c.count {
            if (c[i].y > p.y) != (c[j].y > p.y), p.x < (c[j].x - c[i].x) * (p.y - c[i].y) / (c[j].y - c[i].y) + c[i].x { inside.toggle() }
            j = i
        }
        return inside
    }
}

// MARK: - Colours

struct MadeColor: Equatable {
    var rgb: RGB
    var alpha = 1.0
}

/// The colours of the tile the style is drawn on.
struct MadePalette: Equatable {
    /// What is behind it.
    var surface: [RGB]
    var colors: [String: MadeColor]

    /// The palette for a style that brings its own background: words follow the background, the accent stays the dock's.
    func on(_ ground: [RGB]) -> MadePalette {
        let dark = RGB.prefersDarkText(ground), text = dark ? RGB.ink : RGB.white
        let back = ground[ground.count / 2]
        var c = colors
        c["text"] = MadeColor(rgb: text)
        c["soft"] = MadeColor(rgb: RGB.mix(text, back, 0.25).legible(on: ground, 4.5))
        c["faint"] = MadeColor(rgb: RGB.mix(text, back, 0.4).legible(on: ground, 3.2))
        c["track"] = MadeColor(rgb: text, alpha: dark ? 0.12 : 0.18)
        for name in ["accent", "ok", "warn", "danger"] {
            if let own = colors[name] { c[name] = MadeColor(rgb: own.rgb.legible(on: ground, 2.6), alpha: own.alpha) }
        }
        return MadePalette(surface: ground, colors: c)
    }

    func color(_ name: String) -> MadeColor {
        name.hasPrefix("#") ? MadeColor(rgb: RGB(hex: name)) : (colors[name] ?? colors["text"] ?? MadeColor(rgb: .white))
    }

    static let dark = MadePalette(surface: [RGB(hex: "#1C1E23")], colors: [
        "text": MadeColor(rgb: .white), "soft": MadeColor(rgb: RGB(hex: "#A9AEB8")), "faint": MadeColor(rgb: RGB(hex: "#7F8590")), "accent": MadeColor(rgb: RGB(hex: "#4FC3F7")),
        "track": MadeColor(rgb: .white, alpha: 0.12), "ok": MadeColor(rgb: RGB(hex: "#4CD787")), "warn": MadeColor(rgb: RGB(hex: "#FFB454")), "danger": MadeColor(rgb: RGB(hex: "#FF6B62"))])
    static let light = MadePalette(surface: [RGB(hex: "#F4F1EA")], colors: [
        "text": MadeColor(rgb: RGB(hex: "#1B1D22")), "soft": MadeColor(rgb: RGB(hex: "#5A5F69")), "faint": MadeColor(rgb: RGB(hex: "#7C818A")), "accent": MadeColor(rgb: RGB(hex: "#0B6E99")),
        "track": MadeColor(rgb: .ink, alpha: 0.12), "ok": MadeColor(rgb: RGB(hex: "#1E7A46")), "warn": MadeColor(rgb: RGB(hex: "#9A5A06")), "danger": MadeColor(rgb: RGB(hex: "#B42318"))])
}

// MARK: - The drawing

struct MadeWords: Equatable {
    var text: String
    var at: CGPoint
    var size: Double
    var weight = "semibold"
    var font = ""
    /// left, center or right of `at`.
    var align = "center"
    /// Widest it may get. Longer text is made smaller, down to `least`, then cut.
    var fit: Double
    var color: MadeColor
    /// Put behind the letters where the background has no single tone.
    var halo: MadeColor?

    /// A guess at the width, good enough for laying out and checking.
    var width: Double { MadeWords.width(text, size: size, weight: weight, font: font) }

    static func width(_ text: String, size: Double, weight: String, font: String) -> Double {
        if font == "mono" { return Double(text.count) * size * 0.62 }
        var sum = 0.0
        for c in text {
            switch c {
            case " ", ".", ",", ":", ";", "'", "’", "|", "!", "i", "l", "j", "I": sum += 0.28
            case "f", "t", "r", "°", "/", "(", ")", "-": sum += 0.38
            case "m", "w", "M", "W", "%": sum += 0.86
            default: sum += c.isUppercase ? 0.68 : (c.isNumber ? 0.62 : 0.55)
            }
        }
        return sum * size * (["bold", "heavy"].contains(weight) ? 1.05 : 1)
    }

    /// How far it may shrink: not below 12, and never to less than two thirds of a bigger size.
    var least: Double { min(1, max(0.62, 12 / size)) }

    /// Its scale, and the text that fits, given how wide a text gets at full size.
    func fitted(_ measure: (String) -> Double) -> (text: String, scale: Double) {
        let full = measure(text)
        guard full > fit else { return (text, 1) }
        if fit / full >= least { return (text, fit / full) }
        var cut = text
        while cut.count > 1, measure(cut + "…") * least > fit { cut.removeLast() }
        return (cut.trimmingCharacters(in: .whitespaces) + "…", least)
    }

    /// The room it takes, after being made to fit.
    var box: CGRect {
        let w = min(width, fit), h = size * min(1, max(least, fit / max(1, width))) * 0.74
        return CGRect(x: align == "left" ? at.x : (align == "right" ? at.x - w : at.x - w / 2), y: at.y - h / 2, width: w, height: h)
    }
}

struct MadePiece: Equatable {
    enum What: Equatable {
        case fill(MadeOutline, [MadeColor])
        /// `trace` is how much of the line is drawn, from its start.
        case line(MadeOutline, MadeColor, width: Double, trace: Double)
        case words(MadeWords)
        case icon(String, at: CGPoint, size: Double, MadeColor)
        case picture(String, CGRect, corner: Double)
    }

    var what: What
    var clips: [MadeOutline] = []
    var opacity = 1.0
}

struct MadeScene {
    var ground: [RGB]?
    var pieces: [MadePiece] = []
    /// Has water in it, so it is drawn again and again.
    var moves = false

    /// `time` moves the water. `grounded` is false on a tile without a background.
    static func make(_ drawing: MadeDrawing, width: Double, values: MadeValues, palette: MadePalette, time: Double = 0, grounded: Bool = true) -> MadeScene {
        var maker = Maker(width: width, values: values, palette: palette, time: time)
        if grounded, let colors = drawing.ground?.colors.map({ RGB(hex: $0) }), !colors.isEmpty {
            maker.palette = palette.on(colors)
            maker.scene.ground = colors
        }
        for layer in drawing.layers where maker.scene.pieces.count < MadeReader.maxPieces { maker.add(layer) }
        return maker.scene
    }

    private struct Maker {
        let width: Double
        let values: MadeValues
        var palette: MadePalette
        let time: Double
        var scene = MadeScene()

        init(width: Double, values: MadeValues, palette: MadePalette, time: Double) {
            self.width = width
            self.values = values
            self.palette = palette
            self.time = time
        }

        func part(_ name: String?) -> Double {
            guard let name = name, let v = values.parts[name], v.isFinite else { return 0 }
            return min(1, max(0, v))
        }

        mutating func add(_ layer: MadeLayer) {
            if let show = layer.show {
                let v = part(show.by)
                if let above = show.above, v <= above { return }
                if let below = show.below, v >= below { return }
            }
            let copies = layer.copies ?? MadeCopies(count: 1)
            let lit = copies.by.map { Int((part($0) * Double(copies.count)).rounded()) } ?? copies.count
            for i in 0..<copies.count where scene.pieces.count < MadeReader.maxPieces { add(layer, copy: i, of: copies, lit: i < lit) }
        }

        /// Where one point or outline of the layer ends up.
        private func place(_ layer: MadeLayer, copy i: Int, of copies: MadeCopies) -> (CGPoint) -> CGPoint {
            let center = layer.about.map { CGPoint(x: $0[0], y: $0[1]) } ?? CGPoint(x: width / 2, y: 50)
            var turn = (layer.turn ?? 0) + (copies.turn ?? 0) * Double(i)
            if let spin = layer.spin { turn += (spin.from ?? 0) + ((spin.to ?? 360) - (spin.from ?? 0)) * part(spin.by) }
            var x = (copies.x ?? 0) * Double(i), y = (copies.y ?? 0) * Double(i)
            if let move = layer.move {
                x += (move.x ?? 0) * part(move.by)
                y += (move.y ?? 0) * part(move.by)
            }
            return { p in
                let q = turn == 0 ? p : MadeOutline.turn(p, turn, about: center)
                return CGPoint(x: q.x + x, y: q.y + y)
            }
        }

        private mutating func add(_ layer: MadeLayer, copy i: Int, of copies: MadeCopies, lit: Bool) {
            let place = self.place(layer, copy: i, of: copies)
            var piece = MadePiece(what: .picture("", .zero, corner: 0), opacity: layer.opacity ?? 1)
            if let inside = layer.inside.flatMap(MadeOutline.read) { piece.clips.append(inside) }

            func colors(_ paint: MadePaint?) -> [MadeColor] { (lit ? paint : (copies.rest ?? MadePaint(["track"])))?.colors.map { palette.color($0) } ?? [] }

            switch layer.draw {
            case "shape":
                guard let plain = layer.path.flatMap(MadeOutline.read) else { return }
                let outline = plain.mapped(place)
                if let grow = layer.grow {
                    let b = outline.bounds, v = part(grow.by), m = 40.0
                    switch grow.side ?? "up" {
                    case "right": piece.clips.append(.rect(b.minX - m, b.minY - m, b.width * v + m, b.height + 2 * m))
                    case "left": piece.clips.append(.rect(b.maxX - b.width * v, b.minY - m, b.width * v + m, b.height + 2 * m))
                    case "down": piece.clips.append(.rect(b.minX - m, b.minY - m, b.width + 2 * m, b.height * v + m))
                    default: piece.clips.append(.rect(b.minX - m, b.maxY - b.height * v, b.width + 2 * m, b.height * v + m))
                    }
                    if v <= 0.002 { return }
                }
                if let fill = layer.fill {
                    piece.what = .fill(outline, colors(fill))
                    scene.pieces.append(piece)
                }
                if let line = layer.line, let color = colors(line).first {
                    let trace = layer.trace.map { part($0.by) } ?? 1
                    if trace > 0.002 {
                        piece.what = .line(outline, color, width: layer.width ?? 3, trace: trace)
                        scene.pieces.append(piece)
                    }
                }
            case "water":
                guard let held = layer.path.flatMap(MadeOutline.read)?.mapped(place) else { return }
                water(held, level: part(layer.by), colors: colors(layer.fill ?? MadePaint(["accent"])), piece)
            case "chart":
                guard let b = layer.box, let name = layer.by, let all = values.series[name] else { return }
                chart(all, in: CGRect(x: b[0], y: b[1], width: b[2], height: b[3]), layer, piece)
            case "picture":
                guard let b = layer.box, let name = layer.by else { return }
                piece.what = .picture(name, CGRect(x: b[0], y: b[1], width: b[2], height: b[3]), corner: b.count > 4 ? max(0, b[4]) : 0)
                scene.pieces.append(piece)
            default: words(layer, place, lit ? layer.fill : copies.rest, piece)
            }
        }

        private mutating func water(_ held: MadeOutline, level: Double, colors: [MadeColor], _ base: MadePiece) {
            guard level > 0.004, !colors.isEmpty else { return }
            let b = held.bounds, top = b.maxY - b.height * level
            // Calm when nearly empty or full, so it never spills over the edge.
            let swell = min(2.6, b.height * 0.05) * min(1, level * 6) * min(1, (1 - level) * 6 + 0.15)
            func surface(_ phase: Double, _ speed: Double, _ lift: Double) -> [CGPoint] {
                (0...24).map { i in
                    let x = b.minX + b.width * Double(i) / 24
                    let a = x / 19 + phase + time * speed
                    return CGPoint(x: x, y: top - lift + swell * (sin(a) + 0.35 * sin(a * 2.3 + 1)))
                }
            }
            func body(_ line: [CGPoint]) -> MadeOutline {
                var steps: [MadeOutline.Step] = [.move(CGPoint(x: b.minX, y: b.maxY + 1))]
                steps += line.map { .line($0) }
                steps += [.line(CGPoint(x: b.maxX, y: b.maxY + 1)), .close]
                return MadeOutline(steps: steps)
            }
            var piece = base
            piece.clips.append(held)
            let front = surface(0, 1.5, 0)
            piece.what = .fill(body(surface(2.1, -1.1, swell * 1.1)), [MadeColor(rgb: colors[0].rgb, alpha: colors[0].alpha * 0.4)])
            scene.pieces.append(piece)
            piece.what = .fill(body(front), colors)
            scene.pieces.append(piece)
            var crest = MadeOutline()
            crest.steps = front.enumerated().map { $0.offset == 0 ? .move($0.element) : .line($0.element) }
            piece.what = .line(crest, MadeColor(rgb: RGB.mix(colors[0].rgb, .white, 0.6), alpha: 0.75), width: 1.6, trace: 1)
            scene.pieces.append(piece)
            scene.moves = true
        }

        private mutating func chart(_ all: [Double], in box: CGRect, _ layer: MadeLayer, _ base: MadePiece) {
            let list = Array(all.filter { $0.isFinite }.suffix(40))
            guard list.count > 1 else { return }
            // 0 to 1 values keep their scale; rates are drawn against their own peak.
            let peak = max(list.max() ?? 1, (list.max() ?? 1) <= 1 ? 1 : 0.001)
            let points = list.enumerated().map { i, v in
                CGPoint(x: box.minX + box.width * Double(i) / Double(list.count - 1), y: box.maxY - box.height * max(0, v) / peak)
            }
            var piece = base
            if let fill = layer.fill {
                var steps: [MadeOutline.Step] = [.move(CGPoint(x: box.minX, y: box.maxY))]
                steps += points.map { .line($0) }
                steps += [.line(CGPoint(x: box.maxX, y: box.maxY)), .close]
                piece.what = .fill(MadeOutline(steps: steps), fill.colors.map { palette.color($0) })
                scene.pieces.append(piece)
            }
            if let line = layer.line ?? (layer.fill == nil ? MadePaint(["accent"]) : nil) {
                piece.what = .line(MadeOutline(steps: points.enumerated().map { $0.offset == 0 ? .move($0.element) : .line($0.element) }),
                                   palette.color(line.colors[0]), width: layer.width ?? 2.5, trace: 1)
                scene.pieces.append(piece)
            }
        }

        private mutating func words(_ layer: MadeLayer, _ place: (CGPoint) -> CGPoint, _ paint: MadePaint?, _ base: MadePiece) {
            guard let pattern = layer.text, let x = layer.x, let y = layer.y, let size = layer.size else { return }
            let text = MadeText.fill(pattern, values.texts).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            let at = place(CGPoint(x: x, y: y)), own = palette.color(paint?.colors.first ?? "text")
            var piece = base
            if layer.draw == "icon" {
                let half = size * 0.45
                let under = surfaces(CGRect(x: at.x - half, y: at.y - half, width: half * 2, height: half * 2))
                piece.what = .icon(text, at: at, size: size, MadeColor(rgb: own.rgb.legible(on: under, 3), alpha: own.alpha))
                scene.pieces.append(piece)
                return
            }
            let align = ["left", "right"].contains(layer.align ?? "") ? layer.align! : "center"
            // Never past the edge of the tile, whatever was asked for.
            let room = align == "left" ? width - 5 - at.x : (align == "right" ? at.x - 5 : 2 * min(at.x - 5, width - 5 - at.x))
            var words = MadeWords(text: text, at: at, size: size, weight: layer.weight ?? "semibold", font: layer.font ?? "", align: align,
                                  fit: max(10, min(layer.fit ?? 1000, room)), color: own)
            let under = surfaces(words.box), wanted = paint?.colors.first == "faint" ? 3.2 : 4.5
            words.color.rgb = own.rgb.legible(on: under, wanted)
            if (under.map { RGB.contrast(words.color.rgb, $0) }.min() ?? 21) < 3.2 {
                words.halo = MadeColor(rgb: RGB.prefersDarkText([words.color.rgb]) ? .ink : .white, alpha: 0.7)
            }
            // Faded words stay readable.
            piece.opacity = max(0.7, piece.opacity)
            piece.what = .words(words)
            scene.pieces.append(piece)
        }

        /// The colours under a box: what the words on it have to stand out from.
        private func surfaces(_ box: CGRect) -> [RGB] {
            let points = [CGPoint(x: box.midX, y: box.midY), CGPoint(x: box.minX + 1, y: box.midY), CGPoint(x: box.maxX - 1, y: box.midY),
                          CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.midX, y: box.maxY)]
            var out: [RGB] = []
            for p in points {
                var here = palette.surface
                for piece in scene.pieces where piece.opacity > 0.02 && piece.clips.allSatisfy({ $0.contains(p) }) {
                    var paint: [MadeColor] = []
                    if case .fill(let outline, let colors) = piece.what, outline.contains(p) {
                        let b = outline.bounds, t = b.height > 0 ? min(1, max(0, (p.y - b.minY) / b.height)) : 0
                        if let a = colors.first, let z = colors.last { paint = [MadeColor(rgb: RGB.mix(a.rgb, z.rgb, t), alpha: a.alpha)] }
                    } else if case .picture(_, let rect, _) = piece.what, rect.contains(p) {
                        // Any picture at all may be there.
                        paint = [MadeColor(rgb: RGB(hex: "#101114")), MadeColor(rgb: RGB(hex: "#F2F2F2"))]
                    }
                    guard !paint.isEmpty else { continue }
                    let below = here
                    here = paint.flatMap { c in c.alpha * piece.opacity > 0.96 ? [c.rgb] : below.map { RGB.mix($0, c.rgb, c.alpha * piece.opacity) } }
                    if here.count > 8 { here = Array(here.prefix(8)) }
                }
                for c in here where !out.contains(c) { out.append(c) }
            }
            return out
        }
    }
}

// MARK: - Looking it over

/// What a person would notice at a glance, measured, so that Claude can put it right.
enum MadeCheck {
    static func isLive(_ layer: MadeLayer) -> Bool {
        if layer.spin != nil || layer.grow != nil || layer.trace != nil || layer.move != nil || layer.show != nil || layer.copies?.by != nil { return true }
        if ["water", "chart", "picture"].contains(layer.draw) { return true }
        return layer.text.map { !MadeText.names(in: $0).isEmpty } ?? false
    }

    static func pieces(_ drawing: MadeDrawing) -> Int { drawing.layers.reduce(0) { $0 + ($1.copies?.count ?? 1) } }

    static func notes(_ drawing: MadeDrawing, width: Double, shelf: MadeShelf) -> [String] {
        var notes: [String] = []
        func add(_ note: String) { if !notes.contains(note) { notes.append(note) } }
        for long in [false, true] {
            let scene = MadeScene.make(drawing, width: width, values: shelf.sample(long: long), palette: .dark)
            var words: [MadeWords] = []
            for piece in scene.pieces {
                switch piece.what {
                case .words(let w):
                    let fitted = w.fitted { MadeWords.width($0, size: w.size, weight: w.weight, font: w.font) }
                    // A long title may be cut; a number or a time may not.
                    if fitted.text != w.text, !long || w.text.count <= 8 { add("there is no room for \"\(w.text)\", which is \(Int(w.width)) wide at that size.") }
                    let shown = w.size * fitted.scale
                    if shown < 12, fitted.text == w.text { add("\"\(w.text)\" is only \(Int(shown)) high, too small to read; use at least 13, with room for \(Int(MadeWords.width(w.text, size: 13, weight: w.weight, font: w.font))) wide.") }
                    if w.box.minY < 3 || w.box.maxY > 97 || w.box.minX < 2 || w.box.maxX > width - 2 { add("\"\(w.text)\" runs off the tile.") }
                    for other in words {
                        let shared = other.box.intersection(w.box)
                        if !shared.isNull, shared.width > 3, shared.height > 3 { add("\"\(w.text)\" is on top of \"\(other.text)\".") }
                    }
                    words.append(w)
                case .icon(let name, let at, let size, _):
                    if at.x < 4 || at.x > width - 4 || at.y < 4 || at.y > 96 { add("the icon \(name) is off the tile.") }
                    for other in words where other.box.contains(at) && size > 6 { add("the icon \(name) is on top of \"\(other.text)\".") }
                default: break
                }
            }
        }
        return Array(notes.prefix(12))
    }
}
