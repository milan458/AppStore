import AppKit
import SwiftUI

// MARK: - Tile context and type scale

/// Everything a tile needs to lay itself out: which widget, which size, how big a dock tile is,
/// and (v1.3) which theme it is drawn in.
struct TileContext {
    var kind: WidgetKind
    var size: WidgetSize
    /// Height of one dock tile (the dock's tile size).
    var tile: CGFloat
    var style: String = ""
    var theme: HarborThemeID = .darkGlass
    /// Position among the dock's widgets (Contrast alternates white and black tiles).
    var slot: Int = 0
    /// v1.3: false hides the tile background; content is still clipped to the tile shape.
    var framed = true
    var itemID: UUID? = nil
    var isPreview = false
    /// v1.8: the dock's own colours.
    var look = DockLook()
    /// v1.10: set for content drawn on a picture of its own, such as the sky behind the weather.
    var scene: TileInk? = nil

    /// Colours and weights for this tile. Without a background the content sits on the dock,
    /// so light themes fall back to their dark-on-light ink.
    var ink: TileInk {
        if let scene = scene { return scene }
        if let tone = tone { return .toned(tone, on: surface) }
        if framed { return look.plate.mode == .theme ? theme.ink(slot: slot) : .plateDark }
        if let light = look.lightBackdrop { return light ? .plateLight : .plateDark }
        switch theme {
        case .contrast: return .contrastWhite
        case .frostedBlue, .clearGlass: return .clearGlass
        case .darkGlass, .smokedGlass, .colorful: return theme.ink(slot: slot)
        }
    }

    /// v1.10: the text and accent colours in use, when the tile has a colour of its own.
    var tone: DockTone? {
        if framed { return look.plate.mode == .color || look.plate.mode == .glass ? look.tone : nil }
        guard !look.backdrop.isEmpty else { return nil }
        return look.tone ?? DockTone.derived(from: look.backdrop.map { RGB(hex: $0) })
    }

    /// What the content is drawn on, for keeping it readable.
    private var surface: [String] {
        guard framed else { return look.backdrop }
        let own = look.plate.surface
        guard look.plate.opacity < 0.98, let behind = look.backdrop.first else { return own }
        return own.map { RGB.mix(RGB(hex: behind), RGB(hex: $0), look.plate.opacity).hex }
    }

    /// Accent for rings and highlights: the widget's own on Dark Glass, the look's or theme's colour elsewhere.
    var accent: Color { tint(kind.accent) }
    /// A widget-specific colour that collapses to one accent on looks and themes that have one.
    func tint(_ own: Color) -> Color {
        if let line = ink.line { return line }
        return scene == nil && tone != nil ? AccentPicker.readable(own, on: surface) : own
    }
    /// Fill of an active button or highlighted cell, and what is drawn on top of it.
    var fill: Color { ink.fill ?? tint(kind.accent) }
    var onFill: Color { ink.onFill }
    /// Battery-style level colour: danger up to 20%, warn up to 40%, ok above.
    func level(_ percent: Int) -> Color {
        percent <= 20 ? ink.danger : (percent <= 40 ? ink.warn : ink.ok)
    }
    var pad: CGFloat { max(4, tile * 0.12) }
    /// Rounder tiles need more room at their ends, or the corners cut into text.
    var padX: CGFloat { size == .small ? pad : pad + max(0, radius - tile * 0.3) * 0.5 }
    var radius: CGFloat {
        if let tone = tone { return tile * CGFloat(min(0.5, max(0.1, tone.radius))) }
        return HarborTheme.tileCornerRadius(theme, tile: tile)
    }
    var inner: CGFloat { tile - pad * 2 }

    /// The style id to use, falling back to the widget's first option.
    var resolvedStyle: String {
        if !style.isEmpty, kind.styleOptions.contains(where: { $0.id == style }) { return style }
        return kind.styleOptions.first?.id ?? ""
    }

