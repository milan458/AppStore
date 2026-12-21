import Foundation
import AppKit

/// A ready-made deep link. `{placeholders}` are asked for when the action runs.
/// Only publicly documented URL schemes (or the app's https links, opened with the app) are used.
struct DeepLinkTemplate: Identifiable {
    var id: String { app + "|" + name }
    let app: String
    let name: String
    let url: String
    let symbol: String
    /// Candidate app locations, for "Open with" and the app's icon.
    let appPaths: [String]
    let note: String

    init(_ app: String, _ name: String, _ url: String, symbol: String, apps: [String] = [], note: String = "") {
        self.app = app
        self.name = name
        self.url = url
        self.symbol = symbol
        self.appPaths = apps
        self.note = note
    }

    /// The first candidate app that is installed, or "".
    var installedAppPath: String {
        for p in appPaths {
            let e = ScriptRunner.expandPath(p)
            if FileManager.default.fileExists(atPath: e) { return e }
        }
        return ""
    }

    var placeholders: [String] {
        Placeholders.find(in: url).map { $0.name }.filter { !Placeholders.isBuiltin($0) }
    }
}

enum DeepLinkLibrary {
    static let all: [DeepLinkTemplate] = [
        // Meetings & chat
        DeepLinkTemplate("Zoom", "Join Meeting", "zoommtg://zoom.us/join?confno={meeting_id}&pwd={passcode}", symbol: "video", apps: ["/Applications/zoom.us.app"], note: "Zoom's documented zoommtg:// scheme. Paste a zoom.us/j/… link to fill it."),
        DeepLinkTemplate("Slack", "Open Workspace", "slack://open?team={team_id}", symbol: "number", apps: ["/Applications/Slack.app"], note: "Slack's documented deep links. Team ID starts with T."),
        DeepLinkTemplate("Slack", "Open Channel", "slack://channel?team={team_id}&id={channel_id}", symbol: "number", apps: ["/Applications/Slack.app"]),
        DeepLinkTemplate("Slack", "Message a Person", "slack://user?team={team_id}&id={user_id}", symbol: "person.bubble", apps: ["/Applications/Slack.app"]),
        DeepLinkTemplate("Microsoft Teams", "Chat with…", "msteams://teams.microsoft.com/l/chat/0/0?users={email}", symbol: "person.2", apps: ["/Applications/Microsoft Teams.app", "/Applications/Microsoft Teams (work or school).app"], note: "Teams' documented chat deep link."),
        DeepLinkTemplate("Discord", "Open Channel", "discord://-/channels/{server_id}/{channel_id}", symbol: "bubble.left.and.bubble.right", apps: ["/Applications/Discord.app"], note: "Right-click a channel → Copy Link to get the IDs (Developer Mode)."),
        DeepLinkTemplate("WhatsApp", "Message a Number", "https://wa.me/{phone_number}?text={message=}", symbol: "message", apps: ["/Applications/WhatsApp.app"], note: "WhatsApp's documented click-to-chat link; international number without +."),
        DeepLinkTemplate("Telegram", "Open Chat", "tg://resolve?domain={username}", symbol: "paperplane", apps: ["/Applications/Telegram.app"]),
        DeepLinkTemplate("FaceTime", "Call", "facetime://{phone_or_email}", symbol: "video.fill"),
        DeepLinkTemplate("Messages", "New Message", "sms:{phone_or_email}", symbol: "message.fill"),
        DeepLinkTemplate("Mail", "New Email", "mailto:{to}?subject={subject=}&body={body=}", symbol: "envelope"),
        DeepLinkTemplate("Google Meet", "Join Meeting", "https://meet.google.com/{meeting_code}", symbol: "video.badge.checkmark"),

        // Design & docs
        DeepLinkTemplate("Figma", "Open File in Figma", "https://www.figma.com/design/{file_key}", symbol: "pencil.and.ruler", apps: ["/Applications/Figma.app"], note: "Opens the link in the Figma desktop app. Paste a figma.com link to fill it."),
        DeepLinkTemplate("Notion", "Open Page in Notion", "notion://www.notion.so/{page_id}", symbol: "doc.text", apps: ["/Applications/Notion.app"], note: "Paste a notion.so link to fill it."),
        DeepLinkTemplate("Obsidian", "Open Note", "obsidian://open?vault={vault}&file={note}", symbol: "diamond", apps: ["/Applications/Obsidian.app"], note: "Obsidian URI (documented in Obsidian Help)."),
        DeepLinkTemplate("Obsidian", "New Note", "obsidian://new?vault={vault}&name={title}&content={content=}", symbol: "square.and.pencil", apps: ["/Applications/Obsidian.app"]),
        DeepLinkTemplate("Obsidian", "Search Vault", "obsidian://search?vault={vault}&query={query}", symbol: "magnifyingglass", apps: ["/Applications/Obsidian.app"]),
        DeepLinkTemplate("Bear", "New Note", "bear://x-callback-url/create?title={title}&text={text=}", symbol: "square.and.pencil", apps: ["/Applications/Bear.app"], note: "Bear's documented x-callback-url API."),
        DeepLinkTemplate("Bear", "Search Notes", "bear://x-callback-url/search?term={term}", symbol: "magnifyingglass", apps: ["/Applications/Bear.app"]),
        DeepLinkTemplate("Drafts", "New Draft", "drafts://create?text={text}", symbol: "doc.plaintext", apps: ["/Applications/Drafts.app"]),

        // Tasks & projects
        DeepLinkTemplate("Things", "Add To-Do", "things:///add?title={title}&notes={notes=}&when={when=today}", symbol: "checkmark.square", apps: ["/Applications/Things3.app"], note: "Things URL scheme (documented by Cultured Code)."),
        DeepLinkTemplate("Things", "Show Today", "things:///show?id=today", symbol: "star", apps: ["/Applications/Things3.app"]),
        DeepLinkTemplate("Things", "Search", "things:///search?query={query}", symbol: "magnifyingglass", apps: ["/Applications/Things3.app"]),
        DeepLinkTemplate("Todoist", "Add Task", "todoist://addtask?content={task}", symbol: "checklist", apps: ["/Applications/Todoist.app"]),
        DeepLinkTemplate("OmniFocus", "Add Action", "omnifocus:///add?name={task}", symbol: "checkmark.circle", apps: ["/Applications/OmniFocus.app"]),
        DeepLinkTemplate("Linear", "New Issue", "https://linear.new?title={title}&description={description=}", symbol: "square.and.pencil", apps: ["/Applications/Linear.app"], note: "Linear's documented linear.new link with prefilled fields."),
        DeepLinkTemplate("GitHub", "New Issue", "https://github.com/{owner}/{repo}/issues/new?title={title}", symbol: "exclamationmark.circle"),
        DeepLinkTemplate("Fantastical", "Add Event (Natural Language)", "x-fantastical3://parse?s={sentence}", symbol: "calendar.badge.plus", apps: ["/Applications/Fantastical.app"]),

        // Developer
        DeepLinkTemplate("VS Code", "Open File", "vscode://file/{path}", symbol: "chevron.left.forwardslash.chevron.right", apps: ["/Applications/Visual Studio Code.app"], note: "Documented vscode://file/<full path>[:line[:column]]."),
        DeepLinkTemplate("VS Code", "Clone Repository", "vscode://vscode.git/clone?url={repository_url}", symbol: "arrow.down.doc", apps: ["/Applications/Visual Studio Code.app"]),
        DeepLinkTemplate("Raycast", "Run Extension Command", "raycast://extensions/{author}/{extension}/{command}", symbol: "sparkle", apps: ["/Applications/Raycast.app"], note: "Raycast deeplinks (raycast://extensions/…)."),
        DeepLinkTemplate("Raycast", "Confetti", "raycast://confetti", symbol: "party.popper", apps: ["/Applications/Raycast.app"]),
        DeepLinkTemplate("Terminal", "SSH to Host", "ssh://{user}@{host}", symbol: "terminal"),

        // Media
        DeepLinkTemplate("Spotify", "Search", "spotify:search:{query}", symbol: "music.note", apps: ["/Applications/Spotify.app"], note: "Spotify URIs (documented by Spotify)."),
        DeepLinkTemplate("Spotify", "Open Playlist", "spotify:playlist:{playlist_id}", symbol: "music.note.list", apps: ["/Applications/Spotify.app"]),
        DeepLinkTemplate("Apple Maps", "Directions To…", "https://maps.apple.com/?daddr={destination}", symbol: "map", note: "Apple Map Links."),

        // Apple
        DeepLinkTemplate("Shortcuts", "Run Shortcut with Text", "shortcuts://run-shortcut?name={shortcut}&input=text&text={text=}", symbol: "square.2.layers.3d", note: "Apple's documented Shortcuts URL scheme."),
        DeepLinkTemplate("1Password", "Open Item (Private Link)", "{private_link}", symbol: "key", apps: ["/Applications/1Password.app"], note: "In 1Password choose Copy Private Link on an item and paste it here; it opens in the app.")
    ]

