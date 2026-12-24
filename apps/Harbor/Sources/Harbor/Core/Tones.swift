import SwiftUI

// v1.10 looks. A dock's colours used to stop at its background and tiles, with everything on the
// tiles forced to white or black. A tone adds the rest: text, soft text, one accent, the type,
// a surface texture and a glow, so one choice sets the whole dock.

/// How the widgets of a dock use colour.
enum AccentMode: String, Codable, CaseIterable, Identifiable {
    case matched, vivid, single
    var id: String { rawValue }
    var title: String {
        switch self {
        case .matched: return "Matched"
        case .vivid: return "Vivid"
        case .single: return "One Colour"
        }
    }
    var blurb: String {
        switch self {
        case .matched: return "Every widget uses the look's own accent."
        case .vivid: return "Each widget keeps its own colour."
        case .single: return "Rings and highlights take the text colour."
        }
    }
}

enum LookFont: String, Codable, CaseIterable, Identifiable {
    case standard, rounded, serif, mono
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var design: Font.Design {
        switch self {
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }
}

/// What the surface of the dock is made of.
enum LookFinish: String, Codable, CaseIterable, Identifiable {
    case plain, sheen, water, stars, aurora, rain, wood, sand, pebbles, marble, weave, brushed, grid
    /// v1.16. `sky` and `sleeve` stand for whatever the weather and the music are; see `LiveNow`.
    case chart, shelf, sleeve, reef, sky, clouds, snow, pixels
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pebbles: return "Petals"
        case .sky: return "Sky Outside"
        case .sleeve: return "Record Grooves"
        case .chart: return "Sea Chart"
        default: return rawValue.capitalized
        }
    }
}

/// The outline of the dock behind its tiles.
enum DockShape: String, Codable, CaseIterable, Identifiable {
    case bar, islands, bare
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bar: return "Bar"
        case .islands: return "Islands"
        case .bare: return "No Bar"
        }
    }
    var blurb: String {
        switch self {
        case .bar: return "One surface behind everything."
        case .islands: return "A separate surface for each group. Separators divide the groups."
        case .bare: return "Only the tiles and icons, with nothing behind them."
        }
    }
}

struct DockTone: Codable, Equatable, Hashable {
    /// The look or palette this came from, to mark it as chosen.
    var name = ""
    var ink = "#FFFFFF"
    var soft = "#D0D4DA"
    var accent = "#FFFFFF"
    var mode: AccentMode = .matched
    var font: LookFont = .standard
    var finish: LookFinish = .plain
    /// Empty for no glow.
    var glow = ""
    /// Tile corner radius as a share of its height.
    var radius: Double = 0.34

    init() {}

    init(name: String = "", ink: String, soft: String, accent: String, font: LookFont = .standard,
         finish: LookFinish = .plain, glow: String = "", radius: Double = 0.34) {
        self.name = name
        self.ink = ink
        self.soft = soft
        self.accent = accent
        self.font = font
        self.finish = finish
        self.glow = glow
        self.radius = radius
    }

    enum CodingKeys: String, CodingKey { case name, ink, soft, accent, mode, font, finish, glow, radius }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockTone()
        name = c.value(.name, d.name)
        ink = c.value(.ink, d.ink)
        soft = c.value(.soft, d.soft)
        accent = c.value(.accent, d.accent)
        mode = c.value(.mode, d.mode)
        font = c.value(.font, d.font)
        finish = c.value(.finish, d.finish)
        glow = c.value(.glow, d.glow)
        radius = c.value(.radius, d.radius)
    }

    /// Text and an accent for tiles in colours somebody picked by hand.
    static func derived(from surface: [RGB]) -> DockTone {
        let base = surface.first ?? RGB(hex: "#24262B")
        let light = RGB.prefersDarkText(surface)
        let c = base.hsb
        let end: RGB = light ? .ink : .white
        var tone = DockTone()
        tone.ink = RGB.mix(end, base, 0.05).hex
        tone.soft = RGB.mix(end, base, 0.3).hex
        // A grey has no hue to build an accent from.
        tone.accent = c.s < 0.08 ? tone.ink : (light ? RGB.hsb(c.h, max(0.7, c.s), 0.55) : RGB.hsb(c.h, 0.48, 1)).hex
        return tone
    }
}

