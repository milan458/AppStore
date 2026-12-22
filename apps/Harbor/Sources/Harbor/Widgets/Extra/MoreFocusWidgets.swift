import AppKit
import SwiftUI

// MARK: - Snippets

struct SnippetItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var text: String
}

@MainActor
final class SnippetStore: ObservableObject {
    static let shared = SnippetStore()
    static let fileName = "snippets.json"
    @Published private(set) var items: [SnippetItem]

    private init() {
        items = Persistence.load([SnippetItem].self, from: SnippetStore.fileName) ?? []
    }

    func add(title: String, text: String) {
        guard !text.isEmpty else { return }
        let name = title.trimmingCharacters(in: .whitespaces)
        items.append(SnippetItem(title: name.isEmpty ? String(text.prefix(24)) : name, text: text))
        Persistence.save(items, to: SnippetStore.fileName)
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        Persistence.save(items, to: SnippetStore.fileName)
    }
}

struct SnippetsTile: View {
    let ctx: TileContext
    @ObservedObject private var store = SnippetStore.shared

    var body: some View {
        if store.items.isEmpty {
            ToolTile(ctx: ctx)
        } else if ctx.size == .small {
            CountGlyph(count: "\(store.items.count)", label: "snippets", ctx: ctx)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(store.items.prefix(3))) { item in
                    Button { Clipboard.copy(item.text) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.doc").font(ctx.symbol(0.13)).foregroundStyle(ctx.accent)
                            Text(item.title).font(ctx.body).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TilePressStyle())
                    .help("Copy")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct SnippetsDetail: View {
    @ObservedObject private var store = SnippetStore.shared
    @State private var title = ""
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .snippets)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(store.items) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Text(item.text).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button("Copy") { Clipboard.copy(item.text) }.controlSize(.small)
                            TrashButton { store.remove(item.id) }
                        }
                        .rowCard()
                    }
                }
            }
            TextField("Name", text: $title).textFieldStyle(.roundedBorder)
            ToolEditor(text: $text, height: 70)
            HStack {
                Text("Saved as plain text. Don't keep passwords here.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Save") {
                    store.add(title: title, text: text)
                    title = ""
                    text = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(text.isEmpty)
            }
        }
        .padding(16)
    }
}

// MARK: - Goals

struct GoalItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var current: Double = 0
    var target: Double

    var progress: Double { target > 0 ? min(1, max(0, current / target)) : 0 }
}

@MainActor
final class GoalStore: ObservableObject {
    static let shared = GoalStore()
    static let fileName = "goals.json"
    @Published private(set) var goals: [GoalItem]

    private init() {
        goals = Persistence.load([GoalItem].self, from: GoalStore.fileName) ?? []
    }

    private func save() { Persistence.save(goals, to: GoalStore.fileName) }

    func add(_ name: String, target: Double) {
        goals.append(GoalItem(name: name, target: max(1, target)))
        save()
    }

    func bump(_ id: UUID, by delta: Double) {
        guard let i = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[i].current = max(0, goals[i].current + delta)
        save()
    }

    func remove(_ id: UUID) {
        goals.removeAll { $0.id == id }
        save()
    }
}

struct GoalsTile: View {
    let ctx: TileContext
    @ObservedObject private var store = GoalStore.shared

    var body: some View {
        if let goal = store.goals.first {
            SimpleTile(ctx: ctx, value: "\(Int(goal.progress * 100))%", label: goal.name,
                       detail: "\(Int(goal.current)) of \(Int(goal.target))", progress: goal.progress)
        } else {
            ToolTile(ctx: ctx)
        }
    }
}

struct GoalsDetail: View {
    @ObservedObject private var store = GoalStore.shared
    @State private var target = "10"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .goals)
            ScrollView {
                VStack(spacing: 6) {
                    if store.goals.isEmpty {
                        Text("Read 12 books, run 100 km… The first goal shows on the tile.")
                            .font(.callout).foregroundStyle(.secondary).padding(.top, 20)
                    }
                    ForEach(store.goals) { goal in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(goal.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Spacer()
                                Text("\(Int(goal.current)) / \(Int(goal.target))").font(.caption).monospacedDigit()
                                Button { store.bump(goal.id, by: -1) } label: { Image(systemName: "minus") }
                                Button { store.bump(goal.id, by: 1) } label: { Image(systemName: "plus") }
                                TrashButton { store.remove(goal.id) }
                            }
                            MeterBar(value: goal.progress, tint: goal.progress >= 1 ? HarborTheme.accentOK : Color.accentColor)
                        }
                        .rowCard()
                    }
                }
            }
            FieldRow(label: "Target", text: $target)
            AddField(prompt: "New goal") { store.add($0, target: Num.parse(target) ?? 10) }
        }
        .padding(16)
    }
}

