import AppKit
import SwiftUI

enum PomodoroPhase: String, Codable {
    case work, shortBreak, longBreak

    var title: String {
        switch self {
        case .work: return "Focus"
        case .shortBreak: return "Short break"
        case .longBreak: return "Long break"
        }
    }

    var color: Color {
        switch self {
        case .work: return Color(red: 0.95, green: 0.36, blue: 0.32)
        case .shortBreak: return Color(red: 0.25, green: 0.75, blue: 0.5)
        case .longBreak: return Color(red: 0.3, green: 0.55, blue: 0.95)
        }
    }
}

struct PomodoroLog: Codable {
    var day = ""
    var completed = 0
}

@MainActor
final class PomodoroTimer: ObservableObject {
    static let shared = PomodoroTimer()
    static let fileName = "pomodoro.json"

    @Published private(set) var phase: PomodoroPhase = .work
    @Published private(set) var remaining: Int = 25 * 60
    @Published private(set) var isRunning = false
    @Published private(set) var roundsDone = 0
    @Published private(set) var completedToday = 0

    private var timer: Timer?
    private var endDate: Date?

    private init() {
        let log = Persistence.load(PomodoroLog.self, from: PomodoroTimer.fileName) ?? PomodoroLog()
        completedToday = log.day == PomodoroTimer.today() ? log.completed : 0
        remaining = duration(for: .work)
    }

    static func today() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    func duration(for phase: PomodoroPhase) -> Int {
        let w = HarborStore.shared.widgets
        switch phase {
        case .work: return Int(max(1, w.pomodoroWork) * 60)
        case .shortBreak: return Int(max(1, w.pomodoroShortBreak) * 60)
        case .longBreak: return Int(max(1, w.pomodoroLongBreak) * 60)
        }
    }

    var progress: Double {
        let total = Double(duration(for: phase))
        return total > 0 ? 1 - Double(remaining) / total : 0
    }

    func toggle() {
        isRunning ? pause() : start()
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        endDate = Date().addingTimeInterval(TimeInterval(remaining))
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func pause() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        endDate = nil
    }

    func reset() {
        pause()
        remaining = duration(for: phase)
    }

    func skip() {
        advance(completed: false)
    }

    func select(_ newPhase: PomodoroPhase) {
        pause()
        phase = newPhase
        remaining = duration(for: newPhase)
    }

    private func tick() {
        guard let end = endDate else { return }
        let left = Int(ceil(end.timeIntervalSinceNow))
        if left <= 0 {
            remaining = 0
            advance(completed: true)
        } else if left != remaining {
            remaining = left
        }
    }

    private func advance(completed: Bool) {
        pause()
        let settings = HarborStore.shared.widgets
        if phase == .work {
            if completed {
                roundsDone += 1
                completedToday += 1
                Persistence.save(PomodoroLog(day: PomodoroTimer.today(), completed: completedToday), to: PomodoroTimer.fileName)
            }
            phase = (roundsDone > 0 && roundsDone % max(1, settings.pomodoroRoundsBeforeLong) == 0) ? .longBreak : .shortBreak
        } else {
            phase = .work
        }
        remaining = duration(for: phase)
        if completed {
            if settings.pomodoroSound {
                NSSound(named: NSSound.Name("Glass"))?.play()
            }
            Notifier.post(title: phase == .work ? "Break's over" : "Focus session done",
                          body: phase == .work ? "Time to focus again." : "Take a \(phase.title.lowercased()).")
        }
        if completed && settings.pomodoroAutoStartNext {
            start()
        }
    }
}

struct PomodoroTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var timer = PomodoroTimer.shared

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                RingView(progress: timer.progress, lineWidth: tile * 0.07, tint: .white)
                if wide {
                    Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: tile * 0.2, weight: .bold))
                } else {
                    Text(Format.duration(timer.remaining))
                        .font(.system(size: tile * 0.19, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                }
            }
            .padding(tile * 0.04)
            .frame(width: tile * 0.82)
            if wide {
                VStack(alignment: .leading, spacing: 0) {
                    Text(timer.phase.title.uppercased())
                        .font(.system(size: tile * 0.13, weight: .bold))
                        .opacity(0.8)
                    Text(Format.duration(timer.remaining))
                        .font(.system(size: tile * 0.3, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct PomodoroDetail: View {
    @ObservedObject private var timer = PomodoroTimer.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        VStack(spacing: 14) {
            WidgetHeader(kind: .pomodoro) {
                Text("\(timer.completedToday) today")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Picker("", selection: Binding(get: { timer.phase }, set: { timer.select($0) })) {
                Text("Focus").tag(PomodoroPhase.work)
                Text("Short").tag(PomodoroPhase.shortBreak)
                Text("Long").tag(PomodoroPhase.longBreak)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            ZStack {
                RingView(progress: timer.progress, lineWidth: 10, tint: timer.phase.color)
                VStack(spacing: 2) {
                    Text(Format.duration(timer.remaining))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(timer.phase.title).foregroundStyle(.secondary)
                }
            }
            .frame(width: 150, height: 150)
            HStack(spacing: 12) {
                Button {
                    timer.reset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .help("Reset")
                Button {
                    timer.toggle()
                } label: {
                    Label(timer.isRunning ? "Pause" : "Start", systemImage: timer.isRunning ? "pause.fill" : "play.fill")
                        .frame(width: 80)
                }
                .keyboardShortcut(.space, modifiers: [])
                .buttonStyle(.borderedProminent)
                .tint(timer.phase.color)
                Button {
                    timer.skip()
                } label: {
                    Image(systemName: "forward.end.fill")
                }
                .help("Skip to next phase")
            }
            Text("\(Int(store.state.widgets.pomodoroWork)) min focus · \(Int(store.state.widgets.pomodoroShortBreak)) min break · long break every \(store.state.widgets.pomodoroRoundsBeforeLong)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
    }
}
