import AppKit
import SwiftUI

// MARK: - Pomodoro

struct PomodoroTile: View {
    let ctx: TileContext
    @ObservedObject private var timer = PomodoroTimer.shared
    @ObservedObject private var store = HarborStore.shared

    private var tint: Color { ctx.tint(timer.phase == .work ? HarborTheme.accentDanger : HarborTheme.accentOK) }

    var body: some View {
        switch ctx.size == .wide ? "tomato" : ctx.resolvedStyle {
        case "ring": PomodoroRing(ctx: ctx, tint: tint, line: phaseLine)
        case "fill": PomodoroFill(ctx: ctx, tint: tint, line: phaseLine)
        default: tomato
        }
    }

    @ViewBuilder
    private var tomato: some View {
        switch ctx.size {
        case .small:
            ArtRing(ctx: ctx, value: timer.progress, text: Format.duration(timer.remaining), tint: tint)
        case .medium:
            HStack(spacing: ctx.pad * 0.8) {
                Button { timer.toggle() } label: {
                    WidgetArt(kind: .pomodoro, side: ctx.inner * 0.92)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                                .font(.system(size: ctx.inner * 0.17, weight: .bold))
                                .foregroundStyle(ctx.onFill)
                                .frame(width: ctx.inner * 0.38, height: ctx.inner * 0.38)
                                .background(Circle().fill(ctx.ink.buttonFill(tint)))
                        }
                }
                .buttonStyle(TilePressStyle())
                .help(timer.isRunning ? "Pause" : "Start")
                VStack(alignment: .leading, spacing: 1) {
                    Text(Format.duration(timer.remaining)).font(ctx.number(0.3)).lineLimit(1).minimumScaleFactor(0.5)
                    Text(phaseLine).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                    ThinBar(value: timer.progress, tint: tint, height: max(2, ctx.tile * 0.045))
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                RingGauge(value: timer.progress, tint: tint, lineWidth: max(2.5, ctx.tile * 0.06)) {
                    WidgetArt(kind: timer.phase == .work ? .pomodoro : .keepAwake, side: ctx.inner * 0.46)
                }
                .frame(width: ctx.inner * 0.8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(timer.phase.title).font(ctx.caption).foregroundStyle(tint).lineLimit(1)
                    Text(Format.duration(timer.remaining)).font(ctx.number(0.32)).lineLimit(1).minimumScaleFactor(0.5)
                    roundDots
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    IconToggleButton(symbol: "arrow.counterclockwise", tint: tint, diameter: ctx.inner * 0.42, help: "Reset") {
                        timer.reset()
                    }
                    IconToggleButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", isOn: true, tint: tint,
                                     diameter: ctx.inner * 0.58, help: timer.isRunning ? "Pause" : "Start") {
                        timer.toggle()
                    }
                    IconToggleButton(symbol: "forward.end.fill", tint: tint, diameter: ctx.inner * 0.42, help: "Skip") {
                        timer.skip()
                    }
                }
            }
        }
    }

    private var roundsPerSet: Int { max(1, store.state.widgets.pomodoroRoundsBeforeLong) }

    private var phaseLine: String {
        let round = timer.roundsDone % roundsPerSet + (timer.phase == .work ? 1 : 0)
        return timer.phase == .work ? "Focus \(max(1, round))/\(roundsPerSet)" : timer.phase.title
    }

    private var roundDots: some View {
        let done = timer.roundsDone % roundsPerSet
        return HStack(spacing: 3) {
            ForEach(0..<roundsPerSet, id: \.self) { i in
                Circle()
                    .fill(i < done ? tint : ctx.ink.track)
                    .frame(width: max(3, ctx.tile * 0.07), height: max(3, ctx.tile * 0.07))
            }
        }
    }
}

// MARK: - Notes

struct NotesTile: View {
    private let base: TileContext
    @ObservedObject private var store = NotesStore.shared

    init(ctx: TileContext) { base = ctx }

    private var onPaper: Bool { base.framed && base.size != .small && base.resolvedStyle == "paper" }

    private var ctx: TileContext {
        guard onPaper else { return base }
        var c = base
        c.scene = .onPaper
        return c
    }

    var body: some View {
        if onPaper {
            tile
                .foregroundStyle(ctx.ink.primary)
                .environment(\.tileInk, ctx.ink)
                .background(NotePaper().bleed(ctx))
        } else {
            tile
        }
    }