    static var apps: [String] {
        var seen: [String] = []
        for t in all where !seen.contains(t.app) { seen.append(t.app) }
        return seen
    }

    static func templates(for app: String) -> [DeepLinkTemplate] {
        all.filter { $0.app == app }
    }

    // MARK: Paste a link → detect parameters

    struct Detected {
        var title: String
        var url: String
        var appPath: String
        var symbol: String
        var explanation: String
    }

    /// Recognizes Zoom, Figma and Notion share links and turns them into a deep link.
    static func detect(_ raw: String) -> Detected? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: text), let host = comps.host?.lowercased() else { return nil }
        let parts = comps.path.split(separator: "/").map(String.init)
        let query = comps.queryItems ?? []
        func q(_ name: String) -> String? { query.first(where: { $0.name == name })?.value }

        if host.hasSuffix("zoom.us") || host.hasSuffix("zoom.com") {
            // https://us02web.zoom.us/j/123456789?pwd=abc  or  /my/<vanity>
            if let i = parts.firstIndex(of: "j"), i + 1 < parts.count {
                let id = parts[i + 1].filter { $0.isNumber }
                guard !id.isEmpty else { return nil }
                var url = "zoommtg://zoom.us/join?confno=\(id)"
                if let pwd = q("pwd"), !pwd.isEmpty { url += "&pwd=\(pwd)" }
                return Detected(title: "Join Zoom \(id)", url: url, appPath: path(["/Applications/zoom.us.app"]), symbol: "video",
                                explanation: "Meeting ID \(id)" + (q("pwd") != nil ? " with passcode" : "") + " → opens straight in the Zoom app.")
            }
            return nil
        }

        if host.hasSuffix("figma.com") {
            // /file/<key>/<name>, /design/<key>/<name>, /board/<key>/…, /proto/<key>/…
            let kinds = ["file", "design", "board", "proto", "slides"]
            if let i = parts.firstIndex(where: { kinds.contains($0) }), i + 1 < parts.count {
                let kind = parts[i]
                let key = parts[i + 1]
                var url = "https://www.figma.com/\(kind)/\(key)"
                if i + 2 < parts.count { url += "/" + parts[i + 2] }
                if let node = q("node-id"), !node.isEmpty { url += "?node-id=\(node)" }
                let name = i + 2 < parts.count ? parts[i + 2].replacingOccurrences(of: "-", with: " ") : "Figma file"
                return Detected(title: name.removingPercentEncoding ?? name, url: url, appPath: path(["/Applications/Figma.app"]), symbol: "pencil.and.ruler",
                                explanation: "File \(key)" + (q("node-id") != nil ? ", frame \(q("node-id") ?? "")" : "") + " → opens in the Figma desktop app.")
            }
            return nil
        }

        if host.hasSuffix("notion.so") || host.hasSuffix("notion.site") {
            guard let last = parts.last, !last.isEmpty else { return nil }
            // The page id is the trailing 32 hex characters of the last path part.
            let hex = String(last.filter { $0.isHexDigit }.suffix(32))
            guard hex.count == 32 else { return nil }
            var title = last
            if let dash = last.range(of: "-", options: .backwards) { title = String(last[last.startIndex..<dash.lowerBound]).replacingOccurrences(of: "-", with: " ") }
            if title == last { title = "Notion page" }
            return Detected(title: title, url: "notion://www.notion.so/\(hex)", appPath: path(["/Applications/Notion.app"]), symbol: "doc.text",
                            explanation: "Page \(hex.prefix(8))… → opens in the Notion app.")
        }
        return nil
    }

    private static func path(_ candidates: [String]) -> String {
        candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) ?? ""
    }

    /// Turns the query values of any URL into placeholders with the current value as default:
    /// `https://x.com/s?q=cats&lang=en` → `https://x.com/s?q={q=cats}&lang={lang=en}`.
    static func parameterize(_ raw: String) -> String? {
        guard var comps = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let items = comps.queryItems, !items.isEmpty else { return nil }
        var parts: [String] = []
        for item in items {
            let name = item.name
            let safe = name.filter { $0.isLetter || $0.isNumber || $0 == "_" }
            guard let first = safe.first, first.isLetter else {
                parts.append(name + "=" + (item.value ?? ""))
                continue
            }
            let value = (item.value ?? "").replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
            parts.append("\(name)={\(safe)=\(value)}")
        }
        comps.query = nil
        guard let base = comps.string else { return nil }
        return base + "?" + parts.joined(separator: "&")
    }
}

