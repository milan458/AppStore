import AppKit
import SwiftUI

/// The styles made to order, kept in made-styles.json.
@MainActor
final class MadeStyles: ObservableObject {
    static let shared = MadeStyles()
    static let fileName = "made-styles.json"

    @Published private(set) var all: [MadeStyle] = [] {
        didSet { MadeOptions.styles = all }
    }

    private init() {
        // Read as strictly as a new answer, in case the file was changed by hand.
        let saved = Persistence.load([MadeStyle].self, from: MadeStyles.fileName) ?? []
        all = saved.compactMap { style in
            guard let kind = WidgetKind(rawValue: style.widget) else { return nil }
            var checked = MadeReader.read(MadeBrief.json(style), widget: style.widget, spans: kind.madeSpans, ask: style.ask, id: style.id).style
            checked?.made = style.made
            return checked
        }
        MadeOptions.styles = all
    }

    nonisolated static func options(_ kind: WidgetKind, _ size: WidgetSize?) -> [WidgetStyleOption] {
        let fitting = MadeOptions.styles.filter { style in
            guard style.widget == kind.rawValue else { return false }
            guard let size = size else { return true }
            return style.drawings[size.rawValue] != nil
        }
        return fitting.map { WidgetStyleOption(id: $0.id, title: $0.name) }
    }

    func style(_ id: String) -> MadeStyle? { all.first { $0.id == id } }
    func styles(for kind: WidgetKind) -> [MadeStyle] { all.filter { $0.widget == kind.rawValue } }

    func drawing(_ id: String, _ kind: WidgetKind, _ size: WidgetSize) -> MadeDrawing? {
        guard id.hasPrefix("made-") else { return nil }
        return all.first { $0.id == id && $0.widget == kind.rawValue }?.drawings[size.rawValue]
    }

    /// Adds a style, or replaces the one with the same id.
    func save(_ style: MadeStyle) {
        if let i = all.firstIndex(where: { $0.id == style.id }) { all[i] = style } else { all.append(style) }
        write()
    }

    func rename(_ id: String, _ name: String) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].name = MadeReader.name(name)
        write()
    }

    /// Widgets wearing it go back to what the look gives them.
    func remove(_ id: String) {
        let store = HarborStore.shared
        for dock in store.state.docks {
            for item in dock.items where item.widgetStyle == id { WidgetActions.setStyle("", item: item.id, dock: dock.id) }
        }
        for i in store.state.floating.indices where store.state.floating[i].item.widgetStyle == id { store.state.floating[i].item.widgetStyle = "" }
        all.removeAll { $0.id == id }
        write()
    }

    private func write() { Persistence.save(all, to: MadeStyles.fileName) }
}

/// The same list where menus and layouts can read it. Only touched on the main thread.
private enum MadeOptions {
    static var styles: [MadeStyle] = []
}

extension WidgetKind {
    /// Tiles across at small, medium and wide.
    var madeSpans: [Int] { [WidgetSize.small, .medium, .wide].map { span(for: $0) } }
}

// MARK: - What the widgets hold right now

