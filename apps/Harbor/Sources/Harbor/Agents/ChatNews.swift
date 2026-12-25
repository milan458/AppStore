import Foundation

// v1.23 News from chats LagoonDock did not start. No interface code here, so it can be tested anywhere.

/// Something a chat elsewhere wants you to know.
struct ChatNews: Identifiable, Equatable {
    enum Kind: Equatable { case asks, news }
    var id = UUID()
    let kind: Kind
    let title: String
    let text: String
    var date = Date()
    /// The chat on this Mac it is about.
    var session: OtherSession?
    /// The name of the app whose notification it was.
    var app: String?
    var seen = false
    /// v1.24: from the list of cloud chats, not from a notification.
    var isListed = false
}

enum ChatReader {
    // MARK: Chats on this Mac

    /// Chats that finished a turn between two looks. Without an earlier look there is nothing to tell.
    static func finished(_ old: [OtherSession]?, _ new: [OtherSession]) -> [OtherSession] {
        guard let old = old else { return [] }
        let before = Dictionary(old.map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first })
        return new.filter { session in
            guard session.state == .idle || session.state == .over, let was = before[session.id] else { return false }
            return was == .working || was == .waiting
        }
    }

    // MARK: Notifications

    /// Notification Center gives the sender's name, not its bundle identifier.
    static let claude = "Claude"
    static let claudeID = "com.anthropic.claudefordesktop"
    private static let browsers = ["Safari", "Google Chrome", "Chrome", "Arc", "Dia", "Microsoft Edge", "Brave Browser", "Firefox", "Vivaldi", "Opera", "ChatGPT Atlas"]

    /// Who a notification is from, when that may be Claude. It is read out as "Claude, title, subtitle, body".
    /// Everything else on screen is left alone.
    static func sender(_ description: String) -> String? {
        ([claude] + browsers).first { description.hasPrefix($0 + ", ") }
    }

    /// `texts` are the notification's own lines, title first. nil when it is not from Claude.
    static func news(app: String, texts: [String]) -> ChatNews? {
        var lines = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if app != claude {
            // A browser names the site it speaks for.
            guard browsers.contains(app), lines.contains(where: isSite) else { return nil }
            lines.removeAll(where: isSite)
        }
        guard let title = lines.first else { return nil }
        let text = lines.dropFirst().joined(separator: " · ")
        return ChatNews(kind: asks(title + " " + text) ? .asks : .news, title: String(title.prefix(120)), text: String(text.prefix(240)), app: app)
    }

    private static func isSite(_ line: String) -> Bool {
        let line = line.lowercased()
        return line == "claude.ai" || line == "https://claude.ai" || line == "www.claude.ai"
    }

    /// Notifications have no field for this, so it goes by the words. Wrong only costs the wrong sign over the spider.
    static func asks(_ text: String) -> Bool {
        let t = " " + text.lowercased() + " "
        return ["needs your", "needs you ", "needs you.", "need your", "needs input", "needs permission", "needs approval", "waiting for you", "waiting on you", "permission to",
                "permission request", "asks for", "has a question", "asked a question", "approve ", "wants to "].contains { t.contains($0) }
    }
}
