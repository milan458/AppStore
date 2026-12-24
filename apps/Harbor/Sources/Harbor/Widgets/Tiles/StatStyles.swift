import SwiftUI

// v1.16: more ways to draw the widgets that show one value. Small and medium only; the wide size
// has a single drawing that already shows everything.

/// A value without the widget's picture: large, filling the tile, on a dial, or as cells.
struct StyledStat: View {
    static let styles: Set<String> = ["big", "fill", "dial", "cells"]

    let ctx: TileContext
    let label: String
    let text: String
    let value: Double

    private var small: Bool { ctx.size == .small }
    private var part: Double { value.isFinite ? min(1, max(0, value)) : 0 }

    var body: some View {
        switch ctx.resolvedStyle {
        case "fill":
            ZStack {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Rectangle().fill(ctx.accent.opacity(ctx.ink.isLight ? 0.22 : 0.3))
                            .frame(height: geo.size.height * CGFloat(part))
                    }
                }
                .bleed(ctx)
                words(small ? 0.32 : 0.4)
            }
        case "dial":
            HStack(spacing: ctx.pad) {
                dial
                if !small {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(label).font(ctx.title).lineLimit(1).minimumScaleFactor(0.6)
                        Text("\(Int((part * 100).rounded()))%").font(ctx.caption).foregroundStyle(ctx.ink.secondary)
                            // Said once is enough where the value is a percentage itself.
                            .opacity(text.hasSuffix("%") ? 0 : 1)
                            .frame(height: text.hasSuffix("%") ? 0 : nil)
                    }
                    Spacer(minLength: 0)
                }
            }
            .tileFill()
        case "cells":
            VStack(alignment: small ? .center : .leading, spacing: ctx.tile * 0.06) {
                HStack(spacing: 3) {
                    Text(text).font(ctx.number(small ? 0.26 : 0.3)).lineLimit(1).minimumScaleFactor(0.6)
                    if !small {
                        Spacer(minLength: 0)
                        Text(label).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                CellRow(value: part, count: small ? 5 : 10, tint: ctx.accent, track: ctx.ink.track, gap: small ? 1.5 : 2.5)
                    .frame(height: ctx.tile * 0.24)
            }
            .tileFill()
        default:
            words(small ? 0.36 : 0.42, tint: ctx.accent)
        }
    }

    private func words(_ scale: CGFloat, tint: Color? = nil) -> some View {
        VStack(alignment: small ? .center : .leading, spacing: -1) {
            Text(text).font(ctx.number(scale, .bold)).foregroundStyle(tint ?? ctx.ink.primary).lineLimit(1).minimumScaleFactor(0.45)
            Text(label).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .tileFill(small ? .center : .leading)
    }

    /// Two thirds of a circle, open at the bottom, with a knob where the value is.
    private var dial: some View {
        let line = max(3, ctx.tile * 0.075)
        let sweep = 0.7
        return ZStack {
            Circle().trim(from: 0, to: CGFloat(sweep))
                .stroke(ctx.ink.track, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(144))
            Circle().trim(from: 0, to: CGFloat(max(0.001, sweep * part)))
                .stroke(ctx.accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(144))
            Circle().fill(ctx.ink.primary)
                .frame(width: line * 1.35, height: line * 1.35)
                .offset(x: (ctx.inner - line) / 2)
                .rotationEffect(.degrees(144 + 360 * sweep * part))
            Text(text).font(ctx.number(0.22)).lineLimit(1).minimumScaleFactor(0.5).frame(width: ctx.inner * 0.66)
        }
        .padding(line / 2)
        .frame(width: ctx.inner, height: ctx.inner)
        // The open end leaves room below, so the arc sits a little lower to look centred.
        .offset(y: ctx.tile * 0.03)
    }
}

/// A row of blocks, lit from the left.
struct CellRow: View {
    let value: Double
    let count: Int
    let tint: Color
    let track: Color
    let gap: CGFloat

