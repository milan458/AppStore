import AppKit
import SwiftUI

// MARK: - Pomodoro

struct PomodoroTile: View {
    let ctx: TileContext
    @ObservedObject private var timer = PomodoroTimer.shared
    @ObservedObject private var store = HarborStore.shared

    private var tint: Color { ctx.surface == .colorful ? .white : timer.phase.color }

    var body: some View {
        switch ctx.size {
        case .small:
            RingGauge(value: timer.progress, tint: tint, lineWidth: max(2.5, ctx.tile * 0.07)) {
                Text(Format.duration(timer.remaining))
                    .font(ctx.number(0.18))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 2)
            }
            .tileFill()
        case .medium:
            HStack(spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(phaseLine).font(ctx.caption).foregroundStyle(Ink.secondary).lineLimit(1)
                    Text(Format.duration(timer.remaining)).font(ctx.number(0.38)).lineLimit(1)
                    ThinBar(value: timer.progress, tint: tint, height: max(2, ctx.tile * 0.045))
                }
                Spacer(minLength: 0)
                IconToggleButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", isOn: true, tint: tint,
                                 diameter: ctx.inner * 0.66, help: timer.isRunning ? "Pause" : "Start") {
                    timer.toggle()
                }
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                RingGauge(value: timer.progress, tint: tint, lineWidth: max(2.5, ctx.tile * 0.06)) {
                    Image(systemName: timer.phase == .work ? "brain.head.profile" : "cup.and.saucer.fill")
                        .font(ctx.text(0.17, .semibold))
                        .foregroundStyle(tint)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(timer.phase.title).font(ctx.caption).foregroundStyle(tint).lineLimit(1)
                    Text(Format.duration(timer.remaining)).font(ctx.number(0.32)).lineLimit(1)
                    roundDots
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    IconToggleButton(symbol: "arrow.counterclockwise", tint: tint, diameter: ctx.inner * 0.5, help: "Reset") {
                        timer.reset()
                    }
                    IconToggleButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", isOn: true, tint: tint,
                                     diameter: ctx.inner * 0.66, help: timer.isRunning ? "Pause" : "Start") {
                        timer.toggle()
                    }
                    IconToggleButton(symbol: "forward.end.fill", tint: tint, diameter: ctx.inner * 0.5, help: "Skip") {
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
                    .fill(i < done ? tint : Ink.track)
                    .frame(width: max(3, ctx.tile * 0.07), height: max(3, ctx.tile * 0.07))
            }
            Text("\(timer.completedToday) today").font(ctx.caption).foregroundStyle(Ink.tertiary).lineLimit(1)
        }
    }
}

// MARK: - Notes

struct NotesTile: View {
    let ctx: TileContext
    @ObservedObject private var store = NotesStore.shared

    var body: some View {
        switch ctx.size {
        case .small:
            VStack(spacing: 0) {
                Image(systemName: "note.text").font(ctx.text(0.24, .semibold)).foregroundStyle(ctx.accent)
                Text("\(store.notes.count)").font(ctx.number(0.26))
                Text(store.notes.count == 1 ? "note" : "notes").font(ctx.caption).foregroundStyle(Ink.secondary)
            }
            .tileFill()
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
                                Text(note.title).font(ctx.caption).foregroundStyle(Ink.secondary).lineLimit(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func notePreview(_ note: QuickNote?, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Image(systemName: "note.text").foregroundStyle(ctx.accent)
                Text("Notes").foregroundStyle(Ink.secondary)
                Spacer(minLength: 2)
                if let note = note {
                    Text(note.updatedAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))).foregroundStyle(Ink.tertiary).lineLimit(1)
                }
            }
            .font(ctx.caption)
            Text(note?.title ?? "No notes yet").font(ctx.title).lineLimit(1)
            Text(snippet(note)).font(ctx.caption).foregroundStyle(Ink.secondary).lineLimit(lines)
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

struct WaterTile: View {
    let ctx: TileContext
    @ObservedObject private var water = WaterStore.shared
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        switch ctx.size {
        case .small:
            ring.tileFill()
        case .medium:
            HStack(spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Water").font(ctx.caption).foregroundStyle(Ink.secondary)
                    Text("\(water.today * store.state.widgets.waterGlassML) ml").font(ctx.number(0.28)).lineLimit(1)
                    Text(reminderLine).font(ctx.caption).foregroundStyle(ctx.accent).lineLimit(1)
                    ThinBar(value: water.progress, tint: ctx.accent, height: max(2, ctx.tile * 0.045))
                }
                Spacer(minLength: 0)
                addButton
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                ring
                VStack(alignment: .leading, spacing: 0) {
                    Text("Today").font(ctx.caption).foregroundStyle(Ink.secondary)
                    Text("\(water.today * store.state.widgets.waterGlassML) ml").font(ctx.number(0.26)).lineLimit(1)
                    Text(reminderLine).font(ctx.caption).foregroundStyle(ctx.accent).lineLimit(1)
                }
                VStack(spacing: 1) {
                    MiniBarRow(values: water.history(days: 7).map { Double($0.1) }, tint: ctx.accent)
                    HStack(spacing: 0) {
                        ForEach(Array(water.history(days: 7).enumerated()), id: \.offset) { pair in
                            Text(pair.element.0).font(ctx.text(0.11, .semibold)).foregroundStyle(Ink.tertiary).frame(maxWidth: .infinity)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                addButton
            }
        }
    }

    private var ring: some View {
        RingGauge(value: water.progress, tint: ctx.accent, lineWidth: max(2.5, ctx.tile * 0.07)) {
            VStack(spacing: -1) {
                Image(systemName: "drop.fill").font(ctx.text(0.14)).foregroundStyle(ctx.accent)
                Text("\(water.today)/\(water.goal)").font(ctx.number(0.15)).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
    }

    private var addButton: some View {
        IconToggleButton(symbol: "plus", isOn: true, tint: ctx.accent, diameter: ctx.inner * 0.6, help: "Add a glass") {
            water.add(1)
        }
    }

    private var reminderLine: String {
        _ = ticker.now
        let w = store.state.widgets
        if water.today >= water.goal { return "Goal reached" }
        guard w.waterRemindersOn else { return "Goal \(water.goal) glasses" }
        if let next = water.nextReminder {
            let minutes = Int(next.timeIntervalSinceNow / 60)
            return minutes <= 0 ? "Drink now" : "Next in \(minutes) min"
        }
        return "Every \(w.waterReminderMinutes) min"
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
                Image(systemName: "plus.forwardslash.minus").font(ctx.text(0.18, .semibold)).foregroundStyle(ctx.accent)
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
                            .font(ctx.caption).foregroundStyle(Ink.tertiary).lineLimit(1).monospacedDigit()
                    }
                    if model.history.count < 2 {
                        Text("History").font(ctx.caption).foregroundStyle(Ink.tertiary)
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
                .font(ctx.caption).foregroundStyle(Ink.secondary).lineLimit(1).monospacedDigit()
            Text(model.lastResult).font(ctx.number(0.36)).foregroundStyle(ctx.accent).lineLimit(1).minimumScaleFactor(0.4)
        }
        .tileFill(.trailing)
    }
}
