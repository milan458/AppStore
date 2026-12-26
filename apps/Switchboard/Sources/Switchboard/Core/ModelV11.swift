import Foundation
import AppKit

// v1.1 model types. Every decoder is lenient: unknown or missing values fall back to defaults,
// so older or hand-edited configs keep loading.

// MARK: - Profiles

struct Profile: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String = "Profile"
    var symbol: String = "square.stack.3d.up"
    /// Menu bar items shown while this profile is active.
    var barIDs: [UUID] = []
    var hotkey: KeyCombo? = nil
    /// Bundle identifiers that switch to this profile automatically when they become frontmost.
    var autoBundleIDs: [String] = []

    init(name: String = "Profile", barIDs: [UUID] = []) {
        self.name = name
        self.barIDs = barIDs
    }

    enum CodingKeys: String, CodingKey {
        case id, name, symbol, barIDs, hotkey, autoBundleIDs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Profile"
        symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? "square.stack.3d.up"
        barIDs = (try? c.decodeIfPresent([UUID].self, forKey: .barIDs)) ?? []
        hotkey = (try? c.decodeIfPresent(KeyCombo.self, forKey: .hotkey)) ?? nil
        autoBundleIDs = (try? c.decodeIfPresent([String].self, forKey: .autoBundleIDs)) ?? []
    }
}

// MARK: - Display modes

enum DisplayMode: String, Codable, CaseIterable, Identifiable {
    case menuBar, floating, collapsed
    // v1.2
    case notch
    var id: String { rawValue }
    var label: String {
        switch self {
        case .menuBar: return "Menu bar"
        case .floating: return "Floating bar"
        case .collapsed: return "Collapsed (one icon)"
        case .notch: return "Around the notch"
        }
    }
}

enum FloatingSize: String, Codable, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var iconSize: CGFloat {
        switch self {
        case .small: return 13
        case .medium: return 17
        case .large: return 23
        }
    }
    var height: CGFloat {
        switch self {
        case .small: return 26
        case .medium: return 34
        case .large: return 46
        }
    }
    var fontSize: CGFloat {
        switch self {
        case .small: return 11
        case .medium: return 13
        case .large: return 15
        }
    }
}

struct FloatPoint: Codable, Equatable {
    var x: Double
    var y: Double
}

// MARK: - App commands

enum AppActionKind: String, Codable, CaseIterable, Identifiable {
    case open, newWindow, closeAllWindows, hide, quit, forceQuit, revealInFinder
    var id: String { rawValue }

    static let defaults: [AppActionKind] = [.open, .newWindow, .closeAllWindows, .hide, .quit]

    var label: String {
        switch self {
        case .open: return "Open"
        case .newWindow: return "New Window"
        case .closeAllWindows: return "Close All Windows"
        case .hide: return "Hide"
        case .quit: return "Quit"
        case .forceQuit: return "Force Quit"
        case .revealInFinder: return "Show in Finder"
        }
    }

    var symbol: String {
        switch self {
        case .open: return "arrow.up.forward.app"
        case .newWindow: return "macwindow.badge.plus"
        case .closeAllWindows: return "xmark.rectangle"
        case .hide: return "eye.slash"
        case .quit: return "xmark.app"
        case .forceQuit: return "exclamationmark.octagon"
        case .revealInFinder: return "folder"
        }
    }

    var needsAccessibility: Bool {
        self == .newWindow || self == .closeAllWindows
    }
}

// MARK: - Triggers

enum TriggerKind: String, Codable, CaseIterable, Identifiable {
    case leader, doubleTap, schedule, interval, wake, appLaunch, appQuit
    // v1.2
    case wifiJoined, wifiLeft, fileChanged, displayConnected, displayDisconnected
    var id: String { rawValue }
    var label: String {
        switch self {
        case .leader: return "Leader key sequence"
        case .doubleTap: return "Double-tap a modifier"
        case .schedule: return "At a time of day"
        case .interval: return "Every N minutes"
        case .wake: return "When the Mac wakes"
        case .appLaunch: return "When an app launches"
        case .appQuit: return "When an app quits"
        case .wifiJoined: return "When joining a Wi-Fi network"
        case .wifiLeft: return "When leaving a Wi-Fi network"
        case .fileChanged: return "When a file or folder changes"
        case .displayConnected: return "When a display is connected"
        case .displayDisconnected: return "When a display is disconnected"
        }
    }
    var symbol: String {
        switch self {
        case .leader: return "keyboard"
        case .doubleTap: return "command"
        case .schedule: return "clock"
        case .interval: return "timer"
        case .wake: return "sunrise"
        case .appLaunch: return "app.badge.checkmark"
        case .appQuit: return "xmark.app"
        case .wifiJoined: return "wifi"
        case .wifiLeft: return "wifi.slash"
        case .fileChanged: return "doc.badge.clock"
        case .displayConnected: return "display"
        case .displayDisconnected: return "display.trianglebadge.exclamationmark"
        }
    }
    /// Keyboard triggers follow the same rules as hotkeys (active profile, Pause Hotkeys).
    var isKeyboard: Bool { self == .leader || self == .doubleTap }
}

