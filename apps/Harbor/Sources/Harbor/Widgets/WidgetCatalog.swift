import SwiftUI

/// v1.2: size variants. Each one has its own layout, not a stretched copy of the small tile.
enum WidgetSize: String, Codable, CaseIterable, Identifiable {
    case small, medium, wide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .wide: return "Wide"
        }
    }
}

/// v1.2: what widget tiles are drawn on.
enum TileSurfaceStyle: String, Codable, CaseIterable, Identifiable {
    case dark, glass, colorful

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark: return "Dark"
        case .glass: return "Glass (macOS 26)"
        case .colorful: return "Colourful (v1.1)"
        }
    }
}

/// v1.2: categories used by the widget gallery.
enum WidgetCategory: String, CaseIterable, Identifiable {
    case time = "Time"
    case productivity = "Productivity"
    case system = "System"
    case media = "Media"
    case files = "Files"
    case utilities = "Utilities"
    case info = "Weather & Info"
    case health = "Focus & Health"
    case developer = "Developer"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .time: return "clock"
        case .productivity: return "checkmark.circle"
        case .system: return "cpu"
        case .media: return "play.circle"
        case .files: return "folder"
        case .utilities: return "wrench.and.screwdriver"
        case .info: return "cloud.sun"
        case .health: return "heart"
        case .developer: return "hammer"
        }
    }
}

/// A named look a widget can switch between (clock face, progress period…).
struct WidgetStyleOption: Identifiable, Hashable {
    let id: String
    let title: String
}

extension WidgetKind {
    var galleryCategory: WidgetCategory {
        switch self {
        case .clock, .progress, .calendar, .stopwatch: return .time
        case .reminders, .pomodoro, .notes, .water: return .productivity
        case .systemStats, .toggles, .audio, .bluetooth: return .system
        case .nowPlaying, .voiceMemo, .screenshots: return .media
        case .clipboard, .shelf, .downloads, .bookmarks, .search: return .files
        case .colorPicker, .converter, .emoji, .calculator: return .utilities
        case .weather, .currency, .stocks: return .info
        case .github: return .developer
        default: return extraMeta?.gallery ?? .utilities
        }
    }

    /// Tiles the wide variant spans (small = 1, medium = 2).
    var wideSpan: Int {
        switch self {
        case .github: return 4
        case .clock, .weather, .calendar, .clipboard, .emoji, .screenshots, .toggles, .reminders, .systemStats: return 4
        default: return 3
        }
    }

    func span(for size: WidgetSize) -> Int {
        switch size {
        case .small: return 1
        case .medium: return 2
        case .wide: return wideSpan
        }
    }

    var defaultSize: WidgetSize { defaultWide ? .medium : .small }

    /// Accent used sparingly on Dark Glass (rings, highlights, one key number). All from the
    /// v1.3 tokens: the spec's water / ok / warn / danger set first, then the extra hues.
    var accent: Color {
        switch self {
        case .water: return HarborTheme.accentWater
        case .weather, .systemStats, .audio: return HarborTheme.accentWater
        case .bluetooth, .currency, .stocks: return HarborTheme.accentOK
        case .clock, .progress, .converter, .calculator, .stopwatch: return HarborTheme.accentWarn
        case .calendar, .reminders, .pomodoro, .voiceMemo: return HarborTheme.accentDanger
        case .toggles: return HarborTheme.Hue.blue
        case .nowPlaying: return HarborTheme.Hue.pink
        case .screenshots, .colorPicker, .emoji: return HarborTheme.Hue.violet
        case .clipboard, .shelf, .downloads, .search: return HarborTheme.Hue.teal
        case .bookmarks, .notes: return HarborTheme.Hue.yellow
        case .github: return HarborTheme.Hue.indigo
        default: return extraMeta?.accent ?? HarborTheme.Hue.violet
        }
    }

