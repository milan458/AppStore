import Foundation

// v1.20 styles made to order. A made style is a list of shapes, words and live values: data that is
// read, checked and drawn by LagoonDock. Nothing in it is ever run, opened or fetched.

/// One or two colours: a name from the dock's look ("text", "accent"…) or "#RRGGBB".
struct MadePaint: Codable, Equatable {
    var colors: [String]

    init(_ colors: [String]) { self.colors = colors }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let one = try? c.decode(String.self) { colors = [one] } else { colors = try c.decode([String].self) }
        colors = Array(colors.prefix(2))
        guard !colors.isEmpty, colors.allSatisfy({ MadePaint.isColor($0) }) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown colour \(colors.joined(separator: ", "))")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if colors.count == 1 { try c.encode(colors[0]) } else { try c.encode(colors) }
    }

    static let names = ["text", "soft", "faint", "accent", "track", "ok", "warn", "danger"]

    static func isColor(_ text: String) -> Bool { names.contains(text) || isHex(text) }

    static func isHex(_ text: String) -> Bool {
        text.count == 7 && text.hasPrefix("#") && text.dropFirst().allSatisfy { $0.isHexDigit && $0.isASCII }
    }
}

/// Ties part of a layer to a live value that runs from 0 to 1.
struct MadeLink: Codable, Equatable {
    var by: String
    var from: Double?
    var to: Double?
    var x: Double?
    var y: Double?
    var side: String?
    var above: Double?
    var below: Double?
}

/// Draws a layer several times, each a step further.
struct MadeCopies: Codable, Equatable {
    var count: Int
    var x: Double?
    var y: Double?
    var turn: Double?
    /// The value that decides how many are lit. The others are painted with `rest`.
    var by: String?
    var rest: MadePaint?
}

struct MadeLayer: Codable, Equatable {
    /// shape, text, icon, water, chart or picture.
    var draw: String
    var path: String?
    /// Another outline that cuts this layer off.
    var inside: String?
    var box: [Double]?
    var fill: MadePaint?
    var line: MadePaint?
    var width: Double?
    var opacity: Double?
    var turn: Double?
    var about: [Double]?
    var by: String?

    var text: String?
    var x: Double?
    var y: Double?
    var size: Double?
    var weight: String?
    var font: String?
    var align: String?
    var fit: Double?

    var spin: MadeLink?
    var grow: MadeLink?
    var trace: MadeLink?
    var move: MadeLink?
    var show: MadeLink?
    var copies: MadeCopies?

    static let kinds = ["shape", "text", "icon", "water", "chart", "picture"]
}

struct MadeDrawing: Codable, Equatable {
    /// The style's own background. Without one it is drawn on the dock's tile, whatever that is.
    var ground: MadePaint?
    var layers: [MadeLayer]
}

struct MadeStyle: Codable, Equatable, Identifiable {
    var id: String
    /// The widget it is for (`WidgetKind.rawValue`).
    var widget: String
    var name: String
    /// What was asked for.
    var ask: String
    var made: Date
    /// By size: small, medium, wide.
    var drawings: [String: MadeDrawing]

    static let sizes = ["small", "medium", "wide"]
    static func newID() -> String { "made-" + UUID().uuidString.prefix(8).lowercased() }
}

/// What a widget can show right now.
struct MadeValues: Equatable {
    var texts: [String: String] = [:]
    /// 0 to 1.
    var parts: [String: Double] = [:]
    var series: [String: [Double]] = [:]
}

/// The canvas is 100 high. Its width depends on how many tiles the widget spans.
enum MadeCanvas {
    static let height = 100.0
    static func width(span: Int) -> Double { 100.0 * Double(span) + 10.0 * Double(span - 1) }
}

// MARK: - Reading an answer

/// Turns an answer into a style, leaving out anything that isn't allowed.
struct MadeReader {
    var style: MadeStyle?
    /// What was left out or looks wrong, in words Claude can act on.
    var notes: [String] = []

    static let maxLayers = 40
    static let maxPieces = 400
    static let maxAnswer = 200_000

