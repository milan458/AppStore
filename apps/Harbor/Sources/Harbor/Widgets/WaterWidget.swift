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
    /// v1.3: when a glass was last added (drives the splash on the tile).
    @Published private(set) var lastLogged = Date.distantPast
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
        if delta > 0 { lastLogged = Date() }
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

    /// v1.3: empty today's glass.
    func resetToday() {
        log.days[WaterStore.key()] = 0
        Persistence.save(log, to: WaterStore.fileName)
    }

    /// v1.2: restart the reminder countdown from now.
    func resetReminder() {
        log.lastReminder = Date()
        Persistence.save(log, to: WaterStore.fileName)
    }

    /// v1.2: when the next reminder is due, if reminders are on.
    var nextReminder: Date? {
        let w = HarborStore.shared.widgets
        guard w.waterRemindersOn, today < goal else { return nil }
        let interval = TimeInterval(max(15, w.waterReminderMinutes) * 60)
        return (log.lastReminder ?? Date()).addingTimeInterval(interval)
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

/// v1.3 popover (right-click › Reminders & Goal…): the glass, the daily goal stepper,
/// interval presets plus a stepper, and Reset.
struct WaterDetail: View {
    @ObservedObject private var water = WaterStore.shared
    @ObservedObject private var store = HarborStore.shared
    @Environment(\.panelTheme) private var panelTheme

    private static let presets = [15, 20, 30, 45, 60]

    var body: some View {
        let theme = panelTheme ?? store.state.widgets.theme
        let minutes = store.state.widgets.waterReminderMinutes
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Drink water").font(.system(size: 14, weight: .bold))
                Spacer()
                Text(nextLine).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                glass
                VStack(alignment: .leading, spacing: 8) {
                    Text("Daily goal").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        roundButton("minus", help: "Fewer glasses") {
                            store.state.widgets.waterGoalGlasses = max(1, store.state.widgets.waterGoalGlasses - 1)
                        }
                        Text("\(water.goal)").font(.system(size: 20, weight: .semibold)).frame(minWidth: 28)
                        roundButton("plus", help: "More glasses") {
                            store.state.widgets.waterGoalGlasses = min(20, store.state.widgets.waterGoalGlasses + 1)
                        }
                    }
                    Text("Click the glass to log one").font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Button("− Glass") { water.add(-1) }.disabled(water.today == 0)
                        Button("+ Glass") { water.add(1) }
                    }
                    .controlSize(.small)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Remind every").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(WaterDetail.presets, id: \.self) { preset in
                        let selected = store.state.widgets.waterRemindersOn && minutes == preset
                        Button {
                            store.state.widgets.waterReminderMinutes = preset
                            store.state.widgets.waterRemindersOn = true
                            water.resetReminder()
                        } label: {
                            Text(preset == 60 ? "1h" : "\(preset)m")
                                .font(.system(size: 12, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .foregroundStyle(selected ? HarborTheme.chipText(theme) : Color.primary)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? HarborTheme.chipFill(theme) : Color.primary.opacity(0.07)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(TilePressStyle())
                    }
                }
                Stepper("Every \(minutes) min", value: Binding(
                    get: { store.state.widgets.waterReminderMinutes },
                    set: { value in
                        store.state.widgets.waterReminderMinutes = min(60, max(15, value))
                        water.resetReminder()
                    }
                ), in: 15...60, step: 5)
                .font(.system(size: 12))
                Toggle("Reminders on (9:00–21:00)", isOn: $store.state.widgets.waterRemindersOn)
                    .font(.system(size: 12))
            }
            Button {
                water.resetToday()
            } label: {
                Text("Reset today")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.08)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(TilePressStyle())
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    /// The big glass: the same liquid fill as the tile, on a plate that matches the panel.
    private var glass: some View {
        let light = (panelTheme ?? store.state.widgets.theme).isLight
        let plate = light ? [Color.white, Color.white] : [HarborTheme.tileTop, HarborTheme.tileBottom]
        let shape = RoundedRectangle(cornerRadius: HarborTheme.tileRadius, style: .continuous)
        return ZStack {
            shape.fill(LinearGradient(colors: plate, startPoint: .top, endPoint: .bottom))
            LiquidFill(level: min(1, water.progress), splashAt: water.lastLogged, onLight: light)
            VStack(spacing: 3) {
                Text("\(water.today)/\(water.goal)").font(.system(size: 30, weight: .bold))
                Text("glasses").font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(light ? HarborTheme.waterLabelOnLight : HarborTheme.waterLabel)
            .shadow(color: light ? Color.clear : Color.black.opacity(0.55), radius: 1.5, y: 1)
        }
        .frame(width: 120, height: 120)
        .clipShape(shape)
        .overlay(shape.strokeBorder(light ? Color.black.opacity(0.10) : HarborTheme.tileBorder, lineWidth: 1))
        .contentShape(shape)
        .onTapGesture { water.add(1) }
        .help("Click to log a glass")
    }

    private var nextLine: String {
        guard let next = water.nextReminder else {
            return store.state.widgets.waterRemindersOn ? "Goal reached" : "Reminders off"
        }
        return "Next reminder " + next.formatted(date: .omitted, time: .shortened)
    }

    private func roundButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.primary.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(TilePressStyle())
        .help(help)
    }
}
