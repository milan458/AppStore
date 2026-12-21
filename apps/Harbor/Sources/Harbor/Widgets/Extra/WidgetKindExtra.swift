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
        case .developer: return "Developer Tools"
        default: return "Creator Tools"
        }
    }

    var accent: Color {
        switch gallery {
        case .time: return Color(red: 1.0, green: 0.62, blue: 0.22)
        case .system: return Color(red: 0.35, green: 0.62, blue: 1.0)
        case .health: return Color(red: 0.30, green: 0.85, blue: 0.55)
        case .productivity: return Color(red: 1.0, green: 0.42, blue: 0.30)
        case .developer: return Color(red: 1.0, green: 0.58, blue: 0.20)
        default: return Color(red: 0.85, green: 0.50, blue: 1.0)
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
        case .stopwatch: return WidgetMeta.make("Stopwatch", "stopwatch", .time, "Start, stop and laps", h: 380)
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
        default: return nil
        }
    }
}

// MARK: - Shared tile layouts

/// Glyph, one value and a label. Each size has its own layout; `progress` turns the small one into a ring.
struct SimpleTile: View {
    let ctx: TileContext
    let symbol: String
    let value: String
    let label: String
    var detail: String = ""
    var progress: Double? = nil

    var body: some View {
        switch ctx.size {
        case .small:
            if let p = progress {
                RingGauge(value: p, tint: ctx.accent, lineWidth: max(2.5, ctx.tile * 0.07)) {
                    Text(value)
                        .font(ctx.number(0.18))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 2)
                }
                .tileFill()
            } else {
                CountGlyph(symbol: symbol, count: value, label: label, ctx: ctx)
            }
        case .medium:
            HStack(spacing: ctx.pad) {
                GlyphWell(symbol: symbol, tint: ctx.accent, side: ctx.inner * 0.62)
                valueBlock
                Spacer(minLength: 0)
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                GlyphWell(symbol: symbol, tint: ctx.accent, side: ctx.inner * 0.62)
                valueBlock
                TileDivider()
                Text(detail.isEmpty ? ctx.kind.blurb : detail)
                    .font(ctx.caption)
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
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

/// Ring when small; value with a sparkline or bar when there is room.
struct GaugeTile: View {
    let ctx: TileContext
    let label: String
    let value: Double
    let text: String
    var history: [Double] = []
    var detail: String = ""

    var body: some View {
        switch ctx.size {
        case .small:
            RingGauge(value: value, tint: ctx.accent, lineWidth: max(2.5, ctx.tile * 0.07)) {
                VStack(spacing: -1) {
                    Text(text).font(ctx.number(0.19)).lineLimit(1).minimumScaleFactor(0.5)
                    Text(label).font(ctx.text(0.11, .semibold)).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .tileFill()
        case .medium:
            HStack(spacing: ctx.pad) {
                StatBlock(label: label, value: text, ctx: ctx, tint: ctx.accent)
                chart
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                RingGauge(value: value, tint: ctx.accent, lineWidth: max(2.5, ctx.tile * 0.06))
                VStack(alignment: .leading, spacing: 1) {
                    StatBlock(label: label, value: text, ctx: ctx, tint: ctx.accent)
                    if !detail.isEmpty {
                        Text(detail).font(ctx.caption).foregroundStyle(Ink.secondary).lineLimit(1)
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
        case .stopwatch: StopwatchTile(ctx: ctx)
        case .timer: CountdownTimerTile(ctx: ctx)
        case .countdown: CountdownTile(ctx: ctx)
        case .monthCalendar: MonthCalendarTile(ctx: ctx)
        case .moonPhase: MoonTile(ctx: ctx)
        case .dateInfo: DateInfoTile(ctx: ctx)
        case .cpu, .memory, .disk, .network, .battery: SystemGaugeTile(ctx: ctx)
        case .ipAddress: IPAddressTile(ctx: ctx)
        case .runningApps: RunningAppsTile(ctx: ctx)
        case .keepAwake: KeepAwakeTile(ctx: ctx)
        case .breathing: SimpleTile(ctx: ctx, symbol: "wind", value: "Breathe", label: "4-4-4-4")
        case .eyeRest: EyeRestTile(ctx: ctx)
        case .habits: HabitsTile(ctx: ctx)
        case .counter: CounterTile(ctx: ctx)
        case .todo: TodoTile(ctx: ctx)
        case .quote: QuoteTile(ctx: ctx)
        case .metronome: MetronomeTile(ctx: ctx)
        case .timestamp: TimestampTile(ctx: ctx)
        default: SimpleTile(ctx: ctx, symbol: ctx.kind.symbol, value: ExtraWidgetTile.shortName(ctx.kind), label: "Open")
        }
    }

    /// One short word for tool tiles that have nothing live to show.
    static func shortName(_ kind: WidgetKind) -> String {
        switch kind {
        case .password: return "Pass"
        case .qrCode: return "QR"
        case .textTools: return "Text"
        case .random: return "Roll"
        case .lorem: return "Lorem"
        case .hash: return "Hash"
        case .jsonFormat: return "JSON"
        case .numberBase: return "0x"
        case .encoder: return "B64"
        default: return kind.title
        }
    }
}

struct ExtraWidgetDetail: View {
    let kind: WidgetKind

    var body: some View {
        switch kind {
        case .stopwatch: StopwatchDetail()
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
        default: GenericDetail(kind: kind)
        }
    }
}