extension RGB {
    /// This colour moved toward white or black until it has `ratio` against every one of `surface`.
    func legible(on surface: [RGB], _ ratio: Double) -> RGB {
        func worst(_ c: RGB) -> Double { surface.map { RGB.contrast(c, $0) }.min() ?? 21 }
        if worst(self) >= ratio { return self }
        let end = RGB.prefersDarkText(surface) ? RGB(r: 0, g: 0, b: 0) : RGB.white
        for step in 1...20 {
            let c = RGB.mix(self, end, Double(step) / 20)
            if worst(c) >= ratio { return c }
        }
        // A mid-tone can't give 7:1 to anything: take the end that reads best.
        let black = RGB(r: 0, g: 0, b: 0)
        return worst(black) > worst(.white) ? black : .white
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
}

/// The checked colours a tone gives on one surface.
struct ToneColors: Equatable {
    let ink: RGB
    let soft: RGB
    let faint: RGB
    let accent: RGB
    let onAccent: RGB
    let warn: RGB
    let danger: RGB
    let light: Bool

    init(_ tone: DockTone, on surface: [RGB]) {
        let base = surface.first ?? RGB(hex: "#24262B")
        light = RGB.prefersDarkText(surface)
        ink = RGB(hex: tone.ink).legible(on: surface, 7)
        soft = RGB(hex: tone.soft).legible(on: surface, 4.5)
        faint = RGB.mix(RGB(hex: tone.soft), base, 0.12).legible(on: surface, 4.5)
        accent = RGB(hex: tone.accent).legible(on: surface, 4.5)
        onAccent = RGB.contrast(accent, .white) >= RGB.contrast(accent, .ink) ? .white : .ink
        warn = RGB(hex: light ? "#A85A00" : "#FFC04D").legible(on: surface, 4.5)
        danger = RGB(hex: light ? "#C4262E" : "#FF8078").legible(on: surface, 4.5)
    }
}

extension TileInk {
    private struct Key: Hashable {
        let tone: DockTone
        let surface: String
    }
    /// Tiles ask for their ink many times in every drawing pass. Only used while drawing, on the main thread.
    private static var made: [Key: TileInk] = [:]

    static func toned(_ tone: DockTone, on hexes: [String]) -> TileInk {
        let key = Key(tone: tone, surface: hexes.joined())
        if let hit = made[key] { return hit }
        let c = ToneColors(tone, on: hexes.map { RGB(hex: $0) })
        let ink = c.ink.color
        let line: Color?
        switch tone.mode {
        case .matched: line = c.accent.color
        case .vivid: line = nil
        case .single: line = ink
        }
        let onInk: RGB = RGB.contrast(c.ink, .white) >= RGB.contrast(c.ink, .ink) ? .white : .ink
        let result = TileInk(
            primary: ink, secondary: c.soft.color, tertiary: c.faint.color,
            track: ink.opacity(0.16), well: ink.opacity(0.11), divider: ink.opacity(0.13),
            line: line, fill: line,
            onFill: tone.mode == .vivid ? HarborTheme.onAccent : (tone.mode == .single ? onInk.color : c.onAccent.color),
            ok: tone.mode == .vivid ? HarborTheme.accentOK : (line ?? ink),
            warn: tone.mode == .single ? ink : c.warn.color,
            danger: tone.mode == .single ? ink : c.danger.color,
            numberWeight: .bold, symbolWeight: .semibold, multicolorSymbols: false, isLight: c.light)
        if made.count > 400 { made.removeAll() }
        made[key] = result
        return result
    }
}

// MARK: - Looks

/// A complete look: dock, tiles, text, accent, type, surface and shape, designed together.
struct Look: Identifiable, Equatable {
    let name: String
    let blurb: String
    let dock: String
    let dock2: String
    let tile: String
    let tone: DockTone
    let corner: Double

    var id: String { name }

    init(_ name: String, _ blurb: String, _ dock: String, _ dock2: String, _ tile: String, ink: String, soft: String, accent: String,
         font: LookFont = .standard, finish: LookFinish = .plain, glow: String = "", radius: Double, corner: Double) {
        self.name = name
        self.blurb = blurb
        self.dock = dock
        self.dock2 = dock2
        self.tile = tile
        self.corner = corner
        tone = DockTone(name: name, ink: ink, soft: soft, accent: accent, font: font, finish: finish, glow: glow, radius: radius)
    }

