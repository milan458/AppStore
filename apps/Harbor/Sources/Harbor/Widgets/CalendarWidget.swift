import AppKit
import SwiftUI
import EventKit

struct EventInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let colorHex: String
    let location: String
    let meetingURL: URL?
}

struct ReminderInfo: Identifiable, Equatable {
    let id: String
    let title: String
    let due: Date?
    let listName: String
    let colorHex: String
}

/// EventKit-backed calendar events and reminders.
@MainActor
final class CalendarService: ObservableObject {
    static let shared = CalendarService()

    @Published private(set) var events: [EventInfo] = []
    @Published private(set) var reminders: [ReminderInfo] = []
    @Published private(set) var eventsAllowed = false
    @Published private(set) var remindersAllowed = false

    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var store: EKEventStore { PermissionCenter.shared.eventStore }

    func start() {
        guard observers.isEmpty else { return }
        observers.append(NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CalendarService.shared.reload() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .harborPermissionsChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CalendarService.shared.reload() }
        })
        let t = Timer(timeInterval: 300, repeats: true) { _ in
            MainActor.assumeIsolated { CalendarService.shared.reload() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        reload()
    }

    func reload() {
        eventsAllowed = PermissionCenter.map(EKEventStore.authorizationStatus(for: .event)) == .granted
        remindersAllowed = PermissionCenter.map(EKEventStore.authorizationStatus(for: .reminder)) == .granted
        if eventsAllowed { loadEvents() } else { events = [] }
        if remindersAllowed { loadReminders() } else { reminders = [] }
    }

    private func loadEvents() {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let days = max(1, HarborStore.shared.widgets.calendarDaysAhead)
        let end = cal.date(byAdding: .day, value: days, to: start) ?? start.addingTimeInterval(86400)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let now = Date()
        let list = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(40)
            .map { e -> EventInfo in
                EventInfo(id: e.eventIdentifier ?? UUID().uuidString,
                          title: e.title ?? "Untitled",
                          start: e.startDate,
                          end: e.endDate,
                          allDay: e.isAllDay,
                          colorHex: e.calendar.map { NSColor(cgColor: $0.cgColor)?.hexString ?? "#3478F6" } ?? "#3478F6",
                          location: e.location ?? "",
                          meetingURL: CalendarService.meetingLink(e))
            }
        events = Array(list)
    }

    static func meetingLink(_ event: EKEvent) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "whereby.com", "around.co"]
        var candidates: [String] = []
        if let url = event.url { candidates.append(url.absoluteString) }
        candidates.append(event.location ?? "")
        candidates.append(event.notes ?? "")
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in candidates where !text.isEmpty {
            let range = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, options: [], range: range) {
                if let url = match.url, let host = url.host?.lowercased(), hosts.contains(where: { host.contains($0) }) {
                    return url
                }
            }
        }
        return nil
    }

    private func loadReminders() {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { items in
            let infos: [ReminderInfo] = (items ?? []).map { r in
                ReminderInfo(id: r.calendarItemIdentifier,
                             title: r.title ?? "Untitled",
                             due: r.dueDateComponents?.date,
                             listName: r.calendar?.title ?? "",
                             colorHex: r.calendar.map { NSColor(cgColor: $0.cgColor)?.hexString ?? "#FF9500" } ?? "#FF9500")
            }
            let sorted = infos.sorted { a, b in
                switch (a.due, b.due) {
                case let (x?, y?): return x < y
                case (.some, .none): return true
                case (.none, .some): return false
                default: return a.title < b.title
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    CalendarService.shared.reminders = sorted
                }
            }
        }
    }

    func complete(_ reminder: ReminderInfo) {
        guard let item = store.calendarItem(withIdentifier: reminder.id) as? EKReminder else { return }
        item.isCompleted = true
        try? store.save(item, commit: true)
        reminders.removeAll { $0.id == reminder.id }
    }

    func addReminder(_ title: String) {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let calendar = store.defaultCalendarForNewReminders() else { return }
        let reminder = EKReminder(eventStore: store)
        reminder.title = text
        reminder.calendar = calendar
        try? store.save(reminder, commit: true)
        loadReminders()
    }

    var nextEvent: EventInfo? {
        events.first { !$0.allDay } ?? events.first
    }
}

enum EventFormat {
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func dayHeader(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInTomorrow(date) { return "Tomorrow" }
        return date.formatted(.dateTime.weekday(.wide).month().day())
    }

    static func relative(_ date: Date) -> String {
        let minutes = Int(date.timeIntervalSinceNow / 60)
        if minutes <= 0 { return "now" }
        if minutes < 60 { return "in \(minutes) min" }
        return time(date)
    }
}