extension MadeValues {
    /// nil when the widget has nothing to show, so its own drawing can say why.
    @MainActor
    static func live(_ kind: WidgetKind, now: Date) -> MadeValues? {
        var v = MadeValues()
        let w = HarborStore.shared.state.widgets
        func flag(_ on: Bool) -> Double { on ? 1 : 0 }
        func percent(_ part: Double) -> String { "\(Int((min(1, max(0, part)) * 100).rounded()))%" }

        func date() {
            v.texts["weekday"] = now.formatted(.dateTime.weekday(.wide))
            v.texts["weekdayShort"] = now.formatted(.dateTime.weekday(.abbreviated))
            v.texts["day"] = "\(Calendar.current.component(.day, from: now))"
            v.texts["month"] = now.formatted(.dateTime.month(.wide))
            v.texts["monthShort"] = now.formatted(.dateTime.month(.abbreviated))
            v.texts["year"] = "\(Calendar.current.component(.year, from: now))"
            v.parts["dayPart"] = ProgressPeriod.day.fraction(at: now)
        }

        switch kind {
        case .clock:
            date()
            let c = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
            let hour = c.hour ?? 0, minute = Double(c.minute ?? 0), second = Double(c.second ?? 0)
            v.texts["time"] = ClockFormat.time(now, h24: w.clock24Hour, seconds: false)
            v.texts["hour"] = w.clock24Hour ? String(format: "%02d", hour) : "\((hour + 11) % 12 + 1)"
            v.texts["minute"] = String(format: "%02d", Int(minute))
            v.texts["second"] = String(format: "%02d", Int(second))
            v.texts["ampm"] = w.clock24Hour ? "" : ClockFormat.ampm(now)
            v.parts["hourTurn"] = (Double(hour % 12) + minute / 60) / 12
            v.parts["minuteTurn"] = (minute + second / 60) / 60
            v.parts["secondTurn"] = second / 60
        case .progress, .dateInfo:
            date()
            let day = ProgressPeriod.day.fraction(at: now), month = ProgressPeriod.month.fraction(at: now), year = ProgressPeriod.year.fraction(at: now)
            v.parts["monthPart"] = month
            v.parts["yearPart"] = year
            v.texts["dayPercent"] = "\(Int(day * 100))%"
            v.texts["monthPercent"] = "\(Int(month * 100))%"
            v.texts["yearPercent"] = "\(Int(year * 100))%"
            v.texts["week"] = "\(Calendar.current.component(.weekOfYear, from: now))"
            v.texts["yearDay"] = "\(Calendar.current.ordinality(of: .day, in: .year, for: now) ?? 1)"
        case .weather:
            let service = WeatherService.shared
            guard let current = service.forecast?.current else { return nil }
            let daily = service.forecast?.daily
            let day = (current.is_day ?? 1) == 1
            let high = daily?.temperature_2m_max.first ?? current.temperature_2m, low = daily?.temperature_2m_min.first ?? current.temperature_2m
            func degrees(_ t: Double) -> String { "\(Int(t.rounded()))°" }
            v.texts["temp"] = degrees(current.temperature_2m)
            v.texts["high"] = degrees(high)
            v.texts["low"] = degrees(low)
            v.texts["city"] = w.weatherCity.components(separatedBy: ",").first ?? w.weatherCity
            v.texts["condition"] = WeatherCode.text(current.weather_code)
            v.texts["icon"] = WeatherCode.symbol(current.weather_code, day: day)
            let rain = (daily?.precipitation_probability_max?.first ?? nil) ?? 0
            v.texts["rain"] = "\(rain)%"
            v.parts["rainPart"] = Double(rain) / 100
            v.parts["daylight"] = flag(day)
            v.parts["tempPart"] = high > low ? (current.temperature_2m - low) / (high - low) : 0.5
            if let sun = service.sunTimes, sun.1 > sun.0 {
                v.texts["sunrise"] = EventFormat.time(sun.0)
                v.texts["sunset"] = EventFormat.time(sun.1)
                v.parts["sunPart"] = now.timeIntervalSince(sun.0) / sun.1.timeIntervalSince(sun.0)
            }
        case .calendar:
            let service = CalendarService.shared
            date()
            let next = service.nextEvent
            v.texts["next"] = next?.title ?? "Nothing else today"
            v.texts["nextTime"] = next.map { $0.allDay ? "All day" : EventFormat.relative($0.start) } ?? ""
            v.texts["count"] = "\(service.events.filter { Calendar.current.isDateInToday($0.start) && $0.end > now }.count)"
            v.parts["hasNext"] = flag(next != nil)
        case .reminders:
            let service = CalendarService.shared
            guard service.remindersAllowed else { return nil }
            let late = service.reminders.filter { ($0.due ?? .distantFuture) < now }.count
            v.texts["count"] = "\(service.reminders.count)"
            v.texts["overdue"] = "\(late)"
            v.texts["next"] = service.reminders.first?.title ?? "All done"
            v.parts["hasAny"] = flag(!service.reminders.isEmpty)
            v.parts["isLate"] = flag(late > 0)
        case .pomodoro:
            let timer = PomodoroTimer.shared
            v.texts["left"] = Format.duration(timer.remaining)
            v.texts["phase"] = timer.phase.title
            v.texts["done"] = "\(timer.completedToday)"
            v.parts["part"] = timer.progress
            v.parts["running"] = flag(timer.isRunning)
            v.parts["isFocus"] = flag(timer.phase == .work)
        case .timer:
            let timer = CountdownTimerModel.shared
            v.texts["left"] = Format.duration(Int(timer.remaining(at: now).rounded()))
            v.parts["part"] = timer.progress(at: now)
            v.parts["running"] = flag(timer.isRunning)
        case .stopwatch:
            let watch = StopwatchModel.shared
            v.texts["elapsed"] = Format.duration(Int(watch.elapsed))
            v.texts["laps"] = "\(watch.laps.count)"
            v.parts["secondTurn"] = watch.elapsed.truncatingRemainder(dividingBy: 60) / 60
            v.parts["minuteTurn"] = watch.elapsed.truncatingRemainder(dividingBy: 3600) / 3600
            v.parts["running"] = flag(watch.isRunning)
        case .countdown:
            guard let event = CountdownStore.shared.next else { return nil }
            let days = CountdownStore.days(to: event.date, from: now)
            v.texts["days"] = "\(abs(days))"
            v.texts["title"] = event.title
            v.texts["words"] = CountdownStore.label(days)
            v.texts["date"] = event.date.formatted(.dateTime.day().month(.abbreviated))
            v.parts["near"] = days < 0 ? 1 : 1 - Double(min(60, days)) / 60
        case .nowPlaying:
            let player = NowPlayingService.shared
            guard !player.title.isEmpty else { return nil }
            v.texts["title"] = player.title
            v.texts["artist"] = player.artist
            v.parts["playing"] = flag(player.isPlaying)
            v.parts["volume"] = player.volume / 100
        case .water:
            let water = WaterStore.shared
            v.texts["count"] = "\(water.today)"
            v.texts["goal"] = "\(water.goal)"
            v.texts["left"] = "\(max(0, water.goal - water.today))"
            v.parts["part"] = water.progress
        case .habits:
            let habits = HabitStore.shared
            guard !habits.habits.isEmpty else { return nil }
            v.texts["done"] = "\(habits.doneToday)"
            v.texts["total"] = "\(habits.habits.count)"
            v.texts["left"] = "\(habits.habits.count - habits.doneToday)"
            v.parts["part"] = Double(habits.doneToday) / Double(habits.habits.count)
        case .fasting:
            let fast = FastingStore.shared, on = fast.state.start != nil
            v.texts["elapsed"] = on ? Span.short(fast.elapsed(now)) : "0m"
            v.texts["goal"] = "\(fast.state.hours)h"
            v.texts["state"] = on ? "Fasting" : "Not started"
            v.parts["part"] = fast.progress(now)
            v.parts["running"] = flag(on)
        case .moonPhase:
            let lit = Moon.illumination(now)
            v.texts["name"] = Moon.names[Moon.index(now)]
            v.texts["percent"] = percent(lit)
            v.texts["fullIn"] = "\(Int((Moon.next(0.5, after: now).timeIntervalSince(now) / 86400).rounded()))"
            v.parts["age"] = Moon.age(now) / Moon.synodic
            v.parts["lit"] = lit
        case .battery:
            let stats = SystemStats.shared
            guard let level = stats.battery else { return nil }
            v.texts["percent"] = percent(level)
            v.texts["state"] = stats.charging ? "Charging" : "On battery"
            v.parts["level"] = level
            v.parts["charging"] = flag(stats.charging)
        case .cpu:
            let stats = SystemStats.shared
            v.texts["percent"] = percent(stats.cpu)
            v.texts["detail"] = "\(ProcessInfo.processInfo.activeProcessorCount) cores"
            v.texts["label"] = "CPU"
            v.parts["level"] = stats.cpu
            v.series["history"] = stats.cpuHistory
        case .memory:
            let stats = SystemStats.shared
            v.texts["percent"] = percent(stats.memoryFraction)
            v.texts["detail"] = Format.bytes(stats.memoryUsed) + " used"
            v.texts["label"] = "Memory"
            v.parts["level"] = stats.memoryFraction
            v.series["history"] = stats.memoryHistory
        case .disk:
            let stats = SystemStats.shared
            v.texts["percent"] = percent(stats.diskUsedFraction)
            v.texts["detail"] = Format.bytes(stats.diskFree) + " free"
            v.texts["label"] = "Disk"
            v.parts["level"] = stats.diskUsedFraction
        case .network:
            let stats = SystemStats.shared
            v.texts["down"] = Format.rate(stats.netIn)
            v.texts["up"] = Format.rate(stats.netOut)
            v.series["downHistory"] = stats.netInHistory
            v.series["upHistory"] = stats.netOutHistory
        case .systemStats:
            let stats = SystemStats.shared
            v.texts["cpu"] = percent(stats.cpu)
            v.texts["ram"] = percent(stats.memoryFraction)
            v.texts["disk"] = percent(stats.diskUsedFraction)
            v.texts["battery"] = stats.battery.map(percent) ?? "AC"
            v.parts["cpuPart"] = stats.cpu
            v.parts["ramPart"] = stats.memoryFraction
            v.parts["diskPart"] = stats.diskUsedFraction
            v.parts["batteryPart"] = stats.battery ?? 1
            v.series["cpuHistory"] = stats.cpuHistory
            v.series["ramHistory"] = stats.memoryHistory
        default: return nil
        }
        return v
    }
}