    static let all: [Look] = [
        Look("Lagoon", "Sunlight through shallow water", "#07323A", "#0C5560", "#125E69", ink: "#EFFCFB", soft: "#A5D3D4", accent: "#5DF0D0",
             finish: .water, glow: "#3FF0CF", radius: 0.37, corner: 26),
        Look("Night Swim", "Deep blue under the stars", "#0A1030", "#1B1F57", "#262C69", ink: "#EEF0FF", soft: "#B0B6E2", accent: "#9DB4FF",
             finish: .stars, radius: 0.46, corner: 32),
        Look("Driftwood", "Warm timber and lamplight", "#3A261B", "#56392A", "#664735", ink: "#FFF3E2", soft: "#DCBFA5", accent: "#FFBE73",
             font: .serif, finish: .wood, radius: 0.31, corner: 22),
        Look("Kelp", "Forest greens with a lime edge", "#10271B", "#1D4029", "#29503A", ink: "#F0FAE9", soft: "#ADCBB1", accent: "#C7E86A",
             finish: .sheen, radius: 0.28, corner: 22),
        Look("Lava Tube", "Dark rock, glowing seams", "#1C0B0A", "#4A150E", "#542119", ink: "#FFEEE6", soft: "#DFAEA0", accent: "#FF8A4C",
             glow: "#FF5A24", radius: 0.46, corner: 32),
        Look("Terminal", "Black, square and monospaced", "#0B0D0F", "#14181B", "#1F2529", ink: "#E9F2EC", soft: "#92A39A", accent: "#5EE787",
             font: .mono, radius: 0.19, corner: 14),
        Look("Shell", "Warm paper and fine sand", "#F4ECE0", "#E9DCC9", "#FFFAF1", ink: "#33261B", soft: "#84705E", accent: "#B8602A",
             font: .serif, finish: .sand, radius: 0.31, corner: 22),
        Look("Sea Glass", "Pale green, softly polished", "#D5EFE6", "#B5E0D6", "#F1FBF7", ink: "#12352F", soft: "#4F7A71", accent: "#0F8A78",
             finish: .sheen, radius: 0.37, corner: 26),
        Look("Coral", "Pink, round and cheerful", "#FFD9CF", "#FFC0B3", "#FFF3EE", ink: "#431A14", soft: "#93594D", accent: "#D63F2C",
             font: .rounded, finish: .pebbles, radius: 0.46, corner: 32),
        Look("Salt Flat", "Clean white and one clear blue", "#EEF0F3", "#DFE3E8", "#FFFFFF", ink: "#15181D", soft: "#69717D", accent: "#2563EB",
             radius: 0.25, corner: 20),
        // v1.11
        Look("Northern Lights", "Green curtains over a cold sky", "#0B1424", "#13283A", "#1C3347", ink: "#EAF7F5", soft: "#A7C2C8", accent: "#7CF5C4",
             finish: .aurora, radius: 0.4, corner: 28),
        Look("Monsoon", "Warm rain on slate", "#26323D", "#394956", "#435560", ink: "#F2F7FA", soft: "#C3D0D8", accent: "#8FD3FF",
             finish: .rain, radius: 0.34, corner: 24),
        Look("Obsidian", "Black glass, veins of gold", "#0C0C0E", "#17171A", "#232327", ink: "#F5F1E8", soft: "#A9A49A", accent: "#E4C277",
             finish: .marble, radius: 0.3, corner: 22),
        Look("Copper", "Brushed metal with a green patina", "#3A2019", "#6A3B28", "#5A3326", ink: "#FFF1E7", soft: "#E0B59D", accent: "#7FE0C3",
             finish: .brushed, radius: 0.24, corner: 18),
        Look("Blackberry", "Dark fruit, pink cream", "#2A0F2E", "#4A1A48", "#572659", ink: "#FFEFFB", soft: "#D9AFD3", accent: "#FF8FC7",
             font: .rounded, finish: .sheen, radius: 0.46, corner: 32),
        Look("Neon Pier", "Midnight arcade by the water", "#0A0816", "#170D2B", "#21163A", ink: "#F6EEFF", soft: "#B5A3D6", accent: "#35E6FF",
             finish: .grid, glow: "#FF3FB4", radius: 0.22, corner: 16),
        Look("Quarry", "White marble, slate lettering", "#F3F3F1", "#E2E3E2", "#FFFFFF", ink: "#1E2226", soft: "#676D73", accent: "#3F5E7A",
             font: .serif, finish: .marble, radius: 0.28, corner: 20),
        Look("Linen", "Woven cloth, navy and madder", "#E6E2D8", "#D6D0C2", "#F8F5EE", ink: "#23303D", soft: "#666B73", accent: "#B0413E",
             finish: .weave, radius: 0.3, corner: 22),
        Look("Citrus", "Lemon peel in the sun", "#FFF0B3", "#FFDD85", "#FFFAE6", ink: "#3B2C05", soft: "#7A6732", accent: "#C25A00",
             font: .rounded, finish: .sheen, radius: 0.42, corner: 30),
        Look("Lilac Fog", "Soft violet morning", "#E7E1F7", "#D3CBEF", "#F8F5FF", ink: "#2A2144", soft: "#6E6490", accent: "#6D4AD6",
             finish: .sheen, radius: 0.37, corner: 26),
        // v1.16
        Look("Sea Chart", "Old map paper and a plotted course", "#EFE4C8", "#E3D3AC", "#FBF6E8", ink: "#2B3A4A", soft: "#5E6872", accent: "#B6453A",
             font: .serif, finish: .chart, radius: 0.2, corner: 12),
        Look("Boat Deck", "A tilted shelf with reflections", "#C3CEDA", "#F2F6FA", "#2B3748", ink: "#FFFFFF", soft: "#C6D1DF", accent: "#8CC8FF",
             finish: .shelf, radius: 0.25, corner: 10),
        Look("Record Sleeve", "The colours of the album that's playing", "#5A1746", "#B23A3C", "#6E2140", ink: "#FFF4EA", soft: "#F0C3B0", accent: "#FFC39A",
             finish: .sleeve, radius: 0.2, corner: 18),
        Look("Reef", "Fish drift behind your widgets", "#0A5C86", "#157FA6", "#06324B", ink: "#FFFFFF", soft: "#BFDDEB", accent: "#FFB03A",
             font: .rounded, finish: .reef, radius: 0.37, corner: 26),
        Look("Weatherglass", "The sky outside: sun, cloud, rain or stars", "#5FAEEB", "#C3E5FA", "#F5FBFF", ink: "#0F2C47", soft: "#365672", accent: "#0B66B8",
             finish: .sky, radius: 0.4, corner: 28),
        Look("Pixel Pier", "Blocky, bright and square", "#1A1440", "#241C5A", "#2C2366", ink: "#FFFFFF", soft: "#C9C2FF", accent: "#31D6C4",
             font: .mono, finish: .pixels, radius: 0.06, corner: 6)
    ]

