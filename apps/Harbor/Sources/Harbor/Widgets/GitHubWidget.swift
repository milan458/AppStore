import AppKit
import SwiftUI

// v1.4 GitHub widget: tiles, and the pieces the tiles and the panel share.

// MARK: - Colours

enum GitHubPalette {
    /// Five colours: empty, then four intensity steps of `tint`.
    static func levels(tint: Color, track: Color) -> [Color] {
        [track, tint.opacity(0.36), tint.opacity(0.56), tint.opacity(0.78), tint]
    }

    /// The optional "GitHub green" ramp (Customize…), in a dark and a light variant.
    static func green(track: Color, onLight: Bool) -> [Color] {
        if onLight {
            return [track, HarborTheme.rgb(0x9B, 0xE9, 0xA8), HarborTheme.rgb(0x40, 0xC4, 0x63),
                    HarborTheme.rgb(0x30, 0xA1, 0x4E), HarborTheme.rgb(0x21, 0x6E, 0x39)]
        }
        return [track, HarborTheme.rgb(0x0E, 0x44, 0x29), HarborTheme.rgb(0x00, 0x6D, 0x32),
                HarborTheme.rgb(0x26, 0xA6, 0x41), HarborTheme.rgb(0x39, 0xD3, 0x53)]
    }

    /// Accent for the panel, which sits on the theme's panel colour rather than on a tile.
    static func panelTint(_ theme: HarborThemeID) -> Color {
        switch theme {
        case .darkGlass, .smokedGlass, .colorful: return WidgetKind.github.accent
        case .contrast: return HarborTheme.rgb(0xCF, 0x3A, 0x1A)
        case .frostedBlue: return HarborTheme.rgb(0x1F, 0x54, 0xC4)
        case .clearGlass: return HarborTheme.rgb(0x1B, 0x25, 0x30)
        }
    }
}

enum GitHubFormat {
    /// "5m", "3h", "2d", "6w"
    static func age(_ date: Date) -> String {
        guard date > Date.distantPast else { return "" }
        let seconds = max(0, Date().timeIntervalSince(date))
        if seconds < 3600 { return "\(max(1, Int(seconds / 60)))m" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h" }
        if seconds < 86400 * 14 { return "\(Int(seconds / 86400))d" }
        return "\(Int(seconds / (86400 * 7)))w"
    }

    static func count(_ value: Int, more: Bool = false) -> String {
        if value > 999 { return "999+" }
        return more ? "\(value)+" : "\(value)"
    }
}

@MainActor
enum GitHubActions {
    static func open(_ url: URL?) {
        guard let url = url else { return }
        PopoverController.shared.close()
        NSWorkspace.shared.open(url)
    }

    /// Settings › Widgets with the GitHub section first.
    static func showAccount() {
        PopoverController.shared.close()
        AppDelegate.shared?.settingsModel.widgetsFocus = "github"
        AppDelegate.shared?.showSettings(section: .widgets, dockID: nil)
    }
}

// MARK: - Contribution grid

/// Weeks as columns, Sunday at the top, coloured by level (0–4).
struct ContributionGrid: View {
    let weeks: [[GitHubDay]]
    /// Five colours, index = level.
    let colors: [Color]
    var maxWeeks: Int = 16