/// System Settings panes reachable with x-apple.systempreferences: links (macOS 13+ identifiers).
enum SettingsPanes {
    static let all: [(name: String, id: String, symbol: String)] = [
        ("Wi-Fi", "com.apple.wifi-settings-extension", "wifi"),
        ("Bluetooth", "com.apple.BluetoothSettings", "dot.radiowaves.left.and.right"),
        ("Network", "com.apple.Network-Settings.extension", "network"),
        ("Notifications", "com.apple.Notifications-Settings.extension", "bell.badge"),
        ("Sound", "com.apple.Sound-Settings.extension", "speaker.wave.2"),
        ("Focus", "com.apple.Focus-Settings.extension", "moon"),
        ("Screen Time", "com.apple.Screen-Time-Settings.extension", "hourglass"),
        ("General", "com.apple.systempreferences.GeneralSettings", "gearshape"),
        ("Software Update", "com.apple.Software-Update-Settings.extension", "arrow.down.circle"),
        ("Storage", "com.apple.settings.Storage", "internaldrive"),
        ("Login Items", "com.apple.LoginItems-Settings.extension", "power"),
        ("Date & Time", "com.apple.Date-Time-Settings.extension", "clock"),
        ("Sharing", "com.apple.Sharing-Settings.extension", "person.2.circle"),
        ("Time Machine", "com.apple.Time-Machine-Settings.extension", "clock.arrow.circlepath"),
        ("Appearance", "com.apple.Appearance-Settings.extension", "circle.lefthalf.filled"),
        ("Accessibility", "com.apple.Accessibility-Settings.extension", "accessibility"),
        ("Control Center", "com.apple.ControlCenter-Settings.extension", "switch.2"),
        ("Siri", "com.apple.Siri-Settings.extension", "mic"),
        ("Privacy & Security", "com.apple.settings.PrivacySecurity.extension", "hand.raised"),
        ("Privacy: Accessibility", "com.apple.preference.security?Privacy_Accessibility", "accessibility"),
        ("Privacy: Input Monitoring", "com.apple.preference.security?Privacy_ListenEvent", "keyboard"),
        ("Privacy: Screen Recording", "com.apple.preference.security?Privacy_ScreenCapture", "rectangle.dashed.badge.record"),
        ("Privacy: Automation", "com.apple.preference.security?Privacy_Automation", "applescript"),
        ("Desktop & Dock", "com.apple.Desktop-Settings.extension", "dock.rectangle"),
        ("Displays", "com.apple.Displays-Settings.extension", "display"),
        ("Wallpaper", "com.apple.Wallpaper-Settings.extension", "photo"),
        ("Screen Saver", "com.apple.ScreenSaver-Settings.extension", "sparkles.tv"),
        ("Battery", "com.apple.Battery-Settings.extension", "battery.75percent"),
        ("Lock Screen", "com.apple.Lock-Screen-Settings.extension", "lock"),
        ("Touch ID & Password", "com.apple.Touch-ID-Settings.extension", "touchid"),
        ("Users & Groups", "com.apple.Users-Groups-Settings.extension", "person.2"),
        ("Passwords", "com.apple.Passwords-Settings.extension", "key"),
        ("Internet Accounts", "com.apple.Internet-Accounts-Settings.extension", "at"),
        ("Keyboard", "com.apple.Keyboard-Settings.extension", "keyboard"),
        ("Trackpad", "com.apple.Trackpad-Settings.extension", "rectangle.and.hand.point.up.left"),
        ("Mouse", "com.apple.Mouse-Settings.extension", "computermouse"),
        ("Printers & Scanners", "com.apple.Print-Scan-Settings.extension", "printer")
    ]

    static func url(_ id: String) -> String { "x-apple.systempreferences:" + id }
}