// MARK: - The tile

/// Redraws its content when a widget's own model changes.
private struct MadeWatch<Model: ObservableObject, Content: View>: View {
    @ObservedObject var model: Model
    let content: () -> Content
    var body: some View { content() }
}

struct MadeTile<Own: View>: View {
    let ctx: TileContext
    let drawing: MadeDrawing
    /// The widget's own drawing, for when it has nothing to show.
    @ViewBuilder let own: () -> Own
    @ObservedObject private var ticker = Ticker.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(ctx: TileContext, drawing: MadeDrawing, @ViewBuilder own: @escaping () -> Own) {
        self.ctx = ctx
        self.drawing = drawing
        self.own = own
    }

    var body: some View {
        switch ctx.kind {
        case .weather: MadeWatch(model: WeatherService.shared) { tile }
        case .calendar, .reminders: MadeWatch(model: CalendarService.shared) { tile }
        case .pomodoro: MadeWatch(model: PomodoroTimer.shared) { tile }
        case .timer: MadeWatch(model: CountdownTimerModel.shared) { tile }
        case .nowPlaying: MadeWatch(model: NowPlayingService.shared) { tile }
        case .water: MadeWatch(model: WaterStore.shared) { tile }
        case .habits: MadeWatch(model: HabitStore.shared) { tile }
        case .fasting: MadeWatch(model: FastingStore.shared) { tile }
        case .countdown: MadeWatch(model: CountdownStore.shared) { tile }
        default: tile
        }
    }

