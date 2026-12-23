import AppKit
import SwiftUI

// v1.3 design tokens. Every colour, radius and timing the dock, tiles, popovers and the
// widget browser use is named here. Tiles never use literal colours: they read `ctx.ink`
// (or the `tileInk` environment value inside shared components), which comes from the
// active theme.

/// The looks LagoonDock ships. "Dark Glass" is Milan's written spec and the default.
enum HarborThemeID: String, Codable, CaseIterable, Identifiable {
    case darkGlass, contrast, frostedBlue, clearGlass
    // Legacy tile surfaces from v1.2 and v1.1, kept for people who liked them.
    case smokedGlass, colorful

    var id: String { rawValue }

    static let current: [HarborThemeID] = [.darkGlass, .contrast, .frostedBlue, .clearGlass]
    static let legacy: [HarborThemeID] = [.smokedGlass, .colorful]

    var title: String {
        switch self {
        case .darkGlass: return "Dark Glass"
        case .contrast: return "Contrast"
        case .frostedBlue: return "Frosted Blue"
        case .clearGlass: return "Clear Glass"
        case .smokedGlass: return "Smoked Glass (v1.2)"
        case .colorful: return "Colourful (v1.1)"
        }
    }

    var blurb: String {
        switch self {
        case .darkGlass: return "Dark translucent dock, near-black tiles, one accent per widget"
        case .contrast: return "Black and white tiles, orange and lime accents"
        case .frostedBlue: return "Every tile in one clear blue with a frosted edge"
        case .clearGlass: return "Light glass panes, dark type, one lime highlight"
        case .smokedGlass: return "Dark glass tiles on macOS 26"
        case .colorful: return "Bright gradient tiles"
        }
    }

    /// True when popovers, the widget browser and a theme-following dock are light.
    var isLight: Bool {
        switch self {
        case .contrast, .frostedBlue, .clearGlass: return true
        case .darkGlass, .smokedGlass, .colorful: return false
        }
    }
}

