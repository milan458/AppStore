import SwiftUI

/// The glanceable tile shown inside a dock.
struct WidgetTile: View {
    let kind: WidgetKind
    let wide: Bool
    let tile: CGFloat
    let vertical: Bool

    var body: some View {
        WidgetChrome(kind: kind) {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .clock: ClockTile(wide: wide, tile: tile)
        case .progress: ProgressTile(wide: wide, tile: tile)
        case .shelf: ShelfTile(wide: wide, tile: tile)
        case .notes: NotesTile(wide: wide, tile: tile)
        case .pomodoro: PomodoroTile(wide: wide, tile: tile)
        case .systemStats: SystemStatsTile(wide: wide, tile: tile)
        case .clipboard: ClipboardTile(wide: wide, tile: tile)
        case .nowPlaying: NowPlayingTile(wide: wide, tile: tile)
        case .calendar: CalendarTile(wide: wide, tile: tile)
        case .reminders: RemindersTile(wide: wide, tile: tile)
        case .toggles: TogglesTile(wide: wide, tile: tile)
        case .audio: AudioTile(wide: wide, tile: tile)
        case .water: WaterTile(wide: wide, tile: tile)
        case .colorPicker: ColorPickerTile(wide: wide, tile: tile)
        case .converter: ConverterTile(wide: wide, tile: tile)
        case .emoji: EmojiTile(wide: wide, tile: tile)
        case .downloads: DownloadsTile(wide: wide, tile: tile)
        case .search: SearchTile(wide: wide, tile: tile)
        case .weather: WeatherTile(wide: wide, tile: tile)
        case .screenshots: ScreenshotsTile(wide: wide, tile: tile)
        case .voiceMemo: VoiceMemoTile(wide: wide, tile: tile)
        case .bookmarks: BookmarksTile(wide: wide, tile: tile)
        case .currency: CurrencyTile(wide: wide, tile: tile)
        case .calculator: CalculatorTile(wide: wide, tile: tile)
        case .bluetooth: BluetoothTile(wide: wide, tile: tile)
        }
    }
}

/// The popover opened by clicking a widget tile.
struct WidgetDetailView: View {
    let kind: WidgetKind

    var body: some View {
        Group {
            switch kind {
            case .clock: ClockDetail()
            case .progress: ProgressDetail()
            case .shelf: ShelfDetail()
            case .notes: NotesDetail()
            case .pomodoro: PomodoroDetail()
            case .systemStats: SystemStatsDetail()
            case .clipboard: ClipboardDetail()
            case .nowPlaying: NowPlayingDetail()
            case .calendar: CalendarDetail()
            case .reminders: RemindersDetail()
            case .toggles: TogglesDetail()
            case .audio: AudioDetail()
            case .water: WaterDetail()
            case .colorPicker: ColorPickerDetail()
            case .converter: ConverterDetail()
            case .emoji: EmojiDetail()
            case .downloads: DownloadsDetail()
            case .search: SearchDetail()
            case .weather: WeatherDetail()
            case .screenshots: ScreenshotsDetail()
            case .voiceMemo: VoiceMemoDetail()
            case .bookmarks: BookmarksDetail()
            case .currency: CurrencyDetail()
            case .calculator: CalculatorDetail()
            case .bluetooth: BluetoothDetail()
            }
        }
    }
}

struct GenericTile: View {
    let kind: WidgetKind
    let wide: Bool
    let tile: CGFloat

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: kind.symbol)
                .font(.system(size: tile * 0.36, weight: .semibold))
            if wide {
                Text(kind.title).font(.system(size: 9, weight: .medium)).lineLimit(1)
            }
        }
    }
}

struct GenericDetail: View {
    let kind: WidgetKind

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: kind)
            Spacer()
        }
        .padding(16)
    }
}

/// Starts background services that should run even when no popover is open.
@MainActor
enum WidgetServices {
    static func startAll() {
        _ = SystemStats.shared
        _ = PomodoroTimer.shared
        _ = ShelfStore.shared
        startExtra()
    }
}