    @ViewBuilder
    private var tile: some View {
        if let values = MadeValues.live(ctx.kind, now: ticker.now) ?? (ctx.isPreview ? MadeCatalog.shelf(ctx.kind.rawValue)?.sample() : nil) {
            picture(values).tileFill().bleed(ctx)
        } else {
            own()
        }
    }

    @ViewBuilder
    private func picture(_ values: MadeValues) -> some View {
        let palette = MadePalette(ctx), width = MadeCanvas.width(span: ctx.kind.span(for: ctx.size)), grounded = ctx.framed
        let art = ctx.kind == .nowPlaying ? NowPlayingService.shared.artwork : nil
        let design = ctx.tone?.font.design ?? Font.Design.default
        let still = MadeScene.make(drawing, width: width, values: values, palette: palette, grounded: grounded)
        if still.moves && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
                let scene = MadeScene.make(drawing, width: width, values: values, palette: palette, time: time, grounded: grounded)
                Canvas { context, size in MadeInk.draw(scene, width: width, in: &context, size: size, design: design, art: art) }
            }
        } else {
            Canvas { context, size in MadeInk.draw(still, width: width, in: &context, size: size, design: design, art: art) }
        }
    }
}

extension MadePalette {
    /// The colours of the tile being drawn.
    init(_ ctx: TileContext) {
        let ink = ctx.ink
        func color(_ c: Color) -> MadeColor {
            var out = MadeColor(rgb: .white)
            NSAppearance(named: ink.isLight ? .aqua : .darkAqua)?.performAsCurrentDrawingAppearance {
                if let n = NSColor(c).usingColorSpace(.sRGB) {
                    out = MadeColor(rgb: RGB(r: Double(n.redComponent), g: Double(n.greenComponent), b: Double(n.blueComponent)), alpha: Double(n.alphaComponent))
                }
            }
            return out
        }
        let behind: [String]
        if ctx.tone != nil {
            behind = ctx.surface
        } else {
            switch ctx.framed ? ctx.theme : .darkGlass {
            case .frostedBlue: behind = ["#3577EA", "#2A66DC"]
            case .colorful: behind = ["#3A3F6B"]
            default: behind = [ink.isLight ? "#F2F3F5" : "#1C1E23"]
            }
        }
        self.init(surface: behind.isEmpty ? [RGB(hex: "#1C1E23")] : behind.map { RGB(hex: $0) }, colors: [
            "text": color(ink.primary), "soft": color(ink.secondary), "faint": color(ink.tertiary), "accent": color(ctx.accent),
            "track": color(ink.track), "ok": color(ink.ok), "warn": color(ink.warn), "danger": color(ink.danger)
        ])
    }
}

