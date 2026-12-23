import AppKit
import SwiftUI

// MARK: - Time tracker

struct TrackedProject: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// Seconds per day key.
    var days: [String: Double] = [:]
}

struct TrackerState: Codable {
    var projects: [TrackedProject] = []
    var activeID: UUID?
    var since: Date?
}

@MainActor
final class TimeTrackerStore: ObservableObject {
    static let shared = TimeTrackerStore()
    static let fileName = "time-tracker.json"

    @Published private(set) var state: TrackerState

    private init() {
        state = Persistence.load(TrackerState.self, from: TimeTrackerStore.fileName) ?? TrackerState()
    }

    private func save() { Persistence.save(state, to: TimeTrackerStore.fileName) }

    var active: TrackedProject? { state.projects.first { $0.id == state.activeID } }

    func add(_ name: String) {
        state.projects.append(TrackedProject(name: name))
        save()
    }

    func remove(_ id: UUID) {
        if state.activeID == id { stop() }
        state.projects.removeAll { $0.id == id }
        save()
    }

    func toggle(_ id: UUID) {
        let wasActive = state.activeID == id
        stop()
        if !wasActive {
            state.activeID = id
            state.since = Date()
        }
        save()
    }

    /// Books the running time, split at midnight so each day gets its own share.
    private func stop() {
        defer {
            state.activeID = nil
            state.since = nil
        }
        guard let start = state.since,
              let i = state.projects.firstIndex(where: { $0.id == state.activeID }) else { return }
        let end = Date()
        var cursor = start
        while cursor < end {
            let dayStart = Calendar.current.startOfDay(for: cursor)
            let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: dayStart) ?? end
            let stopAt = min(end, nextDay)
            state.projects[i].days[DayKey.string(cursor), default: 0] += stopAt.timeIntervalSince(cursor)
            cursor = stopAt
        }
    }

    func today(_ project: TrackedProject, now: Date) -> Double {
        var total = project.days[DayKey.string(now)] ?? 0
        if state.activeID == project.id, let since = state.since {
            total += max(0, now.timeIntervalSince(max(since, Calendar.current.startOfDay(for: now))))
        }
        return total
    }

    func todayTotal(now: Date) -> Double {
        state.projects.reduce(0) { $0 + today($1, now: now) }
    }
}

struct TimeTrackerTile: View {
    let ctx: TileContext
    @ObservedObject private var store = TimeTrackerStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let active = store.active
        let seconds = active.map { store.today($0, now: ticker.now) } ?? store.todayTotal(now: ticker.now)
        SimpleTile(ctx: ctx, value: Span.short(seconds),
                   label: active?.name ?? "Tracked",
                   detail: active == nil ? "Open to start a project" : "Running")
    }
}

struct TimeTrackerDetail: View {
    @ObservedObject private var store = TimeTrackerStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .timeTracker) {
                Text("Today \(Span.short(store.todayTotal(now: ticker.now)))")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            ScrollView {
                VStack(spacing: 6) {
                    if store.state.projects.isEmpty {
                        Text("Add a project, then press play to track it.")
                            .font(.callout).foregroundStyle(.secondary).padding(.top, 20)
                    }
                    ForEach(store.state.projects) { project in
                        let running = store.state.activeID == project.id
                        HStack(spacing: 8) {
                            Button { store.toggle(project.id) } label: {
                                Image(systemName: running ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 20))
                                    .foregroundStyle(running ? HarborTheme.accentWarn : Color.accentColor)
                            }
                            .buttonStyle(TilePressStyle())
                            Text(project.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Spacer()
                            Text(Span.short(store.today(project, now: ticker.now))).monospacedDigit()
                            TrashButton { store.remove(project.id) }
                        }
                        .rowCard()
                    }
                }
            }
            AddField(prompt: "New project") { store.add($0) }
        }
        .padding(16)
    }
}

// MARK: - Alarm

struct AlarmItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var label: String
    var hour: Int
    var minute: Int
    var enabled = true

    var timeText: String { String(format: "%02d:%02d", hour, minute) }

    func next(after now: Date) -> Date? {
        var c = DateComponents()
        c.hour = hour
        c.minute = minute
        c.second = 0
        return Calendar.current.nextDate(after: now, matching: c, matchingPolicy: .nextTime)
    }
}

@MainActor
final class AlarmStore: ObservableObject {
    static let shared = AlarmStore()
    static let fileName = "alarms.json"

