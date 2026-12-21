import AppKit
import SwiftUI

// MARK: - Breathing

struct BreathStep {
    let name: String
    let seconds: Double
}

struct BreathPattern: Identifiable {
    let id: String
    let title: String
    let steps: [BreathStep]

    static let all: [BreathPattern] = [
        BreathPattern(id: "box", title: "Box 4-4-4-4", steps: [
            BreathStep(name: "Inhale", seconds: 4), BreathStep(name: "Hold", seconds: 4),
            BreathStep(name: "Exhale", seconds: 4), BreathStep(name: "Hold", seconds: 4)]),
        BreathPattern(id: "relax", title: "Relax 4-7-8", steps: [
            BreathStep(name: "Inhale", seconds: 4), BreathStep(name: "Hold", seconds: 7),
            BreathStep(name: "Exhale", seconds: 8)]),
        BreathPattern(id: "calm", title: "Calm 5-5", steps: [
            BreathStep(name: "Inhale", seconds: 5), BreathStep(name: "Exhale", seconds: 5)])
    ]

    struct Moment {
        var label: String
        var scale: Double
        var secondsLeft: Int
    }

    func moment(at elapsed: Double) -> Moment {
        let total = steps.reduce(0.0) { $0 + $1.seconds }
        guard total > 0 else { return Moment(label: "Inhale", scale: 0.5, secondsLeft: 0) }
        var t = max(0, elapsed).truncatingRemainder(dividingBy: total)
        var level = 0.5
        for step in steps {
            var end = level
            if step.name == "Inhale" { end = 1.0 }
            if step.name == "Exhale" { end = 0.5 }
            if t < step.seconds {
                let f = t / step.seconds
                return Moment(label: step.name, scale: level + (end - level) * f, secondsLeft: Int((step.seconds - t).rounded(.up)))
            }
            t -= step.seconds
            level = end
        }
        return Moment(label: "Inhale", scale: 0.5, secondsLeft: 0)
    }
}

struct BreathingDetail: View {
    @State private var started: Date? = nil
    @State private var patternID = "box"

    private var pattern: BreathPattern {
        BreathPattern.all.first { $0.id == patternID } ?? BreathPattern.all[0]
    }

