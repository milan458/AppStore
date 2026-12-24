import AppKit
import SwiftUI

/// Metadata for widgets added after v1.2's redesign. Keeping it in one table means a new
/// widget only touches this file, its tile and its detail view.
struct WidgetMeta {
    let title: String
    let symbol: String
    let gallery: WidgetCategory
    let blurb: String
    let size: CGSize
    let keyboard: Bool

    /// The v1.1 category string (Settings › Docks › Add Widget menu, colourful gradients).
    var category: String {
        switch gallery {
        case .time: return "Time & Planning"
        case .system: return "Mac Controls"
        case .health, .productivity: return "Focus & Health"
        case .files: return "Files & Clipboard"
        case .developer: return "Developer"
        default: return "Creator Tools"
        }
    }

    var accent: Color {
        switch gallery {
        case .time: return HarborTheme.accentWarn
        case .system: return HarborTheme.accentWater
        case .health: return HarborTheme.accentOK
        case .productivity: return HarborTheme.Hue.pink
        case .files: return HarborTheme.Hue.teal
        case .media: return HarborTheme.Hue.violet
        case .developer: return HarborTheme.Hue.indigo
        default: return HarborTheme.Hue.blue
        }
    }

    static func make(_ title: String, _ symbol: String, _ gallery: WidgetCategory, _ blurb: String,
                     w: CGFloat = 320, h: CGFloat = 360, keyboard: Bool = false) -> WidgetMeta {
        WidgetMeta(title: title, symbol: symbol, gallery: gallery, blurb: blurb,
                   size: CGSize(width: w, height: h), keyboard: keyboard)
    }
}