    @Published private(set) var alarms: [AlarmItem]
    @Published private(set) var ringing: AlarmItem?
    private var timer: Timer?
    private var sound: NSSound?
    private var ringStarted = Date.distantPast
    private var lastFired = ""

    private init() {
        alarms = Persistence.load([AlarmItem].self, from: AlarmStore.fileName) ?? []
    }

    private func save() { Persistence.save(alarms, to: AlarmStore.fileName) }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { AlarmStore.shared.check() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func add(label: String, date: Date) {
        Notifier.requestAuthorization()
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let name = label.trimmingCharacters(in: .whitespaces)
        alarms.append(AlarmItem(label: name.isEmpty ? "Alarm" : name, hour: c.hour ?? 8, minute: c.minute ?? 0))
        alarms.sort { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
        save()
    }

    func remove(_ id: UUID) {
        if ringing?.id == id { silence() }
        alarms.removeAll { $0.id == id }
        save()
    }

    func setEnabled(_ id: UUID, _ on: Bool) {
        guard let i = alarms.firstIndex(where: { $0.id == id }) else { return }
        alarms[i].enabled = on
        save()
    }

    func nextAlarm(after now: Date) -> (AlarmItem, Date)? {
        var best: (AlarmItem, Date)?
        for alarm in alarms where alarm.enabled {
            guard let date = alarm.next(after: now) else { continue }
            if let current = best, current.1 <= date { continue }
            best = (alarm, date)
        }
        return best
    }

    func silence() {
        sound?.stop()
        sound = nil
        ringing = nil
    }

    private func check() {
        let now = Date()
        if ringing != nil, now.timeIntervalSince(ringStarted) > 60 { silence() }
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        guard let due = alarms.first(where: { $0.enabled && $0.hour == c.hour && $0.minute == c.minute }) else { return }
        let key = "\(DayKey.string(now)) \(due.timeText)"
        guard key != lastFired else { return }
        lastFired = key
        silence()
        ringing = due
        ringStarted = now
        let s = NSSound(named: NSSound.Name("Submarine"))
        s?.loops = true
        s?.play()
        sound = s
        Notifier.post(title: due.label, body: "It's \(due.timeText).", sound: false)
    }
}

struct AlarmTile: View {
    let ctx: TileContext
    @ObservedObject private var store = AlarmStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        if let ringing = store.ringing {
            Button { store.silence() } label: {
                SimpleTile(ctx: ctx, value: "Stop", label: ringing.label, detail: "Click to stop the alarm")
                    .contentShape(Rectangle())
            }
            .buttonStyle(TilePressStyle())
        } else if let next = store.nextAlarm(after: ticker.now) {
            SimpleTile(ctx: ctx, value: next.0.timeText, label: next.0.label,
                       detail: "In \(Span.short(next.1.timeIntervalSince(ticker.now)))")
        } else {
            SimpleTile(ctx: ctx, value: "Off", label: "Alarm", detail: "Open to set an alarm")
        }
    }
}

struct AlarmDetail: View {
    @ObservedObject private var store = AlarmStore.shared
    @State private var label = ""
    @State private var time = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .alarm) {
                if store.ringing != nil {
                    Button("Stop") { store.silence() }.buttonStyle(.borderedProminent)
                }
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(store.alarms) { alarm in
                        HStack {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(alarm.timeText).font(.system(size: 20, weight: .semibold)).monospacedDigit()
                                Text(alarm.label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(get: { alarm.enabled }, set: { store.setEnabled(alarm.id, $0) }))
                                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            TrashButton { store.remove(alarm.id) }
                        }
                        .rowCard()
                    }
                }
            }
            Text("Alarms repeat daily and ring while LagoonDock is running and the Mac is awake.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                DatePicker("", selection: $time, displayedComponents: .hourAndMinute).labelsHidden()
                TextField("Label", text: $label).textFieldStyle(.roundedBorder)
                Button("Add") {
                    store.add(label: label, date: time)
                    label = ""
                }
            }
        }
        .padding(16)
    }
}

// MARK: - Date calculator

struct DateCalcDetail: View {
    @State private var from = Date()
    @State private var to = Date()
    @State private var addText = "30"

    private var days: Int { CountdownStore.days(to: to, from: from) }