/// Fixed tokens (the spec's CSS variables) and the per-theme lookups.
enum HarborTheme {
    static func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: a)
    }

    /// A colour with a bright value for dark surfaces and a deep one for light surfaces, picked
    /// from the colour scheme of whatever it is drawn on. Popovers and the widget browser take
    /// their scheme from the theme, tiles from their ink, and Settings from macOS.
    static func adaptive(dark: Int, light: Int) -> Color {
        let darkNS = nsColor(dark)
        let lightNS = nsColor(light)
        return Color(nsColor: NSColor(name: nil, dynamicProvider: { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? darkNS : lightNS
        }))
    }

    private static func nsColor(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    // MARK: Spec tokens (Dark Glass)

    /// `--dock-bg`: rgba(18, 19, 23, 0.78) over a behind-window blur.
    static let dockBase = rgb(18, 19, 23)
    static let dockOpacity: Double = 0.78
    /// `--dock-radius`
    static let dockRadius: CGFloat = 22
    /// `--popover-bg`
    static let popover = rgb(0x16, 0x17, 0x1B)
    /// The 1 px border on popovers, the browser and the dock: white at 10%.
    static let hairline = Color.white.opacity(0.10)
    /// `--tile-bg`: linear-gradient(180deg, rgba(28, 30, 36, 0.95) 0%, #141518 100%)
    static let tileTop = rgb(28, 30, 36, 0.95)
    static let tileBottom = rgb(0x14, 0x15, 0x18)
    static let tileBorder = Color.white.opacity(0.08)
    /// `--tile-radius`
    static let tileRadius: CGFloat = 16
    /// `--text-primary`
    static let textPrimary = rgb(0xF5, 0xF5, 0xF7)
    /// `--text-secondary`
    static let textSecondary = rgb(0x9C, 0xA3, 0xAF)
    /// `--accent-water` and its set.
    static let accentWater = adaptive(dark: 0x7DD3FC, light: 0x005A8F)
    static let waterFill = rgb(0x03, 0x69, 0xA1)
    /// A paler water for light tiles, so the navy label stays readable over it.
    static let waterFillOnLight = rgb(0x38, 0xBD, 0xF8)
    static let waterCrestOnLight = rgb(0x02, 0x84, 0xC7)
    /// Back wave 40%, front wave 55% (the spec's 40–55% range).
    static let waterFillBackOpacity: Double = 0.40
    static let waterFillFrontOpacity: Double = 0.55
    static let waterCrest = rgb(0x7D, 0xD3, 0xFC)
    static let waterLabel = rgb(0xE0, 0xF2, 0xFE)
    /// Label over the pale fill on light tiles.
    static let waterLabelOnLight = rgb(0x04, 0x1A, 0x2B)
    /// `--accent-ok`, `--accent-warn`, `--accent-danger`
    static let accentOK = adaptive(dark: 0x22C55E, light: 0x166534)
    static let accentWarn = adaptive(dark: 0xF59E0B, light: 0xA84606)
    static let accentDanger = adaptive(dark: 0xEF4444, light: 0xB91C1C)
    /// Text or a glyph on top of an accent fill.
    static let onAccent = adaptive(dark: 0x16171B, light: 0xFFFFFF)

    /// Extra hues for per-widget accents on Dark Glass (one accent per widget, used sparingly).
    enum Hue {
        static let blue = HarborTheme.adaptive(dark: 0x60A5FA, light: 0x1D4ED8)
        static let indigo = HarborTheme.adaptive(dark: 0x818CF8, light: 0x4338CA)
        static let violet = HarborTheme.adaptive(dark: 0xA78BFA, light: 0x6D28D9)
        static let pink = HarborTheme.adaptive(dark: 0xF472B6, light: 0xBE185D)
        static let teal = HarborTheme.adaptive(dark: 0x2DD4BF, light: 0x0F766E)
        static let yellow = HarborTheme.adaptive(dark: 0xFACC15, light: 0x7A5B00)
        static let slate = HarborTheme.adaptive(dark: 0x94A3B8, light: 0x475569)
    }

    // MARK: Motion

    static let pressScale: CGFloat = 0.97
    /// 120 ms cubic-bezier(0.22, 1, 0.36, 1)
    static let press = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.12)
    /// Widget magnification follows the pointer with a short, critically damped spring, so the
    /// 30 Hz pointer samples are interpolated at display refresh without overshoot.
    static let magnify = Animation.spring(response: 0.2, dampingFraction: 1.0)
    /// Gauge, ring and bar changes: 700 ms damped ease-out (spec: 650–800 ms).
    static let gaugeDuration: Double = 0.70
    static let gauge = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.70)
    /// Water level changes.
    static let waterDuration: Double = 0.72
    /// Wave amplitude stays inside the spec's 3–5 pt.
    static let waveAmplitudeMin: CGFloat = 3
    static let waveAmplitudeMax: CGFloat = 5

    /// Damped ease-out from 0 to 1 (a critically damped step response, normalised to end on 1).
    static func dampedEaseOut(_ t: Double) -> Double {
        let x = max(0, min(1, t))
        let w = 7.0
        let raw = 1 - (1 + w * x) * exp(-w * x)
        let end = 1 - (1 + w) * exp(-w)
        return raw / end
    }

    // MARK: Per-theme surfaces outside tiles

    /// Colour laid over the behind-window blur for a dock that follows the theme.
    static func dockTint(_ theme: HarborThemeID) -> Color {
        switch theme {
        case .darkGlass, .smokedGlass, .colorful: return dockBase.opacity(dockOpacity)
        case .contrast: return rgb(0xD9, 0xD9, 0xDC, 0.72)
        case .frostedBlue: return rgb(0xDD, 0xE3, 0xEE, 0.72)
        case .clearGlass: return Color.white.opacity(0.45)
        }
    }

    static func dockBorder(_ theme: HarborThemeID) -> Color {
        theme.isLight ? Color.white.opacity(0.55) : hairline
    }

    static func dockCornerRadius(_ theme: HarborThemeID) -> CGFloat {
        switch theme {
        case .darkGlass, .smokedGlass, .colorful: return dockRadius
        case .contrast, .frostedBlue, .clearGlass: return 26
        }
    }

    /// Popover and widget-browser background.
    static func panelBackground(_ theme: HarborThemeID) -> Color {
        switch theme {
        case .darkGlass, .smokedGlass, .colorful: return popover
        case .contrast: return rgb(0xF4, 0xF4, 0xF5)
        case .frostedBlue: return rgb(0xEE, 0xF0, 0xF4)
        case .clearGlass: return rgb(0xF3, 0xF6, 0xF9)
        }
    }

    static func panelBackgroundNS(_ theme: HarborThemeID) -> NSColor {
        switch theme {
        case .darkGlass, .smokedGlass, .colorful: return NSColor(srgbRed: 0x16 / 255.0, green: 0x17 / 255.0, blue: 0x1B / 255.0, alpha: 1)
        case .contrast: return NSColor(srgbRed: 0xF4 / 255.0, green: 0xF4 / 255.0, blue: 0xF5 / 255.0, alpha: 1)
        case .frostedBlue: return NSColor(srgbRed: 0xEE / 255.0, green: 0xF0 / 255.0, blue: 0xF4 / 255.0, alpha: 1)
        case .clearGlass: return NSColor(srgbRed: 0xF3 / 255.0, green: 0xF6 / 255.0, blue: 0xF9 / 255.0, alpha: 1)
        }
    }

    static func panelBorder(_ theme: HarborThemeID) -> Color {
        theme.isLight ? Color.black.opacity(0.10) : hairline
    }

    /// Highlight for the selected chip in the browser and popovers, with its text colour.
    static func chipFill(_ theme: HarborThemeID) -> Color {
        switch theme {
        case .darkGlass, .smokedGlass, .colorful: return textPrimary
        case .contrast: return rgb(0x11, 0x11, 0x11)
        case .frostedBlue: return rgb(0x1F, 0x54, 0xC4)
        case .clearGlass: return rgb(0xC5, 0xEE, 0x4F)
        }
    }

    static func chipText(_ theme: HarborThemeID) -> Color {
        switch theme {
        case .darkGlass, .smokedGlass, .colorful: return popover
        case .contrast, .frostedBlue: return Color.white
        case .clearGlass: return rgb(0x1B, 0x25, 0x30)
        }
    }

    static func colorScheme(_ theme: HarborThemeID) -> ColorScheme {
        theme.isLight ? .light : .dark
    }

    static func appearance(_ theme: HarborThemeID) -> NSAppearance? {
        NSAppearance(named: theme.isLight ? NSAppearance.Name.aqua : NSAppearance.Name.darkAqua)
    }

    // MARK: Tile geometry

    /// Corner radius for a tile of the given height. Dark Glass is the spec's 16 pt; it only
    /// shrinks on tiles too short to carry it. The other themes scale from their catalogues.
    static func tileCornerRadius(_ theme: HarborThemeID, tile: CGFloat) -> CGFloat {
        switch theme {
        case .darkGlass: return min(tileRadius, max(8, tile * 0.34))
        case .contrast: return min(28, max(8, tile * 0.36))
        case .frostedBlue: return min(38, max(8, tile * 0.41))
        case .clearGlass: return min(24, max(8, tile * 0.37))
        case .smokedGlass, .colorful: return min(20, max(9, tile * 0.3))
        }
    }
}