struct CalendarTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var service = CalendarService.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let now = ticker.now
        if wide {
            HStack(spacing: 6) {
                dateBadge(now)
                VStack(alignment: .leading, spacing: 0) {
                    if let next = service.nextEvent {
                        Text(next.title).font(.system(size: tile * 0.15, weight: .bold)).lineLimit(1)
                        Text(next.allDay ? "All day" : EventFormat.relative(next.start))
                            .font(.system(size: tile * 0.13)).opacity(0.85)
                    } else {
                        Text(service.eventsAllowed ? "No more events" : "Allow Calendar")
                            .font(.system(size: tile * 0.14, weight: .semibold))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
        } else {
            dateBadge(now)
        }
    }

    private func dateBadge(_ now: Date) -> some View {
        VStack(spacing: -2) {
            Text(now.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.system(size: tile * 0.14, weight: .bold))
                .opacity(0.85)
            Text("\(Calendar.current.component(.day, from: now))")
                .font(.system(size: tile * 0.36, weight: .bold, design: .rounded))
        }
        .frame(width: tile * 0.8)
    }
}

struct CalendarDetail: View {
    @ObservedObject private var service = CalendarService.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .calendar) {
                Stepper("\(store.state.widgets.calendarDaysAhead) days", value: $store.state.widgets.calendarDaysAhead, in: 1...14)
                    .controlSize(.small)
                    .onChange(of: store.state.widgets.calendarDaysAhead) { _, _ in service.reload() }
            }
            if !service.eventsAllowed {
                PermissionPrompt(kind: .calendars)
            } else if service.events.isEmpty {
                Spacer()
                Text("Nothing on your calendar").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(groupedDays) { group in
                            Text(EventFormat.dayHeader(group.id)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.top, 4)
                            ForEach(group.items) { event in
                                EventRow(event: event)
                            }
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Open Calendar") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
                    PopoverController.shared.close()
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .onAppear { service.reload() }
    }

    private var groupedDays: [DayGroup] {
        let cal = Calendar.current
        var result: [DayGroup] = []
        for event in service.events {
            let day = cal.startOfDay(for: max(event.start, cal.startOfDay(for: Date())))
            if let i = result.firstIndex(where: { $0.id == day }) {
                result[i].items.append(event)
            } else {
                result.append(DayGroup(id: day, items: [event]))
            }
        }
        return result
    }
}

struct DayGroup: Identifiable {
    let id: Date
    var items: [EventInfo]
}

struct EventRow: View {
    let event: EventInfo

    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(Color(hex: event.colorHex)).frame(width: 4, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(event.allDay ? "All day" : "\(EventFormat.time(event.start)) – \(EventFormat.time(event.end))")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer()
            if let url = event.meetingURL {
                Button("Join") { NSWorkspace.shared.open(url) }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }
}

struct PermissionPrompt: View {
    let kind: PermissionKind

    var body: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: kind.symbol).font(.system(size: 30)).foregroundStyle(.secondary)
            Text("Harbor needs \(kind.title) access").font(.headline)
            Text(kind.reason).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack {
                Button("Allow…") { PermissionCenter.shared.request(kind) }
                    .buttonStyle(.borderedProminent)
                Button("Open Settings") { PermissionCenter.shared.open(kind) }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

struct RemindersTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var service = CalendarService.shared

    var body: some View {
        if wide {
            HStack(spacing: 6) {
                count
                VStack(alignment: .leading, spacing: 0) {
                    Text(service.reminders.first?.title ?? (service.remindersAllowed ? "All done" : "Allow Reminders"))
                        .font(.system(size: tile * 0.15, weight: .semibold))
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        } else {
            count
        }
    }

    private var count: some View {
        VStack(spacing: -2) {
            Image(systemName: "checklist").font(.system(size: tile * 0.2, weight: .bold))
            Text("\(service.reminders.count)")
                .font(.system(size: tile * 0.28, weight: .bold, design: .rounded))
        }
        .frame(width: tile * 0.8)
    }
}

struct RemindersDetail: View {
    @ObservedObject private var service = CalendarService.shared
    @State private var newTitle = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .reminders) {
                Text("\(service.reminders.count) open").font(.caption).foregroundStyle(.secondary)
            }
            if !service.remindersAllowed {
                PermissionPrompt(kind: .reminders)
            } else {
                HStack {
                    TextField("New reminder", text: $newTitle)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(add)
                    Button("Add", action: add).disabled(newTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if service.reminders.isEmpty {
                    Spacer()
                    Text("All done 🎉").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(service.reminders) { reminder in
                                HStack(spacing: 8) {
                                    Button {
                                        service.complete(reminder)
                                    } label: {
                                        Image(systemName: "circle").font(.system(size: 16)).foregroundStyle(Color(hex: reminder.colorHex))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Mark as completed")
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(reminder.title).font(.system(size: 12)).lineLimit(2)
                                        HStack(spacing: 4) {
                                            Text(reminder.listName)
                                            if let due = reminder.due {
                                                Text("· \(due.formatted(date: .abbreviated, time: .shortened))")
                                                    .foregroundStyle(due < Date() ? Color.red : Color.secondary)
                                            }
                                        }
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .onAppear { service.reload() }
    }

    private func add() {
        service.addReminder(newTitle)
        newTitle = ""
    }
}
