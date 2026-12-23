import AppKit
import SwiftUI

// v1.11: more ways to draw the main widgets. Each is picked under Style in the widget's menu;
// the first style of every widget is the one it had before.

// MARK: - Clock

/// Hours over minutes, as large as the tile allows.
struct StackedClock: View {
    let ctx: TileContext
    let now: Date
    let h24: Bool

    var body: some View {
        let parts = ClockFormat.flipParts(now, h24: h24)
        let digits = VStack(spacing: -ctx.tile * 0.13) {
            Text(parts.0).foregroundStyle(ctx.ink.primary)
            Text(parts.1).foregroundStyle(ctx.accent)
        }
        .font(ctx.number(0.46, .heavy))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        if ctx.size == .small {
            digits.tileFill()
        } else {
            HStack(spacing: ctx.pad) {
                digits.frame(width: ctx.inner)
                VStack(alignment: .leading, spacing: 0) {
                    ViewThatFits(in: .horizontal) {
                        Text(now.formatted(.dateTime.weekday(.wide))).lineLimit(1)
                        Text(now.formatted(.dateTime.weekday(.abbreviated))).lineLimit(1)
                    }
                    .font(ctx.title)
                    ViewThatFits(in: .horizontal) {
                        Text(now.formatted(.dateTime.day().month(.wide))).lineLimit(1)
                        Text(now.formatted(.dateTime.day().month(.abbreviated))).lineLimit(1)
                    }
                    .font(ctx.caption)
                    .foregroundStyle(ctx.ink.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

enum ClockWords {
    private static let hours = ["twelve", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven"]
    private static let steps = ["", "five", "ten", "quarter", "twenty", "twenty-five", "half"]

    /// The time to the nearest five minutes, as somebody would say it.
    static func lines(hour: Int, minute: Int) -> [String] {
        let slot = (minute + 2) / 5
        let next = slot > 6
        let name = hours[(hour + (next ? 1 : 0)) % 12]
        if slot == 0 { return [name, "o'clock"] }
        if slot == 12 { return [name, "o'clock"] }
        return [steps[next ? 12 - slot : slot] + (next ? " to" : " past"), name]
    }

    static func lines(_ date: Date) -> [String] {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return lines(hour: c.hour ?? 0, minute: c.minute ?? 0)
    }
}

struct WordClock: View {
    let ctx: TileContext
    let now: Date

    var body: some View {
        let words = ClockWords.lines(now)
        let small = ctx.size == .small
        VStack(alignment: small ? .center : .leading, spacing: 0) {
            Text(words[0]).font(ctx.text(small ? 0.18 : 0.25, .semibold)).foregroundStyle(ctx.ink.secondary)
            Text(words[1]).font(ctx.text(small ? 0.24 : 0.36, .bold)).foregroundStyle(ctx.accent)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .tileFill(small ? .center : .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words.joined(separator: " "))
    }
}

// MARK: - Calendar

/// A page off a tear-off calendar.
struct CalendarPage: View {
    let ctx: TileContext
    let now: Date
    let side: CGFloat
    /// Fills a small tile; otherwise it is a card of its own.
    var bleeds = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: bleeds ? 0 : side * 0.2, style: .continuous)
        VStack(spacing: 0) {
            Text(now.formatted(.dateTime.month(.abbreviated)).uppercased())
                .font(.system(size: max(7, side * 0.17), weight: .bold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: side * 0.3)
                .background(HarborTheme.rgb(0xD9, 0x3A, 0x36))
            Text("\(Calendar.current.component(.day, from: now))")
                .font(.system(size: side * 0.46, weight: .bold).monospacedDigit())
                .foregroundStyle(HarborTheme.rgb(0x1D, 0x20, 0x26))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: side, height: side)
        .background(LinearGradient(colors: [Color.white, HarborTheme.rgb(0xEC, 0xED, 0xF0)], startPoint: .top, endPoint: .bottom))
        .clipShape(shape)
    }
}

/// This month as dots, today marked, beside the date.
struct MonthDots: View {
    let ctx: TileContext
    let now: Date
    let busy: Set<Date>

    var body: some View {
        let cal = Calendar.current
        let first = cal.dateInterval(of: .month, for: now)?.start ?? now
        let count = cal.range(of: .day, in: .month, for: now)?.count ?? 30
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let rows = (lead + count + 6) / 7
        let today = cal.component(.day, from: now)
        let gap = max(1.5, ctx.tile * 0.035)
        let dot = min((ctx.inner - gap * CGFloat(rows - 1)) / CGFloat(rows), ctx.tile * 0.11)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: -1) {
                Text(now.formatted(.dateTime.month(.abbreviated)).uppercased()).font(ctx.caption).foregroundStyle(ctx.accent)
                Text("\(today)").font(ctx.number(0.42, .bold))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Spacer(minLength: ctx.pad * 0.5)
            VStack(spacing: gap) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<7, id: \.self) { column in
                            let day = row * 7 + column - lead + 1
                            dotView(day, valid: day >= 1 && day <= count, today: today, first: first)
                                .frame(width: dot, height: dot)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func dotView(_ day: Int, valid: Bool, today: Int, first: Date) -> some View {
        if !valid {
            Color.clear
        } else if day == today {
            Circle().fill(ctx.accent).scaleEffect(1.25)
        } else {
            let date = Calendar.current.date(byAdding: .day, value: day - 1, to: first) ?? first
            Circle().fill(busy.contains(date) ? ctx.accent.opacity(0.6) : (day < today ? ctx.ink.track : ctx.ink.tertiary.opacity(0.75)))
        }
    }
}

// MARK: - Battery

/// Ten cells that empty one by one.
struct BatteryCells: View {
    let ctx: TileContext
    let level: Double
    let charging: Bool

    var body: some View {
        let percent = Int((level * 100).rounded())
        let tint = percent <= 20 && !charging ? ctx.ink.danger : ctx.accent
        let small = ctx.size == .small
        VStack(alignment: small ? .center : .leading, spacing: ctx.tile * 0.06) {
            HStack(spacing: 3) {
                Text("\(percent)%").font(ctx.number(small ? 0.26 : 0.3)).lineLimit(1).minimumScaleFactor(0.6)
                if charging { Image(systemName: "bolt.fill").font(ctx.text(0.15, .bold)).foregroundStyle(tint) }
                if !small {
                    Spacer(minLength: 0)
                    Text(charging ? "Charging" : "Battery").font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            HStack(spacing: small ? 1.5 : 2.5) {
                ForEach(0..<(small ? 5 : 10), id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(Double(i) < level * (small ? 5 : 10) - 0.25 ? tint : ctx.ink.track)
                }
            }
            .frame(height: ctx.tile * 0.24)
        }
        .tileFill()
    }
}

// MARK: - System

/// CPU, memory and storage as three columns.
struct StatColumns: View {
    let ctx: TileContext
    let values: [(String, Double, Color)]

    var body: some View {
        HStack(spacing: ctx.size == .small ? ctx.tile * 0.1 : ctx.pad) {
            ForEach(Array(values.enumerated()), id: \.offset) { pair in
                if ctx.size == .small {
                    VStack(spacing: 1) {
                        column(pair.element.1, pair.element.2)
                        Text(pair.element.0.prefix(1)).font(ctx.text(0.13, .bold)).foregroundStyle(ctx.ink.secondary)
                    }
                } else {
                    HStack(spacing: 3) {
                        column(pair.element.1, pair.element.2).frame(width: ctx.tile * 0.13)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(Int(pair.element.1 * 100))").font(ctx.number(0.2))
                            Text(pair.element.0).font(ctx.text(0.125, .semibold)).foregroundStyle(ctx.ink.secondary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        // Clear of the round corners.
        .padding(.vertical, ctx.tile * 0.05)
        .padding(.horizontal, ctx.size == .small ? ctx.tile * 0.07 : 0)
        .tileFill()
    }

    private func column(_ value: Double, _ tint: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Capsule().fill(ctx.ink.track)
                Capsule().fill(tint).frame(height: max(geo.size.width, geo.size.height * CGFloat(min(1, max(0, value)))))
            }
        }
    }
}

// MARK: - Pomodoro

/// The tile itself fills up as the session goes by.
struct PomodoroFill: View {
    let ctx: TileContext
    let tint: Color
    let line: String
    @ObservedObject private var timer = PomodoroTimer.shared

    var body: some View {
        ZStack {
            GeometryReader { geo in
                Rectangle().fill(tint.opacity(0.3))
                    .frame(width: geo.size.width * CGFloat(min(1, max(0, timer.progress))))
            }
            .bleed(ctx)
            Button { timer.toggle() } label: {
                HStack(spacing: ctx.pad) {
                    if ctx.size != .small {
                        Image(systemName: timer.isRunning ? "pause.fill" : "play.fill").font(ctx.symbol(0.26)).foregroundStyle(tint)
                    }
                    VStack(alignment: ctx.size == .small ? .center : .leading, spacing: 0) {
                        Text(Format.duration(timer.remaining)).font(ctx.number(ctx.size == .small ? 0.26 : 0.36)).lineLimit(1).minimumScaleFactor(0.5)
                        Text(line).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    if ctx.size != .small { Spacer(minLength: 0) }
                }
                .tileFill()
                .contentShape(Rectangle())
            }
            .buttonStyle(TilePressStyle())
            .help(timer.isRunning ? "Pause" : "Start")
            // A click on a small tile opens its panel, like every other small tile.
            .allowsHitTesting(ctx.size != .small)
        }
    }
}

/// A large ring with the time inside it.
struct PomodoroRing: View {
    let ctx: TileContext
    let tint: Color
    let line: String
    @ObservedObject private var timer = PomodoroTimer.shared

    var body: some View {
        HStack(spacing: ctx.pad) {
            RingGauge(value: timer.progress, tint: tint, lineWidth: max(3, ctx.tile * 0.08)) {
                Text(Format.duration(timer.remaining)).font(ctx.number(0.2)).lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: ctx.inner * 0.72)
            }
            if ctx.size != .small {
                VStack(alignment: .leading, spacing: 3) {
                    Text(line).font(ctx.title).lineLimit(1).minimumScaleFactor(0.7)
                    IconToggleButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", isOn: true, tint: tint,
                                     diameter: ctx.inner * 0.46, help: timer.isRunning ? "Pause" : "Start") {
                        timer.toggle()
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .tileFill()
    }
}

// MARK: - Now playing

/// The artwork as the label of a record.
struct RecordDisc: View {
    let image: NSImage?
    let side: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(HarborTheme.rgb(0x17, 0x18, 0x1C))
            ForEach(0..<4, id: \.self) { i in
                Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7).padding(side * (0.05 + 0.055 * CGFloat(i)))
            }
            AngularGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.22), Color.white.opacity(0),
                                     Color.white.opacity(0), Color.white.opacity(0.22), Color.white.opacity(0)], center: .center)
                .clipShape(Circle())
            Group {
                if let image = image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    LinearGradient(colors: [HarborTheme.rgb(0xF5, 0x8A, 0x6B), HarborTheme.rgb(0xB8, 0x3B, 0x7C)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: side * 0.48, height: side * 0.48)
            .clipShape(Circle())
            Circle().fill(HarborTheme.rgb(0x17, 0x18, 0x1C)).frame(width: side * 0.09, height: side * 0.09)
            Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

extension TileInk {
    /// Dark brown, for writing on yellow note paper.
    static let onPaper = TileInk(
        primary: HarborTheme.rgb(0x3A, 0x2B, 0x05), secondary: HarborTheme.rgb(0x5E, 0x48, 0x10), tertiary: HarborTheme.rgb(0x5E, 0x48, 0x10),
        track: Color.black.opacity(0.13), well: Color.black.opacity(0.08), divider: Color.black.opacity(0.14),
        line: HarborTheme.rgb(0x7A, 0x3E, 0x08), fill: HarborTheme.rgb(0x7A, 0x3E, 0x08), onFill: Color.white,
        ok: HarborTheme.rgb(0x3A, 0x2B, 0x05), warn: HarborTheme.rgb(0x7A, 0x3E, 0x08), danger: HarborTheme.rgb(0x9A, 0x22, 0x1C),
        numberWeight: .semibold, symbolWeight: .semibold, multicolorSymbols: false, isLight: true)
}

/// The yellow of a note.
struct NotePaper: View {
    var body: some View {
        LinearGradient(colors: [HarborTheme.rgb(0xFF, 0xEC, 0x9A), HarborTheme.rgb(0xFF, 0xD6, 0x5E)], startPoint: .top, endPoint: .bottom)
    }
}
