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
        case .developer: return "chevron.left.forwardslash.chevron.right"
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
        case .clock, .progress, .calendar: return .time
        case .reminders, .pomodoro, .notes, .water: return .productivity
        case .systemStats, .toggles, .audio, .bluetooth: return .system
        case .nowPlaying, .voiceMemo, .screenshots: return .media
        case .clipboard, .shelf, .downloads, .bookmarks, .search: return .files
        case .colorPicker, .converter, .emoji, .calculator: return .utilities
        case .weather, .currency: return .info
        default: return extraMeta?.gallery ?? .utilities
        }
    }

    /// Tiles the wide variant spans (small = 1, medium = 2).
    var wideSpan: Int {
        switch self {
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

    /// Accent used sparingly on the dark tiles (rings, highlights, one key number).
    var accent: Color {
        switch self {
        case .clock, .progress: return Color(red: 1.0, green: 0.62, blue: 0.22)
        case .calendar, .reminders: return Color(red: 1.0, green: 0.33, blue: 0.33)
        case .pomodoro: return Color(red: 1.0, green: 0.42, blue: 0.30)
        case .water: return Color(red: 0.30, green: 0.72, blue: 1.0)
        case .weather: return Color(red: 0.40, green: 0.75, blue: 1.0)
        case .systemStats: return Color(red: 0.35, green: 0.62, blue: 1.0)
        case .toggles, .audio: return Color(red: 0.30, green: 0.55, blue: 1.0)
        case .bluetooth: return Color(red: 0.30, green: 0.85, blue: 0.45)
        case .nowPlaying: return Color(red: 1.0, green: 0.30, blue: 0.45)
        case .voiceMemo: return Color(red: 1.0, green: 0.27, blue: 0.27)
        case .screenshots: return Color(red: 0.62, green: 0.50, blue: 1.0)
        case .clipboard, .shelf, .downloads, .search: return Color(red: 0.35, green: 0.80, blue: 0.78)
        case .bookmarks: return Color(red: 1.0, green: 0.78, blue: 0.25)
        case .notes: return Color(red: 1.0, green: 0.84, blue: 0.30)
        case .colorPicker, .emoji: return Color(red: 0.85, green: 0.50, blue: 1.0)
        case .converter, .calculator: return Color(red: 1.0, green: 0.62, blue: 0.22)
        case .currency: return Color(red: 0.35, green: 0.85, blue: 0.50)
        default: return extraMeta?.accent ?? Color(red: 0.85, green: 0.50, blue: 1.0)
        }
    }

    /// Looks the user can pick from the context menu. Empty for widgets with one look.
    var styleOptions: [WidgetStyleOption] {
        switch self {
        case .clock:
            return [WidgetStyleOption(id: "digital", title: "Digital"),
                    WidgetStyleOption(id: "analog", title: "Analog"),
                    WidgetStyleOption(id: "flip", title: "Flip")]
        case .weather:
            return [WidgetStyleOption(id: "hourly", title: "Hourly Forecast"),
                    WidgetStyleOption(id: "sun", title: "Sunrise & Sunset")]
        case .calendar:
            return [WidgetStyleOption(id: "next", title: "Next Event"),
                    WidgetStyleOption(id: "week", title: "Week Strip")]
        case .progress:
            return [WidgetStyleOption(id: "day", title: "Day"),
                    WidgetStyleOption(id: "month", title: "Month"),
                    WidgetStyleOption(id: "year", title: "Year")]
        default:
            return []
        }
    }

    /// Short line shown in the gallery.
    var blurb: String {
        switch self {
        case .clock: return "Digital, analog or flip clock, plus world clocks"
        case .weather: return "Now, hourly strip, sun arc or five-day forecast"
        case .systemStats: return "CPU ring, live sparklines, full stats row"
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
        case .water: return "Glasses today, reminders, weekly bars"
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
        default: return extraMeta?.blurb ?? ""
        }
    }

    /// Words the gallery search also matches.
    var searchText: String {
        "\(title) \(galleryCategory.rawValue) \(blurb) \(rawValue)".lowercased()
    }
}