enum ModifierKey: String, Codable, CaseIterable, Identifiable {
    case command, option, control, shift
    var id: String { rawValue }
    var label: String {
        switch self {
        case .command: return "⌘ Command"
        case .option: return "⌥ Option"
        case .control: return "⌃ Control"
        case .shift: return "⇧ Shift"
        }
    }
    var glyph: String {
        switch self {
        case .command: return "⌘"
        case .option: return "⌥"
        case .control: return "⌃"
        case .shift: return "⇧"
        }
    }
    var cgFlag: CGEventFlags {
        switch self {
        case .command: return .maskCommand
        case .option: return .maskAlternate
        case .control: return .maskControl
        case .shift: return .maskShift
        }
    }
}

struct Trigger: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var kind: TriggerKind = .schedule
    var enabled: Bool = true
    /// Leader sequence: the key pressed after the leader key.
    var leaderKeyCode: Int = 0
    /// Double-tap: which modifier.
    var modifier: ModifierKey = .option
    /// Schedule: time of day and weekdays (Calendar weekday numbers, 1 = Sunday).
    var hour: Int = 9
    var minute: Int = 0
    var weekdays: [Int] = [2, 3, 4, 5, 6]
    /// Interval in minutes.
    var intervalMinutes: Double = 60
    /// App launch / quit.
    var bundleID: String = ""
    var appName: String = ""
    /// v1.2: Wi-Fi network or display name (empty = any), or the watched file or folder.
    var value: String = ""

    init(kind: TriggerKind) {
        self.kind = kind
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, enabled, leaderKeyCode, modifier, hour, minute, weekdays, intervalMinutes, bundleID, appName, value
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        let known = (try? c.decodeIfPresent(TriggerKind.self, forKey: .kind)) ?? nil
        kind = known ?? .schedule
        // v1.2: a kind from a newer version must not turn into a schedule that runs.
        enabled = ((try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true) && (known != nil || !c.contains(.kind))
        leaderKeyCode = (try? c.decodeIfPresent(Int.self, forKey: .leaderKeyCode)) ?? 0
        modifier = (try? c.decodeIfPresent(ModifierKey.self, forKey: .modifier)) ?? .option
        hour = (try? c.decodeIfPresent(Int.self, forKey: .hour)) ?? 9
        minute = (try? c.decodeIfPresent(Int.self, forKey: .minute)) ?? 0
        weekdays = (try? c.decodeIfPresent([Int].self, forKey: .weekdays)) ?? [2, 3, 4, 5, 6]
        intervalMinutes = (try? c.decodeIfPresent(Double.self, forKey: .intervalMinutes)) ?? 60
        bundleID = (try? c.decodeIfPresent(String.self, forKey: .bundleID)) ?? ""
        appName = (try? c.decodeIfPresent(String.self, forKey: .appName)) ?? ""
        value = (try? c.decodeIfPresent(String.self, forKey: .value)) ?? ""
    }

    static let weekdaySymbols = ["S", "M", "T", "W", "T", "F", "S"]

    var summary: String {
        switch kind {
        case .leader:
            let leader = ConfigStore.shared.config.settings.leaderKey?.displayString ?? "Leader (not set)"
            return "\(leader) then \(KeyNames.name(for: leaderKeyCode))"
        case .doubleTap:
            return "Double-tap \(modifier.glyph)"
        case .schedule:
            let days: String
            let set = Set(weekdays)
            if set.count == 7 { days = "every day" }
            else if set == Set([2, 3, 4, 5, 6]) { days = "weekdays" }
            else if set == Set([1, 7]) { days = "weekends" }
            else if set.isEmpty { days = "never (no days)" }
            else {
                let names = Calendar.current.shortWeekdaySymbols
                days = weekdays.sorted().compactMap { ($0 >= 1 && $0 <= 7) ? names[$0 - 1] : nil }.joined(separator: ", ")
            }
            return String(format: "%02d:%02d, %@", hour, minute, days)
        case .interval:
            let m = Int(intervalMinutes)
            return m % 60 == 0 && m >= 60 ? "Every \(m / 60) h" : "Every \(m) min"
        case .wake:
            return "On wake"
        case .appLaunch:
            return "When \(appName.isEmpty ? (bundleID.isEmpty ? "an app" : bundleID) : appName) launches"
        case .appQuit:
            return "When \(appName.isEmpty ? (bundleID.isEmpty ? "an app" : bundleID) : appName) quits"
        case .wifiJoined: return "On joining \(value.isEmpty ? "any Wi-Fi network" : "“\(value)”")"
        case .wifiLeft: return "On leaving \(value.isEmpty ? "any Wi-Fi network" : "“\(value)”")"
        case .fileChanged: return value.isEmpty ? "No file or folder chosen" : "When \((value as NSString).lastPathComponent) changes"
        case .displayConnected: return "When \(value.isEmpty ? "a display" : "“\(value)”") is connected"
        case .displayDisconnected: return "When \(value.isEmpty ? "a display" : "“\(value)”") is disconnected"
        }
    }
}
