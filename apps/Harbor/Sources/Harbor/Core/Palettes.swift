import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// v1.8 colours: what widget tiles are drawn on, picture backgrounds, ready-made palettes, and
// palettes made from a picture.

// MARK: - Colour maths

struct RGB: Equatable {
    var r: Double
    var g: Double
    var b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(hex: String) {
        let text = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let v = UInt32(text, radix: 16) ?? 0x1C1C1E
        self.init(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
    }

    var hex: String {
        String(format: "#%02X%02X%02X", RGB.byte(r), RGB.byte(g), RGB.byte(b))
    }

    private static func byte(_ v: Double) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }

    /// WCAG relative luminance.
    var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    static func mix(_ a: RGB, _ b: RGB, _ amount: Double = 0.5) -> RGB {
        RGB(r: a.r + (b.r - a.r) * amount, g: a.g + (b.g - a.g) * amount, b: a.b + (b.b - a.b) * amount)
    }

    static let white = RGB(r: 1, g: 1, b: 1)
    static let ink = RGB(hex: "14161A")

    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let hi = max(a.luminance, b.luminance)
        let lo = min(a.luminance, b.luminance)
        return (hi + 0.05) / (lo + 0.05)
    }

    /// Dark text reads better than white on all of these.
    static func prefersDarkText(_ colors: [RGB]) -> Bool {
        let onWhite = colors.map { contrast($0, white) }.min() ?? 1
        let onInk = colors.map { contrast($0, ink) }.min() ?? 1
        return onInk > onWhite
    }

    var hsb: (h: Double, s: Double, b: Double) {
        let hi = max(r, g, b)
        let lo = min(r, g, b)
        let d = hi - lo
        var h = 0.0
        if d > 0.0001 {
            if hi == r { h = (g - b) / d } else if hi == g { h = 2 + (b - r) / d } else { h = 4 + (r - g) / d }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, hi > 0 ? d / hi : 0, hi)
    }

    static func hsb(_ h: Double, _ s: Double, _ v: Double) -> RGB {
        let x = (h - floor(h)) * 6
        let i = Int(x) % 6
        let f = x - floor(x)
        let p = v * (1 - s)
        let q = v * (1 - s * f)
        let t = v * (1 - s * (1 - f))
        switch i {
        case 0: return RGB(r: v, g: t, b: p)
        case 1: return RGB(r: q, g: v, b: p)
        case 2: return RGB(r: p, g: v, b: t)
        case 3: return RGB(r: p, g: q, b: v)
        case 4: return RGB(r: t, g: p, b: v)
        default: return RGB(r: v, g: p, b: q)
        }
    }
}

// MARK: - Widget tile background

enum PlateMode: String, Codable, CaseIterable, Identifiable {
    case theme, glass, color, image
    var id: String { rawValue }
    var title: String {
        switch self {
        case .theme: return "Match Theme"
        case .glass: return "Glass"
        case .color: return "Colour"
        case .image: return "Picture"
        }
    }
}

/// What the widgets of one dock are drawn on.
struct TilePlate: Codable, Equatable, Hashable {
    var mode: PlateMode = .theme
    var hex = "#24262B"
    /// Second colour of a gradient; empty for a flat colour.
    var hex2 = ""
    var opacity: Double = 1
    var image = ""
    /// How much a picture is darkened, so text stays readable on it.
    var dim: Double = 0.4

    init() {}

    enum CodingKeys: String, CodingKey { case mode, hex, hex2, opacity, image, dim }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TilePlate()
        mode = c.value(.mode, d.mode)
        hex = c.value(.hex, d.hex)
        hex2 = c.value(.hex2, d.hex2)
        opacity = c.value(.opacity, d.opacity)
        image = c.value(.image, d.image)
        dim = c.value(.dim, d.dim)
    }

    var surface: [String] { hex2.isEmpty ? [hex] : [hex, hex2] }

    /// Only a light colour is light; pictures are darkened instead.
    var isLight: Bool {
        (mode == .color || mode == .glass) && RGB.prefersDarkText([RGB(hex: hex), RGB(hex: hex2.isEmpty ? hex : hex2)])
    }
}