// MARK: - Ink: what a tile draws with

/// The colours and weights one tile uses. Resolved per tile, because Contrast alternates
/// white and black tiles and Frosted Blue treats tall tiles differently.
struct TileInk {
    var primary: Color
    var secondary: Color
    var tertiary: Color
    /// Unfilled part of rings, bars and dot grids.
    var track: Color
    /// Resting background of round buttons and chips.
    var well: Color
    /// Hairlines inside a tile (dividers, thumbnail borders).
    var divider: Color
    /// Rings, charts and highlighted text. nil means "the widget's own accent".
    var line: Color?
    /// Fill of an active button or chip. nil means "the widget's own accent".
    var fill: Color?
    /// Glyph or text on top of `fill`.
    var onFill: Color
    var ok: Color
    var warn: Color
    var danger: Color
    var numberWeight: Font.Weight
    var symbolWeight: Font.Weight
    /// Weather glyphs keep their own colours only where they read well.
    var multicolorSymbols: Bool
    /// The tile behind the content is light (drives the water label and soft shadows).
    var isLight: Bool

    /// A widget-specific colour, or the theme's single line colour on monochrome themes.
    func tint(_ own: Color) -> Color { line ?? own }
    func buttonFill(_ own: Color) -> Color { fill ?? own }

    static let darkGlass = TileInk(
        primary: HarborTheme.textPrimary,
        secondary: HarborTheme.textSecondary,
        tertiary: HarborTheme.textSecondary.opacity(0.62),
        track: Color.white.opacity(0.10),
        well: Color.white.opacity(0.08),
        divider: Color.white.opacity(0.08),
        line: nil, fill: nil, onFill: Color.white,
        ok: HarborTheme.accentOK, warn: HarborTheme.accentWarn, danger: HarborTheme.accentDanger,
        numberWeight: .semibold, symbolWeight: .semibold,
        multicolorSymbols: true, isLight: false)