    var body: some View {
        VStack(spacing: 12) {
            WidgetHeader(kind: .breathing)
            Picker("", selection: $patternID) {
                ForEach(BreathPattern.all) { p in
                    Text(p.title).tag(p.id)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let start = started {
                TimelineView(.animation) { context in
                    let m = pattern.moment(at: context.date.timeIntervalSince(start))
                    circle(scale: m.scale, label: m.label, sub: "\(m.secondsLeft)")
                }
            } else {
                circle(scale: 0.5, label: "Ready", sub: "")
            }
            Button(started == nil ? "Start" : "Stop") {
                started = started == nil ? Date() : nil
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
    }

    private func circle(scale: Double, label: String, sub: String) -> some View {
        ZStack {
            Circle().fill(Color.accentColor.opacity(0.12))
            Circle().fill(Color.accentColor.opacity(0.55)).scaleEffect(CGFloat(scale))
            VStack(spacing: 0) {
                Text(label).font(.system(size: 17, weight: .semibold))
                Text(sub).font(.system(size: 13, design: .rounded)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .frame(width: 190, height: 190)
    }
}

// MARK: - Eye rest (20-20-20)

@MainActor
final class EyeRestModel: ObservableObject {
    static let shared = EyeRestModel()
    private static let enabledKey = "eyeRest.enabled"
    private static let minutesKey = "eyeRest.minutes"

    @Published private(set) var enabled: Bool
    @Published private(set) var minutes: Int
    @Published private(set) var nextBreak: Date?
    private var timer: Timer?

    private init() {
        let defaults = UserDefaults.standard
        let on = defaults.bool(forKey: EyeRestModel.enabledKey)
        let stored = defaults.integer(forKey: EyeRestModel.minutesKey)
        let m = stored == 0 ? 20 : stored
        enabled = on
        minutes = m
        nextBreak = on ? Date().addingTimeInterval(Double(m) * 60) : nil
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: EyeRestModel.enabledKey)
        if on { Notifier.requestAuthorization() }
        schedule()
    }

    func setMinutes(_ value: Int) {
        minutes = max(5, min(120, value))
        UserDefaults.standard.set(minutes, forKey: EyeRestModel.minutesKey)
        schedule()
    }

    private func schedule() {
        nextBreak = enabled ? Date().addingTimeInterval(Double(minutes) * 60) : nil
    }

    func minutesLeft(at now: Date) -> Int {
        guard let next = nextBreak else { return 0 }
        return max(0, Int((next.timeIntervalSince(now) / 60).rounded(.up)))
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 15, repeats: true) { _ in
            MainActor.assumeIsolated { EyeRestModel.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard enabled, let next = nextBreak, Date() >= next else { return }
        schedule()
        guard HarborStore.shared.hasWidget(.eyeRest) else { return }
        Notifier.post(title: "Rest your eyes", body: "Look at something 20 feet (6 m) away for 20 seconds.")
    }
}

struct EyeRestTile: View {
    let ctx: TileContext
    @ObservedObject private var model = EyeRestModel.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        if model.enabled {
            let left = model.minutesLeft(at: ticker.now)
            SimpleTile(ctx: ctx, symbol: "eye", value: "\(left)m", label: "Eye rest",
                       detail: "Next break in \(left) min",
                       progress: 1 - Double(left) / Double(max(1, model.minutes)))
        } else {
            SimpleTile(ctx: ctx, symbol: "eye.slash", value: "Off", label: "Eye rest", detail: "Open to turn reminders on")
        }
    }
}

struct EyeRestDetail: View {
    @ObservedObject private var model = EyeRestModel.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .eyeRest)
            Toggle("Remind me to rest my eyes", isOn: Binding(get: { model.enabled }, set: { model.setEnabled($0) }))
                .toggleStyle(.switch)
            Stepper("Every \(model.minutes) minutes", value: Binding(get: { model.minutes }, set: { model.setMinutes($0) }), in: 5...120, step: 5)
            if model.enabled {
                Text("Next break in \(model.minutesLeft(at: ticker.now)) min").font(.callout).foregroundStyle(.secondary)
            }
            Text("The 20-20-20 rule: every 20 minutes, look at something 20 feet away for 20 seconds. Reminders only arrive while this widget is on a dock.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Habits

struct Habit: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var days: [String] = []
}

@MainActor
final class HabitStore: ObservableObject {
    static let shared = HabitStore()
    static let fileName = "habits.json"

    @Published private(set) var habits: [Habit]

    private init() {
        habits = Persistence.load([Habit].self, from: HabitStore.fileName) ?? []
    }

    private func save() {
        Persistence.save(habits, to: HabitStore.fileName)
    }

    func isDone(_ habit: Habit, on date: Date = Date()) -> Bool {
        habit.days.contains(WaterStore.key(date))
    }

    var doneToday: Int { habits.filter { isDone($0) }.count }

    func add(_ name: String) {
        let text = name.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        habits.append(Habit(name: text))
        save()
    }

    func remove(_ id: UUID) {
        habits.removeAll { $0.id == id }
        save()
    }

    func toggleToday(_ id: UUID) {
        guard let i = habits.firstIndex(where: { $0.id == id }) else { return }
        let key = WaterStore.key()
        if habits[i].days.contains(key) {
            habits[i].days.removeAll { $0 == key }
        } else {
            habits[i].days.append(key)
            // A year of history is plenty for streaks.
            if habits[i].days.count > 400 {
                habits[i].days = Array(habits[i].days.sorted().suffix(400))
            }
        }
        save()
    }

    /// Consecutive days done, counting back from today (or yesterday if today is still open).
    func streak(_ habit: Habit) -> Int {
        let cal = Calendar.current
        var day = Date()
        if !isDone(habit, on: day) {
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
        }
        var count = 0
        while count < 400, isDone(habit, on: day) {
            count += 1
            day = cal.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }
}

struct HabitsTile: View {
    let ctx: TileContext
    @ObservedObject private var store = HabitStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let total = store.habits.count
        let done = store.doneToday
        SimpleTile(ctx: ctx, symbol: "checkmark.seal", value: total == 0 ? "–" : "\(done)/\(total)",
                   label: "Habits",
                   detail: total == 0 ? "Open to add your first habit" : "\(total - done) left today",
                   progress: total == 0 ? nil : Double(done) / Double(total))
    }
}

struct HabitsDetail: View {
    @ObservedObject private var store = HabitStore.shared
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .habits)
            ScrollView {
                VStack(spacing: 4) {
                    if store.habits.isEmpty {
                        Text("Add a habit to track it every day.").font(.callout).foregroundStyle(.secondary).padding(.top, 20)
                    }
                    ForEach(store.habits) { habit in
                        let done = store.isDone(habit)
                        HStack(spacing: 8) {
                            Button {
                                store.toggleToday(habit.id)
                            } label: {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 18))
                                    .foregroundStyle(done ? Color.green : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            Text(habit.name).font(.system(size: 13)).lineLimit(1)
                            Spacer()
                            Text("\(store.streak(habit)) day streak").font(.caption).foregroundStyle(.secondary)
                            Button {
                                store.remove(habit.id)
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
            HStack {
                TextField("New habit", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { add() }
                Button("Add") { add() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
    }

    private func add() {
        store.add(name)
        name = ""
    }
}

// MARK: - Counter

struct TallyCounter: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var value: Int = 0
}

@MainActor
final class CounterStore: ObservableObject {
    static let shared = CounterStore()
    static let fileName = "counters.json"

    @Published private(set) var counters: [TallyCounter]

    private init() {
        let loaded = Persistence.load([TallyCounter].self, from: CounterStore.fileName) ?? []
        counters = loaded.isEmpty ? [TallyCounter(name: "Counter")] : loaded
    }

    private func save() {
        Persistence.save(counters, to: CounterStore.fileName)
    }

    func bump(_ id: UUID, by delta: Int) {
        guard let i = counters.firstIndex(where: { $0.id == id }) else { return }
        counters[i].value += delta
        save()
    }

    func reset(_ id: UUID) {
        guard let i = counters.firstIndex(where: { $0.id == id }) else { return }
        counters[i].value = 0
        save()
    }

    func add(_ name: String) {
        let text = name.trimmingCharacters(in: .whitespaces)
        counters.append(TallyCounter(name: text.isEmpty ? "Counter \(counters.count + 1)" : text))
        save()
    }

    func remove(_ id: UUID) {
        counters.removeAll { $0.id == id }
        save()
    }
}

struct CounterTile: View {
    let ctx: TileContext
    @ObservedObject private var store = CounterStore.shared

    var body: some View {
        if let first = store.counters.first {
            switch ctx.size {
            case .small:
                Button {
                    store.bump(first.id, by: 1)
                } label: {
                    CountGlyph(symbol: "plus.circle.fill", count: "\(first.value)", label: first.name, ctx: ctx)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Click to add one")
            default:
                HStack(spacing: ctx.pad) {
                    StatBlock(label: first.name, value: "\(first.value)", ctx: ctx, valueScale: 0.32)
                    Spacer(minLength: 0)
                    IconToggleButton(symbol: "minus", tint: ctx.accent, diameter: ctx.inner * 0.5, help: "Subtract one") {
                        store.bump(first.id, by: -1)
                    }
                    IconToggleButton(symbol: "plus", isOn: true, tint: ctx.accent, diameter: ctx.inner * 0.66, help: "Add one") {
                        store.bump(first.id, by: 1)
                    }
                }
            }
        } else {
            SimpleTile(ctx: ctx, symbol: "plusminus.circle", value: "–", label: "Counter", detail: "Open to add a counter")
        }
    }
}

struct CounterDetail: View {
    @ObservedObject private var store = CounterStore.shared
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .counter)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(store.counters) { counter in
                        HStack(spacing: 8) {
                            Text(counter.name).font(.system(size: 13)).lineLimit(1)
                            Spacer()
                            Button { store.bump(counter.id, by: -1) } label: { Image(systemName: "minus") }
                            Text("\(counter.value)")
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .frame(minWidth: 44)
                            Button { store.bump(counter.id, by: 1) } label: { Image(systemName: "plus") }
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                        .contextMenu {
                            Button("Copy Value") { Clipboard.copy("\(counter.value)") }
                            Button("Reset to 0") { store.reset(counter.id) }
                            Button("Delete", role: .destructive) { store.remove(counter.id) }
                        }
                    }
                }
            }
            Text("The first counter shows on the tile. Right-click a counter to reset or delete it.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("New counter", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { add() }
                Button("Add") { add() }
            }
        }
        .padding(16)
    }

    private func add() {
        store.add(name)
        name = ""
    }
}

// MARK: - To-do

struct TodoItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var done = false
}

@MainActor
final class TodoStore: ObservableObject {
    static let shared = TodoStore()
    static let fileName = "todos.json"

    @Published private(set) var items: [TodoItem]

    private init() {
        items = Persistence.load([TodoItem].self, from: TodoStore.fileName) ?? []
    }

    private func save() {
        Persistence.save(items, to: TodoStore.fileName)
    }

    var open: [TodoItem] { items.filter { !$0.done } }

    func add(_ title: String) {
        let text = title.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        items.insert(TodoItem(title: text), at: 0)
        save()
    }

    func toggle(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].done.toggle()
        save()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func clearDone() {
        items.removeAll { $0.done }
        save()
    }
}

struct TodoTile: View {
    let ctx: TileContext
    @ObservedObject private var store = TodoStore.shared

    var body: some View {
        let open = store.open
        switch ctx.size {
        case .small:
            CountGlyph(symbol: "list.bullet.circle", count: "\(open.count)", label: "to do", ctx: ctx)
        default:
            VStack(alignment: .leading, spacing: 2) {
                if open.isEmpty {
                    Text("All done").font(ctx.title)
                    Text("Open to add a task").font(ctx.caption).foregroundStyle(Ink.secondary)
                }
                ForEach(Array(open.prefix(3))) { item in
                    HStack(spacing: 4) {
                        Button {
                            store.toggle(item.id)
                        } label: {
                            Image(systemName: "circle").font(ctx.text(0.17, .semibold)).foregroundStyle(ctx.accent)
                        }
                        .buttonStyle(.plain)
                        Text(item.title).font(ctx.body).lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct TodoDetail: View {
    @ObservedObject private var store = TodoStore.shared
    @State private var title = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .todo) {
                Button("Clear Done") { store.clearDone() }
                    .buttonStyle(.borderless)
                    .disabled(!store.items.contains { $0.done })
            }
            TextField("Add a task and press Return", text: $title)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    store.add(title)
                    title = ""
                }
            ScrollView {
                VStack(spacing: 2) {
                    if store.items.isEmpty {
                        Text("Nothing to do yet.").font(.callout).foregroundStyle(.secondary).padding(.top, 20)
                    }
                    ForEach(store.items) { item in
                        HStack(spacing: 8) {
                            Button {
                                store.toggle(item.id)
                            } label: {
                                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 16))
                                    .foregroundStyle(item.done ? Color.green : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            Text(item.title)
                                .font(.system(size: 13))
                                .strikethrough(item.done)
                                .foregroundStyle(item.done ? Color.secondary : Color.primary)
                                .lineLimit(2)
                            Spacer()
                            Button {
                                store.remove(item.id)
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                    }
                }
            }
        }
        .padding(16)
    }
}

// MARK: - Daily quote

struct Quote {
    let text: String
    let author: String

    static let all: [Quote] = [
        Quote(text: "We suffer more often in imagination than in reality.", author: "Seneca"),
        Quote(text: "It is not that we have a short time to live, but that we waste a lot of it.", author: "Seneca"),
        Quote(text: "You have power over your mind, not outside events.", author: "Marcus Aurelius"),
        Quote(text: "The impediment to action advances action. What stands in the way becomes the way.", author: "Marcus Aurelius"),
        Quote(text: "Well begun is half done.", author: "Aristotle"),
        Quote(text: "We are what we repeatedly do.", author: "Will Durant, on Aristotle"),
        Quote(text: "A journey of a thousand miles begins with a single step.", author: "Lao Tzu"),
        Quote(text: "He who has a why to live can bear almost any how.", author: "Friedrich Nietzsche"),
        Quote(text: "Simplicity is the ultimate sophistication.", author: "Attributed to Leonardo da Vinci"),
        Quote(text: "Lost time is never found again.", author: "Benjamin Franklin"),
        Quote(text: "Energy and persistence conquer all things.", author: "Benjamin Franklin"),
        Quote(text: "Whether you think you can, or you think you can't, you're right.", author: "Attributed to Henry Ford"),
        Quote(text: "The secret of getting ahead is getting started.", author: "Attributed to Mark Twain"),
        Quote(text: "Do what you can, with what you have, where you are.", author: "Theodore Roosevelt"),
        Quote(text: "Nothing great was ever achieved without enthusiasm.", author: "Ralph Waldo Emerson"),
        Quote(text: "Our life is frittered away by detail. Simplify, simplify.", author: "Henry David Thoreau"),
        Quote(text: "It always seems impossible until it is done.", author: "Proverb"),
        Quote(text: "Fall seven times, stand up eight.", author: "Japanese proverb"),
        Quote(text: "The best time to plant a tree was twenty years ago. The second best time is now.", author: "Proverb"),
        Quote(text: "Little by little, one travels far.", author: "Proverb"),
        Quote(text: "No man ever steps in the same river twice.", author: "Heraclitus"),
        Quote(text: "The only true wisdom is in knowing you know nothing.", author: "Socrates"),
        Quote(text: "First say to yourself what you would be; and then do what you have to do.", author: "Epictetus"),
        Quote(text: "It's not what happens to you, but how you react to it that matters.", author: "Epictetus"),
        Quote(text: "Patience is bitter, but its fruit is sweet.", author: "Attributed to Rousseau"),
        Quote(text: "What we think, we become.", author: "Attributed to the Buddha"),
        Quote(text: "The harder I work, the luckier I get.", author: "Proverb"),
        Quote(text: "Make haste slowly.", author: "Latin proverb"),
        Quote(text: "Fortune favours the bold.", author: "Latin proverb"),
        Quote(text: "Measure twice, cut once.", author: "Proverb"),
        Quote(text: "Done is better than perfect.", author: "Proverb")
    ]

    static func forDay(_ date: Date, offset: Int = 0) -> Quote {
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        let n = all.count
        return all[((day + offset) % n + n) % n]
    }
}

struct QuoteTile: View {
    let ctx: TileContext
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let quote = Quote.forDay(ticker.now)
        switch ctx.size {
        case .small:
            CountGlyph(symbol: "quote.opening", count: "Quote", label: "today", ctx: ctx)
        default:
            VStack(alignment: .leading, spacing: 1) {
                Text(quote.text).font(ctx.body).lineLimit(ctx.size == .wide ? 3 : 2).minimumScaleFactor(0.8)
                Text(quote.author).font(ctx.caption).foregroundStyle(ctx.accent).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct QuoteDetail: View {
    @State private var offset = 0

    var body: some View {
        let quote = Quote.forDay(Date(), offset: offset)
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .quote)
            Text("“\(quote.text)”")
                .font(.system(size: 18, weight: .medium, design: .serif))
                .fixedSize(horizontal: false, vertical: true)
            Text("— \(quote.author)").font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack {
                Button("Copy") { Clipboard.copy("\(quote.text) — \(quote.author)") }
                Spacer()
                Button("Another") { offset += 1 }
            }
        }
        .padding(16)
    }
}

// MARK: - Metronome

@MainActor
final class MetronomeModel: ObservableObject {
    static let shared = MetronomeModel()

    @Published private(set) var bpm: Double = 100
    @Published private(set) var running = false
    @Published private(set) var beat = 0
    private var timer: Timer?
    private let sound = NSSound(named: NSSound.Name("Tink"))

    func setBPM(_ value: Double) {
        bpm = max(30, min(240, value.rounded()))
        if running { schedule() }
    }

    func toggle() {
        if running {
            stop()
        } else {
            running = true
            beat = 0
            tick()
            schedule()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        running = false
        beat = 0
    }

    private func schedule() {
        timer?.invalidate()
        let t = Timer(timeInterval: 60.0 / max(30, bpm), repeats: true) { _ in
            MainActor.assumeIsolated { MetronomeModel.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        beat = beat % 4 + 1
        sound?.stop()
        sound?.play()
    }
}

struct MetronomeTile: View {
    let ctx: TileContext
    @ObservedObject private var model = MetronomeModel.shared

    var body: some View {
        switch ctx.size {
        case .small:
            CountGlyph(symbol: model.running ? "metronome.fill" : "metronome", count: "\(Int(model.bpm))", label: "BPM", ctx: ctx)
        default:
            HStack(spacing: ctx.pad) {
                StatBlock(label: model.running ? "Beat \(model.beat)" : "Metronome", value: "\(Int(model.bpm))", ctx: ctx, valueScale: 0.32)
                Spacer(minLength: 0)
                IconToggleButton(symbol: model.running ? "stop.fill" : "play.fill", isOn: true, tint: ctx.accent,
                                 diameter: ctx.inner * 0.66, help: model.running ? "Stop" : "Start") {
                    model.toggle()
                }
            }
        }
    }
}

struct MetronomeDetail: View {
    @ObservedObject private var model = MetronomeModel.shared

    var body: some View {
        VStack(spacing: 14) {
            WidgetHeader(kind: .metronome)
            Text("\(Int(model.bpm))")
                .font(.system(size: 48, weight: .bold, design: .rounded).monospacedDigit())
            Text("BPM").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(1...4, id: \.self) { i in
                    Circle()
                        .fill(model.running && model.beat == i ? Color.accentColor : Color.primary.opacity(0.15))
                        .frame(width: 12, height: 12)
                }
            }
            Slider(value: Binding(get: { model.bpm }, set: { model.setBPM($0) }), in: 30...240)
            Button(model.running ? "Stop" : "Start") { model.toggle() }
                .buttonStyle(.borderedProminent)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}