    /// Looks the user can pick from the context menu. Empty for widgets with one look.
    var styleOptions: [WidgetStyleOption] {
        switch self {
        case .clock:
            return [WidgetStyleOption(id: "analog", title: "Analog"),
                    WidgetStyleOption(id: "digital", title: "Digital"),
                    WidgetStyleOption(id: "flip", title: "Flip"),
                    WidgetStyleOption(id: "stacked", title: "Stacked"),
                    WidgetStyleOption(id: "words", title: "In Words")]
        case .weather:
            return [WidgetStyleOption(id: "now", title: "Now"),
                    WidgetStyleOption(id: "hourly", title: "Hourly Forecast"),
                    WidgetStyleOption(id: "sun", title: "Sunrise & Sunset"),
                    WidgetStyleOption(id: "days", title: "Next Days")]
        case .calendar:
            return [WidgetStyleOption(id: "next", title: "Next Event"),
                    WidgetStyleOption(id: "week", title: "Week Strip"),
                    WidgetStyleOption(id: "month", title: "Month"),
                    WidgetStyleOption(id: "page", title: "Page")]
        case .pomodoro:
            return [WidgetStyleOption(id: "tomato", title: "Tomato"),
                    WidgetStyleOption(id: "ring", title: "Ring"),
                    WidgetStyleOption(id: "fill", title: "Fill")]
        case .nowPlaying:
            return [WidgetStyleOption(id: "player", title: "Player"),
                    WidgetStyleOption(id: "cover", title: "Cover"),
                    WidgetStyleOption(id: "record", title: "Record")]
        case .notes:
            return [WidgetStyleOption(id: "plain", title: "Plain"),
                    WidgetStyleOption(id: "paper", title: "Paper")]
        case .battery:
            return [WidgetStyleOption(id: "gauge", title: "Gauge"),
                    WidgetStyleOption(id: "cells", title: "Cells"),
                    WidgetStyleOption(id: "fill", title: "Fill"),
                    WidgetStyleOption(id: "dial", title: "Dial")]
        case .cpu, .memory, .disk:
            return [WidgetStyleOption(id: "gauge", title: "Gauge"),
                    WidgetStyleOption(id: "cells", title: "Cells"),
                    WidgetStyleOption(id: "fill", title: "Fill"),
                    WidgetStyleOption(id: "dial", title: "Dial")]
        case .timer, .fasting, .caffeine, .habits, .eyeRest:
            return [WidgetStyleOption(id: "picture", title: "Picture"),
                    WidgetStyleOption(id: "big", title: "Big Number"),
                    WidgetStyleOption(id: "fill", title: "Fill"),
                    WidgetStyleOption(id: "dial", title: "Dial")]
        case .countdown, .dateInfo, .journal, .expenses, .drives, .macInfo, .timeTracker, .alarm, .sleepCalc:
            return [WidgetStyleOption(id: "picture", title: "Picture"),
                    WidgetStyleOption(id: "big", title: "Big Number")]
        case .water:
            return [WidgetStyleOption(id: "wave", title: "Wave"),
                    WidgetStyleOption(id: "glasses", title: "Glasses")]
        case .moonPhase:
            return [WidgetStyleOption(id: "tonight", title: "Tonight"),
                    WidgetStyleOption(id: "nights", title: "Nights Around")]
        case .quote:
            return [WidgetStyleOption(id: "plain", title: "Plain"),
                    WidgetStyleOption(id: "book", title: "Book")]
        case .progress:
            return [WidgetStyleOption(id: "day", title: "Day"),
                    WidgetStyleOption(id: "month", title: "Month"),
                    WidgetStyleOption(id: "year", title: "Year")]
        case .systemStats:
            return [WidgetStyleOption(id: "overview", title: "Overview"),
                    WidgetStyleOption(id: "cpu", title: "CPU"),
                    WidgetStyleOption(id: "ram", title: "RAM"),
                    WidgetStyleOption(id: "storage", title: "Storage"),
                    WidgetStyleOption(id: "battery", title: "Battery"),
                    WidgetStyleOption(id: "network", title: "Network"),
                    WidgetStyleOption(id: "columns", title: "Columns")]
        case .github:
            return [WidgetStyleOption(id: "contributions", title: "Contributions"),
                    WidgetStyleOption(id: "pulls", title: "Pull Requests"),
                    WidgetStyleOption(id: "notifications", title: "Notifications")]
        default:
            return []
        }
    }

