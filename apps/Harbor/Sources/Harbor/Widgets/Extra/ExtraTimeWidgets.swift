import AppKit
import SwiftUI

// MARK: - Timer

@MainActor
final class CountdownTimerModel: ObservableObject {
    static let shared = CountdownTimerModel()

    @Published private(set) var minutes: Int = 5
    @Published private(set) var endDate: Date?
    @Published private(set) var pausedRemaining: TimeInterval?
    private var timer: Timer?

    var isRunning: Bool { endDate != nil }
    var total: TimeInterval { TimeInterval(max(1, minutes) * 60) }

    func remaining(at now: Date = Date()) -> TimeInterval {
        if let end = endDate { return max(0, end.timeIntervalSince(now)) }
        if let p = pausedRemaining { return p }
        return total
    }

    func progress(at now: Date = Date()) -> Double {
        max(0, min(1, 1 - remaining(at: now) / total))
    }

    func toggle() {
        if let end = endDate {
            pausedRemaining = max(0, end.timeIntervalSinceNow)
            endDate = nil
        } else {
            endDate = Date().addingTimeInterval(pausedRemaining ?? total)
            pausedRemaining = nil
        }
    }

    func reset() {
        endDate = nil
        pausedRemaining = nil
    }

    func set(minutes value: Int) {
        minutes = max(1, min(600, value))
        reset()
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { CountdownTimerModel.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard let end = endDate, Date() >= end else { return }
        endDate = nil
        pausedRemaining = nil
        NSSound(named: NSSound.Name("Glass"))?.play()
        Notifier.post(title: "Timer finished", body: "Your \(minutes) minute timer is done.")
    }
}

struct CountdownTimerTile: View {
    let ctx: TileContext
    @ObservedObject private var model = CountdownTimerModel.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        SimpleTile(ctx: ctx,
                   value: Format.duration(Int(model.remaining(at: ticker.now).rounded())),
                   label: model.isRunning ? "Timer" : "\(model.minutes) min",
                   detail: model.isRunning ? "Running" : "Click to start a timer",
                   progress: model.progress(at: ticker.now))
    }
}

struct CountdownTimerDetail: View {
    @ObservedObject private var model = CountdownTimerModel.shared
    @ObservedObject private var ticker = Ticker.shared
    private let presets = [1, 3, 5, 10, 15, 25, 45, 60]

    var body: some View {
        VStack(spacing: 12) {
            WidgetHeader(kind: .timer)
            ZStack {
                RingView(progress: model.progress(at: ticker.now), lineWidth: 10, tint: .accentColor)
                Text(Format.duration(Int(model.remaining(at: ticker.now).rounded())))
                    .font(.system(size: 30, weight: .semibold).monospacedDigit())
            }
            .frame(width: 130, height: 130)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(presets, id: \.self) { m in
                    Button("\(m)m") { model.set(minutes: m) }
                        .buttonStyle(.bordered)
                        .tint(model.minutes == m ? .accentColor : nil)
                }
            }
            Stepper("Length: \(model.minutes) min", value: Binding(get: { model.minutes }, set: { model.set(minutes: $0) }), in: 1...600)
                .font(.caption)
            HStack(spacing: 12) {
                Button("Reset") { model.reset() }.frame(width: 90)
                Button(model.isRunning ? "Pause" : "Start") { model.toggle() }
                    .buttonStyle(.borderedProminent)
                    .frame(width: 90)
            }
        }
        .padding(16)
    }
}

// MARK: - Countdown to a date

struct CountdownEvent: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var date: Date
}

@MainActor
final class CountdownStore: ObservableObject {
    static let shared = CountdownStore()
    static let fileName = "countdowns.json"

    @Published private(set) var events: [CountdownEvent]

    private init() {
        events = Persistence.load([CountdownEvent].self, from: CountdownStore.fileName) ?? []
    }

    var sorted: [CountdownEvent] { events.sorted { $0.date < $1.date } }

    /// The nearest event that hasn't passed, else the most recent one.
    var next: CountdownEvent? {
        let list = sorted
        return list.first { CountdownStore.days(to: $0.date) >= 0 } ?? list.last
    }

    func add(title: String, date: Date) {
        let name = title.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        events.append(CountdownEvent(title: name, date: date))
        Persistence.save(events, to: CountdownStore.fileName)
    }