extension WidgetKind {
    var extraMeta: WidgetMeta? {
        switch self {
        // Time
        case .timer: return WidgetMeta.make("Timer", "hourglass", .time, "Countdown timer with presets and a chime", h: 400)
        case .countdown: return WidgetMeta.make("Countdown", "calendar.badge.clock", .time, "Days until your dates", w: 340, h: 420, keyboard: true)
        case .monthCalendar: return WidgetMeta.make("Month Calendar", "calendar", .time, "A month grid, no account needed", h: 340)
        case .moonPhase: return WidgetMeta.make("Moon Phase", "moonphase.waxing.gibbous", .time, "Tonight's moon and the next full moon", h: 320)
        case .dateInfo: return WidgetMeta.make("Date & Week", "number.square", .time, "Week number, day of year, quarter", h: 340)
        // System
        case .cpu: return WidgetMeta.make("CPU", "cpu", .system, "CPU load ring and sparkline")
        case .memory: return WidgetMeta.make("Memory", "memorychip", .system, "RAM in use")
        case .disk: return WidgetMeta.make("Disk Space", "internaldrive", .system, "Free space on the startup disk")
        case .network: return WidgetMeta.make("Network Speed", "arrow.up.arrow.down", .system, "Live download and upload rate")
        case .battery: return WidgetMeta.make("Mac Battery", "battery.100", .system, "Charge level and power state", h: 300)
        case .ipAddress: return WidgetMeta.make("IP Address", "network", .system, "Local addresses, public IP on demand", h: 340)
        case .runningApps: return WidgetMeta.make("Running Apps", "square.stack.3d.up", .system, "Switch to or quit open apps", w: 340, h: 440)
        case .keepAwake: return WidgetMeta.make("Keep Awake", "cup.and.saucer.fill", .system, "One-tap caffeine for your display", h: 240)
        // Focus & health
        case .breathing: return WidgetMeta.make("Breathing", "wind", .health, "Guided box and 4-7-8 breathing", h: 400)
        case .eyeRest: return WidgetMeta.make("Eye Rest", "eye", .health, "20-20-20 reminders for your eyes", h: 300)
        case .habits: return WidgetMeta.make("Habits", "checkmark.seal", .health, "Daily habits with streaks", w: 340, h: 420, keyboard: true)
        case .counter: return WidgetMeta.make("Counter", "plusminus.circle", .productivity, "Tally anything with a click", w: 340, h: 400, keyboard: true)
        case .todo: return WidgetMeta.make("To-Do", "list.bullet.circle", .productivity, "A quick local to-do list", w: 340, h: 440, keyboard: true)
        case .quote: return WidgetMeta.make("Daily Quote", "quote.opening", .health, "A line to think about each day", w: 340, h: 300)
        case .metronome: return WidgetMeta.make("Metronome", "metronome", .productivity, "Steady tick from 30 to 240 BPM", h: 320)
        // Utilities
        case .password: return WidgetMeta.make("Password Generator", "key.fill", .utilities, "Strong random passwords", w: 340, h: 340)
        case .qrCode: return WidgetMeta.make("QR Code", "qrcode", .utilities, "Turn text or a link into a QR code", w: 340, h: 460, keyboard: true)
        case .textTools: return WidgetMeta.make("Text Tools", "textformat", .utilities, "Change case, trim, count words", w: 380, h: 420, keyboard: true)
        case .random: return WidgetMeta.make("Randomizer", "dice", .utilities, "Dice, coin flip and random numbers", h: 380, keyboard: true)
        case .lorem: return WidgetMeta.make("Lorem Ipsum", "text.alignleft", .utilities, "Placeholder text, ready to paste", w: 360, h: 400)
        // Developer
        case .timestamp: return WidgetMeta.make("Unix Time", "clock.arrow.2.circlepath", .developer, "Epoch now and conversions", w: 340, h: 380, keyboard: true)
        case .hash: return WidgetMeta.make("Hash", "number", .developer, "MD5, SHA-1 and SHA-256 of any text", w: 380, h: 420, keyboard: true)
        case .jsonFormat: return WidgetMeta.make("JSON Formatter", "curlybraces", .developer, "Pretty-print or minify JSON", w: 420, h: 460, keyboard: true)
        case .numberBase: return WidgetMeta.make("Number Base", "textformat.123", .developer, "Binary, octal, decimal, hex", w: 340, h: 360, keyboard: true)
        case .encoder: return WidgetMeta.make("Encode / Decode", "chevron.left.forwardslash.chevron.right", .developer, "Base64 and URL encoding", w: 380, h: 420, keyboard: true)
        // v1.5, second batch
        case .timeTracker: return WidgetMeta.make("Time Tracker", "record.circle", .time, "Track hours per project, day by day", w: 340, h: 420, keyboard: true)
        case .alarm: return WidgetMeta.make("Alarm", "alarm", .time, "Daily alarms that ring until you stop them", w: 340, h: 400, keyboard: true)
        case .dateCalc: return WidgetMeta.make("Date Calculator", "calendar.badge.plus", .time, "Days between dates, or a date plus days", h: 400, keyboard: true)
        case .meetingPlanner: return WidgetMeta.make("Meeting Planner", "person.2", .time, "Slide through the day across time zones", w: 360, h: 460, keyboard: true)
        case .snippets: return WidgetMeta.make("Snippets", "text.badge.plus", .productivity, "Text you paste often, one click away", w: 360, h: 460, keyboard: true)
        case .goals: return WidgetMeta.make("Goals", "target", .productivity, "Count up to a target with a ring", w: 340, h: 420, keyboard: true)
        case .journal: return WidgetMeta.make("Journal", "book.closed", .productivity, "A few lines a day, with a streak", w: 380, h: 440, keyboard: true)
        case .flashcards: return WidgetMeta.make("Flashcards", "rectangle.on.rectangle", .productivity, "Learn with cards; hard ones return sooner", w: 340, h: 440, keyboard: true)
        case .expenses: return WidgetMeta.make("Expenses", "creditcard", .productivity, "Jot down spending, see the month", w: 340, h: 460, keyboard: true)
        case .drives: return WidgetMeta.make("Drives", "externaldrive", .system, "External drives with space and Eject", w: 340, h: 380)
        case .macInfo: return WidgetMeta.make("This Mac", "laptopcomputer", .system, "Uptime, chip, model and macOS version", w: 340, h: 420)
        case .processes: return WidgetMeta.make("Top Processes", "waveform.path.ecg", .system, "The apps using the most CPU", w: 340, h: 440)
        case .photoFrame: return WidgetMeta.make("Photo Frame", "photo", .media, "A slideshow from any folder", w: 360, h: 400)
        case .ambient: return WidgetMeta.make("Ambient Noise", "water.waves", .media, "White, pink or brown noise to focus", h: 280)
        case .recentFiles: return WidgetMeta.make("Recent Files", "clock.arrow.circlepath", .files, "Files you opened this week", w: 360, h: 460)
        case .folderPeek: return WidgetMeta.make("Folder Peek", "folder", .files, "Newest files in a folder; drag them out", w: 360, h: 460)
        case .quickLinks: return WidgetMeta.make("Quick Links", "link", .files, "Websites one click away", w: 340, h: 380, keyboard: true)
        case .mood: return WidgetMeta.make("Mood", "heart", .health, "Log how each day feels", h: 340)
        case .sleepCalc: return WidgetMeta.make("Sleep Calculator", "bed.double", .health, "Bedtimes that fit your wake-up time", h: 380)
        case .fasting: return WidgetMeta.make("Fasting Timer", "fork.knife", .health, "A 12 to 18 hour fasting ring", h: 360)
        case .intervals: return WidgetMeta.make("Intervals", "bolt", .health, "Work and rest rounds with sounds", h: 420)
        case .caffeine: return WidgetMeta.make("Caffeine", "cup.and.saucer", .health, "Estimate the caffeine still active", w: 360, h: 420)
        case .tipSplit: return WidgetMeta.make("Tip & Split", "percent", .utilities, "Work out the tip and share the bill", h: 380, keyboard: true)
        case .loan: return WidgetMeta.make("Loan Calculator", "house", .utilities, "Monthly payment and total interest", w: 340, h: 380, keyboard: true)
        case .decider: return WidgetMeta.make("Decider", "questionmark.circle", .utilities, "Let chance choose from your list", h: 440, keyboard: true)
        case .aspectRatio: return WidgetMeta.make("Aspect Ratio", "aspectratio", .developer, "Find a ratio and scale sizes", w: 340, h: 420, keyboard: true)
        case .contrast: return WidgetMeta.make("Contrast Checker", "circle.lefthalf.filled", .developer, "WCAG contrast of two colours", w: 340, h: 440, keyboard: true)
        case .gradient: return WidgetMeta.make("Gradient Maker", "paintbrush", .developer, "Preview a gradient, copy the code", w: 340, h: 440, keyboard: true)
        case .regex: return WidgetMeta.make("Regex Tester", "asterisk", .developer, "Try a pattern and list its matches", w: 400, h: 480, keyboard: true)
        case .jwt: return WidgetMeta.make("JWT Decoder", "checkmark.shield", .developer, "Read a token locally", w: 400, h: 480, keyboard: true)
        case .httpStatus: return WidgetMeta.make("HTTP Status", "server.rack", .developer, "What each status code means", w: 360, h: 460, keyboard: true)
        case .unicode: return WidgetMeta.make("Unicode Inspector", "character", .developer, "Code points and names of any text", w: 360, h: 440, keyboard: true)
        case .quickAdd: return WidgetMeta.make("Quick Add", "text.badge.plus", .time, "Type an event or reminder in plain words", w: 380, h: 250, keyboard: true)
        case .agents: return WidgetMeta.make("Agents", "person.wave.2", .developer, "Give Claude or Codex a task, watch it and answer it", w: 420, h: 560, keyboard: true)
        default: return nil
        }
    }
}