    /// `spans` is the number of tiles at small, medium and wide.
    static func read(_ answer: String, widget: String, spans: [Int], ask: String, id: String = MadeStyle.newID()) -> MadeReader {
        var out = MadeReader()
        guard answer.utf8.count <= maxAnswer, let body = object(in: answer) else {
            out.notes.append("The answer was not one JSON object.")
            return out
        }
        guard let shelf = MadeCatalog.shelf(widget) else {
            out.notes.append("This widget has no values to show.")
            return out
        }
        var drawings: [String: MadeDrawing] = [:]
        for (i, size) in MadeStyle.sizes.enumerated() {
            guard let raw = body[size] as? [String: Any] else {
                out.notes.append("\(size): missing.")
                continue
            }
            if let drawing = out.drawing(raw, size: size, shelf: shelf) {
                drawings[size] = drawing
                out.notes += MadeCheck.notes(drawing, width: MadeCanvas.width(span: spans[i]), shelf: shelf).map { "\(size): \($0)" }
            }
        }
        // A dock can always fall back to the small drawing, so that one has to be there.
        guard drawings["small"] != nil else { return out }
        out.style = MadeStyle(id: id, widget: widget, name: name(body["name"] as? String), ask: String(ask.prefix(1000)), made: Date(), drawings: drawings)
        return out
    }

    static func name(_ text: String?) -> String {
        let line = (text ?? "").components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let clean = String(line.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map(Character.init))
        return clean.isEmpty ? "My Style" : String(clean.prefix(24))
    }

    /// The first complete { … } in the text: answers sometimes come with a sentence around them.
    static func object(in text: String) -> [String: Any]? {
        let bytes = Array(text.utf8)
        guard let start = bytes.firstIndex(of: 0x7B) else { return nil }
        var depth = 0, quoted = false, escaped = false
        for i in start..<bytes.count {
            let b = bytes[i]
            if quoted {
                if escaped { escaped = false } else if b == 0x5C { escaped = true } else if b == 0x22 { quoted = false }
                continue
            }
            if b == 0x22 { quoted = true }
            if b == 0x7B { depth += 1 }
            if b == 0x7D {
                depth -= 1
                if depth == 0 { return (try? JSONSerialization.jsonObject(with: Data(bytes[start...i]))) as? [String: Any] }
            }
        }
        return nil
    }