    var body: some View {
        let shown = Array(weeks.suffix(max(1, maxWeeks)))
        let palette = colors
        return Canvas { context, size in
            let columns = max(1, shown.count)
            guard palette.count >= 5, size.width > 0, size.height > 0 else { return }
            let cell = min(size.width / CGFloat(columns), size.height / 7)
            let gap = max(0.6, cell * 0.16)
            let side = max(1, cell - gap)
            let originY = (size.height - cell * 7) / 2
            for (column, week) in shown.enumerated() {
                for day in week {
                    let row = max(0, min(6, day.weekday))
                    let rect = CGRect(x: CGFloat(column) * cell + gap / 2,
                                      y: originY + CGFloat(row) * cell + gap / 2,
                                      width: side, height: side)
                    let level = max(0, min(4, day.level))
                    context.fill(Path(roundedRect: rect, cornerRadius: side * 0.28), with: .color(palette[level]))
                }
            }
        }
    }
}

// MARK: - Tile

struct GitHubTile: View {
    let ctx: TileContext
    @ObservedObject private var service = GitHubService.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        let showSample = ctx.isPreview && !service.isConfigured
        let data: GitHubSnapshot? = showSample ? GitHubSnapshot.sample : service.snapshot
        Group {
            if !showSample && !service.isConfigured {
                message(ctx.size == .small ? "Connect" : "Click to connect", tint: ctx.accent)
            } else if !showSample && service.status == .badToken {
                message("Token invalid", symbol: "exclamationmark.triangle.fill", tint: ctx.ink.danger)
            } else if let data = data {
                content(data)
                    .overlay(alignment: .topTrailing) {
                        if !showSample, let problem = service.shortProblem {
                            Circle().fill(ctx.ink.warn)
                                .frame(width: max(4, ctx.tile * 0.08), height: max(4, ctx.tile * 0.08))
                                .help(problem)
                        }
                    }
            } else {
                message(service.shortProblem ?? "Loading…", tint: ctx.ink.secondary)
            }
        }
        .onAppear {
            if !ctx.isPreview { service.refreshIfStale(after: GitHubService.interval) }
        }
    }