    /// v1.12: the styles that change the widget at this size. Sizes with a single drawing offer none.
    func styleOptions(for size: WidgetSize) -> [WidgetStyleOption] {
        let own = ownStyles(for: size), made = MadeStyles.options(self, size)
        guard !made.isEmpty else { return own }
        // Something to go back to, where the widget has a single drawing of its own.
        return (own.isEmpty ? [WidgetStyleOption(id: "standard", title: "Standard")] : own) + made
    }

    /// v1.20: every style, with the ones made to order.
    var allStyleOptions: [WidgetStyleOption] { styleOptions + MadeStyles.options(self, nil) }

    private func ownStyles(for size: WidgetSize) -> [WidgetStyleOption] {
        func only(_ ids: String...) -> [WidgetStyleOption] { styleOptions.filter { ids.contains($0.id) } }
        switch (self, size) {
        case (.clock, .wide), (.calendar, .wide), (.pomodoro, .wide), (.progress, .wide), (.systemStats, .wide): return []
        case (.weather, .small), (.weather, .wide), (.notes, .small), (.moonPhase, .small), (.quote, .small): return []
        case (.battery, .wide), (.cpu, .wide), (.memory, .wide), (.disk, .wide), (.water, .wide), (.moonPhase, .wide), (.quote, .wide): return []
        case (_, .wide) where styleOptions.contains(where: { $0.id == "big" }): return []
        case (.calendar, .small): return only("next", "page")
        case (.nowPlaying, .small): return only("player", "record")
        default: return styleOptions
        }
    }

    /// The style a menu ticks: the one chosen, or the first when that one does nothing at this size.
    /// `look` is the name of the dock's look, whose own suggestion counts while nothing is chosen.
    func styleInUse(_ chosen: String, size: WidgetSize, look: String? = nil) -> String {
        let options = styleOptions(for: size)
        let style = chosen.isEmpty ? Look.style(look, self, size) : chosen
        return options.contains { $0.id == style } ? style : (options.first?.id ?? "")
    }

    /// Short line shown in the gallery.
    var blurb: String {
        switch self {
        case .clock: return "Digital, analog or flip clock, plus world clocks"
        case .weather: return "Now, hourly strip, sun arc or five-day forecast"
        case .systemStats: return "Rings for CPU, RAM, storage and battery; CPU and network sparklines"
        case .nowPlaying: return "Artwork and controls for Music and Spotify"
        case .calendar: return "Today, next meeting with Join, week, agenda"
        case .reminders: return "Count, top reminders, check them off"
        case .pomodoro: return "Focus timer with a progress ring"
        case .clipboard: return "Latest clips, click to copy again"
        case .shelf: return "Park files, drag them out later"
        case .notes: return "Quick notes at a glance"
        case .toggles: return "Dark Mode, Keep Awake and more as round buttons"
        case .audio: return "Volume, mute and output device"
        case .progress: return "Day, month and year as dot grids"
        case .water: return "A glass that fills as you drink; click to log"
        case .colorPicker: return "Pick from the screen, recent swatches"
        case .converter: return "Length, weight, temperature and more"
        case .emoji: return "Recent emoji, click to copy"
        case .downloads: return "Latest downloads with icons"
        case .search: return "Spotlight-style search for apps and files"
        case .screenshots: return "Latest captures as thumbnails"
        case .voiceMemo: return "Record with a live waveform"
        case .bookmarks: return "Pinned bookmarks from Dogear"
        case .currency: return "Exchange rates, offline after first load"
        case .calculator: return "Last result and history"
        case .bluetooth: return "Battery rings for AirPods, mouse, keyboard"
        case .stopwatch: return "Start, lap and reset; keeps running while LagoonDock is open"
        case .stocks: return "Your watchlist with sparklines (prices entered by hand)"
        case .github: return "Contribution grid, streak, pull requests to review and notifications"
        default: return extraMeta?.blurb ?? ""
        }
    }

    /// Words the gallery search also matches.
    var searchText: String {
        "\(title) \(galleryCategory.rawValue) \(blurb) \(rawValue)".lowercased()
    }
}