// MARK: - Journal

@MainActor
final class JournalStore: ObservableObject {
    static let shared = JournalStore()
    static let fileName = "journal.json"
    @Published private(set) var entries: [String: String]
    private let debouncer = Debouncer(delay: 0.6)

    private init() {
        entries = Persistence.load([String: String].self, from: JournalStore.fileName) ?? [:]
    }

    func set(_ text: String, for key: String) {
        entries[key] = text.isEmpty ? nil : text
        debouncer.schedule {
            MainActor.assumeIsolated {
                Persistence.save(JournalStore.shared.entries, to: JournalStore.fileName)
            }
        }
    }

    var streak: Int {
        let entries = self.entries
        return DayKey.streak { entries[$0] != nil }
    }
}

struct JournalTile: View {
    let ctx: TileContext
    @ObservedObject private var store = JournalStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let today = store.entries[DayKey.string(ticker.now)]
        SimpleTile(ctx: ctx, value: "\(store.streak)", label: ctx.size == .small ? "day streak" : "Journal streak",
                   detail: today ?? "Nothing written today")
    }
}

struct JournalDetail: View {
    @ObservedObject private var store = JournalStore.shared
    @State private var back = 0

    var body: some View {
        let date = DayKey.daysAgo(back)
        let key = DayKey.string(date)
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .journal) {
                Button { back += 1 } label: { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
                Button("Today") { back = 0 }.buttonStyle(.borderless).disabled(back == 0)
                Button { back = max(0, back - 1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.borderless).disabled(back == 0)
            }
            Text(date.formatted(date: .complete, time: .omitted)).font(.callout).foregroundStyle(.secondary)
            TextEditor(text: Binding(get: { store.entries[key] ?? "" }, set: { store.set($0, for: key) }))
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            Text("\(store.entries.count) \(store.entries.count == 1 ? "entry" : "entries"), stored only on this Mac.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
    }
}

// MARK: - Flashcards

struct Flashcard: Codable, Identifiable, Equatable {
    var id = UUID()
    var front: String
    var back: String
    /// Higher boxes come up later (Leitner system).
    var box = 0
    var seen = Date.distantPast
}

@MainActor
final class FlashcardStore: ObservableObject {
    static let shared = FlashcardStore()
    static let fileName = "flashcards.json"
    @Published private(set) var cards: [Flashcard]

    private init() {
        cards = Persistence.load([Flashcard].self, from: FlashcardStore.fileName) ?? []
    }

    private func save() { Persistence.save(cards, to: FlashcardStore.fileName) }

    var next: Flashcard? {
        cards.min { a, b in a.box != b.box ? a.box < b.box : a.seen < b.seen }
    }

    var learned: Int { cards.filter { $0.box >= 3 }.count }

    func answer(_ id: UUID, known: Bool) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[i].box = known ? min(5, cards[i].box + 1) : 0
        cards[i].seen = Date()
        save()
    }

    func add(front: String, back: String) {
        cards.append(Flashcard(front: front, back: back))
        save()
    }

    func remove(_ id: UUID) {
        cards.removeAll { $0.id == id }
        save()
    }
}

struct FlashcardsTile: View {
    let ctx: TileContext
    @ObservedObject private var store = FlashcardStore.shared

    var body: some View {
        if store.cards.isEmpty {
            ToolTile(ctx: ctx)
        } else {
            SimpleTile(ctx: ctx, value: "\(store.learned)/\(store.cards.count)", label: "Learned",
                       detail: store.next?.front ?? "", progress: Double(store.learned) / Double(store.cards.count))
        }
    }
}

struct FlashcardsDetail: View {
    @ObservedObject private var store = FlashcardStore.shared
    @State private var revealed = false
    @State private var front = ""
    @State private var back = ""

