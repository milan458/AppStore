import SwiftUI

/// v1.3 stopwatch: start / lap / reset. State lives in this object, so it keeps counting
/// while LagoonDock runs (it is not saved across launches).
@MainActor
final class StopwatchModel: ObservableObject {
    static let shared = StopwatchModel()

    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var isRunning = false
    @Published private(set) var laps: [TimeInterval] = []

    private var startedAt: Date?
    private var banked: TimeInterval = 0
    private var timer: Timer?

    private init() {}

    func toggle() {
        isRunning ? stop() : start()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        startedAt = Date()
        let t = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                StopwatchModel.shared.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        guard isRunning else { return }
        tick()
        banked = elapsed
        startedAt = nil
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    func lap() {
        guard isRunning else { return }
        tick()
        laps.insert(elapsed, at: 0)
        if laps.count > 99 { laps.removeLast(laps.count - 99) }
    }

    func reset() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        startedAt = nil
        banked = 0
        elapsed = 0
        laps = []
    }

    private func tick() {
        guard let started = startedAt else { return }
        elapsed = banked + Date().timeIntervalSince(started)
    }

    /// Fixed-width "MM:SS.t" (or "H:MM:SS" past an hour), so the digits never shift.
    static func format(_ interval: TimeInterval) -> String {
        let tenths = Int((max(0, interval) * 10).rounded(.down))
        let totalSeconds = tenths / 10
        let h = totalSeconds / 3600
        let m = (totalSeconds % 3600) / 60
        let s = totalSeconds % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d.%d", m, s, tenths % 10)
    }

    /// Time of the lap at `index` (laps are newest first; each is a split from the start).
    func lapDuration(at index: Int) -> TimeInterval {
        guard index >= 0, index < laps.count else { return 0 }
        let previous = index + 1 < laps.count ? laps[index + 1] : 0
        return laps[index] - previous
    }
}

struct StopwatchTile: View {
    let ctx: TileContext
    @ObservedObject private var watch = StopwatchModel.shared

    var body: some View {
        switch ctx.size {
        case .small:
            readout(scale: 0.22, alignment: .center).tileFill()
        case .medium:
            HStack(spacing: ctx.pad) {
                readout(scale: 0.3, alignment: .leading)
                Spacer(minLength: 0)
                toggleButton
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                readout(scale: 0.32, alignment: .leading)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    IconToggleButton(symbol: "arrow.counterclockwise", tint: ctx.accent, diameter: ctx.inner * 0.5, help: "Reset") {
                        watch.reset()
                    }
                    toggleButton
                    IconToggleButton(symbol: "flag.fill", tint: ctx.accent, diameter: ctx.inner * 0.5, help: "Lap") {
                        watch.lap()
                    }
                    .disabled(!watch.isRunning)
                }
            }
        }
    }

    private var status: String {
        if !watch.laps.isEmpty { return "Lap \(watch.laps.count)" }
        return watch.isRunning ? "Running" : "Stopwatch"
    }

    private func readout(scale: CGFloat, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(StopwatchModel.format(watch.elapsed))
                .font(ctx.number(scale))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(status)
                .font(ctx.caption)
                .foregroundStyle(watch.isRunning ? ctx.accent : ctx.ink.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private var toggleButton: some View {
        IconToggleButton(symbol: watch.isRunning ? "pause.fill" : "play.fill", isOn: true, tint: ctx.accent,
                         diameter: ctx.inner * 0.66, help: watch.isRunning ? "Stop" : "Start") {
            watch.toggle()
        }
    }
}

struct StopwatchDetail: View {
    @ObservedObject private var watch = StopwatchModel.shared

    var body: some View {
        VStack(spacing: 12) {
            WidgetHeader(kind: .stopwatch)
            Text(StopwatchModel.format(watch.elapsed))
                .font(.system(size: 40, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                Button(watch.isRunning ? "Lap" : "Reset") {
                    if watch.isRunning { watch.lap() } else { watch.reset() }
                }
                .frame(maxWidth: .infinity)
                Button(watch.isRunning ? "Stop" : "Start") { watch.toggle() }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            if watch.laps.isEmpty {
                Text("Laps appear here. The stopwatch keeps running while LagoonDock is open.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(Array(watch.laps.enumerated()), id: \.offset) { pair in
                            HStack {
                                Text("Lap \(watch.laps.count - pair.offset)").foregroundStyle(.secondary)
                                Spacer()
                                Text(StopwatchModel.format(watch.lapDuration(at: pair.offset)))
                                Text(StopwatchModel.format(pair.element)).foregroundStyle(.secondary)
                                    .frame(width: 78, alignment: .trailing)
                            }
                            .font(.system(size: 12).monospacedDigit())
                        }
                    }
                }
            }
        }
        .padding(16)
    }
}