/// The dock's own colours, for the tiles drawn in it.
struct DockLook: Equatable {
    var plate = TilePlate()
    /// Set when the dock has its own colour or picture: whether that is light. nil follows the theme.
    var lightBackdrop: Bool?
    /// v1.10: the text and accent on tiles with their own colour. nil on tiles that match the theme.
    var tone: DockTone?
    /// The dock's own colours, for widgets drawn without a tile. Empty when it has none.
    var backdrop: [String] = []
    /// v1.13: for glass tiles: whether a bar is drawn behind them, and which glass they are without one.
    var onBar = true
    var clearTiles = false
    /// v1.16: the look worn, for the widget styles it brings.
    var worn: String?
}

/// How a panel joined to a dock is drawn: a theme's own surface, or a plain colour with that
/// theme's chips and text on it.
struct PanelSkin: Equatable {
    var theme: HarborThemeID
    var hex: String?
    /// v1.13: set on glass docks: how much of the colour covers the glass. High, because
    /// the names of files on the desktop must not mix with the panel's own text.
    var cover: Double?

    var background: Color { hex.map { Color(hex: $0) } ?? HarborTheme.panelBackground(theme) }
    var border: Color { HarborTheme.panelBorder(theme) }
    var colorScheme: ColorScheme { HarborTheme.colorScheme(theme) }
}

private struct PanelThemeKey: EnvironmentKey {
    static let defaultValue: HarborThemeID? = nil
}

private struct DockLookKey: EnvironmentKey {
    static let defaultValue = DockLook()
}

extension EnvironmentValues {
    /// Set inside a panel that has a dock's colour; nil means the theme in use.
    var panelTheme: HarborThemeID? {
        get { self[PanelThemeKey.self] }
        set { self[PanelThemeKey.self] = newValue }
    }

    var dockLook: DockLook {
        get { self[DockLookKey.self] }
        set { self[DockLookKey.self] = newValue }
    }
}

extension DockConfig {
    /// nil follows the theme.
    var lightBackdrop: Bool? {
        guard shape != .bare else { return nil }
        switch background {
        case .tinted: return tintOpacity > 0.45 && RGB.prefersDarkText([RGB(hex: tintHex), RGB(hex: tintHex2.isEmpty ? tintHex : tintHex2)])
        case .image: return false
        case .glass: return glassIsLight
        case .theme, .invisible: return nil
        }
    }

    /// The one colour of panels that grow out of this dock, and of its toolbar.
    @MainActor
    func panelSkin(_ theme: HarborThemeID) -> PanelSkin {
        switch background {
        case .theme, .invisible:
            return PanelSkin(theme: theme)
        case .glass:
            let light = glassIsLight
            var hex = light ? "#F3F6F9" : "#171B21"
            if glass == .tinted { hex = PaletteMaker.readable(RGB(hex: glassSurface), dark: !light, ratio: 8).hex }
            return PanelSkin(theme: light ? .clearGlass : .darkGlass, hex: hex, cover: 0.88)
        case .tinted:
            let light = lightBackdrop ?? false
            let mix = RGB.mix(RGB(hex: tintHex), RGB(hex: tintHex2.isEmpty ? tintHex : tintHex2))
            return PanelSkin(theme: light ? .contrast : .darkGlass, hex: PaletteMaker.readable(mix, dark: !light, ratio: 8).hex)
        case .image:
            let average = BackgroundImages.average(imagePath) ?? RGB(hex: "#1C1C1E")
            let dimmed = RGB.mix(average, RGB(r: 0, g: 0, b: 0), imageDim)
            return PanelSkin(theme: .darkGlass, hex: PaletteMaker.readable(dimmed, dark: true, ratio: 8).hex)
        }
    }

    var look: DockLook {
        var result = DockLook(plate: plate, lightBackdrop: lightBackdrop)
        if background == .tinted && tintOpacity > 0.45 && shape != .bare { result.backdrop = tintHex2.isEmpty ? [tintHex] : [tintHex, tintHex2] }
        if background == .tinted { result.worn = tone?.name }
        if plate.mode == .color { result.tone = tone ?? DockTone.derived(from: plate.surface.map { RGB(hex: $0) }) }
        if plate.mode == .glass {
            result.tone = glassTone
            result.plate.hex = glassSurface
            result.plate.hex2 = ""
            result.plate.opacity = 1
            result.onBar = drawsBar
            result.clearTiles = glass == .clear
        }
        return result
    }

    /// Drawn on the dock's own colour, not on a picture or the theme's glass.
    var surfaceTone: DockTone? { background == .tinted && shape != .bare ? tone : nil }