    var body: some View {
        VStack(spacing: 10) {
            WidgetHeader(kind: .flashcards) {
                Text("\(store.learned) of \(store.cards.count) learned").font(.caption).foregroundStyle(.secondary)
            }
            if let card = store.next {
                VStack(spacing: 8) {
                    Text(card.front).font(.system(size: 18, weight: .semibold)).multilineTextAlignment(.center)
                    if revealed {
                        Divider()
                        Text(card.back).font(.system(size: 15)).multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 130)
                .rowCard()
                if revealed {
                    HStack {
                        Button("Again") { answer(card, known: false) }
                        Button("Got It") { answer(card, known: true) }.buttonStyle(.borderedProminent)
                        TrashButton {
                            store.remove(card.id)
                            revealed = false
                        }
                    }
                } else {
                    Button("Show Answer") { revealed = true }.buttonStyle(.borderedProminent)
                }
            } else {
                Text("Add your first card below.").foregroundStyle(.secondary).padding(.vertical, 40)
            }
            Spacer(minLength: 0)
            TextField("Front", text: $front).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Back", text: $back).textFieldStyle(.roundedBorder)
                Button("Add") {
                    store.add(front: front, back: back)
                    front = ""
                    back = ""
                }
                .disabled(front.isEmpty || back.isEmpty)
            }
        }
        .padding(16)
    }

    private func answer(_ card: Flashcard, known: Bool) {
        revealed = false
        store.answer(card.id, known: known)
    }
}

// MARK: - Expenses

struct ExpenseItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var amount: Double
    var note: String
    var date: Date
}

@MainActor
final class ExpenseStore: ObservableObject {
    static let shared = ExpenseStore()
    static let fileName = "expenses.json"
    @Published private(set) var items: [ExpenseItem]

    private init() {
        items = Persistence.load([ExpenseItem].self, from: ExpenseStore.fileName) ?? []
    }

    func add(_ amount: Double, note: String) {
        items.insert(ExpenseItem(amount: amount, note: note.isEmpty ? "Expense" : note, date: Date()), at: 0)
        Persistence.save(items, to: ExpenseStore.fileName)
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        Persistence.save(items, to: ExpenseStore.fileName)
    }

    func total(_ unit: Calendar.Component) -> Double {
        let now = Date()
        return items.filter { Calendar.current.isDate($0.date, equalTo: now, toGranularity: unit) }
            .reduce(0) { $0 + $1.amount }
    }
}

struct ExpensesTile: View {
    let ctx: TileContext
    @ObservedObject private var store = ExpenseStore.shared

    var body: some View {
        let month = store.total(.month)
        SimpleTile(ctx: ctx, value: month.formatted(.currency(code: Num.currencyCode).precision(.fractionLength(0))),
                   label: "This month", detail: "Today \(Num.money(store.total(.day)))")
    }
}

struct ExpensesDetail: View {
    @ObservedObject private var store = ExpenseStore.shared
    @State private var amount = ""
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .expenses)
            VStack(spacing: 4) {
                ResultRow(label: "This month", value: Num.money(store.total(.month)), strong: true)
                ResultRow(label: "Today", value: Num.money(store.total(.day)))
            }
            .rowCard()
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(store.items.prefix(60))) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.note).font(.system(size: 13)).lineLimit(1)
                                Text(item.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Num.money(item.amount)).monospacedDigit()
                            TrashButton { store.remove(item.id) }
                        }
                        .rowCard()
                    }
                }
            }
            HStack {
                TextField("Amount", text: $amount).textFieldStyle(.roundedBorder).frame(width: 80)
                TextField("What for?", text: $note).textFieldStyle(.roundedBorder).onSubmit { add() }
                Button("Add") { add() }.disabled(Num.parse(amount) == nil)
            }
        }
        .padding(16)
    }

    private func add() {
        guard let value = Num.parse(amount) else { return }
        store.add(value, note: note.trimmingCharacters(in: .whitespaces))
        amount = ""
        note = ""
    }
}

// MARK: - Mood

