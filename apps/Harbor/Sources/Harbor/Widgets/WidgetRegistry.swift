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
        default: GenericTile(kind: kind, wide: wide, tile: tile)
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
            default: GenericDetail(kind: kind)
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