    static let contrastWhite = TileInk(
        primary: HarborTheme.rgb(0x11, 0x11, 0x11),
        secondary: HarborTheme.rgb(0x5C, 0x5C, 0x61),
        tertiary: HarborTheme.rgb(0x5C, 0x5C, 0x61).opacity(0.75),
        track: HarborTheme.rgb(0xEC, 0xEC, 0xEE),
        well: HarborTheme.rgb(0xEC, 0xEC, 0xEE),
        divider: Color.black.opacity(0.10),
        line: HarborTheme.rgb(0xCF, 0x3A, 0x1A), fill: HarborTheme.rgb(0xCF, 0x3A, 0x1A), onFill: Color.white,
        ok: HarborTheme.rgb(0x11, 0x11, 0x11), warn: HarborTheme.rgb(0xCF, 0x3A, 0x1A), danger: HarborTheme.rgb(0xCF, 0x3A, 0x1A),
        numberWeight: .semibold, symbolWeight: .semibold,
        multicolorSymbols: false, isLight: true)

    static let contrastBlack = TileInk(
        primary: Color.white,
        secondary: HarborTheme.rgb(0xB0, 0xB0, 0xB5),
        tertiary: HarborTheme.rgb(0xB0, 0xB0, 0xB5).opacity(0.7),
        track: HarborTheme.rgb(0x30, 0x30, 0x33),
        well: HarborTheme.rgb(0x30, 0x30, 0x33),
        divider: Color.white.opacity(0.12),
        line: HarborTheme.rgb(0xD4, 0xF2, 0x4A), fill: HarborTheme.rgb(0xD4, 0xF2, 0x4A), onFill: HarborTheme.rgb(0x11, 0x11, 0x11),
        ok: HarborTheme.rgb(0xD4, 0xF2, 0x4A), warn: HarborTheme.rgb(0xE8, 0x49, 0x2A), danger: HarborTheme.rgb(0xE8, 0x49, 0x2A),
        numberWeight: .semibold, symbolWeight: .semibold,
        multicolorSymbols: false, isLight: false)

    /// Frosted Blue: everything in the tile sits on blue, so text and lines are white and
    /// controls are white pills with blue glyphs.
    static let frostedBlue = TileInk(
        primary: Color.white,
        secondary: HarborTheme.rgb(0xF1, 0xF6, 0xFF),
        tertiary: HarborTheme.rgb(0xF1, 0xF6, 0xFF).opacity(0.78),
        track: Color.white.opacity(0.35),
        well: Color.white.opacity(0.22),
        divider: Color.white.opacity(0.30),
        line: Color.white, fill: Color.white, onFill: HarborTheme.rgb(0x1F, 0x54, 0xC4),
        ok: Color.white, warn: Color.white, danger: Color.white,
        numberWeight: .medium, symbolWeight: .medium,
        multicolorSymbols: false, isLight: false)