    /// Labels, dots and separators on this dock.
    func colorScheme(_ theme: HarborThemeID) -> ColorScheme {
        if let light = lightBackdrop { return light ? .light : .dark }
        return background == .theme && theme.isLight ? .light : .dark
    }
}

extension TileInk {
    /// White on a darkened picture. One colour for everything: no accent can be relied on over
    /// pictures people choose.
    static let plateDark = TileInk(
        primary: Color.white, secondary: Color.white.opacity(0.86), tertiary: Color.white.opacity(0.7),
        track: Color.white.opacity(0.22), well: Color.white.opacity(0.16), divider: Color.white.opacity(0.2),
        line: Color.white, fill: Color.white, onFill: HarborTheme.rgb(0x14, 0x16, 0x1A),
        ok: Color.white, warn: Color.white, danger: Color.white,
        numberWeight: .semibold, symbolWeight: .semibold, multicolorSymbols: false, isLight: false)

    static let plateLight = TileInk(
        primary: HarborTheme.rgb(0x14, 0x16, 0x1A), secondary: HarborTheme.rgb(0x14, 0x16, 0x1A).opacity(0.72),
        tertiary: HarborTheme.rgb(0x14, 0x16, 0x1A).opacity(0.6),
        track: Color.black.opacity(0.13), well: Color.black.opacity(0.08), divider: Color.black.opacity(0.13),
        line: HarborTheme.rgb(0x14, 0x16, 0x1A), fill: HarborTheme.rgb(0x14, 0x16, 0x1A), onFill: Color.white,
        ok: HarborTheme.rgb(0x14, 0x16, 0x1A), warn: HarborTheme.rgb(0x14, 0x16, 0x1A), danger: HarborTheme.rgb(0x14, 0x16, 0x1A),
        numberWeight: .semibold, symbolWeight: .semibold, multicolorSymbols: false, isLight: true)
}

/// One or two colours, corner to corner.
struct ColorFill: View {
    let hex: String
    let hex2: String