    private var workdays: Int {
        let cal = Calendar.current
        let low = min(from, to)
        let count = min(abs(days), 20000)
        var total = 0
        for i in 0..<count {
            if let d = cal.date(byAdding: .day, value: i, to: low), !cal.isDateInWeekend(d) { total += 1 }
        }
        return total
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .dateCalc)
            DatePicker("From", selection: $from, displayedComponents: .date)
            DatePicker("To", selection: $to, displayedComponents: .date)
            VStack(spacing: 6) {
                ResultRow(label: "Days between", value: "\(abs(days))", strong: true)
                ResultRow(label: "Weeks", value: "\(abs(days) / 7) w \(abs(days) % 7) d")
                ResultRow(label: "Weekdays", value: "\(workdays)")
            }
            .rowCard()
            Divider()
            FieldRow(label: "From date plus", text: $addText, unit: "days")
            if let n = Int(addText.trimmingCharacters(in: .whitespaces)), abs(n) < 1_000_000,
               let date = Calendar.current.date(byAdding: .day, value: n, to: from) {
                ResultRow(label: "Lands on", value: date.formatted(date: .complete, time: .omitted)).rowCard()
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Meeting planner

@MainActor
final class MeetingPlannerStore: ObservableObject {
    static let shared = MeetingPlannerStore()
    static let fileName = "meeting-planner.json"

    @Published private(set) var zones: [String]

    private init() {
        zones = Persistence.load([String].self, from: MeetingPlannerStore.fileName)
            ?? ["America/New_York", "Europe/London", "Asia/Tokyo"]
    }

    func add(_ id: String) {
        guard !zones.contains(id) else { return }
        zones.append(id)
        Persistence.save(zones, to: MeetingPlannerStore.fileName)
    }

    func remove(_ id: String) {
        zones.removeAll { $0 == id }
        Persistence.save(zones, to: MeetingPlannerStore.fileName)
    }

    static func city(_ id: String) -> String {
        let last = id.split(separator: "/").last.map(String.init) ?? id
        return last.replacingOccurrences(of: "_", with: " ")
    }

    static func time(_ date: Date, zone: String, day: Bool) -> String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: zone) ?? .current
        f.dateFormat = day ? "EEE HH:mm" : "HH:mm"
        return f.string(from: date)
    }

    static func hour(_ date: Date, zone: String) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: zone) ?? .current
        return cal.component(.hour, from: date)
    }
}

struct MeetingPlannerTile: View {
    let ctx: TileContext
    @ObservedObject private var store = MeetingPlannerStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        if let zone = store.zones.first {
            SimpleTile(ctx: ctx, value: MeetingPlannerStore.time(ticker.now, zone: zone, day: false),
                       label: MeetingPlannerStore.city(zone), detail: "Open to compare time zones")
        } else {
            ToolTile(ctx: ctx)
        }
    }
}

struct MeetingPlannerDetail: View {
    @ObservedObject private var store = MeetingPlannerStore.shared
    @ObservedObject private var ticker = Ticker.shared
    @State private var offset = 0.0
    @State private var query = ""

    private var matches: [String] {
        let q = query.lowercased().replacingOccurrences(of: " ", with: "_")
        guard q.count > 1 else { return [] }
        return Array(TimeZone.knownTimeZoneIdentifiers.filter { $0.lowercased().contains(q) }.prefix(4))
    }

    var body: some View {
        let date = ticker.now.addingTimeInterval(offset * 3600)
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .meetingPlanner) {
                Button("Now") { offset = 0 }.buttonStyle(.borderless).disabled(offset == 0)
            }
            row(TimeZone.current.identifier, name: "You", date: date, removable: false)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(store.zones, id: \.self) { zone in
                        row(zone, name: MeetingPlannerStore.city(zone), date: date, removable: true)
                    }
                }
            }
            Slider(value: $offset, in: -12...12, step: 0.5)
            Text("Green: 9 to 5. Amber: early or late. Red: night.").font(.caption).foregroundStyle(.secondary)
            TextField("Add a city (e.g. Berlin)", text: $query).textFieldStyle(.roundedBorder)
            ForEach(matches, id: \.self) { zone in
                Button(zone.replacingOccurrences(of: "_", with: " ")) {
                    store.add(zone)
                    query = ""
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(16)
    }

    private func row(_ zone: String, name: String, date: Date, removable: Bool) -> some View {
        let hour = MeetingPlannerStore.hour(date, zone: zone)
        let color: Color
        if hour >= 9 && hour < 17 {
            color = HarborTheme.accentOK
        } else if hour >= 7 && hour < 22 {
            color = HarborTheme.accentWarn
        } else {
            color = HarborTheme.accentDanger
        }
        return HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Spacer()
            Text(MeetingPlannerStore.time(date, zone: zone, day: true)).monospacedDigit()
            if removable { TrashButton { store.remove(zone) } }
        }
        .rowCard()
    }
}