    static let clearGlass = TileInk(
        primary: HarborTheme.rgb(0x1B, 0x25, 0x30),
        secondary: HarborTheme.rgb(0x46, 0x52, 0x5F),
        tertiary: HarborTheme.rgb(0x46, 0x52, 0x5F).opacity(0.8),
        track: HarborTheme.rgb(27, 37, 48, 0.12),
        well: HarborTheme.rgb(27, 37, 48, 0.07),
        divider: HarborTheme.rgb(27, 37, 48, 0.14),
        line: HarborTheme.rgb(0x1B, 0x25, 0x30), fill: HarborTheme.rgb(0xC5, 0xEE, 0x4F), onFill: HarborTheme.rgb(0x1B, 0x25, 0x30),
        ok: HarborTheme.rgb(0x1B, 0x25, 0x30), warn: HarborTheme.rgb(0x9A, 0x4A, 0x06), danger: HarborTheme.rgb(0xB4, 0x23, 0x18),
        numberWeight: .medium, symbolWeight: .light,
        multicolorSymbols: false, isLight: true)

    /// v1.2 dark tiles (also the base for Smoked Glass).
    static let smoked = TileInk(
        primary: Color.white.opacity(0.94),
        secondary: Color.white.opacity(0.56),
        tertiary: Color.white.opacity(0.32),
        track: Color.white.opacity(0.12),
        well: Color.white.opacity(0.07),
        divider: Color.white.opacity(0.08),
        line: nil, fill: nil, onFill: Color.white,
        ok: HarborTheme.accentOK, warn: HarborTheme.accentWarn, danger: HarborTheme.accentDanger,
        numberWeight: .semibold, symbolWeight: .semibold,
        multicolorSymbols: true, isLight: false)

    /// v1.1 gradients: everything white.
    static let colorful = TileInk(
        primary: Color.white.opacity(0.96),
        secondary: Color.white.opacity(0.88),
        tertiary: Color.white.opacity(0.72),
        track: Color.white.opacity(0.22),
        well: Color.white.opacity(0.16),
        divider: Color.white.opacity(0.16),
        line: Color.white, fill: Color.white.opacity(0.35), onFill: Color.white,
        ok: Color.white, warn: Color.white, danger: Color.white,
        numberWeight: .semibold, symbolWeight: .semibold,
        multicolorSymbols: true, isLight: false)
}

extension HarborThemeID {
    /// Ink for one tile. `slot` is the widget's position among the dock's widgets.
    func ink(slot: Int) -> TileInk {
        switch self {
        case .darkGlass: return .darkGlass
        case .contrast: return slot % 2 == 0 ? .contrastWhite : .contrastBlack
        case .frostedBlue: return .frostedBlue
        case .clearGlass: return .clearGlass
        case .smokedGlass: return .smoked
        case .colorful: return .colorful
        }
    }
}

private struct TileInkKey: EnvironmentKey {
    static let defaultValue = TileInk.darkGlass
}

extension EnvironmentValues {
    /// The ink of the tile a shared component is drawn in.
    var tileInk: TileInk {
        get { self[TileInkKey.self] }
        set { self[TileInkKey.self] = newValue }
    }
}

/// Switching theme from Settings.
@MainActor
enum HarborThemeSwitch {
    /// How things looked before a theme replaced the docks' own colours.
    struct Before {
        let theme: HarborThemeID
        let docks: [DockConfig]
    }

    /// `everyDock` also puts the theme on docks with a look, colours or picture of their own.
    /// Returns what to pass to `restore` when that changed any of them.
    @discardableResult
    static func select(_ theme: HarborThemeID, everyDock: Bool = false) -> Before? {
        let store = HarborStore.shared
        var before: Before?
        if everyDock {
            let old = store.state.docks
            var docks = old
            for i in docks.indices { docks[i].wearTheme() }
            if docks != old {
                before = Before(theme: store.state.widgets.theme, docks: old)
                store.state.docks = docks
            }
        }
        apply(theme)
        return before
    }

