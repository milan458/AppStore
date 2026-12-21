import SwiftUI

struct WaterLog: Codable {
    var days: [String: Int] = [:]
    var lastReminder: Date? = nil
}

@MainActor
final class WaterStore: ObservableObject {
    static let shared = WaterStore()
    static let fileName = "water.json"

    @Published private(set) var log: WaterLog
    private var timer: Timer?

    private init() {
        log = Persistence.load(WaterLog.self, from: WaterStore.fileName) ?? WaterLog()
    }

    static func key(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    var today: Int { log.days[WaterStore.key()] ?? 0 }
    var goal: Int { max(1, HarborStore.shared.widgets.waterGoalGlasses) }
    var progress: Double { Double(today) / Double(goal) }

    func add(_ delta: Int) {
        let k = WaterStore.key()
        log.days[k] = max(0, (log.days[k] ?? 0) + delta)
        // Keep two weeks of history.
        if log.days.count > 14 {
            let keys = log.days.keys.sorted()
            for old in keys.prefix(log.days.count - 14) { log.days.removeValue(forKey: old) }
        }
        Persistence.save(log, to: WaterStore.fileName)
    }

    func history(days: Int) -> [(String, Int)] {
        let cal = Calendar.current
        return (0..<days).reversed().map { offset in
            let date = cal.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
            let f = DateFormatter()
            f.dateFormat = "EEEEE"
            return (f.string(from: date), log.days[WaterStore.key(date)] ?? 0)
        }
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { WaterStore.shared.checkReminder() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func checkReminder() {
        let w = HarborStore.shared.widgets
        guard w.waterRemindersOn, today < goal else { return }
        let hour = Calendar.current.component(.hour, from: Date())
        guard hour >= 9 && hour < 21 else { return }
        let interval = TimeInterval(max(15, w.waterReminderMinutes) * 60)
        if let last = log.lastReminder, Date().timeIntervalSince(last) < interval { return }
        log.lastReminder = Date()
        Persistence.save(log, to: WaterStore.fileName)
        Notifier.post(title: "Time for some water 💧", body: "\(today) of \(goal) glasses so far today.")
    }
}

struct WaterTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var water = WaterStore.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                RingView(progress: water.progress, lineWidth: tile * 0.07)
                    .padding(tile * 0.04)
                VStack(spacing: -2) {
                    Image(systemName: "drop.fill").font(.system(size: tile * 0.16))
                    Text("\(water.today)/\(water.goal)")
                        .font(.system(size: tile * 0.15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
            }
            .frame(width: tile * 0.86)
            if wide {
                VStack(alignment: .leading, spacing: 0) {
                    Text("WATER").font(.system(size: tile * 0.13, weight: .bold)).opacity(0.8)
                    Text("\(water.today * store.state.widgets.waterGlassML) ml")
                        .font(.system(size: tile * 0.2, weight: .bold, design: .rounded))
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct WaterDetail: View {
    @ObservedObject private var water = WaterStore.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        VStack(spacing: 12) {
            WidgetHeader(kind: .water)
            ZStack {
                RingView(progress: water.progress, lineWidth: 10, tint: Color(red: 0.2, green: 0.6, blue: 1))
                VStack(spacing: 0) {
                    Text("\(water.today)").font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("of \(water.goal) glasses").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 120, height: 120)
            HStack(spacing: 12) {
                Button { water.add(-1) } label: { Image(systemName: "minus").frame(width: 30) }
                    .disabled(water.today == 0)
                Button { water.add(1) } label: {
                    Label("Add glass", systemImage: "drop.fill").frame(width: 110)
                }
                .buttonStyle(.borderedProminent)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(water.history(days: 7).enumerated()), id: \.offset) { pair in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.accentColor.opacity(pair.element.1 >= water.goal ? 1 : 0.5))
                            .frame(width: 16, height: max(3, CGFloat(min(pair.element.1, water.goal * 2)) / CGFloat(water.goal) * 30))
                        Text(pair.element.0).font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 70, alignment: .bottom)
            Toggle("Remind me every \(store.state.widgets.waterReminderMinutes) min (9:00–21:00)", isOn: $store.state.widgets.waterRemindersOn)
                .font(.caption)
                .toggleStyle(.checkbox)
        }
        .padding(16)
    }
}