    /// Plain text in the system font. `scale` is a fraction of the tile height.
    func text(_ scale: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: max(7.5, tile * scale * widthFit), weight: weight, design: design)
    }

    private var design: Font.Design { tone?.font.design ?? .default }
    /// Monospaced letters are wider, so they are drawn a little smaller.
    private var widthFit: CGFloat { tone?.font == .mono ? 0.88 : 1 }

    /// Numbers: system font with tabular digits, so clocks and counters never shift.
    /// The weight comes from the theme unless a tile asks for a specific one.
    func number(_ scale: CGFloat, _ weight: Font.Weight? = nil) -> Font {
        .system(size: max(7.5, tile * scale * widthFit), weight: weight ?? ink.numberWeight, design: design).monospacedDigit()
    }

    /// SF Symbols: the theme decides the stroke weight (thin on Clear Glass).
    func symbol(_ scale: CGFloat) -> Font {
        .system(size: max(7.5, tile * scale), weight: ink.symbolWeight)
    }

    /// Small label above or below a value.
    var caption: Font { text(0.145, .semibold) }
    var body: Font { text(0.17, .medium) }
    var title: Font { text(0.19, .semibold) }
}

// MARK: - Surface

/// The rounded plate every widget sits on, drawn for the active theme.
struct TileChrome<Content: View>: View {
    let ctx: TileContext
    let content: Content