    /// Glass for every dock, whatever it wears now.
    static func wear(_ glass: GlassLook) -> Before? {
        let store = HarborStore.shared
        let old = store.state.docks
        var docks = old
        for i in docks.indices { glass.apply(to: &docks[i]) }
        guard docks != old else { return nil }
        let before = Before(theme: store.state.widgets.theme, docks: old)
        store.state.docks = docks
        apply(before.theme)
        return before
    }

    static func restore(_ before: Before) {
        let store = HarborStore.shared
        for old in before.docks {
            if let i = store.state.docks.firstIndex(where: { $0.id == old.id }) { store.state.docks[i].takeLook(from: old) }
        }
        apply(before.theme)
    }

    private static func apply(_ theme: HarborThemeID) {
        let store = HarborStore.shared
        store.state.widgets.theme = theme
        // Keep the v1.2 field in step, so an older build opening this file shows a close match.
        switch theme {
        case .smokedGlass: store.state.widgets.tileSurface = .glass
        case .colorful: store.state.widgets.tileSurface = .colorful
        case .darkGlass, .contrast, .frostedBlue, .clearGlass: store.state.widgets.tileSurface = .dark
        }
        PopoverController.shared.close()
        for controller in DockManager.shared.allControllers { controller.relayout() }
    }
}

// MARK: - Magnified widget tile

/// A widget tile laid out at `baseTile × scale`. The scale is animatable, so while the dock
/// magnifies, the tile is re-laid out at every frame (type and strokes stay sharp) instead of
/// being stretched as a bitmap.
struct MagnifiedWidgetTile: View, Animatable {
    let item: DockItem
    let baseTile: CGFloat
    let vertical: Bool
    let slot: Int
    var scale: CGFloat

    var animatableData: CGFloat {
        get { scale }
        set { scale = newValue }
    }

    var body: some View {
        WidgetTile(item: item, tile: baseTile * scale, vertical: vertical, slot: slot)
    }
}

// MARK: - Press feedback

/// Scale 0.97 over 120 ms for every button inside a tile.
struct TilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? HarborTheme.pressScale : 1)
            .animation(HarborTheme.press, value: configuration.isPressed)
    }
}

// MARK: - Theme preview (Settings › Widgets)

/// A small live sample of a theme: its dock strip with three tiles.
struct ThemePreviewCard: View {
    let theme: HarborThemeID
    let selected: Bool

    var body: some View {
        let tile: CGFloat = 38
        let outer = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                // A stand-in wallpaper so translucent themes have something to sit on.
                LinearGradient(colors: [HarborTheme.rgb(0x9F, 0xC0, 0xDF), HarborTheme.rgb(0x2F, 0x6F, 0xE0)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 4) {
                    WidgetTile(kind: .clock, size: .small, tile: tile, isPreview: true, slot: 0, themeOverride: theme)
                        .frame(width: tile, height: tile)
                    WidgetTile(kind: .pomodoro, size: .medium, tile: tile, isPreview: true, slot: 1, themeOverride: theme)
                        .frame(width: tile * 2 + 4, height: tile)
                    WidgetTile(kind: .water, size: .small, tile: tile, isPreview: true, slot: 2, themeOverride: theme)
                        .frame(width: tile, height: tile)
                }
                .padding(5)
                .background(
                    RoundedRectangle(cornerRadius: HarborTheme.dockCornerRadius(theme) * 0.6, style: .continuous)
                        .fill(HarborTheme.dockTint(theme))
                )
                .allowsHitTesting(false)
            }
            .frame(height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(theme.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            Text(theme.blurb).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .topLeading)
        }
        .padding(8)
        .background(outer.fill(Color.primary.opacity(selected ? 0.10 : 0.04)))
        .overlay(outer.strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.10), lineWidth: selected ? 2 : 1))
        .contentShape(outer)
    }
}