    func remove(_ id: UUID) {
        events.removeAll { $0.id == id }
        Persistence.save(events, to: CountdownStore.fileName)
    }

    static func days(to date: Date, from now: Date = Date()) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day ?? 0
    }

    static func label(_ days: Int) -> String {
        if days == 0 { return "today" }
        if days == 1 { return "tomorrow" }
        if days > 0 { return "days to go" }
        return "days ago"
    }
}

struct CountdownTile: View {
    let ctx: TileContext
    @ObservedObject private var store = CountdownStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        if let event = store.next {
            let days = CountdownStore.days(to: event.date, from: ticker.now)
            SimpleTile(ctx: ctx, value: "\(abs(days))",
                       label: ctx.size == .small ? "days" : event.title,
                       detail: "\(event.title)\n\(event.date.formatted(date: .abbreviated, time: .omitted))")
        } else {
            SimpleTile(ctx: ctx, value: "–", label: "Add a date",
                       detail: "Count the days to a launch, trip or birthday")
        }
    }
}

struct CountdownDetail: View {
    @ObservedObject private var store = CountdownStore.shared
    @State private var title = ""
    @State private var date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .countdown)
            ScrollView {
                VStack(spacing: 6) {
                    if store.events.isEmpty {
                        Text("No dates yet. Add one below.").font(.callout).foregroundStyle(.secondary).padding(.top, 20)
                    }
                    ForEach(store.sorted) { event in
                        let days = CountdownStore.days(to: event.date)
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Text(event.date.formatted(date: .long, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\(abs(days))").font(.system(size: 18, weight: .bold))
                                Text(CountdownStore.label(days)).font(.system(size: 9)).foregroundStyle(.secondary)
                            }
                            Button {
                                store.remove(event.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                    }
                }
            }
            TextField("Name (e.g. Launch day)", text: $title)
                .textFieldStyle(.roundedBorder)
                .onSubmit { add() }
            HStack {
                DatePicker("", selection: $date, displayedComponents: .date).labelsHidden()
                Spacer()
                Button("Add") { add() }
                    .buttonStyle(.borderedProminent)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
    }

    private func add() {
        store.add(title: title, date: date)
        title = ""
    }
}

// MARK: - Month calendar

enum MonthGrid {
    static func days(for month: Date) -> [Date?] {
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: .month, for: month) else { return [] }
        let first = interval.start
        let count = cal.range(of: .day, in: .month, for: first)?.count ?? 30
        let weekday = cal.component(.weekday, from: first)
        let lead = (weekday - cal.firstWeekday + 7) % 7
        var out: [Date?] = Array(repeating: nil, count: lead)
        for d in 0..<count {
            out.append(cal.date(byAdding: .day, value: d, to: first))
        }
        return out
    }

    static var weekdaySymbols: [String] {
        let cal = Calendar.current
        let symbols = cal.veryShortWeekdaySymbols
        let shift = max(0, min(symbols.count - 1, cal.firstWeekday - 1))
        return Array(symbols[shift...]) + Array(symbols[..<shift])
    }

    static func weekday(_ date: Date, short: Bool) -> String {
        let f = DateFormatter()
        f.dateFormat = short ? "EEE" : "EEEE"
        return f.string(from: date)
    }

    static func title(_ month: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "LLLL yyyy"
        return f.string(from: month)
    }
}

struct MonthCalendarTile: View {
    let ctx: TileContext
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let now = ticker.now
        let day = Calendar.current.component(.day, from: now)
        SimpleTile(ctx: ctx, value: "\(day)",
                   label: MonthGrid.weekday(now, short: ctx.size == .small),
                   detail: MonthGrid.title(now))
    }
}

struct MonthCalendarDetail: View {
    @State private var offset = 0

    private var month: Date {
        Calendar.current.date(byAdding: .month, value: offset, to: Date()) ?? Date()
    }

