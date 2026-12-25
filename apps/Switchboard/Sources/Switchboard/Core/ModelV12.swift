import Foundation

// v1.2 settings. Everything that reads personal data or opens a door is off until the user turns it on,
// and decodes that way from older configurations.

struct MeetingSettings: Codable, Equatable {
    var enabled = false
    /// How far ahead a meeting appears in the menu bar.
    var lookAheadHours: Double = 8
    /// A plain click joins from 10 minutes before the start; otherwise it opens the menu.
    var clickJoins = true
    var maxTitleLength = 24
    var hiddenCalendarIDs: [String] = []

    init() {}

    enum CodingKeys: String, CodingKey { case enabled, lookAheadHours, clickJoins, maxTitleLength, hiddenCalendarIDs }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        lookAheadHours = (try? c.decodeIfPresent(Double.self, forKey: .lookAheadHours)) ?? 8
        clickJoins = (try? c.decodeIfPresent(Bool.self, forKey: .clickJoins)) ?? true
        maxTitleLength = (try? c.decodeIfPresent(Int.self, forKey: .maxTitleLength)) ?? 24
        hiddenCalendarIDs = (try? c.decodeIfPresent([String].self, forKey: .hiddenCalendarIDs)) ?? []
    }
}

struct ClipboardSettings: Codable, Equatable {
    var enabled = false
    var maxItems = 200
    var maxAgeDays: Double = 7
    var excludedApps: [String] = ClipboardRules.defaultExcludedApps
    /// Also paste the chosen entry into the frontmost app (needs Accessibility).
    var pasteOnSelect = false

    init() {}

    enum CodingKeys: String, CodingKey { case enabled, maxItems, maxAgeDays, excludedApps, pasteOnSelect }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        maxItems = (try? c.decodeIfPresent(Int.self, forKey: .maxItems)) ?? 200
        maxAgeDays = (try? c.decodeIfPresent(Double.self, forKey: .maxAgeDays)) ?? 7
        excludedApps = (try? c.decodeIfPresent([String].self, forKey: .excludedApps)) ?? ClipboardRules.defaultExcludedApps
        pasteOnSelect = (try? c.decodeIfPresent(Bool.self, forKey: .pasteOnSelect)) ?? false
    }
}

/// The local MCP server for AI assistants.
struct AssistantSettings: Codable, Equatable {
    static let defaultPort = 8377
    var enabled = false
    var port = AssistantSettings.defaultPort

    init() {}

    enum CodingKeys: String, CodingKey { case enabled, port }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        let p = (try? c.decodeIfPresent(Int.self, forKey: .port)) ?? AssistantSettings.defaultPort
        port = (1024...65535).contains(p) ? p : AssistantSettings.defaultPort
    }
}

struct SyncSettings: Codable, Equatable {
    var enabled = false
    /// Empty = the Switchboard folder in iCloud Drive.
    var folder = ""
    /// Run live scripts and triggers that arrive from other Macs without asking on this Mac first.
    var trustAutomations = false

    init() {}

    enum CodingKeys: String, CodingKey { case enabled, folder, trustAutomations }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        folder = (try? c.decodeIfPresent(String.self, forKey: .folder)) ?? ""
        trustAutomations = (try? c.decodeIfPresent(Bool.self, forKey: .trustAutomations)) ?? false
    }
}