    private mutating func drawing(_ raw: [String: Any], size: String, shelf: MadeShelf) -> MadeDrawing? {
        guard let list = raw["layers"] as? [Any] else {
            notes.append("\(size): no layers.")
            return nil
        }
        if list.count > MadeReader.maxLayers { notes.append("\(size): more than \(MadeReader.maxLayers) layers; the rest were left out.") }
        var layers: [MadeLayer] = []
        for (i, item) in list.prefix(MadeReader.maxLayers).enumerated() {
            do {
                layers.append(try MadeReader.layer(item, shelf: shelf))
            } catch let problem as MadeProblem {
                notes.append("\(size) layer \(i + 1): \(problem.text)")
            } catch DecodingError.keyNotFound(let key, _) {
                notes.append("\(size) layer \(i + 1): \"\(key.stringValue)\" is missing.")
            } catch DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context), DecodingError.dataCorrupted(let context) {
                let where_ = context.codingPath.map { $0.stringValue }.joined(separator: ".")
                notes.append("\(size) layer \(i + 1): \"\(where_)\" can't be read. \(String(context.debugDescription.prefix(120)))")
            } catch {
                notes.append("\(size) layer \(i + 1): can't be read.")
            }
        }
        var ground: MadePaint?
        if let raw = raw["ground"], !(raw is NSNull) {
            ground = (raw as? String).map { [$0] }.map(MadePaint.init) ?? (raw as? [String]).map { MadePaint(Array($0.prefix(2))) }
            // A ground named after the look would be painted over itself.
            if ground.map({ $0.colors.isEmpty || !$0.colors.allSatisfy(MadePaint.isHex) }) ?? true {
                notes.append("\(size): \"ground\" must be one or two #RRGGBB colours.")
                ground = nil
            }
        }
        var drawing = MadeDrawing(ground: ground, layers: layers)
        while MadeCheck.pieces(drawing) > MadeReader.maxPieces, !drawing.layers.isEmpty { drawing.layers.removeLast() }
        guard !drawing.layers.isEmpty else {
            notes.append("\(size): nothing left to draw.")
            return nil
        }
        guard drawing.layers.contains(where: { MadeCheck.isLive($0) }) else {
            notes.append("\(size): shows no live value, so it would never change.")
            return nil
        }
        return drawing
    }

    static func layer(_ item: Any, shelf: MadeShelf) throws -> MadeLayer {
        guard let raw = item as? [String: Any] else { throw MadeProblem("is not an object.") }
        var layer = try JSONDecoder().decode(MadeLayer.self, from: JSONSerialization.data(withJSONObject: raw))
        guard MadeLayer.kinds.contains(layer.draw) else { throw MadeProblem("\"draw\" can't be \"\(layer.draw.prefix(20))\".") }

        func number(_ value: Double?, _ low: Double, _ high: Double) -> Double? { value.map { $0.isFinite ? min(high, max(low, $0)) : low } }
        layer.width = number(layer.width, 0, 60)
        layer.opacity = number(layer.opacity, 0, 1)
        layer.turn = number(layer.turn, -3600, 3600)
        layer.x = number(layer.x, -500, 1000)
        layer.y = number(layer.y, -500, 1000)
        layer.size = number(layer.size, 4, 140)
        layer.fit = number(layer.fit, 5, 1000)
        if let about = layer.about {
            guard about.count == 2, about.allSatisfy({ $0.isFinite && abs($0) < 2000 }) else { throw MadeProblem("\"about\" must be [x, y].") }
        }
        if let box = layer.box {
            guard box.count == 4 || box.count == 5, box.allSatisfy({ $0.isFinite && abs($0) < 2000 }), box[2] > 0, box[3] > 0 else { throw MadeProblem("\"box\" must be [x, y, width, height].") }
        }
        if let path = layer.path {
            guard path.count <= 900, MadeOutline.read(path) != nil else { throw MadeProblem("the path can't be read: \(path.prefix(60))") }
        }
        if let inside = layer.inside {
            guard inside.count <= 900, MadeOutline.read(inside) != nil else { throw MadeProblem("\"inside\" can't be read: \(inside.prefix(60))") }
        }
        for link in [layer.spin, layer.grow, layer.trace, layer.move, layer.show] {
            guard let link = link else { continue }
            guard shelf.parts.contains(where: { $0.name == link.by }) else { throw MadeProblem("there is no 0 to 1 value called \"\(link.by.prefix(30))\".") }
            for n in [link.from, link.to, link.x, link.y, link.above, link.below] {
                if let n = n, !n.isFinite || abs(n) > 3600 { throw MadeProblem("a number is out of range.") }
            }
        }
        if var copies = layer.copies {
            copies.count = min(80, max(1, copies.count))
            if let by = copies.by, !shelf.parts.contains(where: { $0.name == by }) { throw MadeProblem("there is no 0 to 1 value called \"\(by.prefix(30))\".") }
            for n in [copies.x, copies.y, copies.turn] {
                if let n = n, !n.isFinite || abs(n) > 1000 { throw MadeProblem("a number is out of range.") }
            }
            layer.copies = copies
        }

        switch layer.draw {
        case "shape":
            guard layer.path != nil else { throw MadeProblem("a shape needs a \"path\".") }
            guard layer.fill != nil || layer.line != nil else { throw MadeProblem("a shape needs \"fill\" or \"line\".") }
        case "water":
            guard layer.path != nil else { throw MadeProblem("water needs the \"path\" it is held in.") }
            guard let by = layer.by, shelf.parts.contains(where: { $0.name == by }) else { throw MadeProblem("water needs \"by\", a 0 to 1 value.") }
        case "chart":
            guard layer.box != nil else { throw MadeProblem("a chart needs a \"box\".") }
            guard let by = layer.by, shelf.series.contains(where: { $0.name == by }) else { throw MadeProblem("a chart needs \"by\", a list of values.") }
        case "picture":
            guard layer.box != nil else { throw MadeProblem("a picture needs a \"box\".") }
            guard let by = layer.by, shelf.pictures.contains(by) else { throw MadeProblem("this widget has no such picture.") }
        default:
            guard let text = layer.text, !text.isEmpty, text.count <= 60 else { throw MadeProblem("needs a short \"text\".") }
            guard layer.x != nil, layer.y != nil, layer.size != nil else { throw MadeProblem("needs \"x\", \"y\" and \"size\".") }
            for name in MadeText.names(in: text) where !shelf.texts.contains(where: { $0.name == name }) {
                throw MadeProblem("there is no value called {\(name.prefix(30))}.")
            }
            if layer.draw == "icon" {
                guard text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".{}".contains($0)) }) else { throw MadeProblem("an icon needs an SF Symbols name.") }
            }
        }
        return layer
    }
}

struct MadeProblem: Error {
    let text: String
    init(_ text: String) { self.text = text }
}

enum MadeText {
    /// The {names} in a text.
    static func names(in text: String) -> [String] {
        var names: [String] = [], current: String?
        for c in text {
            if c == "{" { current = "" } else if c == "}" { if let name = current { names.append(name) }; current = nil } else if current != nil { current?.append(c) }
        }
        return names
    }

    /// Fills in the {names}. Values are put in once, so braces inside a value stay as they are.
    static func fill(_ text: String, _ values: [String: String]) -> String {
        var out = "", current: String?
        for c in text {
            if c == "{" { current = "" } else if c == "}", let name = current { out += values[name] ?? ""; current = nil } else if current != nil { current?.append(c) } else { out.append(c) }
        }
        return out
    }
}