/// Puts a worked-out scene on screen.
enum MadeInk {
    static func draw(_ scene: MadeScene, width: Double, in context: inout GraphicsContext, size: CGSize, design: Font.Design, art: NSImage?) {
        guard size.height > 0, size.width > 0 else { return }
        if let ground = scene.ground {
            context.fill(Path(CGRect(origin: .zero, size: size)), with: shading(ground.map { MadeColor(rgb: $0) }, CGRect(origin: .zero, size: size)))
        }
        let scale = size.height / MadeCanvas.height
        // The gap between tiles differs from dock to dock, so the canvas gives a little to meet both edges.
        let wide = min(1.1, max(0.9, size.width / (width * scale)))
        context.translateBy(x: (size.width - width * scale * wide) / 2, y: 0)
        context.scaleBy(x: scale * wide, y: scale)
        for piece in scene.pieces {
            var c = context
            c.opacity = piece.opacity
            for clip in piece.clips { c.clip(to: path(clip)) }
            switch piece.what {
            case .fill(let outline, let colors):
                let p = path(outline)
                c.fill(p, with: shading(colors, p.boundingRect))
            case .line(let outline, let color, let width, let trace):
                let p = path(outline)
                c.stroke(trace < 1 ? p.trimmedPath(from: 0, to: trace) : p, with: shading([color], .zero), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            case .words(let words): self.words(words, &c, design)
            case .icon(let name, let at, let size, let color):
                let mark = c.resolve(Text(Image(systemName: name)).font(.system(size: size * 0.86, weight: .semibold)).foregroundColor(self.color(color)))
                c.draw(mark, at: at, anchor: .center)
            case .picture(_, let rect, let corner):
                let p = Path(roundedRect: rect, cornerRadius: corner, style: .continuous)
                c.clip(to: p)
                if let art = art, art.size.width > 0, art.size.height > 0 {
                    let k = max(rect.width / art.size.width, rect.height / art.size.height)
                    let w = art.size.width * k, h = art.size.height * k
                    c.draw(Image(nsImage: art), in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
                } else {
                    c.fill(p, with: .linearGradient(Gradient(colors: [Color(white: 0.55), Color(white: 0.35)]), startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))
                }
            }
        }
    }

    private static func words(_ words: MadeWords, _ c: inout GraphicsContext, _ design: Font.Design) {
        let weights: [String: Font.Weight] = ["light": .light, "regular": .regular, "medium": .medium, "bold": .bold, "heavy": .heavy]
        let designs: [String: Font.Design] = ["rounded": .rounded, "serif": .serif, "mono": .monospaced]
        let font = Font.system(size: words.size, weight: weights[words.weight] ?? .semibold, design: designs[words.font] ?? design).monospacedDigit()
        let context = c
        func resolve(_ text: String) -> GraphicsContext.ResolvedText {
            context.resolve(Text(verbatim: text).font(font).foregroundColor(color(words.color)))
        }
        let endless = CGSize(width: 4000, height: 400)
        let fitted = words.fitted { Double(resolve($0).measure(in: endless).width) }
        c.translateBy(x: words.at.x, y: words.at.y)
        c.scaleBy(x: fitted.scale, y: fitted.scale)
        if let halo = words.halo { c.addFilter(.shadow(color: color(halo), radius: 3)) }
        c.draw(resolve(fitted.text), at: .zero, anchor: words.align == "left" ? .leading : (words.align == "right" ? .trailing : .center))
    }

    private static func color(_ c: MadeColor) -> Color { Color(.sRGB, red: c.rgb.r, green: c.rgb.g, blue: c.rgb.b, opacity: c.alpha) }

    private static func shading(_ colors: [MadeColor], _ box: CGRect) -> GraphicsContext.Shading {
        guard colors.count > 1 else { return .color(colors.first.map(color) ?? .clear) }
        return .linearGradient(Gradient(colors: colors.map(color)), startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY))
    }

    private static func path(_ outline: MadeOutline) -> Path {
        var p = Path()
        for step in outline.steps {
            switch step {
            case .move(let a): p.move(to: a)
            case .line(let a): p.addLine(to: a)
            case .curve(let a, let b, let c): p.addCurve(to: c, control1: a, control2: b)
            case .close: p.closeSubpath()
            }
        }
        return p
    }
}
