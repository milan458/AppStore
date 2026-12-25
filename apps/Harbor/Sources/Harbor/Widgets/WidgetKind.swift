import Foundation
import CoreGraphics

enum WidgetKind: String, Codable, CaseIterable, Identifiable {
    case clock
    case weather
    case systemStats
    case nowPlaying
    case calendar
    case reminders
    case pomodoro
    case clipboard
    case shelf
    case notes
    case toggles
    case audio
    case progress
    case water
    case colorPicker
    case converter
    case emoji
    case downloads
    case search
    // v1.1
    case screenshots
    case voiceMemo
    case bookmarks
    case currency
    case calculator
    case bluetooth
    // v1.3
    case stopwatch
    case stocks
    // v1.4
    case github
    // v1.5
    case timer, countdown, monthCalendar, moonPhase, dateInfo
    case cpu, memory, disk, network, battery, ipAddress, runningApps, keepAwake
    case breathing, eyeRest, habits, counter, todo, quote, metronome
    case password, qrCode, textTools, random, lorem
    case timestamp, hash, jsonFormat, numberBase, encoder
    case timeTracker, alarm, dateCalc, meetingPlanner, snippets, goals, journal, flashcards, expenses, drives, macInfo
    case processes, photoFrame, ambient, recentFiles, folderPeek, quickLinks, mood, sleepCalc, fasting, intervals, caffeine
    case tipSplit, loan, decider, aspectRatio, contrast, gradient, regex, jwt, httpStatus, unicode
    // v1.6
    case quickAdd
    // v1.17
    case agents

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clock: return "Clock & World Time"
        case .weather: return "Weather"
        case .systemStats: return "System Stats"
        case .nowPlaying: return "Now Playing"
        case .calendar: return "Calendar"
        case .reminders: return "Reminders"
        case .pomodoro: return "Pomodoro"
        case .clipboard: return "Clipboard History"
        case .shelf: return "File Shelf"
        case .notes: return "Notes"
        case .toggles: return "Quick Toggles"
        case .audio: return "Sound"
        case .progress: return "Day & Year Progress"
        case .water: return "Drink Water"
        case .colorPicker: return "Color Picker"
        case .converter: return "Unit Converter"
        case .emoji: return "Emoji"
        case .downloads: return "Recent Downloads"
        case .search: return "Search"
        case .screenshots: return "Screenshots"
        case .voiceMemo: return "Voice Memo"
        case .bookmarks: return "Bookmarks"
        case .currency: return "Currency"
        case .calculator: return "Calculator"
        case .bluetooth: return "Bluetooth Battery"
        case .stopwatch: return "Stopwatch"
        case .stocks: return "Stocks"
        case .github: return "GitHub"
        default: return extraMeta?.title ?? rawValue
        }
    }

    var symbol: String {
        switch self {
        case .clock: return "clock"
        case .weather: return "cloud.sun"
        case .systemStats: return "cpu"
        case .nowPlaying: return "music.note"
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .pomodoro: return "timer"
        case .clipboard: return "doc.on.clipboard"
        case .shelf: return "tray.full"
        case .notes: return "note.text"
        case .toggles: return "switch.2"
        case .audio: return "speaker.wave.2"
        case .progress: return "chart.bar.fill"
        case .water: return "drop.fill"
        case .colorPicker: return "eyedropper"
        case .converter: return "arrow.left.arrow.right"
        case .emoji: return "face.smiling"
        case .downloads: return "arrow.down.circle"
        case .search: return "magnifyingglass"
        case .screenshots: return "camera.viewfinder"
        case .voiceMemo: return "mic.fill"
        case .bookmarks: return "bookmark.fill"
        case .currency: return "banknote"
        case .calculator: return "plus.forwardslash.minus"
        case .bluetooth: return "battery.75"
        case .stopwatch: return "stopwatch"
        case .stocks: return "chart.line.uptrend.xyaxis"
        case .github: return "chevron.left.forwardslash.chevron.right"
        default: return extraMeta?.symbol ?? "square.grid.2x2"
        }
    }

    var category: String {
        switch self {
        case .clock, .weather, .progress, .calendar, .reminders, .stopwatch:
            return "Time & Planning"
        case .systemStats, .toggles, .audio, .nowPlaying, .bluetooth:
            return "Mac Controls"
        case .pomodoro, .water, .notes, .voiceMemo:
            return "Focus & Health"
        case .clipboard, .shelf, .downloads, .search, .screenshots, .bookmarks:
            return "Files & Clipboard"
        case .colorPicker, .converter, .emoji, .currency, .calculator, .stocks:
            return "Creator Tools"
        case .github:
            return "Developer"
        default:
            return extraMeta?.category ?? "Creator Tools"
        }
    }

    static var categories: [String] {
        ["Time & Planning", "Mac Controls", "Focus & Health", "Files & Clipboard", "Creator Tools", "Developer"]
    }

    var defaultWide: Bool {
        switch self {
        case .nowPlaying, .systemStats, .weather, .clock: return true
        default: return false
        }
    }

    /// Widgets whose popover has text fields need LagoonDock to become the active app.
    var needsKeyboard: Bool {
        switch self {
        case .notes, .converter, .emoji, .search, .clipboard, .reminders, .weather, .clock: return true
        case .bookmarks, .currency, .calculator, .stocks, .github: return true
        default: return extraMeta?.keyboard ?? false
        }
    }

    var popoverSize: CGSize {
        switch self {
        case .clock: return CGSize(width: 320, height: 360)
        case .weather: return CGSize(width: 340, height: 440)
        case .systemStats: return CGSize(width: 320, height: 360)
        case .nowPlaying: return CGSize(width: 320, height: 400)
        case .calendar: return CGSize(width: 340, height: 420)
        case .reminders: return CGSize(width: 340, height: 420)
        case .pomodoro: return CGSize(width: 300, height: 340)
        case .clipboard: return CGSize(width: 360, height: 460)
        case .shelf: return CGSize(width: 340, height: 380)
        case .notes: return CGSize(width: 420, height: 420)
        case .toggles: return CGSize(width: 320, height: 330)
        case .audio: return CGSize(width: 320, height: 320)
        case .progress: return CGSize(width: 300, height: 280)
        case .water: return CGSize(width: 300, height: 400)
        case .colorPicker: return CGSize(width: 300, height: 360)
        case .converter: return CGSize(width: 340, height: 320)
        case .emoji: return CGSize(width: 380, height: 420)
        case .downloads: return CGSize(width: 360, height: 440)
        case .search: return CGSize(width: 420, height: 440)
        case .screenshots: return CGSize(width: 400, height: 460)
        case .voiceMemo: return CGSize(width: 340, height: 440)
        case .bookmarks: return CGSize(width: 380, height: 480)
        case .currency: return CGSize(width: 340, height: 420)
        case .calculator: return CGSize(width: 280, height: 440)
        case .bluetooth: return CGSize(width: 320, height: 340)
        case .stopwatch: return CGSize(width: 280, height: 360)
        case .stocks: return CGSize(width: 340, height: 420)
        case .github: return CGSize(width: 380, height: 540)
        case .agents: return CGSize(width: PanelFit.width, height: PanelFit.shared.height)
        default: return extraMeta?.size ?? CGSize(width: 320, height: 360)
        }
    }
}