    init(ctx: TileContext, @ViewBuilder content: () -> Content) {
        self.ctx = ctx
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ctx.radius, style: .continuous)
        let ink = ctx.ink
        // Straight on the dock or on glass, whatever is behind the text can change under it.
        let loose = !ctx.framed || (ctx.look.plate.mode == .glass && ctx.scene == nil)
        surface(shape)
            .overlay(
                content
                    .foregroundStyle(ink.primary)
                    .monospacedDigit()
                    .fontDesign(ctx.tone?.font.design)
                    .padding(.vertical, ctx.pad)
                    .padding(.horizontal, ctx.padX)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .shadow(color: !loose ? Color.clear : (ink.isLight ? Color.white.opacity(0.5) : Color.black.opacity(0.45)),
                            radius: loose ? 1.5 : 0, y: 0)
            )
            // Always clipped to the tile shape, also with the background off, so animated
            // fills (water) never spill past the rounded corners.
            .clipShape(shape)
            .contentShape(shape)
            .environment(\.tileInk, ink)
            // Glass, system colours and accents inside a tile follow the tile, never macOS or
            // the dock around it. Without this, Clear Glass turned grey in Dark Mode.
            .environment(\.colorScheme, ink.isLight ? .light : .dark)
            .padding(1)
    }

    @ViewBuilder
    private func surface(_ shape: RoundedRectangle) -> some View {
        if !ctx.framed {
            Color.clear
        } else if ctx.look.plate.mode == .glass {
            GlassTilePlate(look: ctx.look, radius: ctx.radius)
        } else if ctx.look.plate.mode != .theme {
            ZStack {
                if ctx.look.plate.mode == .image {
                    PictureFill(path: ctx.look.plate.image, dim: ctx.look.plate.dim).clipShape(shape)
                } else {
                    ColorFill(hex: ctx.look.plate.hex, hex2: ctx.look.plate.hex2).opacity(ctx.look.plate.opacity).clipShape(shape)
                }
                if ctx.look.plate.isLight {
                    shape.strokeBorder(Color.black.opacity(0.07), lineWidth: 1)
                } else {
                    // A little light from above, so a tile stands off a dock of nearly its own colour.
                    shape.fill(LinearGradient(colors: [Color.white.opacity(0.06), Color.white.opacity(0)], startPoint: .top, endPoint: .center))
                    shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                }
            }
        } else {
            switch ctx.theme {
            case .darkGlass:
                ZStack {
                    shape.fill(LinearGradient(colors: [HarborTheme.tileTop, HarborTheme.tileBottom],
                                              startPoint: .top, endPoint: .bottom))
                    shape.strokeBorder(HarborTheme.tileBorder, lineWidth: 1)
                }
            case .contrast:
                let white = ctx.slot % 2 == 0
                ZStack {
                    shape.fill(white ? Color.white : HarborTheme.rgb(0x16, 0x16, 0x16))
                    shape.strokeBorder(white ? Color.black.opacity(0.06) : Color.white.opacity(0.06), lineWidth: 1)
                }
            case .frostedBlue:
                frostPlate(shape)
            case .clearGlass:
                clearGlassPlate(shape)
            case .smokedGlass:
                if #available(macOS 26, *) {
                    Color.clear
                        .glassEffect(.regular, in: shape)
                        .overlay(shape.fill(Color.black.opacity(0.28)))
                        .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                } else {
                    legacyDarkPlate(shape)
                }
            case .colorful:
                ZStack {
                    shape.fill(WidgetStyle.gradient(for: ctx.kind))
                    shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                }
            }
        }
    }

    /// Frosted Blue. Dock tiles are too short for the catalogue's white-to-blue split, so:
    /// small tiles are solid blue with a soft top highlight, and medium / wide tiles keep the
    /// frosted white only as a lip inside the top padding. Content never sits on the light part.
    private func frostPlate(_ shape: RoundedRectangle) -> some View {
        let top = HarborTheme.rgb(0x35, 0x77, 0xEA)
        let bottom = HarborTheme.rgb(0x2A, 0x66, 0xDC)
        return ZStack {
            if ctx.size == .small {
                shape.fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
                shape.fill(LinearGradient(stops: [
                    Gradient.Stop(color: Color.white.opacity(0.22), location: 0),
                    Gradient.Stop(color: Color.white.opacity(0), location: 0.14)
                ], startPoint: .top, endPoint: .bottom))
            } else {
                shape.fill(LinearGradient(stops: [
                    Gradient.Stop(color: HarborTheme.rgb(0xF5, 0xF7, 0xFB), location: 0),
                    Gradient.Stop(color: HarborTheme.rgb(0xDD, 0xE7, 0xF8), location: 0.035),
                    Gradient.Stop(color: HarborTheme.rgb(0x3F, 0x7F, 0xF0), location: 0.11),
                    Gradient.Stop(color: bottom, location: 1)
                ], startPoint: .top, endPoint: .bottom))
            }
            shape.strokeBorder(Color.white, lineWidth: 1)
        }
    }

    /// Clear Glass: white at 78% with a 90% white border, over glass on macOS 26. On macOS 14–15
    /// the pane is drawn straight onto the dock's own behind-window blur (an AppKit blur view
    /// per tile would not follow the tile's hover and press scaling).
    @ViewBuilder
    private func clearGlassPlate(_ shape: RoundedRectangle) -> some View {
        if #available(macOS 26, *) {
            Color.clear
                .glassEffect(.regular, in: shape)
                .overlay(shape.fill(Color.white.opacity(0.78)))
                .overlay(shape.strokeBorder(Color.white.opacity(0.9), lineWidth: 1))
        } else {
            ZStack {
                shape.fill(Color.white.opacity(0.78))
                shape.strokeBorder(Color.white.opacity(0.9), lineWidth: 1)
            }
        }
    }

    private func legacyDarkPlate(_ shape: RoundedRectangle) -> some View {
        ZStack {
            shape.fill(LinearGradient(colors: [Color(white: 0.135), Color(white: 0.075)],
                                      startPoint: .top, endPoint: .bottom))
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
                                              startPoint: .top, endPoint: .bottom),
                               lineWidth: 0.8)
        }
    }
}

// MARK: - Charts

/// Line chart for a short ring buffer. Values are 0...1 unless `autoscale` is on.
struct Sparkline: View {
    let values: [Double]
    var tint: Color = .accentColor
    var lineWidth: CGFloat = 1.5
    var fill: Bool = false
    var autoscale: Bool = false
    var showsBackground: Bool = true