    private func message(_ text: String, symbol: String? = nil, tint: Color) -> some View {
        VStack(spacing: 2) {
            if let symbol = symbol {
                Image(systemName: symbol).font(ctx.symbol(0.24)).foregroundStyle(tint)
            } else {
                HarborIcon(kind: .github, side: ctx.tile * 0.34).foregroundStyle(tint)
            }
            Text(text).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.6)
        }
        .tileFill()
    }

    private var colors: [Color] {
        if store.state.widgets.githubGreen {
            return GitHubPalette.green(track: ctx.ink.track, onLight: ctx.ink.isLight)
        }
        return GitHubPalette.levels(tint: ctx.accent, track: ctx.ink.track)
    }

    @ViewBuilder
    private func content(_ data: GitHubSnapshot) -> some View {
        switch ctx.resolvedStyle {
        case "pulls":
            if data.authenticated { pulls(data) } else { needsToken }
        case "notifications":
            if data.authenticated { notifications(data) } else { needsToken }
        default:
            contributions(data)
        }
    }

    private var needsToken: some View {
        message(ctx.size == .small ? "Needs token" : "Needs a token", symbol: "key.fill", tint: ctx.ink.secondary)
    }

    // MARK: Contributions

    @ViewBuilder
    private func contributions(_ data: GitHubSnapshot) -> some View {
        let palette = colors
        switch ctx.size {
        case .small:
            // Metric: today's count. Label: "today". Visual: the last seven days.
            VStack(spacing: 1) {
                Text(GitHubFormat.count(data.today)).font(ctx.number(0.34)).lineLimit(1).minimumScaleFactor(0.6)
                Text("today").font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                HStack(spacing: max(1.5, ctx.tile * 0.03)) {
                    ForEach(Array(data.lastSevenDays.enumerated()), id: \.offset) { pair in
                        Circle().fill(palette[max(0, min(4, pair.element.level))])
                    }
                }
                .frame(height: max(4, ctx.tile * 0.09))
            }
            .tileFill()
        case .medium:
            // Metric: the streak. Label: "day streak". Visual: about 16 weeks.
            VStack(alignment: .leading, spacing: max(1, ctx.tile * 0.03)) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(data.currentStreak)").font(ctx.number(0.2)).foregroundStyle(ctx.accent)
                    Text(data.authenticated ? "day streak" : "day streak · public")
                        .font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                ContributionGrid(weeks: data.weeks, colors: palette, maxWeeks: 16)
            }
            .tileFill(.leading)
        case .wide:
            // About 26 weeks, plus three counts.
            HStack(spacing: ctx.pad * 0.8) {
                ContributionGrid(weeks: data.weeks, colors: palette, maxWeeks: 26)
                VStack(alignment: .leading, spacing: 0) {
                    if data.authenticated {
                        countRow(GitHubFormat.count(data.reviewCount), "To review")
                        countRow(GitHubFormat.count(data.myPRCount), "My PRs")
                        countRow(data.notificationsAvailable ? GitHubFormat.count(data.notifications, more: data.notificationsMore) : "–", "Notifs")
                    } else {
                        countRow(GitHubFormat.count(data.today), "Today")
                        countRow(GitHubFormat.count(data.thisWeek), "Week")
                        countRow(GitHubFormat.count(data.currentStreak), "Streak")
                    }
                }
                .frame(width: ctx.tile * 1.3, alignment: .leading)
            }
            .tileFill(.leading)
        }
    }

    private func countRow(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(ctx.number(0.19)).lineLimit(1)
            Text(label).font(ctx.text(0.135, .semibold)).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: Pull requests

    private func ciColor(_ state: String) -> Color {
        switch state {
        case "success": return ctx.ink.ok
        case "failure": return ctx.ink.danger
        case "pending": return ctx.ink.warn
        default: return ctx.ink.track
        }
    }

    @ViewBuilder
    private func pulls(_ data: GitHubSnapshot) -> some View {
        switch ctx.size {
        case .small:
            VStack(spacing: 0) {
                Image(systemName: "arrow.triangle.pull").font(ctx.symbol(0.18)).foregroundStyle(ctx.accent)
                Text(GitHubFormat.count(data.reviewCount)).font(ctx.number(0.3)).lineLimit(1).minimumScaleFactor(0.6)
                Text("to review").font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .tileFill()
        case .medium:
            HStack(spacing: ctx.pad) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(GitHubFormat.count(data.reviewCount)).font(ctx.number(0.36)).foregroundStyle(ctx.accent).lineLimit(1)
                    Text("to review").font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    if data.reviewItems.isEmpty {
                        Text("All clear").font(ctx.caption).foregroundStyle(ctx.ink.tertiary)
                    }
                    ForEach(data.reviewItems.prefix(2)) { item in
                        HStack(spacing: 3) {
                            Circle().fill(ciColor(item.ci)).frame(width: max(4, ctx.tile * 0.08), height: max(4, ctx.tile * 0.08))
                            Text(item.title).font(ctx.text(0.14, .medium)).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .tileFill(.leading)
        case .wide:
            HStack(spacing: 0) {
                stat("To review", GitHubFormat.count(data.reviewCount), accent: true)
                TileDivider()
                stat("My PRs", GitHubFormat.count(data.myPRCount), accent: false)
                TileDivider()
                stat("Issues", GitHubFormat.count(data.issueCount), accent: false)
            }
            .tileFill()
        }
    }

    private func stat(_ label: String, _ value: String, accent: Bool) -> some View {
        StatBlock(label: label, value: value, ctx: ctx, valueScale: 0.3, tint: accent ? ctx.accent : nil, alignment: .center)
            .frame(maxWidth: .infinity)
    }

    // MARK: Notifications

    @ViewBuilder
    private func notifications(_ data: GitHubSnapshot) -> some View {
        let value = data.notificationsAvailable ? GitHubFormat.count(data.notifications, more: data.notificationsMore) : "–"
        let label = data.notificationsAvailable ? "unread" : "classic token"
        switch ctx.size {
        case .small:
            VStack(spacing: 0) {
                Image(systemName: data.notifications > 0 ? "bell.badge.fill" : "bell.fill").font(ctx.symbol(0.18)).foregroundStyle(ctx.accent)
                Text(value).font(ctx.number(0.3)).lineLimit(1).minimumScaleFactor(0.6)
                Text(label).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.6)
            }
            .tileFill()
        case .medium:
            HStack(spacing: ctx.pad) {
                Image(systemName: data.notifications > 0 ? "bell.badge.fill" : "bell.fill")
                    .font(ctx.symbol(0.34)).foregroundStyle(ctx.accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text(value).font(ctx.number(0.36)).lineLimit(1)
                    Text(label).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .tileFill(.leading)
        case .wide:
            HStack(spacing: 0) {
                stat(data.notificationsAvailable ? "Unread" : "Notifs", value, accent: true)
                TileDivider()
                stat("To review", GitHubFormat.count(data.reviewCount), accent: false)
                TileDivider()
                stat("My PRs", GitHubFormat.count(data.myPRCount), accent: false)
            }
            .tileFill()
        }
    }
}
