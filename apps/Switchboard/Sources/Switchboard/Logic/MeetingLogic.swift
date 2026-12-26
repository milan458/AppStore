import Foundation

// Pure logic for "next meeting": finding a call link in a calendar event, choosing which event to
// show and wording the countdown. No EventKit here, so it can be unit-tested anywhere.

struct MeetingLink: Equatable {
    var provider: String
    var url: URL
}

struct MeetingInfo: Equatable, Identifiable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var calendarTitle: String = ""
    var link: MeetingLink? = nil
}

enum MeetingLinks {
    private struct Rule {
        let provider: String
        let domains: [String]
        /// Tests the lower-cased path (always starting with "/").
        let path: (String) -> Bool
    }

    private static func hasSegment(_ path: String, after prefix: String) -> Bool {
        path.hasPrefix(prefix) && path.count > prefix.count
    }

    private static let rules: [Rule] = [
        Rule(provider: "Zoom", domains: ["zoom.us", "zoom.com", "zoomgov.com"]) { p in
            ["/j/", "/my/", "/w/", "/s/", "/wc/join/"].contains { hasSegment(p, after: $0) }
        },
        Rule(provider: "Google Meet", domains: ["meet.google.com"]) { p in
            hasSegment(p, after: "/lookup/") || p.range(of: "^/[a-z]{3}-[a-z]{4}-[a-z]{3}/?$", options: .regularExpression) != nil
        },
        Rule(provider: "Microsoft Teams", domains: ["teams.microsoft.com", "teams.live.com", "teams.microsoft.us", "teams.cloud.microsoft"]) { p in
            hasSegment(p, after: "/l/meetup-join/") || hasSegment(p, after: "/meet/")
        },
        Rule(provider: "Webex", domains: ["webex.com"]) { p in
            hasSegment(p, after: "/meet/") || hasSegment(p, after: "/join/") || p.contains("/j.php") || p.hasPrefix("/wbxmjs/joinservice") || p.contains("/meeting/")
        },
        Rule(provider: "GoTo Meeting", domains: ["gotomeet.me", "meet.goto.com", "global.gotomeeting.com"]) { $0.count > 1 },
        Rule(provider: "Whereby", domains: ["whereby.com"]) { p in p.count > 1 && !p.hasPrefix("/information") && !p.hasPrefix("/blog") },
        Rule(provider: "Jitsi Meet", domains: ["meet.jit.si"]) { $0.count > 1 },
        Rule(provider: "FaceTime", domains: ["facetime.apple.com"]) { $0.hasPrefix("/join") },
        Rule(provider: "Slack Huddle", domains: ["app.slack.com"]) { hasSegment($0, after: "/huddle/") },
        Rule(provider: "Amazon Chime", domains: ["chime.aws"]) { $0.count > 1 },
        Rule(provider: "RingCentral", domains: ["v.ringcentral.com", "meetings.ringcentral.com"]) { hasSegment($0, after: "/join/") || hasSegment($0, after: "/j/") }
    ]

    /// True when `host` is `domain` or one of its subdomains (never `evilzoom.us`).
    static func host(_ host: String, isWithin domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    static func provider(for url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased() else { return nil }
        let path = url.path.isEmpty ? "/" : url.path.lowercased()
        return rules.first { rule in rule.domains.contains { MeetingLinks.host(host, isWithin: $0) } && rule.path(path) }?.provider
    }

    /// Web addresses in free text or simple HTML, without trailing punctuation.
    static func urls(in text: String) -> [URL] {
        guard let regex = try? NSRegularExpression(pattern: "https?://[^\\s<>\"'\\\\]+", options: [.caseInsensitive]) else { return [] }
        let clean = text.replacingOccurrences(of: "&amp;", with: "&")
        let ns = clean as NSString
        return regex.matches(in: clean, options: [], range: NSRange(location: 0, length: ns.length)).compactMap { m in
            var s = ns.substring(with: m.range)
            while let last = s.last, ".,;:!?)]}*_".contains(last) { s.removeLast() }
            return URL(string: s)
        }
    }

    /// Mail systems wrap links (Outlook Safe Links, Google redirects): returns the real target.
    static func unwrap(_ url: URL) -> URL {
        guard let host = url.host?.lowercased() else { return url }
        let isSafeLink = MeetingLinks.host(host, isWithin: "safelinks.protection.outlook.com")
        let isGoogle = (host == "www.google.com" || host == "google.com") && url.path == "/url"
        guard isSafeLink || isGoogle, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return url }
        let value = items.first(where: { $0.name == "url" })?.value ?? items.first(where: { $0.name == "q" })?.value
        return value.flatMap { URL(string: $0) } ?? url
    }

    /// First recognised call link in the given texts (event URL, location, notes – in that order).
    static func find(in texts: [String?]) -> MeetingLink? {
        for text in texts {
            guard let t = text, !t.isEmpty else { continue }
            for raw in urls(in: t) {
                let url = unwrap(raw)
                if let p = provider(for: url) { return MeetingLink(provider: p, url: url) }
            }
        }
        return nil
    }
}

enum MeetingLogic {
    /// The meeting to feature. A running meeting stays featured until 15 minutes in (or its end); after
    /// that the next upcoming one takes over, falling back to the running one when nothing else is coming.
    static func featured(_ meetings: [MeetingInfo], now: Date, lookAhead: TimeInterval) -> MeetingInfo? {
        let live = meetings.filter { $0.end > now && $0.start.timeIntervalSince(now) <= lookAhead }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
        let upcoming = live.filter { $0.start > now }
        let running = live.filter { $0.start <= now }
        // Something starting within 5 minutes beats a meeting that is already under way.
        if let soon = upcoming.first, soon.start.timeIntervalSince(now) <= 300 { return soon }
        if let fresh = running.last(where: { now.timeIntervalSince($0.start) < 15 * 60 }) { return fresh }
        return upcoming.first ?? running.last
    }

    static func countdown(to start: Date, end: Date, now: Date) -> String {
        if now >= start {
            let left = Int((end.timeIntervalSince(now) / 60).rounded(.up))
            if now.timeIntervalSince(start) < 60 { return "now" }
            return left <= 0 ? "ended" : "\(duration(left)) left"
        }
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        return "in " + duration(max(1, minutes))
    }

    static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    static func barTitle(_ m: MeetingInfo, now: Date, maxLength: Int) -> String {
        let limit = max(4, maxLength)
        let name = m.title.count > limit ? String(m.title.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…" : m.title
        return "\(name) · \(countdown(to: m.start, end: m.end, now: now))"
    }

    /// Whether a plain click should join rather than open the menu.
    static func isJoinable(_ m: MeetingInfo, now: Date, minutesBefore: Double = 10) -> Bool {
        m.link != nil && m.end > now && m.start.timeIntervalSince(now) <= minutesBefore * 60
    }
}