// MARK: - Shared tile layouts

/// Glyph, one value and a label. Each size has its own layout; `progress` turns the small one into a ring.
struct SimpleTile: View {
    let ctx: TileContext
    /// Tonight's moon (0 new, 0.5 full), drawn in place of the widget's own icon.
    var moon: Double? = nil
    let value: String
    let label: String
    var detail: String = ""
    var progress: Double? = nil

    var body: some View {
        if ctx.size != .wide && StyledStat.styles.contains(ctx.resolvedStyle) {
            StyledStat(ctx: ctx, label: label, text: value, value: progress ?? 0)
        } else {
            standard
        }
    }

    @ViewBuilder
    private var standard: some View {
        switch ctx.size {
        case .small:
            if let p = progress {
                ArtRing(ctx: ctx, value: p, text: value, tint: ctx.accent)
            } else {
                CountGlyph(moon: moon, count: value, label: label, ctx: ctx)
            }
        case .medium:
            HStack(spacing: ctx.pad) {
                glyph
                valueBlock
                Spacer(minLength: 0)
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                glyph
                // A bar takes all the width it is offered, so only bare values go first.
                valueBlock.layoutPriority(progress == nil ? 1 : 0)
                TileDivider()
                Text(detail.isEmpty ? ctx.kind.blurb : detail)
                    .font(ctx.caption)
                    .foregroundStyle(ctx.ink.secondary)
                    .lineLimit(3)
                    .frame(minWidth: ctx.tile * 0.95, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var glyph: some View {
        if let moon = moon {
            MoonDisc(phase: moon, ctx: ctx).frame(width: ctx.inner * 0.84, height: ctx.inner * 0.84)
        } else {
            GlyphWell(kind: ctx.kind, tint: ctx.accent, side: ctx.inner * 0.84)
        }
    }

    private var valueBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            StatBlock(label: label, value: value, ctx: ctx)
            if let p = progress {
                ThinBar(value: p, tint: ctx.accent, height: max(2, ctx.tile * 0.045))
            }
        }
    }
}

/// A small tile's ring, with the widget's drawing and one value inside it.
struct ArtRing: View {
    let ctx: TileContext
    let value: Double
    let text: String
    let tint: Color

    var body: some View {
        RingGauge(value: value, tint: tint, lineWidth: max(2.5, ctx.tile * 0.065)) {
            VStack(spacing: -1) {
                WidgetArt(kind: ctx.kind, side: ctx.tile * 0.27)
                Text(text).font(ctx.number(0.165)).lineLimit(1).minimumScaleFactor(0.5)
            }
            .frame(width: ctx.inner * 0.72)
        }
        .tileFill()
    }
}

/// Ring when small; value with a sparkline or bar when there is room.
struct GaugeTile: View {
    let ctx: TileContext
    let label: String
    let value: Double
    let text: String
    var history: [Double] = []
    var detail: String = ""

    var body: some View {
        if ctx.size != .wide && StyledStat.styles.contains(ctx.resolvedStyle) {
            StyledStat(ctx: ctx, label: label, text: text, value: value)
        } else {
            standard
        }
    }

    @ViewBuilder
    private var standard: some View {
        switch ctx.size {
        case .small:
            ArtRing(ctx: ctx, value: value, text: text, tint: ctx.accent)
        case .medium:
            HStack(spacing: ctx.pad * 0.8) {
                WidgetArt(kind: ctx.kind, side: ctx.inner * 0.74)
                StatBlock(label: label, value: text, ctx: ctx, tint: ctx.accent)
                chart
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                RingGauge(value: value, tint: ctx.accent, lineWidth: max(2.5, ctx.tile * 0.06)) {
                    WidgetArt(kind: ctx.kind, side: ctx.inner * 0.5)
                }
                VStack(alignment: .leading, spacing: 1) {
                    StatBlock(label: label, value: text, ctx: ctx, tint: ctx.accent)
                    if !detail.isEmpty {
                        Text(detail).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                    }
                }
                chart
            }
        }
    }

    @ViewBuilder
    private var chart: some View {
        if history.count > 1 {
            Sparkline(values: history, tint: ctx.accent, fill: true, showsBackground: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack {
                Spacer(minLength: 0)
                ThinBar(value: value, tint: ctx.accent, height: max(3, ctx.tile * 0.07))
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Shared popover pieces

/// A labelled value with a copy button.
struct CopyRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(value.isEmpty ? "–" : value)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
            Button {
                Clipboard.copy(value)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .disabled(value.isEmpty)
            .help("Copy")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

/// Plain text box used by the text and developer tools.
struct ToolEditor: View {
    @Binding var text: String
    var height: CGFloat = 110

    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: 12, design: .monospaced))
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

// MARK: - Dispatch

struct ExtraWidgetTile: View {
    let ctx: TileContext

    var body: some View {
        switch ctx.kind {
        case .agents: AgentsTile(ctx: ctx)
        case .timer: CountdownTimerTile(ctx: ctx)
        case .countdown: CountdownTile(ctx: ctx)
        case .monthCalendar: MonthCalendarTile(ctx: ctx)
        case .moonPhase: MoonTile(ctx: ctx)
        case .dateInfo: DateInfoTile(ctx: ctx)
        case .cpu, .memory, .disk, .network, .battery: SystemGaugeTile(ctx: ctx)
        case .ipAddress: IPAddressTile(ctx: ctx)
        case .runningApps: RunningAppsTile(ctx: ctx)
        case .keepAwake: KeepAwakeTile(ctx: ctx)
        case .breathing: ToolTile(ctx: ctx)
        case .eyeRest: EyeRestTile(ctx: ctx)
        case .habits: HabitsTile(ctx: ctx)
        case .counter: CounterTile(ctx: ctx)
        case .todo: TodoTile(ctx: ctx)
        case .quote: QuoteTile(ctx: ctx)
        case .metronome: MetronomeTile(ctx: ctx)
        case .timestamp: TimestampTile(ctx: ctx)
        case .timeTracker: TimeTrackerTile(ctx: ctx)
        case .alarm: AlarmTile(ctx: ctx)
        case .meetingPlanner: MeetingPlannerTile(ctx: ctx)
        case .snippets: SnippetsTile(ctx: ctx)
        case .goals: GoalsTile(ctx: ctx)
        case .journal: JournalTile(ctx: ctx)
        case .flashcards: FlashcardsTile(ctx: ctx)
        case .expenses: ExpensesTile(ctx: ctx)
        case .drives: DrivesTile(ctx: ctx)
        case .macInfo: MacInfoTile(ctx: ctx)
        case .processes: ProcessesTile(ctx: ctx)
        case .photoFrame: PhotoFrameTile(ctx: ctx)
        case .ambient: AmbientTile(ctx: ctx)
        case .recentFiles: RecentFilesTile(ctx: ctx)
        case .folderPeek: FolderPeekTile(ctx: ctx)
        case .quickLinks: QuickLinksTile(ctx: ctx)
        case .mood: MoodTile(ctx: ctx)
        case .sleepCalc: SleepCalcTile(ctx: ctx)
        case .fasting: FastingTile(ctx: ctx)
        case .intervals: IntervalTile(ctx: ctx)
        case .caffeine: CaffeineTile(ctx: ctx)
        case .decider: DeciderTile(ctx: ctx)
        default: ToolTile(ctx: ctx)
        }
    }

    /// One short word for tool tiles that have nothing live to show.
    static func shortName(_ kind: WidgetKind) -> String {
        switch kind {
        case .breathing: return "Breathe"
        case .password: return "Password"
        case .qrCode: return "QR"
        case .textTools: return "Text"
        case .random: return "Random"
        case .lorem: return "Lorem"
        case .jsonFormat: return "JSON"
        case .numberBase: return "Bases"
        case .encoder: return "Encode"
        case .dateCalc: return "Dates"
        case .meetingPlanner: return "Meeting"
        case .flashcards: return "Cards"
        case .processes: return "Processes"
        case .photoFrame: return "Photos"
        case .recentFiles: return "Recents"
        case .folderPeek: return "Folder"
        case .quickLinks: return "Links"
        case .tipSplit: return "Tip"
        case .loan: return "Loan"
        case .aspectRatio: return "Ratio"
        case .contrast: return "Contrast"
        case .gradient: return "Gradient"
        case .regex: return "Regex"
        case .jwt: return "JWT"
        case .httpStatus: return "HTTP"
        case .unicode: return "Unicode"
        case .quickAdd: return "Add"
        case .agents: return "Agents"
        default: return kind.title
        }
    }
}

struct ExtraWidgetDetail: View {
    let kind: WidgetKind

    var body: some View {
        switch kind {
        case .timer: CountdownTimerDetail()
        case .countdown: CountdownDetail()
        case .monthCalendar: MonthCalendarDetail()
        case .moonPhase: MoonDetail()
        case .dateInfo: DateInfoDetail()
        case .cpu, .memory, .disk, .network: SystemStatsDetail()
        case .battery: BatteryDetail()
        case .ipAddress: IPAddressDetail()
        case .runningApps: RunningAppsDetail()
        case .keepAwake: KeepAwakeDetail()
        case .breathing: BreathingDetail()
        case .eyeRest: EyeRestDetail()
        case .habits: HabitsDetail()
        case .counter: CounterDetail()
        case .todo: TodoDetail()
        case .quote: QuoteDetail()
        case .metronome: MetronomeDetail()
        case .password: PasswordDetail()
        case .qrCode: QRCodeDetail()
        case .textTools: TextToolsDetail()
        case .random: RandomDetail()
        case .lorem: LoremDetail()
        case .timestamp: TimestampDetail()
        case .hash: HashDetail()
        case .jsonFormat: JSONFormatDetail()
        case .numberBase: NumberBaseDetail()
        case .encoder: EncoderDetail()
        case .timeTracker: TimeTrackerDetail()
        case .alarm: AlarmDetail()
        case .dateCalc: DateCalcDetail()
        case .meetingPlanner: MeetingPlannerDetail()
        case .snippets: SnippetsDetail()
        case .goals: GoalsDetail()
        case .journal: JournalDetail()
        case .flashcards: FlashcardsDetail()
        case .expenses: ExpensesDetail()
        case .drives: DrivesDetail()
        case .macInfo: MacInfoDetail()
        case .processes: ProcessesDetail()
        case .photoFrame: PhotoFrameDetail()
        case .ambient: AmbientDetail()
        case .recentFiles: RecentFilesDetail()
        case .folderPeek: FolderPeekDetail()
        case .quickLinks: QuickLinksDetail()
        case .mood: MoodDetail()
        case .sleepCalc: SleepCalcDetail()
        case .fasting: FastingDetail()
        case .intervals: IntervalDetail()
        case .caffeine: CaffeineDetail()
        case .tipSplit: TipSplitDetail()
        case .loan: LoanDetail()
        case .decider: DeciderDetail()
        case .aspectRatio: AspectRatioDetail()
        case .contrast: ContrastDetail()
        case .gradient: GradientDetail()
        case .regex: RegexDetail()
        case .jwt: JWTDetail()
        case .httpStatus: HTTPStatusDetail()
        case .unicode: UnicodeDetail()
        case .quickAdd: QuickAddDetail()
        case .agents: AgentsDetail()
        default: GenericDetail(kind: kind)
        }
    }
}
