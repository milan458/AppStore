import Foundation

// v1.2: open browser tabs saved as a session. Sessions are part of the library file and sync. v1.1 ignores them.

struct SessionTab: Codable, Hashable {
    var url: String
    var title: String

    init(url: String, title: String) {
        self.url = url
        self.title = title
    }

    enum CodingKeys: String, CodingKey { case url, title }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.value(.url, "")
        title = c.value(.title, "")
    }
}

struct SessionWindow: Codable, Hashable {
    var tabs: [SessionTab]
}

struct TabSession: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var browserID: String
    var browserName: String
    var windows: [SessionWindow]
    var createdAt: Date
    var modifiedAt: Date
    var deleted: Bool

    init(name: String, browserID: String, browserName: String, windows: [SessionWindow]) {
        id = UUID()
        self.name = name
        self.browserID = browserID
        self.browserName = browserName
        self.windows = windows
        createdAt = Date()
        modifiedAt = Date()
        deleted = false
    }

    enum CodingKeys: String, CodingKey { case id, name, browserID, browserName, windows, createdAt, modifiedAt, deleted }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = c.value(.name, "Session")
        browserID = c.value(.browserID, "")
        browserName = c.value(.browserName, "")
        windows = c.value(.windows, [SessionWindow]())
        createdAt = c.value(.createdAt, Date())
        modifiedAt = c.value(.modifiedAt, Date.distantPast)
        deleted = c.value(.deleted, false)
    }

    var tabs: [SessionTab] { windows.flatMap { $0.tabs } }

    static func defaultName(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE d MMM, HH:mm"
        return "Tabs from " + f.string(from: date)
    }
}

/// The AppleScript Savelark sends to browsers. Kept as text here so the tests can check it.
enum TabScripts {
    static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// True for private windows, which Savelark neither reads nor closes. Browsers name the property differently, and an
    /// unknown one is an error that `try` swallows. Safari doesn't tell scripts which windows are private.
    private static let privateCheck = """
            set isPrivate to false
            try
                if (mode of window i as text) is "incognito" then set isPrivate to true
            end try
            try
                if (incognito of window i) is true then set isPrivate to true
            end try
    """

    /// Returns a list with one `{URLs, titles}` pair per window.
    static func read(browserID: String, safari: Bool) -> String {
        """
        with timeout of 20 seconds
            tell application id "\(browserID)"
                set found to {}
                repeat with i from 1 to (count of windows)
        \(safari ? "            set isPrivate to false" : privateCheck)
                    if not isPrivate then
                        try
                            set end of found to {URL of every tab of window i, \(safari ? "name" : "title") of every tab of window i}
                        end try
                    end if
                end repeat
                return found
            end tell
        end timeout
        """
    }

    /// Closes the tabs whose address is in `urls` and returns how many. Tabs that moved on to another page stay open.
    static func close(browserID: String, safari: Bool, urls: [String]) -> String {
        """
        set closeList to {\(urls.map(quote).joined(separator: ", "))}
        set closedCount to 0
        with timeout of 60 seconds
            tell application id "\(browserID)"
                repeat with i from (count of windows) to 1 by -1
        \(safari ? "            set isPrivate to false" : privateCheck)
                    if not isPrivate then
                        try
                            repeat with j from (count of tabs of window i) to 1 by -1
                                considering case
                                    set isSaved to (closeList contains (URL of tab j of window i))
                                end considering
                                if isSaved then
                                    close tab j of window i
                                    set closedCount to closedCount + 1
                                end if
                            end repeat
                        end try
                    end if
                end repeat
            end tell
        end timeout
        return closedCount
        """
    }

    /// Keeps web pages only (no start pages, settings or extension pages) and drops windows that end up empty.
    static func windows(from raw: [(urls: [String], titles: [String])]) -> [SessionWindow] {
        raw.compactMap { w in
            var tabs: [SessionTab] = []
            for (i, u) in w.urls.enumerated() {
                let l = u.lowercased()
                guard l.hasPrefix("http://") || l.hasPrefix("https://") else { continue }
                tabs.append(SessionTab(url: u, title: i < w.titles.count ? w.titles[i] : ""))
            }
            return tabs.isEmpty ? nil : SessionWindow(tabs: tabs)
        }
    }
}