@MainActor
final class MoodStore: ObservableObject {
    static let shared = MoodStore()
    static let fileName = "mood.json"
    static let faces = ["😞", "🙁", "😐", "🙂", "😄"]
    @Published private(set) var days: [String: Int]

    private init() {
        days = Persistence.load([String: Int].self, from: MoodStore.fileName) ?? [:]
    }

    func log(_ value: Int) {
        days[DayKey.string()] = value
        Persistence.save(days, to: MoodStore.fileName)
    }

    static func face(_ value: Int?) -> String? {
        guard let v = value, faces.indices.contains(v - 1) else { return nil }
        return faces[v - 1]
    }
}

struct MoodTile: View {
    let ctx: TileContext
    @ObservedObject private var store = MoodStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let today = store.days[DayKey.string(ticker.now)]
        switch ctx.size {
        case .small:
            if let face = MoodStore.face(today) {
                Text(face).font(.system(size: ctx.tile * 0.46)).tileFill()
            } else {
                ToolTile(ctx: ctx)
            }
        default:
            HStack(spacing: ctx.pad * 0.5) {
                ForEach(1...5, id: \.self) { value in
                    Button { store.log(value) } label: {
                        Text(MoodStore.faces[value - 1])
                            .font(.system(size: ctx.tile * 0.24))
                            .opacity(today == nil || today == value ? 1 : 0.4)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TilePressStyle())
                }
            }
        }
    }
}

struct MoodDetail: View {
    @ObservedObject private var store = MoodStore.shared

