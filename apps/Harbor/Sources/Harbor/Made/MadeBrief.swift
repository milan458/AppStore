import Foundation

/// What Claude is told: the drawing format, the values one widget has, and what was asked for.
/// Only names and made-up examples go in it. What the widget really shows never does.
enum MadeBrief {
    static let rules = """
    You design styles for small widgets that sit in a dock on a Mac. You answer with one JSON object and nothing else: no explanation, no code fence.

    THE CANVAS
    Every size is 100 high. On screen that is only about 54 points, so 13 is the smallest size for words and 2 the thinnest line that shows. x goes right, y goes down, angles are degrees clockwise. The tile's rounded corners cut off about 8 at each corner. Backgrounds may run past the edges. Keep words 8 or more away from them.

    THE ANSWER
    {"name": "Two Words", "small": DRAWING, "medium": DRAWING, "wide": DRAWING}
    DRAWING = {"ground": ["#RRGGBB", "#RRGGBB"], "layers": [LAYER, …]}
    "ground" fills the tile, top colour to bottom colour. Leave it out to draw on the dock's own tile, which may be dark, light, coloured or glass; then use mostly the named colours. Layers are painted in order, the first at the back. At most 40 a drawing.

    COLOURS
    "#RRGGBB", or a name that follows the dock's look: "text", "soft", "faint" (quieter words), "accent", "track" (the empty part of a gauge), "ok", "warn", "danger". "fill" can also be two colours, top to bottom. Words are moved lighter or darker by themselves when they can't be read on what is behind them.

    LAYERS
    {"draw": "shape", "path": PATH, "fill": COLOUR, "line": COLOUR, "width": 4}
    {"draw": "text", "text": "{name} left", "x": 50, "y": 50, "size": 30, "weight": "bold", "font": "rounded", "align": "center", "fit": 80, "fill": "text"}
       x, y is the middle of the line of words; with "align": "left" or "right" x is that end. "fit" is the most width it may take: longer words get smaller. weight: light, regular, medium, semibold, bold, heavy. font: rounded, serif, mono, or leave it out.
    {"draw": "icon", "text": "bolt.fill", "x": 20, "y": 20, "size": 24, "fill": "accent"}   an SF Symbols name
    {"draw": "water", "path": PATH, "by": VALUE, "fill": COLOUR}   water that stands as high in PATH as the value, with a moving surface
    {"draw": "chart", "box": [x, y, width, height], "by": LIST, "line": COLOUR, "fill": COLOUR}
    {"draw": "picture", "box": [x, y, width, height, corner], "by": PICTURE}

    PATH is one string:
    "C x y r" circle · "E x y rx ry" ellipse · "R x y width height corner" rectangle · "P x y x y x y …" closed shape · "L x y x y …" open line · "A x y r from to" arc, where 0 is to the right and -90 is the top · "M x y L x y Q cx cy x y C ax ay bx by x y Z" anything else.

    ANY LAYER CAN ALSO HAVE
    "opacity": 0 to 1 · "turn": degrees · "about": [x, y], the point it turns around · "inside": PATH that cuts it off
    "spin": {"by": VALUE, "from": 0, "to": 360}   turns with the value, around "about" (clock hands: draw them pointing up)
    "grow": {"by": VALUE, "side": "up"}   shows only that much of a shape: up, down, left or right
    "trace": {"by": VALUE}   draws only that much of a line from its start (rings: a circle starts at the top and goes clockwise)
    "move": {"by": VALUE, "x": 40, "y": 0}   how far it has moved when the value is 1
    "show": {"by": VALUE, "above": 0.5}   or "below"
    "copies": {"count": 12, "turn": 30, "x": 0, "y": 0, "by": VALUE, "rest": "track"}   repeats it, each a step further; with "by", only that share is painted, the others get "rest"
    VALUE is always one of the 0 to 1 values listed with the request.

    WHAT MAKES A GOOD ONE
    One clear idea, drawn, that you can read from across the desk in half a second. The live value is the hero: show it as part of the picture where you can, and always as words too, big enough (30 to 46 at small). Two sizes of words at most in small, three in the others. Leave room: a small tile holds one picture and one or two short lines. Never put words on top of each other or across a busy edge.
    Medium and wide are new layouts with the same idea, not a small drawing with emptiness beside it. Fill the width.
    Draw real shapes with depth: a few tones of one or two colours, a highlight, a shadow. No emoji. No logos, brand names or characters that belong to someone.
    Check the arithmetic: work out where each shape and line of words begins and ends before you answer.
    """

    static func request(title: String, spans: [Int], shelf: MadeShelf, ask: String) -> String {
        """
        \(values(title: title, spans: spans, shelf: shelf))

        THE STYLE ASKED FOR
        \(clean(ask))
        """
    }

    /// Asks for a change to a style that already exists.
    static func change(title: String, spans: [Int], shelf: MadeShelf, style: MadeStyle, ask: String) -> String {
        """
        \(values(title: title, spans: spans, shelf: shelf))

        THE STYLE SO FAR
        \(json(style))

        CHANGE THIS, AND KEEP THE REST
        \(clean(ask))
        """
    }

    /// Asks for the same style again with its faults put right.
    static func again(_ request: String, answer: String, notes: [String]) -> String {
        """
        \(request)

        YOUR LAST ANSWER
        \(answer.prefix(60_000))

        MEASURED ON THE REAL TILE, THESE THINGS ARE WRONG
        \(notes.prefix(24).map { "- " + $0 }.joined(separator: "\n"))
        Put them right and send the whole object again.
        """
    }

    private static func values(title: String, spans: [Int], shelf: MadeShelf) -> String {
        func rows(_ list: [MadeValue], braces: Bool) -> String {
            list.map { v in
                var row = "  " + (braces ? "{\(v.name)}" : v.name)
                if !v.about.isEmpty { row += ": " + v.about }
                if !v.example.isEmpty { row += (v.about.isEmpty ? ": " : ", ") + "such as \(v.example)" }
                if !v.long.isEmpty { row += ", at its longest \(v.long)" }
                return row
            }.joined(separator: "\n")
        }
        var text = "THE WIDGET\n\(title). Canvas widths: "
        text += zip(MadeStyle.sizes, spans).map { "\($0) \(Int(MadeCanvas.width(span: $1)))" }.joined(separator: ", ") + "; all 100 high.\n\nWORDS IT CAN SHOW\n" + rows(shelf.texts, braces: true)
        if !shelf.parts.isEmpty { text += "\n\n0 TO 1 VALUES\n" + rows(shelf.parts, braces: false) }
        if !shelf.series.isEmpty { text += "\n\nLISTS FOR A CHART\n" + rows(shelf.series, braces: false) }
        if !shelf.pictures.isEmpty { text += "\n\nPICTURES\n  " + shelf.pictures.joined(separator: ", ") }
        return text
    }

    private static func clean(_ ask: String) -> String { String(ask.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000)) }

    static func json(_ style: MadeStyle) -> String {
        struct Sent: Encodable {
            let name, widget: String
            let small, medium, wide: MadeDrawing?
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let sent = Sent(name: style.name, widget: style.widget, small: style.drawings["small"], medium: style.drawings["medium"], wide: style.drawings["wide"])
        return (try? encoder.encode(sent)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