    var body: some View {
        let cal = Calendar.current
        let days = MonthGrid.days(for: month)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)
        VStack(spacing: 10) {
            HStack {
                Text(MonthGrid.title(month)).font(.headline)
                Spacer()
                Button { offset -= 1 } label: { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
                Button("Today") { offset = 0 }.buttonStyle(.borderless).disabled(offset == 0)
                Button { offset += 1 } label: { Image(systemName: "chevron.right") }.buttonStyle(.borderless)
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(Array(MonthGrid.weekdaySymbols.enumerated()), id: \.offset) { pair in
                    Text(pair.element).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { pair in
                    if let date = pair.element {
                        let today = cal.isDateInToday(date)
                        Text("\(cal.component(.day, from: date))")
                            .font(.system(size: 12, weight: today ? .bold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(today ? Color.white : Color.primary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(today ? Color.accentColor : Color.clear))
                    } else {
                        Color.clear.frame(width: 28, height: 28)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Moon phase

enum Moon {
    static let synodic = 29.530588853
    static let names = ["New Moon", "Waxing Crescent", "First Quarter", "Waxing Gibbous",
                        "Full Moon", "Waning Gibbous", "Last Quarter", "Waning Crescent"]

    /// Days since the last new moon (reference new moon: 6 Jan 2000, 18:14 UTC).
    static func age(_ date: Date) -> Double {
        let reference = 947182440.0
        let days = (date.timeIntervalSince1970 - reference) / 86400
        var a = days.truncatingRemainder(dividingBy: synodic)
        if a < 0 { a += synodic }
        return a
    }

    static func illumination(_ date: Date) -> Double {
        let angle = 2 * Double.pi * age(date) / synodic
        return (1 - cos(angle)) / 2
    }

    static func index(_ date: Date) -> Int {
        Int((age(date) / synodic * 8).rounded()) % 8
    }

    /// Next time the moon reaches `fraction` of its cycle (0 = new, 0.5 = full).
    static func next(_ fraction: Double, after date: Date) -> Date {
        var delta = fraction * synodic - age(date)
        if delta <= 0 { delta += synodic }
        return date.addingTimeInterval(delta * 86400)
    }
}

/// Tonight's moon, drawn rather than taken from SF Symbols: a single-colour symbol turns the
/// lit side dark on a light panel. Northern hemisphere, so the right side lights up first.
struct MoonDisc: View {
    /// 0 is new, 0.5 is full, 1 is new again.
    let phase: Double
    let lit: Color
    let shade: Color
    let edge: Color

    var body: some View {
        Canvas { context, size in
            let r = min(size.width, size.height) / 2 - 1
            guard r > 1 else { return }
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            context.fill(disc, with: .color(shade))
            let side: CGFloat = phase < 0.5 ? 1 : -1
            let terminator = CGFloat(cos(phase * 2 * Double.pi)) * side
            let steps = 48
            var path = Path()
            for i in 0...steps {
                let a = Double.pi * Double(i) / Double(steps) - Double.pi / 2
                let p = CGPoint(x: c.x + r * CGFloat(cos(a)) * side, y: c.y + r * CGFloat(sin(a)))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            for i in 0...steps {
                let a = Double.pi / 2 - Double.pi * Double(i) / Double(steps)
                path.addLine(to: CGPoint(x: c.x + r * CGFloat(cos(a)) * terminator, y: c.y + r * CGFloat(sin(a))))
            }
            path.closeSubpath()
            context.fill(path, with: .color(lit))
            // A few maria, so a full moon doesn't read as an empty circle.
            var seas = context
            seas.clip(to: path)
            for sea in [(-0.32, -0.30, 0.30), (0.24, -0.08, 0.20), (-0.12, 0.38, 0.22), (0.42, 0.40, 0.12)] {
                let s = r * CGFloat(sea.2)
                let rect = CGRect(x: c.x + r * CGFloat(sea.0) - s, y: c.y + r * CGFloat(sea.1) - s, width: s * 2, height: s * 2)
                seas.fill(Path(ellipseIn: rect), with: .color(Color.black.opacity(0.16)))
            }
            context.stroke(disc, with: .color(edge), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

extension MoonDisc {
    /// On a tile: the theme's accent for the lit side on dark tiles, white on light ones.
    init(phase: Double, ctx: TileContext) {
        // v1.10: the moon's own colours on every look.
        self.init(phase: phase, lit: HarborTheme.rgb(0xF6, 0xEB, 0xC8), shade: HarborTheme.rgb(0x33, 0x3C, 0x63),
                  edge: ctx.ink.isLight ? HarborTheme.rgb(0x33, 0x3C, 0x63) : Color.white.opacity(0.18))
    }
}

struct MoonTile: View {
    let ctx: TileContext
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let now = ticker.now
        let i = Moon.index(now)
        let full = Moon.next(0.5, after: now)
        if ctx.size == .medium && ctx.resolvedStyle == "nights" {
            MoonNights(ctx: ctx, now: now)
        } else if ctx.size == .small && ctx.framed {
            ZStack {
                NightSky().bleed(ctx)
                MoonDisc(phase: Moon.age(now) / Moon.synodic, ctx: ctx).frame(width: ctx.inner * 0.88, height: ctx.inner * 0.88)
            }
            .tileFill()
            .help("\(Moon.names[i]), \(Int((Moon.illumination(now) * 100).rounded()))% lit")
        } else {
        SimpleTile(ctx: ctx, moon: Moon.age(now) / Moon.synodic, value: "\(Int((Moon.illumination(now) * 100).rounded()))%",
                   label: ctx.size == .small ? "lit" : Moon.names[i],
                   detail: "Full moon \(full.formatted(date: .abbreviated, time: .omitted))")
        }
    }
}

/// A dark sky with a few stars, behind the moon.
struct NightSky: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [HarborTheme.rgb(0x0B, 0x10, 0x2C), HarborTheme.rgb(0x1E, 0x28, 0x58)], startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                for star in [(0.12, 0.2, 1.4), (0.86, 0.14, 1.8), (0.92, 0.62, 1.2), (0.1, 0.74, 1.8), (0.24, 0.92, 1.1), (0.78, 0.9, 1.4), (0.5, 0.07, 1.0)] {
                    let rect = CGRect(x: size.width * CGFloat(star.0), y: size.height * CGFloat(star.1), width: CGFloat(star.2), height: CGFloat(star.2))
                    context.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.85)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct MoonDetail: View {
    var body: some View {
        let now = Date()
        let i = Moon.index(now)
        VStack(spacing: 12) {
            WidgetHeader(kind: .moonPhase)
            MoonDisc(phase: Moon.age(now) / Moon.synodic, lit: HarborTheme.rgb(0xF4, 0xF1, 0xE6),
                     shade: HarborTheme.rgb(0x3A, 0x40, 0x4E), edge: Color.primary.opacity(0.25))
                .frame(width: 84, height: 84)
            Text(Moon.names[i]).font(.title3.weight(.semibold))
            Text("\(Int((Moon.illumination(now) * 100).rounded()))% illuminated · day \(Int(Moon.age(now)) + 1) of the cycle")
                .font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                moonDate("Next full moon", Moon.next(0.5, after: now))
                moonDate("Next new moon", Moon.next(0, after: now))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func moonDate(_ label: String, _ date: Date) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(date.formatted(date: .abbreviated, time: .omitted)).font(.system(size: 13, weight: .medium))
        }
        .frame(maxWidth: .infinity)
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

// MARK: - Date & week

enum DateFacts {
    static func week(_ date: Date) -> Int { Calendar.current.component(.weekOfYear, from: date) }
    static func dayOfYear(_ date: Date) -> Int { Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 1 }
    static func quarter(_ date: Date) -> Int { (Calendar.current.component(.month, from: date) - 1) / 3 + 1 }

    static func daysLeftInMonth(_ date: Date) -> Int {
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: .month, for: date) else { return 0 }
        return max(0, (cal.dateComponents([.day], from: cal.startOfDay(for: date), to: interval.end).day ?? 1) - 1)
    }

    static func iso(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
}

struct DateInfoTile: View {
    let ctx: TileContext
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let now = ticker.now
        SimpleTile(ctx: ctx, value: "W\(DateFacts.week(now))",
                   label: ctx.size == .small ? "week" : "Day \(DateFacts.dayOfYear(now))",
                   detail: "Q\(DateFacts.quarter(now)) · \(DateFacts.iso(now))\n\(ProgressMath.daysLeftInYear(now)) days left this year")
    }
}

struct DateInfoDetail: View {
    var body: some View {
        let now = Date()
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .dateInfo)
            CopyRow(label: "Date (ISO)", value: DateFacts.iso(now))
            CopyRow(label: "Long date", value: now.formatted(date: .complete, time: .omitted))
            CopyRow(label: "Week number", value: "\(DateFacts.week(now))")
            CopyRow(label: "Day of the year", value: "\(DateFacts.dayOfYear(now))")
            CopyRow(label: "Quarter", value: "Q\(DateFacts.quarter(now))")
            Text("\(DateFacts.daysLeftInMonth(now)) days left this month · \(ProgressMath.daysLeftInYear(now)) left this year")
                .font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}