    static func named(_ name: String) -> Look { all.first { $0.name == name } ?? all[0] }

    /// Keeps how the owner likes accents and the dock's shape; everything else is the look's.
    func apply(to config: inout DockConfig) {
        config.tintHex = dock
        config.tintHex2 = dock2
        config.tintOpacity = 1
        config.cornerRadius = corner
        config.plate.mode = .color
        config.plate.hex = tile
        config.plate.hex2 = ""
        config.plate.opacity = 1
        var next = tone
        // Vivid is what glass starts with, not something the owner picked.
        next.mode = config.background == .glass ? .matched : (config.tone?.mode ?? .matched)
        config.background = .tinted
        config.tone = next
        if config.light != .automatic { config.light = .designed }
    }

    func isUsed(by config: DockConfig) -> Bool {
        config.background == .tinted && config.plate.mode == .color && config.tone?.name == name
            && config.tintHex == dock && config.plate.hex == tile
    }
}

extension DockConfig {
    /// The colours, surface and shape of another dock, and nothing else.
    mutating func takeLook(from other: DockConfig) {
        background = other.background
        tintHex = other.tintHex
        tintHex2 = other.tintHex2
        tintOpacity = other.tintOpacity
        cornerRadius = other.cornerRadius
        imagePath = other.imagePath
        imageDim = other.imageDim
        plate = other.plate
        tone = other.tone
        shape = other.shape
        glass = other.glass
        light = other.light
    }

    /// Drops this dock's own colours for the theme's. Shape, size and a hidden bar stay.
    mutating func wearTheme() {
        if background != .invisible { background = .theme }
        plate.mode = .theme
    }

    /// After a tile colour was picked by hand: new text and accent for it. Everything else stays.
    mutating func retone() {
        let old = tone
        var next = DockTone.derived(from: plate.surface.map { RGB(hex: $0) })
        if let old = old {
            next.mode = old.mode
            next.font = old.font
            next.finish = old.finish
            next.glow = old.glow
            next.radius = old.radius
        }
        tone = next
    }

    /// The tone in use, worked out from the tile colour when none was chosen.
    var toneInUse: DockTone { tone ?? DockTone.derived(from: plate.surface.map { RGB(hex: $0) }) }

    /// Something is drawn behind the tiles.
    var drawsBar: Bool { background != .invisible && shape != .bare }
}