    @ViewBuilder
    private var tile: some View {
        switch ctx.size {
        case .small:
            // v1.10: the tile is the note.
            ZStack {
                if ctx.framed {
                    LinearGradient(colors: [HarborTheme.rgb(0xFF, 0xEC, 0x9A), HarborTheme.rgb(0xFF, 0xD0, 0x4A)],
                                   startPoint: .top, endPoint: .bottom).bleed(ctx)
                }
                ArtCanvas(shapes: ctx.framed ? Array(ArtLibrary.shapes(.notes).dropFirst(3)) : ArtLibrary.shapes(.notes), side: ctx.inner)
            }
            .tileFill()
            .help(store.notes.count == 1 ? "1 note" : "\(store.notes.count) notes")
        case .medium:
            notePreview(store.notes.first, lines: 1)
        case .wide:
            HStack(spacing: ctx.pad) {
                notePreview(store.notes.first, lines: 2)
                if store.notes.count > 1 {
                    TileDivider()
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(store.notes.dropFirst().prefix(3))) { note in
                            HStack(spacing: 3) {
                                Circle().fill(ctx.accent.opacity(0.7)).frame(width: 4, height: 4)
                                Text(note.title).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func notePreview(_ note: QuickNote?, lines: Int) -> some View {
        HStack(spacing: ctx.pad * 0.8) {
            if !onPaper { WidgetArt(kind: .notes, side: ctx.inner * 0.84) }
            noteText(note, lines: lines)
        }
    }

    private func noteText(_ note: QuickNote?, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(note.map { $0.updatedAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)) } ?? "Notes")
                .font(ctx.caption).foregroundStyle(ctx.accent).lineLimit(1)
            Text(note?.title ?? "No notes yet").font(ctx.title).lineLimit(1)
            Text(snippet(note)).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(lines)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func snippet(_ note: QuickNote?) -> String {
        guard let note = note else { return "Click to write one" }
        let rest = note.text.split(separator: "\n", omittingEmptySubsequences: true).dropFirst()
        let joined = rest.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return joined.isEmpty ? " " : joined
    }
}

// MARK: - Drink water

/// v1.3: the tile is a glass. The water level is today's progress; a click logs a glass.
struct WaterTile: View {
    let ctx: TileContext
    @ObservedObject private var water = WaterStore.shared
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var ticker = Ticker.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bump = false

    /// Pale blue on dark tiles; navy over paler water on light ones.
    private var label: Color { ctx.ink.isLight ? HarborTheme.waterLabelOnLight : HarborTheme.waterLabel }
    private var halo: Color { ctx.ink.isLight ? Color.clear : Color.black.opacity(0.55) }

    var body: some View {
        if ctx.size != .wide && ctx.resolvedStyle == "glasses" {
            WaterGlasses(ctx: ctx, done: water.today, goal: water.goal)
                .help("Click to log a glass · right-click for reminders and goal")
        } else {
            wave
        }
    }

    private var wave: some View {
        ZStack {
            LiquidFill(level: min(1, water.progress), animated: !ctx.isPreview, splashAt: water.lastLogged,
                       onLight: ctx.ink.isLight)
                .bleed(ctx)
            content
                .foregroundStyle(label)
                .shadow(color: halo, radius: 1.5, y: 1)
                .scaleEffect(bump ? 1.06 : 1)
                .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.5), value: bump)
        }
        .tileFill()
        .onChange(of: water.today) { _, _ in
            guard !reduceMotion else { return }
            bump = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { bump = false }
        }
        .help("Click to log a glass · right-click for reminders and goal")
    }

    @ViewBuilder
    private var content: some View {
        switch ctx.size {
        case .small:
            VStack(spacing: 0) {
                Text("\(water.today)/\(water.goal)").font(ctx.number(0.3, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                Text("glasses").font(ctx.caption).lineLimit(1)
            }
        case .medium:
            HStack(spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(water.today * store.state.widgets.waterGlassML) ml").font(ctx.number(0.3, .bold)).lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(statusLine).font(ctx.caption).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(water.today * store.state.widgets.waterGlassML) ml").font(ctx.number(0.3, .bold)).lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(statusLine).font(ctx.caption).lineLimit(1)
                }
                Spacer(minLength: 0)
                MiniBarRow(values: water.history(days: 7).map { Double($0.1) }, tint: label)
                    .frame(width: ctx.tile * 0.9)
                    .padding(.vertical, 2)
            }
        }
    }

    /// One short status: the next reminder when reminders are on, otherwise glasses of the goal.
    private var statusLine: String {
        if water.today >= water.goal { return "Goal reached" }
        if let next = water.nextReminder {
            let minutes = Int(ceil(next.timeIntervalSince(ticker.now) / 60))
            return minutes <= 0 ? "Time to drink" : "\(water.today) of \(water.goal) · next \(minutes)m"
        }
        return "\(water.today) of \(water.goal) glasses"
    }
}

// MARK: - Calculator

struct CalculatorTile: View {
    let ctx: TileContext
    @ObservedObject private var model = CalculatorModel.shared

    var body: some View {
        switch ctx.size {
        case .small:
            VStack(spacing: 1) {
                WidgetArt(kind: .calculator, side: ctx.tile * 0.42)
                Text(model.lastResult).font(ctx.number(0.26)).lineLimit(1).minimumScaleFactor(0.4)
            }
            .tileFill()
        case .medium:
            display
        case .wide:
            HStack(spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(model.history.dropFirst().prefix(3))) { entry in
                        Text("\(entry.expression) = \(entry.result)")
                            .font(ctx.caption).foregroundStyle(ctx.ink.tertiary).lineLimit(1).monospacedDigit()
                    }
                    if model.history.count < 2 {
                        Text("History").font(ctx.caption).foregroundStyle(ctx.ink.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TileDivider()
                display.frame(maxWidth: .infinity)
            }
        }
    }

    private var display: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(model.history.first?.expression ?? "Calculator")
                .font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).monospacedDigit()
            Text(model.lastResult).font(ctx.number(0.36)).foregroundStyle(ctx.accent).lineLimit(1).minimumScaleFactor(0.4)
        }
        .tileFill(.trailing)
    }
}