    var body: some View {
        Canvas { context, size in
            let pts = Sparkline.points(values, in: size, lineWidth: lineWidth, autoscale: autoscale)
            guard pts.count > 1 else { return }
            var line = Path()
            line.move(to: pts[0])
            for p in pts.dropFirst() { line.addLine(to: p) }
            if fill {
                var area = line
                area.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: size.height))
                area.addLine(to: CGPoint(x: pts[0].x, y: size.height))
                area.closeSubpath()
                context.fill(area, with: .linearGradient(Gradient(colors: [tint.opacity(0.38), tint.opacity(0)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            context.stroke(line, with: .color(tint),
                           style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(showsBackground ? 0.05 : 0)))
    }

    static func points(_ values: [Double], in size: CGSize, lineWidth: CGFloat, autoscale: Bool) -> [CGPoint] {
        let n = values.count
        guard n > 1, size.width > 0, size.height > 0 else { return [] }
        var top = 1.0
        if autoscale {
            top = max(values.max() ?? 1, 0.000001)
        }
        let usable = max(1, size.height - lineWidth)
        var result: [CGPoint] = []
        result.reserveCapacity(n)
        for (i, v) in values.enumerated() {
            let x = size.width * CGFloat(i) / CGFloat(n - 1)
            let f = CGFloat(max(0, min(1, v / top)))
            result.append(CGPoint(x: x, y: lineWidth / 2 + usable * (1 - f)))
        }
        return result
    }
}

/// Progress ring with an optional centre view.
struct RingGauge<Center: View>: View {
    let value: Double
    var tint: Color
    var lineWidth: CGFloat
    let center: Center
    @Environment(\.tileInk) private var ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(value: Double, tint: Color, lineWidth: CGFloat, @ViewBuilder center: () -> Center) {
        self.value = value
        self.tint = tint
        self.lineWidth = lineWidth
        self.center = center()
    }

    var body: some View {
        ZStack {
            Circle().stroke(ink.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(max(0.001, min(1, value))))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // v1.3: value changes ease over 700 ms (damped ease-out); instant with Reduce Motion.
                .animation(reduceMotion ? nil : HarborTheme.gauge, value: value)
            center
        }
        .padding(lineWidth / 2)
        .aspectRatio(1, contentMode: .fit)
    }
}

extension RingGauge where Center == EmptyView {
    init(value: Double, tint: Color, lineWidth: CGFloat) {
        self.init(value: value, tint: tint, lineWidth: lineWidth) { EmptyView() }
    }
}

/// A grid of dots: filled ones are done, the next one is "now", the rest are to come.
struct DotGridProgress: View {
    let total: Int
    let filled: Int
    let columns: Int
    var tint: Color
    @Environment(\.tileInk) private var ink

    var body: some View {
        let ink = self.ink
        return Canvas { context, size in
            let cols = max(1, columns)
            let count = max(1, total)
            let rows = Int(ceil(Double(count) / Double(cols)))
            let cell = min(size.width / CGFloat(cols), size.height / CGFloat(max(1, rows)))
            let dot = cell * 0.7
            let gridW = cell * CGFloat(cols)
            let gridH = cell * CGFloat(rows)
            let ox = (size.width - gridW) / 2
            let oy = (size.height - gridH) / 2
            for i in 0..<count {
                let r = i / cols
                let c = i % cols
                let rect = CGRect(x: ox + CGFloat(c) * cell + (cell - dot) / 2,
                                  y: oy + CGFloat(r) * cell + (cell - dot) / 2,
                                  width: dot, height: dot)
                let color: Color
                if i < filled {
                    color = tint
                } else if i == filled {
                    color = tint.opacity(0.45)
                } else {
                    color = ink.track
                }
                context.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
    }
}

/// Tiny bar chart (last value highlighted).
struct MiniBarRow: View {
    let values: [Double]
    var tint: Color
    var highlightLast = true
    @Environment(\.tileInk) private var ink

    var body: some View {
        let ink = self.ink
        return Canvas { context, size in
            let n = values.count
            guard n > 0 else { return }
            let top = max(values.max() ?? 1, 0.000001)
            let slot = size.width / CGFloat(n)
            let w = max(1.5, slot * 0.58)
            for (i, v) in values.enumerated() {
                let h = max(w, size.height * CGFloat(max(0, v) / top))
                let rect = CGRect(x: CGFloat(i) * slot + (slot - w) / 2, y: size.height - h, width: w, height: h)
                let last = i == n - 1
                let color = v <= 0 ? ink.track : (highlightLast && !last ? tint.opacity(0.45) : tint)
                context.fill(Path(roundedRect: rect, cornerRadius: w / 2), with: .color(color))
            }
        }
    }
}

// MARK: - Controls

/// Round icon button used for quick toggles and media controls inside tiles.
struct IconToggleButton: View {
    let symbol: String
    /// Draws a widget's own icon instead of `symbol`.
    var icon: WidgetKind? = nil
    var isOn: Bool = false
    var tint: Color
    let diameter: CGFloat
    var help: String = ""
    let action: () -> Void
    @Environment(\.tileInk) private var ink

    var body: some View {
        Button(action: action) {
            glyph
                .foregroundStyle(isOn ? ink.onFill : ink.primary.opacity(0.85))
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(isOn ? ink.buttonFill(tint) : ink.well))
                .overlay(Circle().strokeBorder(ink.divider, lineWidth: 0.75))
                .contentShape(Circle())
        }
        .buttonStyle(TilePressStyle())
        .help(help)
    }

    @ViewBuilder
    private var glyph: some View {
        if let icon = icon {
            WidgetArt(kind: icon, side: diameter * 0.72)
        } else {
            Image(systemName: symbol).font(.system(size: diameter * 0.42, weight: ink.symbolWeight))
        }
    }
}

/// Square artwork / thumbnail with a placeholder symbol.
struct ArtworkThumb: View {
    let image: NSImage?
    var symbol: String = "music.note"
    let side: CGFloat
    var radius: CGFloat = 6
    @Environment(\.tileInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if let image = image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
            } else {
                shape.fill(ink.well)
                Image(systemName: symbol)
                    .font(.system(size: side * 0.4, weight: .semibold))
                    .foregroundStyle(ink.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(ink.divider, lineWidth: 0.75))
    }
}

/// Thin progress bar.
struct ThinBar: View {
    let value: Double
    var tint: Color
    var height: CGFloat = 3
    @Environment(\.tileInk) private var ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(ink.track)
                Capsule().fill(tint).frame(width: max(height, CGFloat(max(0, min(1, value))) * geo.size.width))
                    .animation(reduceMotion ? nil : HarborTheme.gauge, value: value)
            }
        }
        .frame(height: height)
    }
}

/// Icon in a small rounded well, used as a leading glyph on list-like tiles.
struct GlyphWell: View {
    /// The widget whose own icon to draw; `symbol` is for anything that is not a widget.
    var kind: WidgetKind? = nil
    var symbol: String = ""
    var tint: Color
    let side: CGFloat

