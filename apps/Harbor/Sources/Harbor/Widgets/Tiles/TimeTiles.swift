import AppKit
import SwiftUI

// MARK: - Clock & world time

extension ClockFormat {
    /// Hour and minute strings for the flip clock.
    static func flipParts(_ date: Date, h24: Bool) -> (String, String) {
        let h = DateFormatter()
        h.dateFormat = h24 ? "HH" : "h"
        let m = DateFormatter()
        m.dateFormat = "mm"
        return (h.string(from: date), m.string(from: date))
    }

    static func isDaytime(_ date: Date, zone: TimeZone) -> Bool {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let hour = cal.component(.hour, from: date)
        return hour >= 6 && hour < 19
    }
}

struct ClockTile: View {
    let ctx: TileContext
    @ObservedObject private var ticker = Ticker.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        let w = store.state.widgets
        let now = ticker.now
        switch ctx.size {
        case .small: small(now, w)
        case .medium: medium(now, w)
        case .wide: world(now, w)
        }
    }

    // Small: digital time, an analog face, or two flip cards.
    @ViewBuilder
    private func small(_ now: Date, _ w: WidgetSettings) -> some View {
        switch ctx.resolvedStyle {
        case "stacked": StackedClock(ctx: ctx, now: now, h24: w.clock24Hour)
        case "words": WordClock(ctx: ctx, now: now)
        case "analog":
            AnalogClockFace(date: now, tint: ctx.accent, showSeconds: true).tileFill()
        case "flip":
            let parts = ClockFormat.flipParts(now, h24: w.clock24Hour)
            VStack(spacing: 2) {
                FlipCard(text: parts.0, height: ctx.inner * 0.48)
                FlipCard(text: parts.1, height: ctx.inner * 0.48)
            }
            .tileFill()
        default:
            VStack(spacing: 0) {
                Text(ClockFormat.time(now, h24: w.clock24Hour, seconds: false))
                    .font(ctx.number(0.32))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(w.clock24Hour ? ClockFormat.shortDate(now) : ClockFormat.shortDate(now) + " " + ClockFormat.ampm(now))
                    .font(ctx.caption).foregroundStyle(ctx.ink.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .tileFill()
        }
    }

    // Medium: time + date + a second city, an analog face with the date, or four flip cards.
    @ViewBuilder
    private func medium(_ now: Date, _ w: WidgetSettings) -> some View {
        switch ctx.resolvedStyle {
        case "stacked": StackedClock(ctx: ctx, now: now, h24: w.clock24Hour)
        case "words": WordClock(ctx: ctx, now: now)
        case "analog":
            HStack(spacing: ctx.pad) {
                AnalogClockFace(date: now, tint: ctx.accent, showSeconds: true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(ClockFormat.time(now, h24: w.clock24Hour, seconds: w.clockShowSeconds))
                        .font(ctx.number(w.clockShowSeconds ? 0.22 : 0.3)).lineLimit(1).minimumScaleFactor(0.6)
                    Text(ClockFormat.shortDate(now)).font(ctx.text(0.16, .semibold)).foregroundStyle(ctx.accent)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
        case "flip":
            let parts = ClockFormat.flipParts(now, h24: w.clock24Hour)
            HStack(spacing: 3) {
                ForEach(Array((parts.0 + parts.1).enumerated()), id: \.offset) { pair in
                    FlipCard(text: String(pair.element), height: ctx.inner)
                    if pair.offset == parts.0.count - 1 {
                        Text(":").font(ctx.number(0.3, .bold)).foregroundStyle(ctx.ink.secondary)
                    }
                }
            }
            .tileFill()
        default:
            let time = ClockFormat.time(now, h24: w.clock24Hour, seconds: w.clockShowSeconds)
            // "11:05" and "11:05:30" leave no room for AM/PM beside them; it moves up to the date.
            let long = time.count > 4
            let date = ClockFormat.shortDate(now) + (long && !w.clock24Hour ? " " + ClockFormat.ampm(now) : "")
            HStack(alignment: .center, spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: -1) {
                    Text(date).font(ctx.caption).foregroundStyle(ctx.accent).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(time)
                            .font(ctx.number(time.count > 5 ? 0.26 : (long ? 0.34 : 0.4)))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        if !w.clock24Hour && !long {
                            Text(ClockFormat.ampm(now)).font(ctx.caption).foregroundStyle(ctx.ink.secondary).fixedSize()
                        }
                    }
                }
                .layoutPriority(1) // The local time keeps its size; the second city gives way.
                if let first = w.worldClocks.first, let zone = TimeZone(identifier: first) {
                    let city = ClockFormat.city(for: first)
                    // Round tiles leave less room: a short name, or no second city at all, never dots.
                    ViewThatFits(in: .horizontal) {
                        secondCity(city, zone, now, h24: w.clock24Hour, scale: 0.24)
                        secondCity(String(city.prefix(3)).uppercased(), zone, now, h24: w.clock24Hour, scale: 0.2)
                        Color.clear.frame(width: 0, height: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func secondCity(_ name: String, _ zone: TimeZone, _ now: Date, h24: Bool, scale: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(name).font(ctx.caption).foregroundStyle(ctx.ink.secondary)
            Text(ClockFormat.time(now, zone: zone, h24: h24, seconds: false)).font(ctx.number(scale))
            Text(ClockFormat.offsetText(for: zone, at: now)).font(ctx.caption).foregroundStyle(ctx.ink.tertiary)
        }
        .lineLimit(1)
        .fixedSize()
    }

    // Wide: local time and up to three world clocks, each with a day/night glyph.
    private func world(_ now: Date, _ w: WidgetSettings) -> some View {
        let zones: [(String, TimeZone)] = [("Local", TimeZone.current)] + w.worldClocks.prefix(3).compactMap { id in
            TimeZone(identifier: id).map { (ClockFormat.city(for: id), $0) }
        }
        return HStack(spacing: 0) {
            ForEach(Array(zones.enumerated()), id: \.offset) { pair in
                if pair.offset > 0 { TileDivider() }
                worldColumn(name: pair.element.0, zone: pair.element.1, now: now, h24: w.clock24Hour, local: pair.offset == 0)
            }
        }
    }

    private func worldColumn(name: String, zone: TimeZone, now: Date, h24: Bool, local: Bool) -> some View {
        let day = ClockFormat.isDaytime(now, zone: zone)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Image(systemName: day ? "sun.max.fill" : "moon.fill")
                    .font(.system(size: max(7, ctx.tile * 0.12)))
                    .foregroundStyle(day ? ctx.accent : ctx.ink.secondary)
                Text(name).font(ctx.caption).foregroundStyle(local ? ctx.accent : ctx.ink.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Text(ClockFormat.time(now, zone: zone, h24: h24, seconds: false))
                .font(ctx.number(0.26))
                .fixedSize()
            Text(local ? ClockFormat.shortDate(now) : ClockFormat.offsetText(for: zone, at: now))
                .font(ctx.caption).foregroundStyle(ctx.ink.tertiary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

// MARK: - Day / month / year progress

enum ProgressPeriod: String {
    case day, month, year

    var title: String { rawValue.capitalized }

    /// (total dots, dots done, columns)
    func grid(at date: Date) -> (Int, Int, Int) {
        let cal = Calendar.current
        switch self {
        case .day:
            return (24, cal.component(.hour, from: date), 6)
        case .month:
            let days = cal.range(of: .day, in: .month, for: date)?.count ?? 30
            return (days, cal.component(.day, from: date) - 1, 7)
        case .year:
            let fraction = ProgressMath.fraction(of: .year, at: date)
            return (52, min(51, Int(fraction * 52)), 13)
        }
    }

    func fraction(at date: Date) -> Double {
        switch self {
        case .day: return ProgressMath.fraction(of: .day, at: date)
        case .month: return ProgressMath.fraction(of: .month, at: date)
        case .year: return ProgressMath.fraction(of: .year, at: date)
        }
    }

    func label(at date: Date) -> String {
        switch self {
        case .day: return date.formatted(.dateTime.weekday(.abbreviated).day())
        case .month: return date.formatted(.dateTime.month(.wide))
        case .year: return date.formatted(.dateTime.year())
        }
    }

    func remaining(at date: Date) -> String {
        let cal = Calendar.current
        switch self {
        case .day:
            let hours = 24 - cal.component(.hour, from: date) - 1
            return "\(max(0, hours))h left"
        case .month:
            let days = (cal.range(of: .day, in: .month, for: date)?.count ?? 30) - cal.component(.day, from: date)
            return "\(days)d left"
        case .year:
            return "\(ProgressMath.daysLeftInYear(date))d left"
        }
    }
}

struct ProgressTile: View {
    let ctx: TileContext
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let now = ticker.now
        let period = ProgressPeriod(rawValue: ctx.resolvedStyle) ?? .day
        switch ctx.size {
        case .small:
            VStack(spacing: 2) {
                grid(period, now)
                footer(period, now)
            }
        case .medium:
            HStack(spacing: ctx.pad) {
                grid(period, now).frame(width: ctx.inner * 1.25)
                VStack(alignment: .leading, spacing: 0) {
                    Text(period.label(at: now)).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.65)
                    Text("\(Int(period.fraction(at: now) * 100))%").font(ctx.number(0.34)).foregroundStyle(ctx.accent)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(period.remaining(at: now)).font(ctx.caption).foregroundStyle(ctx.ink.tertiary).lineLimit(1).minimumScaleFactor(0.65)
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
            }
        case .wide:
            HStack(spacing: 0) {
                ForEach([ProgressPeriod.day, .month, .year], id: \.rawValue) { p in
                    if p != .day { TileDivider() }
                    VStack(spacing: 2) {
                        grid(p, now)
                        footer(p, now)
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
    }

    private func grid(_ period: ProgressPeriod, _ now: Date) -> some View {
        let g = period.grid(at: now)
        return DotGridProgress(total: g.0, filled: g.1, columns: g.2, tint: ctx.accent)
    }

    private func footer(_ period: ProgressPeriod, _ now: Date) -> some View {
        HStack(spacing: 2) {
            Text(period.title).foregroundStyle(ctx.ink.secondary)
            Spacer(minLength: 0)
            Text("\(Int(period.fraction(at: now) * 100))%").monospacedDigit()
        }
        .font(ctx.caption)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

// MARK: - Calendar

struct CalendarTile: View {
    let ctx: TileContext
    @ObservedObject private var service = CalendarService.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let now = ticker.now
        switch ctx.size {
        case .small:
            if ctx.resolvedStyle == "page" {
                CalendarPage(ctx: ctx, now: now, side: ctx.framed ? ctx.tile : ctx.inner, bleeds: ctx.framed)
                    .padding(ctx.framed ? -ctx.pad : 0)
                    .tileFill()
            } else {
                dateBadge(now, showCount: true)
            }
        case .medium:
            if ctx.resolvedStyle == "week" {
                weekStrip(now)
            } else if ctx.resolvedStyle == "month" {
                MonthDots(ctx: ctx, now: now, busy: Set(service.events.map { Calendar.current.startOfDay(for: $0.start) }))
            } else if ctx.resolvedStyle == "page" {
                HStack(spacing: ctx.pad) {
                    CalendarPage(ctx: ctx, now: now, side: ctx.inner)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(service.nextEvent?.title ?? now.formatted(.dateTime.weekday(.wide))).font(ctx.title).lineLimit(1).minimumScaleFactor(0.7)
                        Text(service.nextEvent.map { $0.allDay ? "All day" : EventFormat.relative($0.start) } ?? (service.eventsAllowed ? "No more events" : "Allow access"))
                            .font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                nextEvent(now)
            }
        case .wide: agenda(now)
        }
    }

    private var todayCount: Int {
        service.events.filter { Calendar.current.isDateInToday($0.start) }.count
    }

    private func dateBadge(_ now: Date, showCount: Bool) -> some View {
        VStack(spacing: -1) {
            Text(now.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(ctx.caption)
                .foregroundStyle(ctx.accent)
            Text("\(Calendar.current.component(.day, from: now))")
                .font(ctx.number(0.42, .bold))
            if showCount {
                Text(todayCount == 0 ? "free" : "\(todayCount) today")
                    .font(ctx.caption)
                    .foregroundStyle(ctx.ink.secondary)
                    .lineLimit(1)
            }
        }
        .tileFill()
    }

    @ViewBuilder
    private func nextEvent(_ now: Date) -> some View {
        if let event = service.nextEvent {
            HStack(spacing: ctx.pad * 0.8) {
                Capsule().fill(ctx.tint(Color(hex: event.colorHex))).frame(width: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Text(event.title).font(ctx.title).lineLimit(1)
                    Text(event.allDay ? "All day" : "\(EventFormat.time(event.start)) – \(EventFormat.time(event.end))")
                        .font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                    Text(event.allDay ? EventFormat.dayHeader(event.start) : EventFormat.relative(event.start))
                        .font(ctx.caption).foregroundStyle(ctx.accent).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let url = event.meetingURL {
                    IconToggleButton(symbol: "video.fill", isOn: true, tint: ctx.tint(HarborTheme.accentWater),
                                     diameter: ctx.inner * 0.62, help: "Join meeting") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        } else {
            HStack(spacing: ctx.pad) {
                dateBadge(now, showCount: false).frame(width: ctx.inner)
                Text(service.eventsAllowed ? "No more events" : "Allow Calendar access")
                    .font(ctx.body).foregroundStyle(ctx.ink.secondary).lineLimit(2)
                Spacer(minLength: 0)
            }
        }
    }

    private func weekStrip(_ now: Date) -> some View {
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        let busy = Set(service.events.map { cal.startOfDay(for: $0.start) })
        return HStack(spacing: 1) {
            ForEach(days, id: \.self) { day in
                let today = cal.isDateInToday(day)
                VStack(spacing: 0) {
                    Text(day.formatted(.dateTime.weekday(.narrow))) // Seven days share the width of two tiles.
                        .font(ctx.text(0.14, .semibold))
                        .foregroundStyle(today ? ctx.onFill : ctx.ink.tertiary)
                        .lineLimit(1)
                    Text("\(cal.component(.day, from: day))")
                        .font(ctx.number(0.2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(today ? ctx.onFill : ctx.ink.primary)
                    Circle()
                        .fill(busy.contains(day) ? (today ? ctx.onFill : ctx.accent) : Color.clear)
                        .frame(width: 3, height: 3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: ctx.radius * 0.5, style: .continuous)
                    .fill(today ? ctx.fill : Color.clear))
            }
        }
    }

    private func agenda(_ now: Date) -> some View {
        let upcoming = Array(service.events.filter { $0.end > now }.prefix(3))
        return HStack(spacing: ctx.pad) {
            dateBadge(now, showCount: false).frame(width: ctx.inner)
            TileDivider()
            VStack(alignment: .leading, spacing: 1) {
                if upcoming.isEmpty {
                    Text(service.eventsAllowed ? "Nothing coming up" : "Allow Calendar access")
                        .font(ctx.body).foregroundStyle(ctx.ink.secondary)
                }
                ForEach(upcoming) { event in
                    HStack(spacing: 4) {
                        Circle().fill(ctx.tint(Color(hex: event.colorHex))).frame(width: 5, height: 5)
                        Text(event.title).font(ctx.body).lineLimit(1)
                        Spacer(minLength: 2)
                        if event.meetingURL != nil {
                            Image(systemName: "video.fill").font(ctx.caption).foregroundStyle(ctx.accent)
                        }
                        Text(agendaTime(event)).font(ctx.caption).foregroundStyle(ctx.ink.secondary).monospacedDigit().lineLimit(1)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func agendaTime(_ event: EventInfo) -> String {
        if event.allDay { return Calendar.current.isDateInToday(event.start) ? "All day" : EventFormat.dayHeader(event.start) }
        if Calendar.current.isDateInToday(event.start) { return EventFormat.time(event.start) }
        return event.start.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

// MARK: - Reminders

struct RemindersTile: View {
    let ctx: TileContext
    @ObservedObject private var service = CalendarService.shared

    var body: some View {
        switch ctx.size {
        case .small:
            CountGlyph(count: "\(service.reminders.count)", label: overdueCount > 0 ? "\(overdueCount) overdue" : "to do",
                       ctx: ctx, labelTint: overdueCount > 0 ? ctx.ink.warn : nil)
        case .medium: list(limit: 2)
        case .wide: list(limit: 3)
        }
    }

    private var overdueCount: Int {
        service.reminders.filter { ($0.due ?? .distantFuture) < Date() }.count
    }

    @ViewBuilder
    private func list(limit: Int) -> some View {
        if service.reminders.isEmpty {
            HStack(spacing: ctx.pad) {
                Image(systemName: "checkmark.circle.fill").font(ctx.number(0.34)).foregroundStyle(ctx.accent)
                Text(service.remindersAllowed ? "All done" : "Allow Reminders access")
                    .font(ctx.body).foregroundStyle(ctx.ink.secondary).lineLimit(2)
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(service.reminders.prefix(limit))) { r in
                    HStack(spacing: 4) {
                        Button {
                            service.complete(r)
                        } label: {
                            Image(systemName: "circle")
                                .font(ctx.symbol(0.17))
                                .foregroundStyle(ctx.tint(Color(hex: r.colorHex)))
                        }
                        .buttonStyle(TilePressStyle())
                        .help("Mark as done")
                        Text(r.title).font(ctx.body).lineLimit(1)
                        Spacer(minLength: 2)
                        if let due = r.due {
                            Text(dueText(due)).font(ctx.caption)
                                .foregroundStyle(due < Date() ? ctx.ink.warn : ctx.ink.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                if service.reminders.count > limit {
                    Text("+\(service.reminders.count - limit) more").font(ctx.caption).foregroundStyle(ctx.ink.tertiary)
                }
            }
            .tileFill(.leading)
        }
    }

    private func dueText(_ due: Date) -> String {
        if due < Date() { return "Overdue" }
        let cal = Calendar.current
        if cal.isDateInToday(due) { return EventFormat.time(due) }
        if cal.isDateInTomorrow(due) { return "Tomorrow" }
        return due.formatted(.dateTime.month(.abbreviated).day())
    }
}
