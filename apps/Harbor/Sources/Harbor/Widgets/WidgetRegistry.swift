import SwiftUI

/// The glanceable tile shown inside a dock (v1.2: dark, data-dense, with size variants).
struct WidgetTile: View {
    let kind: WidgetKind
    let size: WidgetSize
    let style: String
    let tile: CGFloat
    let vertical: Bool
    var itemID: UUID? = nil
    var isPreview = false
    /// v1.3: position among the dock's widgets, the per-item background switch, and a
    /// fixed theme for the previews in Settings.
    var slot = 0
    var framed = true
    var themeOverride: HarborThemeID? = nil
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var made = MadeStyles.shared
    @Environment(\.dockLook) private var look

    init(kind: WidgetKind, size: WidgetSize, style: String = "", tile: CGFloat, vertical: Bool = false,
         itemID: UUID? = nil, isPreview: Bool = false, slot: Int = 0, framed: Bool = true,
         themeOverride: HarborThemeID? = nil) {
        self.slot = slot
        self.framed = framed
        self.themeOverride = themeOverride
        self.kind = kind
        self.size = size
        self.style = style
        self.tile = tile
        self.vertical = vertical
        self.itemID = itemID
        self.isPreview = isPreview
    }

    /// The usual call from a dock: everything comes from the item.
    init(item: DockItem, tile: CGFloat, vertical: Bool, slot: Int = 0) {
        self.init(kind: item.widget, size: item.widgetSize, style: item.widgetStyle, tile: tile,
                  vertical: vertical, itemID: item.id, slot: slot, framed: item.framed)
    }

    /// v1.1 call shape, kept so older call sites still compile.
    init(kind: WidgetKind, wide: Bool, tile: CGFloat, vertical: Bool) {
        self.init(kind: kind, size: wide ? .medium : .small, tile: tile, vertical: vertical)
    }

    var body: some View {
        // Vertical docks give a widget a tall slot, so they always use the small layout.
        let ctx = TileContext(kind: kind, size: vertical ? .small : size, tile: tile,
                              style: style.isEmpty ? Look.style(look.worn, kind, vertical ? .small : size) : style,
                              theme: themeOverride ?? store.state.widgets.theme, slot: slot, framed: framed,
                              itemID: itemID, isPreview: isPreview, look: look)
        TileChrome(ctx: ctx) {
            if let drawing = made.drawing(ctx.style, kind, ctx.size) {
                MadeTile(ctx: ctx, drawing: drawing) { content(ctx) }
            } else {
                content(ctx)
            }
        }
    }

    @ViewBuilder
    private func content(_ ctx: TileContext) -> some View {
        switch kind {
        case .clock: ClockTile(ctx: ctx)
        case .progress: ProgressTile(ctx: ctx)
        case .shelf: ShelfTile(ctx: ctx)
        case .notes: NotesTile(ctx: ctx)
        case .pomodoro: PomodoroTile(ctx: ctx)
        case .systemStats: SystemStatsTile(ctx: ctx)
        case .clipboard: ClipboardTile(ctx: ctx)
        case .nowPlaying: NowPlayingTile(ctx: ctx)
        case .calendar: CalendarTile(ctx: ctx)
        case .reminders: RemindersTile(ctx: ctx)
        case .toggles: TogglesTile(ctx: ctx)
        case .audio: AudioTile(ctx: ctx)
        case .water: WaterTile(ctx: ctx)
        case .colorPicker: ColorPickerTile(ctx: ctx)
        case .converter: ConverterTile(ctx: ctx)
        case .emoji: EmojiTile(ctx: ctx)
        case .downloads: DownloadsTile(ctx: ctx)
        case .search: SearchTile(ctx: ctx)
        case .weather: WeatherTile(ctx: ctx)
        case .screenshots: ScreenshotsTile(ctx: ctx)
        case .voiceMemo: VoiceMemoTile(ctx: ctx)
        case .bookmarks: BookmarksTile(ctx: ctx)
        case .currency: CurrencyTile(ctx: ctx)
        case .calculator: CalculatorTile(ctx: ctx)
        case .bluetooth: BluetoothTile(ctx: ctx)
        case .stopwatch: StopwatchTile(ctx: ctx)
        case .stocks: StocksTile(ctx: ctx)
        case .github: GitHubTile(ctx: ctx)
        default: ExtraWidgetTile(ctx: ctx)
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
            case .stopwatch: StopwatchDetail()
            case .stocks: StocksDetail()
            case .github: GitHubDetail()
            default: ExtraWidgetDetail(kind: kind)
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
            WidgetArt(kind: kind, side: tile * 0.6)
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
        _ = MadeStyles.shared
        _ = SystemStats.shared
        _ = PomodoroTimer.shared
        _ = ShelfStore.shared
        startExtra()
    }
}