    var body: some View {
        LinearGradient(colors: [Color(hex: hex), Color(hex: hex2.isEmpty ? hex : hex2)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// A picture that fills whatever it is behind, darkened by `dim`.
struct PictureFill: View {
    let path: String
    let dim: Double

    var body: some View {
        Color(white: 0.16)
            .overlay {
                if let image = BackgroundImages.image(path) {
                    Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                }
            }
            .overlay(Color.black.opacity(dim))
            .clipped()
    }
}

// MARK: - Pictures

/// Pictures people choose, copied (and scaled down) into LagoonDock's own folder.
@MainActor
enum BackgroundImages {
    private static var cache: [String: NSImage] = [:]

    static func image(_ path: String) -> NSImage? {
        guard !path.isEmpty else { return nil }
        if let cached = cache[path] { return cached }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        cache[path] = image
        return image
    }

    private static var averages: [String: RGB] = [:]

    /// The colour a picture has when it is shrunk to one pixel.
    static func average(_ path: String) -> RGB? {
        if let known = averages[path] { return known }
        guard let picture = BackgroundImages.image(path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        let color = RGB(r: Double(pixel[0]) / 255, g: Double(pixel[1]) / 255, b: Double(pixel[2]) / 255)
        averages[path] = color
        return color
    }

    static func pickFile(prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.prompt = prompt
        NSApp.activate()
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func thumbnail(_ url: URL, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Returns the path of LagoonDock's copy.
    static func store(_ url: URL) -> String? {
        guard let image = thumbnail(url, side: 1800),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.88]) else { return nil }
        let folder = Persistence.directory.appendingPathComponent("backgrounds", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(UUID().uuidString + ".jpg")
        do {
            try data.write(to: target, options: .atomic)
            return target.path
        } catch {
            return nil
        }
    }

    static func choose() -> String? {
        guard let url = pickFile(prompt: "Use Picture") else { return nil }
        guard let path = store(url) else {
            _ = Prompt.confirm(title: "LagoonDock can't read this picture", message: "Try a PNG, JPEG or HEIC file.", confirm: "OK")
            return nil
        }
        return path
    }
}

// MARK: - Palettes

struct Palette: Identifiable, Equatable {
    let name: String
    let dock: String
    let dock2: String
    let tile: String
    let tile2: String
    /// Empty to work one out from the tile colour.
    var accent = ""

    var id: String { name }

    init(_ name: String, _ dock: String, _ dock2: String, _ tile: String, _ tile2: String) {
        self.name = name
        self.dock = dock
        self.dock2 = dock2
        self.tile = tile
        self.tile2 = tile2
    }

    /// The dock's two colours and an accent. Tiles are the dock's own colour one step lighter,
    /// so they belong to it.
    static let all: [Palette] = [
        Palette("Deep Sea", "#0A2540", "#10405F", accent: "#5CC8FF"),
        Palette("Steel", "#101820", "#1F2E3D", accent: "#9CC4E8"),
        Palette("Graphite", "#141518", "#24262B", accent: "#FFB35C"),
        Palette("Espresso", "#1D140E", "#33241A", accent: "#F2B97E"),
        Palette("Volcano", "#1C0F0B", "#3D1A10", accent: "#FF8A4C"),
        Palette("Rust", "#241210", "#45201A", accent: "#FF9B7A"),
        Palette("Ember", "#22090B", "#3B1A06", accent: "#FFB03A"),
        Palette("Black Cherry", "#1F0A14", "#3A0F22", accent: "#FF86AE"),
        Palette("Midnight Plum", "#170F2B", "#2C1B4D", accent: "#C7A6FF"),
        Palette("Indigo Night", "#0E1130", "#1D2360", accent: "#9DA9FF"),
        Palette("Neon Dusk", "#1A0B2E", "#0B2545", accent: "#FF7AD9"),
        Palette("Aurora", "#071E26", "#1B1440", accent: "#5FF0C8"),
        Palette("Emerald", "#06251F", "#0B4338", accent: "#4FE0B0"),
        Palette("Pine", "#0D1F17", "#16382A", accent: "#B7E07A"),
        Palette("Paper", "#EDEDEB", "#DBDBD8", accent: "#D9480F"),
        Palette("Sand", "#EFE4D2", "#DFCDB2", accent: "#A8551E"),
        Palette("Butter", "#FBEFC4", "#F4DE96", accent: "#A86400"),
        Palette("Peach", "#FDE3D3", "#FBC9B5", accent: "#C2410C"),
        Palette("Rose", "#FADDE4", "#F3BFCC", accent: "#BE2F5F"),
        Palette("Lilac", "#E5DDF8", "#CFC1F0", accent: "#6D3FD0"),
        Palette("Sky", "#D3E7FA", "#B0D1F3", accent: "#1D5FCB"),
        Palette("Glacier", "#DCEBED", "#BCD8DC", accent: "#0F7482"),
        Palette("Mint", "#D3F1E3", "#B2E3D2", accent: "#0B7A55"),
        Palette("Pistachio", "#E4EDCB", "#CDDDA4", accent: "#55750F")
    ]

    init(_ name: String, _ dock: String, _ dock2: String, accent: String) {
        let light = RGB.prefersDarkText([RGB(hex: dock), RGB(hex: dock2)])
        let near = RGB.mix(RGB(hex: dock), RGB(hex: dock2), light ? 0 : 0.8)
        self.init(name, dock, dock2, RGB.mix(near, .white, light ? 0.78 : 0.13).hex, RGB.mix(near, .white, light ? 0.62 : 0.08).hex)
        self.accent = accent
    }

    var tone: DockTone {
        var tone = DockTone.derived(from: [RGB(hex: tile), RGB(hex: tile2)])
        tone.name = name
        if !accent.isEmpty { tone.accent = accent }
        return tone
    }

    static func named(_ name: String) -> Palette { all.first { $0.name == name } ?? all[0] }

    func apply(to config: inout DockConfig) {
        let wasGlass = config.background == .glass
        if config.light != .automatic { config.light = .designed }
        config.background = .tinted
        config.tintHex = dock
        config.tintHex2 = dock2
        config.tintOpacity = 0.94
        config.plate.mode = .color
        config.plate.hex = tile
        config.plate.hex2 = tile2
        config.plate.opacity = 1
        var next = tone
        next.mode = wasGlass ? .matched : (config.tone?.mode ?? .matched)
        next.radius = config.tone?.radius ?? next.radius
        config.tone = next
    }

    func isUsed(by config: DockConfig) -> Bool {
        config.background == .tinted && config.tintHex == dock && config.tintHex2 == dock2
            && config.plate.mode == .color && config.plate.hex == tile && config.plate.hex2 == tile2
    }
}

/// Palettes from the main colours of a picture.
enum PaletteMaker {
    static func palettes(from image: CGImage) -> [Palette] {
        let found = mainColors(image)
        guard let first = found.first else { return [] }
        let second = found.count > 1 ? found[1] : first
        return palettes(first, second)
    }

    static func palettes(_ first: RGB, _ second: RGB) -> [Palette] {
        let a = first.hsb
        let b = second.hsb
        /// Greys stay grey, everything else keeps some colour.
        func tone(_ c: (h: Double, s: Double, b: Double), _ s: Double, _ v: Double) -> RGB {
            RGB.hsb(c.h, c.s < 0.08 ? c.s : min(s, c.s * 0.5 + s * 0.6), v)
        }
        func make(_ name: String, _ dock: RGB, _ dock2: RGB, _ tile: RGB, _ tile2: RGB, dark: Bool) -> Palette {
            Palette(name, dock.hex, dock2.hex, readable(tile, dark: dark).hex, readable(tile2, dark: dark).hex)
        }
        return [
            make("Night", tone(a, 0.75, 0.13), tone(a, 0.7, 0.24), tone(a, 0.6, 0.34), tone(a, 0.62, 0.29), dark: true),
            make("Day", tone(a, 0.16, 0.95), tone(a, 0.28, 0.9), tone(a, 0.05, 1), tone(a, 0.12, 0.98), dark: false),
            make("Bold", tone(a, 0.8, 0.3), tone(a, 0.8, 0.45), tone(a, 0.9, 0.75), tone(a, 0.9, 0.55), dark: true),
            make("Duet", tone(a, 0.75, 0.2), tone(b, 0.75, 0.26), tone(b, 0.8, 0.62), tone(a, 0.8, 0.5), dark: true)
        ]
    }

    /// Darkens (or lightens) a colour until small text on it passes 5:1, or `ratio`.
    static func readable(_ color: RGB, dark: Bool, ratio: Double = 5) -> RGB {
        var c = color
        for _ in 0..<40 {
            if RGB.contrast(c, dark ? .white : .ink) >= ratio { return c }
            c = dark ? RGB(r: c.r * 0.94, g: c.g * 0.94, b: c.b * 0.94)
                     : RGB(r: 1 - (1 - c.r) * 0.9, g: 1 - (1 - c.g) * 0.9, b: 1 - (1 - c.b) * 0.9)
        }
        return c
    }

    /// The most present colours, favouring vivid ones, that are clearly different from each other.
    static func mainColors(_ image: CGImage) -> [RGB] {
        let side = 48
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return [] }
        struct Bucket {
            var r = 0.0
            var g = 0.0
            var b = 0.0
            var n = 0.0
        }
        var buckets: [Int: Bucket] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > 128 {
            let r = Int(pixels[i])
            let g = Int(pixels[i + 1])
            let b = Int(pixels[i + 2])
            let key = (r >> 5) * 64 + (g >> 5) * 8 + (b >> 5)
            var bucket = buckets[key] ?? Bucket()
            bucket.r += Double(r)
            bucket.g += Double(g)
            bucket.b += Double(b)
            bucket.n += 1
            buckets[key] = bucket
        }
        var scored: [(color: RGB, score: Double)] = []
        for bucket in buckets.values {
            let c = RGB(r: bucket.r / bucket.n / 255, g: bucket.g / bucket.n / 255, b: bucket.b / bucket.n / 255)
            let t = c.hsb
            scored.append((c, bucket.n * (0.15 + t.s * t.b)))
        }
        scored.sort { $0.score == $1.score ? $0.color.hex < $1.color.hex : $0.score > $1.score }
        var result: [RGB] = []
        for s in scored {
            if result.allSatisfy({ apart($0, s.color) }) { result.append(s.color) }
            if result.count == 2 { break }
        }
        return result
    }

    private static func apart(_ a: RGB, _ b: RGB) -> Bool {
        let x = a.hsb
        let y = b.hsb
        let turn = abs(x.h - y.h)
        let hue = min(turn, 1 - turn)
        return (hue > 0.09 && min(x.s, y.s) > 0.12) || abs(x.s - y.s) > 0.45
    }

    @MainActor
    static func wallpaper(for screen: NSScreen?) -> CGImage? {
        guard let screen = screen ?? NSScreen.main, let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        return BackgroundImages.thumbnail(url, side: 240)
    }
}

// MARK: - Ready-made docks

/// A set of widgets with colours to match. Using one swaps a dock's widgets and keeps its apps,
/// folders and separators.
struct DockSetup: Identifiable {
    let name: String
    let blurb: String
    let palette: String
    let widgets: [(WidgetKind, WidgetSize)]

    var id: String { name }

    init(_ name: String, _ blurb: String, _ palette: String, _ widgets: [(WidgetKind, WidgetSize)]) {
        self.name = name
        self.blurb = blurb
        self.palette = palette
        self.widgets = widgets
    }

    static let all: [DockSetup] = [
        DockSetup("Morning", "What today looks like", "Peach", [(.clock, .medium), (.weather, .medium), (.calendar, .medium), (.todo, .small), (.quote, .medium)]),
        DockSetup("Deep Work", "One task, one timer", "Graphite", [(.pomodoro, .medium), (.todo, .medium), (.ambient, .small), (.timeTracker, .medium), (.notes, .small)]),
        DockSetup("Developer", "Code, tools and the machine", "Indigo Night", [(.github, .medium), (.cpu, .small), (.memory, .small), (.jsonFormat, .small), (.regex, .small), (.agents, .medium), (.snippets, .small)]),
        DockSetup("Designer", "Colours, ratios and screenshots", "Neon Dusk", [(.colorPicker, .medium), (.contrast, .small), (.gradient, .small), (.aspectRatio, .small), (.screenshots, .medium), (.converter, .small)]),
        DockSetup("Writer", "Notes, text tools and quiet", "Sand", [(.notes, .medium), (.textTools, .small), (.quote, .medium), (.ambient, .small), (.journal, .small), (.progress, .small)]),
        DockSetup("Student", "Timetable, cards and breaks", "Sky", [(.calendar, .medium), (.flashcards, .small), (.pomodoro, .medium), (.countdown, .medium), (.calculator, .small)]),
        DockSetup("Music", "Now playing up front", "Black Cherry", [(.nowPlaying, .wide), (.audio, .medium), (.metronome, .small), (.ambient, .small)]),
        DockSetup("Health", "Water, rest and moving", "Mint", [(.water, .small), (.breathing, .small), (.eyeRest, .small), (.habits, .medium), (.mood, .small), (.caffeine, .small)]),
        DockSetup("Traveller", "Two time zones, two currencies", "Deep Sea", [(.clock, .medium), (.weather, .medium), (.currency, .medium), (.converter, .small), (.meetingPlanner, .small), (.battery, .small)]),
        DockSetup("Money", "Spending and prices", "Emerald", [(.expenses, .medium), (.stocks, .medium), (.currency, .medium), (.tipSplit, .small), (.loan, .small)]),
        DockSetup("Mac Monitor", "How the Mac is doing", "Steel", [(.systemStats, .medium), (.processes, .small), (.disk, .small), (.network, .medium), (.battery, .small), (.bluetooth, .small)]),
        DockSetup("Meetings", "Join, note, mute", "Lilac", [(.calendar, .medium), (.meetingPlanner, .small), (.audio, .small), (.notes, .medium), (.voiceMemo, .small), (.keepAwake, .small)]),
        DockSetup("File Desk", "Everything you're moving around", "Glacier", [(.shelf, .medium), (.downloads, .medium), (.recentFiles, .small), (.clipboard, .medium), (.folderPeek, .small)]),
        DockSetup("Evening", "Wind down", "Midnight Plum", [(.sleepCalc, .small), (.moonPhase, .small), (.nowPlaying, .medium), (.journal, .small), (.ambient, .small), (.breathing, .small)]),
        DockSetup("Fitness", "Intervals, fasting and goals", "Ember", [(.intervals, .medium), (.stopwatch, .medium), (.water, .small), (.fasting, .medium), (.goals, .small)]),
        DockSetup("Minimal", "The time and nothing to fiddle with", "Paper", [(.clock, .medium), (.dateInfo, .small), (.weather, .small)])
    ]

    func apply(to config: inout DockConfig) {
        Palette.named(palette).apply(to: &config)
        let kept = config.items.filter { $0.kind != .widget }
        var items = kept
        // Separators left dangling at the end by the old widgets would double up with ours.
        while let last = items.last, last.kind == .separator || last.kind == .spacer { items.removeLast() }
        if !items.isEmpty { items.append(DockItem(kind: .separator)) }
        for (kind, size) in widgets {
            var item = DockItem.widget(kind)
            item.widgetSize = size
            items.append(item)
        }
        config.items = items
    }
}