    var body: some View {
        if let kind = kind {
            // A full-colour object needs no well behind it.
            WidgetArt(kind: kind, side: side)
        } else {
            Image(systemName: symbol).font(.system(size: side * 0.46, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: side, height: side)
                .background(RoundedRectangle(cornerRadius: side * 0.28, style: .continuous).fill(tint.opacity(0.16)))
        }
    }
}

/// Hairline divider for splitting a wide tile into columns.
struct TileDivider: View {
    @Environment(\.tileInk) private var ink

    var body: some View {
        Rectangle().fill(ink.divider).frame(width: 1).padding(.vertical, 2)
    }
}

// MARK: - Clock faces

struct AnalogClockFace: View {
    let date: Date
    var zone: TimeZone = .current
    var tint: Color
    var showSeconds = true

    var body: some View {
        // v1.10: a white dial on every look, like a real clock.
        let dark = HarborTheme.rgb(0x1B, 0x1F, 0x27)
        let second = AccentPicker.readable(tint, on: ["#FFFFFF"], ratio: 3)
        return Canvas { context, size in
            let side = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = side / 2
            let dial = Path(ellipseIn: CGRect(x: c.x - r + 0.5, y: c.y - r + 0.5, width: side - 1, height: side - 1))
            context.fill(dial, with: .linearGradient(Gradient(colors: [Color.white, HarborTheme.rgb(0xEE, 0xF1, 0xF5)]),
                                                     startPoint: CGPoint(x: c.x, y: c.y - r), endPoint: CGPoint(x: c.x, y: c.y + r)))
            context.stroke(dial, with: .color(Color.black.opacity(0.16)), lineWidth: 1)
            for i in 0..<12 {
                let a = Double(i) / 12 * 2 * .pi
                let long = i % 3 == 0
                let outer = r * 0.88
                let inner = r * (long ? 0.7 : 0.78)
                var tick = Path()
                tick.move(to: CGPoint(x: c.x + CGFloat(sin(a)) * inner, y: c.y - CGFloat(cos(a)) * inner))
                tick.addLine(to: CGPoint(x: c.x + CGFloat(sin(a)) * outer, y: c.y - CGFloat(cos(a)) * outer))
                context.stroke(tick, with: .color(dark.opacity(long ? 0.9 : 0.45)),
                               style: StrokeStyle(lineWidth: max(0.8, side * (long ? 0.035 : 0.02)), lineCap: .round))
            }
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = zone
            let comps = cal.dateComponents([.hour, .minute, .second], from: date)
            let s = Double(comps.second ?? 0)
            let m = Double(comps.minute ?? 0) + s / 60
            let h = Double((comps.hour ?? 0) % 12) + m / 60
            AnalogClockFace.hand(&context, c, angle: h / 12, length: r * 0.5, width: side * 0.06, color: dark)
            AnalogClockFace.hand(&context, c, angle: m / 60, length: r * 0.75, width: side * 0.045, color: dark)
            if showSeconds {
                AnalogClockFace.hand(&context, c, angle: s / 60, length: r * 0.8, width: max(0.8, side * 0.025), color: second)
            }
            let dot = side * 0.07
            context.fill(Path(ellipseIn: CGRect(x: c.x - dot / 2, y: c.y - dot / 2, width: dot, height: dot)),
                         with: .color(showSeconds ? second : dark))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    static func hand(_ context: inout GraphicsContext, _ c: CGPoint, angle: Double, length: CGFloat, width: CGFloat, color: Color) {
        let a = angle * 2 * .pi
        var p = Path()
        p.move(to: c)
        p.addLine(to: CGPoint(x: c.x + CGFloat(sin(a)) * length, y: c.y - CGFloat(cos(a)) * length))
        context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

/// One split-flap style card.
struct FlipCard: View {
    let text: String
    let height: CGFloat
    @Environment(\.tileInk) private var ink

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: height * 0.16, style: .continuous)
        Text(text)
            .font(.system(size: height * 0.72, weight: .bold).monospacedDigit())
            .foregroundStyle(ink.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(shape.fill(ink.well))
            .overlay(Rectangle().fill(ink.isLight ? Color.white.opacity(0.9) : Color.black.opacity(0.55)).frame(height: max(0.8, height * 0.03)))
            .overlay(shape.strokeBorder(ink.divider, lineWidth: 0.6))
    }
}

/// Half-ellipse sun path between sunrise and sunset, with the sun at the current position.
struct SunArc: View {
    let progress: Double
    var tint: Color
    @Environment(\.tileInk) private var ink

    var body: some View {
        let ink = self.ink
        return Canvas { context, size in
            let rect = CGRect(x: 2, y: 2, width: size.width - 4, height: (size.height - 4) * 2)
            var arc = Path()
            let steps = 40
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let p = SunArc.point(t, rect)
                if i == 0 { arc.move(to: p) } else { arc.addLine(to: p) }
            }
            context.stroke(arc, with: .color(ink.tertiary), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            let clamped = max(0, min(1, progress))
            if clamped > 0 {
                var done = Path()
                let doneSteps = max(1, Int(Double(steps) * clamped))
                for i in 0...doneSteps {
                    let p = SunArc.point(clamped * Double(i) / Double(doneSteps), rect)
                    if i == 0 { done.move(to: p) } else { done.addLine(to: p) }
                }
                context.stroke(done, with: .color(tint), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
            var base = Path()
            base.move(to: CGPoint(x: 0, y: size.height - 1))
            base.addLine(to: CGPoint(x: size.width, y: size.height - 1))
            context.stroke(base, with: .color(ink.track), lineWidth: 0.8)
            if progress > 0 && progress < 1 {
                let sun = SunArc.point(clamped, rect)
                let d: CGFloat = max(5, size.height * 0.16)
                context.fill(Path(ellipseIn: CGRect(x: sun.x - d / 2, y: sun.y - d / 2, width: d, height: d)), with: .color(tint))
            }
        }
    }

    static func point(_ t: Double, _ rect: CGRect) -> CGPoint {
        let a = Double.pi * (1 - t)
        return CGPoint(x: rect.midX + CGFloat(cos(a)) * rect.width / 2,
                       y: rect.midY - CGFloat(sin(a)) * rect.height / 2)
    }
}

// MARK: - Small helpers

/// Makes a widget's own colour readable on a coloured tile (the Vivid accent mode).
enum AccentPicker {
    // Only used while drawing, on the main thread.
    private static var made: [String: Color] = [:]

    static func readable(_ color: Color, on surface: [String], ratio: Double = 4.5) -> Color {
        let colors = surface.map { RGB(hex: $0) }
        let light = RGB.prefersDarkText(colors)
        // Accents have a version for light tiles and one for dark; pick by the tile, not by macOS.
        var hex = "#FFFFFF"
        NSAppearance(named: light ? .aqua : .darkAqua)?.performAsCurrentDrawingAppearance {
            hex = (NSColor(color).usingColorSpace(.sRGB) ?? .white).hexString
        }
        let key = hex + surface.joined() + String(ratio)
        if let hit = made[key] { return hit }
        let result = RGB(hex: hex).legible(on: colors, ratio).color
        if made.count > 800 { made.removeAll() }
        made[key] = result
        return result
    }
}

extension TileInk {
    /// White, for text on a picture that is dark behind it.
    static let onScene = TileInk(
        primary: Color.white, secondary: Color.white.opacity(0.9), tertiary: Color.white.opacity(0.8),
        track: Color.white.opacity(0.26), well: Color.white.opacity(0.18), divider: Color.white.opacity(0.24),
        line: Color.white, fill: Color.white, onFill: HarborTheme.rgb(0x14, 0x3A, 0x78),
        ok: Color.white, warn: Color.white, danger: Color.white,
        numberWeight: .bold, symbolWeight: .semibold, multicolorSymbols: false, isLight: false)
}

extension View {
    /// Fills the tile and aligns content.
    func tileFill(_ alignment: Alignment = .center) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }

    /// Runs to the tile's edges, past its padding. The tile clips the corners.
    func bleed(_ ctx: TileContext) -> some View {
        padding(.vertical, -ctx.pad).padding(.horizontal, -ctx.padX)
    }
}

/// "Label over value" block used all over the tiles.
struct StatBlock: View {
    let label: String
    let value: String
    let ctx: TileContext
    var valueScale: CGFloat = 0.26
    var tint: Color? = nil
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(label)
                .font(ctx.caption)
                .foregroundStyle(ctx.ink.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(value)
                .font(ctx.number(valueScale))
                .foregroundStyle(tint ?? ctx.ink.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}