    var body: some View {
        let today = store.days[DayKey.string()]
        VStack(alignment: .leading, spacing: 14) {
            WidgetHeader(kind: .mood)
            Text("How is today going?").font(.callout).foregroundStyle(.secondary)
            HStack {
                ForEach(1...5, id: \.self) { value in
                    Button { store.log(value) } label: {
                        Text(MoodStore.faces[value - 1])
                            .font(.system(size: 28))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(RoundedRectangle(cornerRadius: 10)
                                .fill(Color.primary.opacity(today == value ? 0.16 : 0.04)))
                    }
                    .buttonStyle(TilePressStyle())
                }
            }
            Text("Last 14 days").font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<14, id: \.self) { i in
                    let value = store.days[DayKey.string(DayKey.daysAgo(13 - i))] ?? 0
                    RoundedRectangle(cornerRadius: 3)
                        .fill(value == 0 ? Color.primary.opacity(0.08) : WidgetKind.mood.accent)
                        .frame(height: CGFloat(max(1, value)) * 14)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 74, alignment: .bottom)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Sleep calculator

enum SleepMath {
    static let storageKey = "sleepWakeMinutes"
    static let fallAsleep = 15

    /// Bedtime for a number of 90-minute cycles before waking, as minutes past midnight.
    static func bedtime(wake: Int, cycles: Int) -> Int {
        let value = wake - cycles * 90 - fallAsleep
        return ((value % 1440) + 1440) % 1440
    }

    static func text(_ minutes: Int) -> String {
        String(format: "%02d:%02d", (minutes / 60) % 24, minutes % 60)
    }
}

struct SleepCalcTile: View {
    let ctx: TileContext
    @AppStorage(SleepMath.storageKey) private var wake = 420

    var body: some View {
        SimpleTile(ctx: ctx, value: SleepMath.text(SleepMath.bedtime(wake: wake, cycles: 5)), label: "Bed by",
                   detail: "For 7.5 hours before \(SleepMath.text(wake))")
    }
}

struct SleepCalcDetail: View {
    @AppStorage(SleepMath.storageKey) private var wake = 420

    private var wakeDate: Binding<Date> {
        Binding(get: {
            Calendar.current.date(bySettingHour: wake / 60, minute: wake % 60, second: 0, of: Date()) ?? Date()
        }, set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            wake = (c.hour ?? 7) * 60 + (c.minute ?? 0)
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .sleepCalc)
            DatePicker("Wake up at", selection: wakeDate, displayedComponents: .hourAndMinute)
            Text("Go to bed at").font(.caption).foregroundStyle(.secondary)
            ForEach([6, 5, 4], id: \.self) { cycles in
                ResultRow(label: "\(cycles) cycles, \((Double(cycles) * 1.5).formatted()) hours",
                          value: SleepMath.text(SleepMath.bedtime(wake: wake, cycles: cycles)), strong: cycles == 5)
                    .rowCard()
            }
            Text("Counts 90-minute cycles plus 15 minutes to fall asleep. Real cycles vary from person to person.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Fasting

struct FastState: Codable {
    var start: Date?
    var hours = 16
    var completed = 0
}

@MainActor
final class FastingStore: ObservableObject {
    static let shared = FastingStore()
    static let fileName = "fasting.json"
    @Published private(set) var state: FastState

    private init() {
        state = Persistence.load(FastState.self, from: FastingStore.fileName) ?? FastState()
    }

    private func save() { Persistence.save(state, to: FastingStore.fileName) }

    func elapsed(_ now: Date) -> Double { state.start.map { max(0, now.timeIntervalSince($0)) } ?? 0 }
    func progress(_ now: Date) -> Double { min(1, elapsed(now) / Double(state.hours * 3600)) }

    func setHours(_ value: Int) {
        state.hours = value
        save()
    }

    func toggle() {
        if state.start == nil {
            state.start = Date()
        } else {
            if progress(Date()) >= 1 { state.completed += 1 }
            state.start = nil
        }
        save()
    }
}

struct FastingTile: View {
    let ctx: TileContext
    @ObservedObject private var store = FastingStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let on = store.state.start != nil
        SimpleTile(ctx: ctx, value: on ? Span.short(store.elapsed(ticker.now)) : "\(store.state.hours)h",
                   label: on ? "Fasting" : "Fast", detail: on ? "Goal \(store.state.hours) hours" : "Open to start",
                   progress: store.progress(ticker.now))
    }
}

struct FastingDetail: View {
    @ObservedObject private var store = FastingStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let on = store.state.start != nil
        VStack(spacing: 12) {
            WidgetHeader(kind: .fasting)
            ZStack {
                RingView(progress: store.progress(ticker.now), lineWidth: 10, tint: .accentColor)
                VStack(spacing: 0) {
                    Text(Span.short(store.elapsed(ticker.now))).font(.system(size: 24, weight: .semibold)).monospacedDigit()
                    Text("of \(store.state.hours) h").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 130, height: 130)
            Picker("", selection: Binding(get: { store.state.hours }, set: { store.setHours($0) })) {
                ForEach([12, 14, 16, 18], id: \.self) { Text("\($0) h").tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().disabled(on)
            Button(on ? "End Fast" : "Start Fast") { store.toggle() }.buttonStyle(.borderedProminent)
            Text("\(store.state.completed) completed. A timer only, not health advice.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Interval timer

@MainActor
final class IntervalModel: ObservableObject {
    static let shared = IntervalModel()

    @Published var work = 30
    @Published var rest = 15
    @Published var rounds = 8
    @Published private(set) var round = 0
    @Published private(set) var resting = false
    @Published private(set) var phaseEnd: Date?
    private var timer: Timer?

    var isRunning: Bool { phaseEnd != nil }

    func remaining(_ now: Date) -> Int {
        guard let end = phaseEnd else { return work }
        return Int(max(0, end.timeIntervalSince(now)).rounded(.up))
    }

    var phaseName: String { !isRunning ? "Ready" : (resting ? "Rest" : "Work") }

    func progress(_ now: Date) -> Double {
        guard isRunning else { return 0 }
        let length = Double(resting ? rest : work)
        return length > 0 ? 1 - Double(remaining(now)) / length : 0
    }

    func toggle() {
        if isRunning {
            stop()
            return
        }
        round = 1
        resting = false
        phaseEnd = Date().addingTimeInterval(Double(work))
        let t = Timer(timeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated { IntervalModel.shared.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        phaseEnd = nil
        round = 0
        resting = false
    }

    private func tick() {
        guard let end = phaseEnd, Date() >= end else { return }
        if resting {
            resting = false
            round += 1
            phaseEnd = end.addingTimeInterval(Double(work))
            NSSound(named: NSSound.Name("Ping"))?.play()
        } else if round >= rounds {
            stop()
            NSSound(named: NSSound.Name("Glass"))?.play()
        } else {
            resting = true
            phaseEnd = end.addingTimeInterval(Double(rest))
            NSSound(named: NSSound.Name("Tink"))?.play()
        }
    }
}

struct IntervalTile: View {
    let ctx: TileContext
    @ObservedObject private var model = IntervalModel.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        if model.isRunning {
            SimpleTile(ctx: ctx, value: "\(model.remaining(ticker.now))", label: model.phaseName,
                       detail: "Round \(model.round) of \(model.rounds)", progress: model.progress(ticker.now))
        } else {
            ToolTile(ctx: ctx)
        }
    }
}

struct IntervalDetail: View {
    @ObservedObject private var model = IntervalModel.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        VStack(spacing: 12) {
            WidgetHeader(kind: .intervals)
            ZStack {
                RingView(progress: model.progress(ticker.now), lineWidth: 10,
                         tint: model.resting ? HarborTheme.accentOK : HarborTheme.accentWarn)
                VStack(spacing: 0) {
                    Text("\(model.remaining(ticker.now))").font(.system(size: 34, weight: .semibold)).monospacedDigit()
                    Text(model.isRunning ? "\(model.phaseName) \(model.round)/\(model.rounds)" : "Ready")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: 130, height: 130)
            VStack(spacing: 6) {
                Stepper("Work: \(model.work) s", value: $model.work, in: 5...600, step: 5)
                Stepper("Rest: \(model.rest) s", value: $model.rest, in: 5...600, step: 5)
                Stepper("Rounds: \(model.rounds)", value: $model.rounds, in: 1...50)
            }
            .disabled(model.isRunning)
            Button(model.isRunning ? "Stop" : "Start") { model.toggle() }.buttonStyle(.borderedProminent)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Caffeine

struct CaffeineDrink: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var mg: Double
    var date: Date
}

@MainActor
final class CaffeineStore: ObservableObject {
    static let shared = CaffeineStore()
    static let fileName = "caffeine.json"
    static let presets: [(String, Double)] = [("Coffee", 95), ("Espresso", 63), ("Tea", 47), ("Cola", 34)]
    @Published private(set) var drinks: [CaffeineDrink]

    private init() {
        drinks = Persistence.load([CaffeineDrink].self, from: CaffeineStore.fileName) ?? []
    }

    private func save() { Persistence.save(drinks, to: CaffeineStore.fileName) }

    /// Amount left with a five-hour half-life.
    func level(_ now: Date) -> Double {
        var total = 0.0
        for drink in drinks {
            let hours = max(0, now.timeIntervalSince(drink.date)) / 3600
            total += drink.mg * pow(0.5, hours / 5)
        }
        return total
    }

    func add(_ name: String, _ mg: Double) {
        let cutoff = DayKey.daysAgo(3)
        drinks.removeAll { $0.date < cutoff }
        drinks.insert(CaffeineDrink(name: name, mg: mg, date: Date()), at: 0)
        save()
    }

    func remove(_ id: UUID) {
        drinks.removeAll { $0.id == id }
        save()
    }
}

struct CaffeineTile: View {
    let ctx: TileContext
    @ObservedObject private var store = CaffeineStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let level = store.level(ticker.now)
        SimpleTile(ctx: ctx, value: "\(Int(level.rounded()))", label: "mg caffeine",
                   detail: "Estimated amount still active", progress: min(1, level / 400))
    }
}

struct CaffeineDetail: View {
    @ObservedObject private var store = CaffeineStore.shared
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .caffeine)
            ResultRow(label: "Still active (estimate)", value: "\(Int(store.level(ticker.now).rounded())) mg", strong: true)
                .rowCard()
            HStack {
                ForEach(CaffeineStore.presets, id: \.0) { preset in
                    Button(preset.0) { store.add(preset.0, preset.1) }.controlSize(.small)
                }
            }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(store.drinks) { drink in
                        HStack {
                            Text(drink.name).font(.system(size: 13))
                            Text("\(Int(drink.mg)) mg").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(drink.date.formatted(date: .omitted, time: .shortened)).font(.caption)
                            TrashButton { store.remove(drink.id) }
                        }
                        .rowCard()
                    }
                }
            }
            Text("Typical amounts and a 5-hour half-life. The ring is full at 400 mg. Not medical advice.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
    }
}