    var body: some View {
        HStack(spacing: gap) {
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(Double(i) < value * Double(count) - 0.25 ? tint : track)
            }
        }
    }
}

// MARK: - Water

/// Every glass of the day, the drunk ones full.
struct WaterGlasses: View {
    let ctx: TileContext
    let done: Int
    let goal: Int

    var body: some View {
        let small = ctx.size == .small
        let shown = min(max(goal, 1), small ? 8 : 16)
        let columns = small || shown > 8 ? (shown + 1) / 2 : shown
        let rows = (shown + columns - 1) / columns
        VStack(alignment: small ? .center : .leading, spacing: ctx.tile * 0.05) {
            if small {
                Text("\(done)/\(goal)").font(ctx.number(0.2, .bold)).lineLimit(1).minimumScaleFactor(0.6)
            } else {
                HStack {
                    Text("\(done) of \(goal)").font(ctx.number(0.21, .bold))
                    Spacer(minLength: 0)
                    Text("glasses").font(ctx.caption).foregroundStyle(ctx.ink.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            VStack(spacing: ctx.tile * 0.04) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: ctx.tile * 0.05) {
                        ForEach(0..<columns, id: \.self) { column in
                            let i = row * columns + column
                            // With a goal above sixteen, the glasses share it out.
                            glass(full: Double(i) < Double(done) / Double(max(goal, 1)) * Double(shown) - 0.01).opacity(i < shown ? 1 : 0)
                        }
                    }
                }
            }
        }
        .tileFill()
    }

    /// Water stays blue on every look.
    private var blue: Color { ctx.ink.isLight ? HarborTheme.rgb(0x2A, 0x8F, 0xD8) : HarborTheme.rgb(0x62, 0xC6, 0xFF) }

    private func glass(full: Bool) -> some View {
        ZStack(alignment: .bottom) {
            GlassShape().fill(ctx.ink.track)
            if full { GlassShape().fill(blue) }
        }
        .aspectRatio(0.82, contentMode: .fit)
        .frame(maxWidth: ctx.tile * (ctx.size == .small ? 0.15 : 0.24))
    }
}

private struct GlassShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let lean = r.width * 0.16
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - lean, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + lean, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Moon

/// Tonight with two moons before and two after, three nights apart.
struct MoonNights: View {
    let ctx: TileContext
    let now: Date

    var body: some View {
        ZStack {
            NightSky().bleed(ctx)
            HStack(spacing: ctx.tile * 0.08) {
                ForEach(-2...2, id: \.self) { step in
                    let date = now.addingTimeInterval(Double(step) * 3 * 86400)
                    VStack(spacing: 2) {
                        MoonDisc(phase: Moon.age(date) / Moon.synodic, ctx: ctx)
                            .frame(width: ctx.tile * (step == 0 ? 0.42 : 0.26), height: ctx.tile * (step == 0 ? 0.42 : 0.26))
                        Text(date.formatted(.dateTime.day())).font(ctx.text(0.125, .semibold))
                            .foregroundStyle(Color.white.opacity(step == 0 ? 1 : 0.78))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .tileFill()
        .help(Moon.names[Moon.index(now)])
    }
}

// MARK: - Quote

/// Set like a page of a book, with a large opening mark.
struct QuoteCard: View {
    let ctx: TileContext
    let quote: Quote

    var body: some View {
        HStack(alignment: .top, spacing: ctx.pad * 0.6) {
            Text("“").font(.system(size: ctx.tile * 0.7, weight: .bold, design: .serif)).foregroundStyle(ctx.accent)
                .frame(height: ctx.tile * 0.4, alignment: .top)
                .fixedSize()
            VStack(alignment: .leading, spacing: 1) {
                Text(quote.text).font(.system(size: max(8, ctx.tile * 0.17), weight: .medium, design: .serif)).italic()
                    .lineLimit(2).minimumScaleFactor(0.75)
                Text(quote.author).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .tileFill()
    }
}
