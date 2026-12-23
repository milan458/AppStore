import AppKit
import SwiftUI
import EventKit

// v1.6 Quick Add: type a line, see how it was understood, press Return.

@MainActor
final class QuickAddModel: ObservableObject {
    static let shared = QuickAddModel()

    @Published private(set) var added: String?
    @Published private(set) var error: String?
    private var lastItem: EKCalendarItem?
    private var store: EKEventStore { PermissionCenter.shared.eventStore }

    static func allowed(_ kind: QuickAddDraft.Kind) -> Bool {
        let type: EKEntityType = kind == .event ? .event : .reminder
        return PermissionCenter.map(EKEventStore.authorizationStatus(for: type)) == .granted
    }

    func clear() {
        added = nil
        error = nil
    }

    /// Returns true when the item was saved.
    func add(_ draft: QuickAddDraft) -> Bool {
        clear()
        let title = draft.title.isEmpty ? (draft.kind == .event ? "New event" : "New reminder") : draft.title
        do {
            if draft.kind == .event, let start = draft.date {
                guard let calendar = store.defaultCalendarForNewEvents else {
                    error = "Choose a default calendar in the Calendar app first."
                    return false
                }
                let event = EKEvent(eventStore: store)
                event.title = title
                event.startDate = start
                event.isAllDay = !draft.hasTime
                event.endDate = draft.hasTime ? start.addingTimeInterval(Double(draft.minutes) * 60) : start
                event.calendar = calendar
                try store.save(event, span: .thisEvent, commit: true)
                lastItem = event
                added = "Added “\(title)” to \(calendar.title)"
            } else {
                guard let list = store.defaultCalendarForNewReminders() else {
                    error = "Choose a default list in the Reminders app first."
                    return false
                }
                let reminder = EKReminder(eventStore: store)
                reminder.title = title
                reminder.calendar = list
                if let date = draft.date {
                    let units: Set<Calendar.Component> = draft.hasTime ? [.calendar, .year, .month, .day, .hour, .minute]
                                                                       : [.calendar, .year, .month, .day]
                    reminder.dueDateComponents = Calendar.current.dateComponents(units, from: date)
                    if draft.hasTime { reminder.addAlarm(EKAlarm(absoluteDate: date)) }
                }
                try store.save(reminder, commit: true)
                lastItem = reminder
                added = "Added “\(title)” to \(list.title)"
            }
        } catch {
            self.error = "Couldn't save it: \(error.localizedDescription)"
            return false
        }
        CalendarService.shared.reload()
        return true
    }

    func undo() {
        do {
            if let event = lastItem as? EKEvent {
                try store.remove(event, span: .thisEvent, commit: true)
            } else if let reminder = lastItem as? EKReminder {
                try store.remove(reminder, commit: true)
            }
            clear()
        } catch {
            self.error = "Couldn't undo: \(error.localizedDescription)"
        }
        lastItem = nil
        CalendarService.shared.reload()
    }
}

/// The text field with its live reading. Shared by Quick Add, Calendar and Reminders.
struct QuickAddField: View {
    /// What the panel is about; nil lets the words decide.
    var prefer: QuickAddDraft.Kind?
    var autofocus = false
    var prompt: String
    @Binding var text: String

    @ObservedObject private var model = QuickAddModel.shared
    @ObservedObject private var service = CalendarService.shared
    @State private var chosen: QuickAddDraft.Kind?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField(prompt, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit(add)
                Button("Add", action: add).disabled(draft == nil)
            }
            if let d = draft {
                reading(d)
            } else if let error = model.error {
                Text(error).font(.caption).foregroundStyle(HarborTheme.accentWarn)
            } else if let added = model.added {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(HarborTheme.accentOK)
                    Text(added).lineLimit(1)
                    Spacer(minLength: 4)
                    Button("Undo") { model.undo() }.controlSize(.small)
                }
                .font(.caption)
            }
        }
        .onAppear {
            model.clear()
            if autofocus { focused = true }
        }
        .onChange(of: text) { _, value in
            if value.isEmpty { chosen = nil } else { model.clear() }
        }
    }

    private var draft: QuickAddDraft? {
        guard var d = QuickAddParser.parse(text, prefer: prefer) else { return nil }
        if let chosen = chosen { d.kind = chosen }
        // An event needs a day.
        if d.date == nil { d.kind = .reminder }
        return d
    }

    private func reading(_ d: QuickAddDraft) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                HarborIcon(kind: d.kind == .event ? .calendar : .reminders, side: 18)
                    .foregroundStyle(d.kind == .event ? WidgetKind.calendar.accent : WidgetKind.reminders.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.title.isEmpty ? (d.kind == .event ? "New event" : "New reminder") : d.title)
                        .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(QuickAddField.when(d)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if d.date != nil {
                    Picker("", selection: Binding(get: { d.kind }, set: { chosen = $0 })) {
                        Text("Event").tag(QuickAddDraft.Kind.event)
                        Text("Reminder").tag(QuickAddDraft.Kind.reminder)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }
            }
            if !QuickAddModel.allowed(d.kind) {
                HStack(spacing: 6) {
                    Text("LagoonDock needs \(d.kind == .event ? "Calendars" : "Reminders") access to save this.")
                        .font(.caption).foregroundStyle(HarborTheme.accentWarn)
                    Spacer(minLength: 0)
                    Button("Allow…") { PermissionCenter.shared.request(d.kind == .event ? .calendars : .reminders) }
                        .controlSize(.small)
                }
            } else if let error = model.error {
                Text(error).font(.caption).foregroundStyle(HarborTheme.accentWarn)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    static func when(_ d: QuickAddDraft) -> String {
        guard let date = d.date else { return "No date" }
        var day = EventFormat.dayHeader(date)
        if !Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year) {
            day = date.formatted(.dateTime.weekday(.abbreviated).month().day().year())
        }
        guard d.hasTime else { return d.kind == .event ? "\(day), all day" : day }
        guard d.kind == .event else { return "\(day), \(EventFormat.time(date))" }
        return "\(day), \(EventFormat.time(date)) – \(EventFormat.time(date.addingTimeInterval(Double(d.minutes) * 60)))"
    }

    private func add() {
        guard let d = draft else { return }
        guard QuickAddModel.allowed(d.kind) else {
            PermissionCenter.shared.request(d.kind == .event ? .calendars : .reminders)
            return
        }
        guard model.add(d) else { return }
        text = ""
        chosen = nil
    }
}

struct QuickAddDetail: View {
    @State private var text = ""

    private static let examples = [
        "Add a meeting tomorrow at 8 am",
        "Lunch with Sam Friday 1-2pm",
        "Remind me to call the bank in 20 minutes"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .quickAdd)
            QuickAddField(prefer: nil, autofocus: true, prompt: "Type an event or a reminder", text: $text)
            Spacer(minLength: 0)
            if text.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Try").font(.caption).foregroundStyle(.secondary)
                    ForEach(QuickAddDetail.examples, id: \.self) { example in
                        Button { text = example } label: {
                            Text(example)
                                .font(.system(size: 12))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
    }
}
