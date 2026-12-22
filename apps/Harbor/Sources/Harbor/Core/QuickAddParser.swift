import Foundation

/// A typed line such as "Lunch with Sam Friday at 1pm for 45 minutes", understood.
struct QuickAddDraft: Equatable {
    enum Kind: String { case event, reminder }
    var kind: Kind
    var title: String
    var date: Date?
    /// False when only a day was given: an all-day event, or a reminder without a time.
    var hasTime: Bool
    var minutes: Int
}

/// Reads dates with Apple's own data detector, on this Mac. Nothing is sent anywhere.
/// What it doesn't cover (ranges, "for 45 minutes", "in 20 minutes") is handled here first.
enum QuickAddParser {
    static let defaultMinutes = 60

    static func parse(_ line: String, prefer: QuickAddDraft.Kind? = nil, now: Date = Date()) -> QuickAddDraft? {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        var reminder = false
        if let m = first(#"^(?:please\s+)?(?:remind me(?:\s+to|\s+about)?|reminder(?:\s+to|:)?|to-?\s?do:?|don['’]?t forget(?:\s+to)?)\s+"#, in: text) {
            reminder = true
            text = remove(m.range, from: text)
        } else if let m = first(#"^(?:please\s+)?(?:add|create|schedule|set up)\s+(?:(?:an?|the|new)\s+)?(?:(event|reminder)(?:\s+(?:to|for|called)|:)?\s+)?"#, in: text) {
            reminder = m.groups[1]?.lowercased() == "reminder"
            text = remove(m.range, from: text)
        }

        var minutes: Int?
        if let m = first(#"\bfor\s+(half an hour|an hour and a half|an hour|(\d+(?:[.,]\d+)?)\s*(hours?|hrs?|h|minutes?|mins?|m))\b"#, in: text) {
            switch m.groups[1]?.lowercased() {
            case "half an hour": minutes = 30
            case "an hour": minutes = 60
            case "an hour and a half": minutes = 90
            default:
                let n = number(m.groups[2])
                minutes = Int(((m.groups[3]?.lowercased().hasPrefix("h") ?? false) ? n * 60 : n).rounded())
            }
            text = remove(m.range, from: text)
        }

        var date: Date?
        var hasTime = false

        if let m = first(#"\bin\s+(half an hour|(an?|\d+)\s*(minutes?|mins?|hours?|hrs?|days?|weeks?))\b"#, in: text) {
            let unit = m.groups[3]?.lowercased() ?? ""
            let word = m.groups[2]?.lowercased() ?? ""
            let n = word.hasPrefix("a") ? 1 : Int(number(m.groups[2]))
            let calendar = Calendar.current
            if m.groups[1]?.lowercased() == "half an hour" {
                date = now.addingTimeInterval(1800)
                hasTime = true
            } else if unit.hasPrefix("m") || unit.hasPrefix("h") {
                date = now.addingTimeInterval(Double(n) * (unit.hasPrefix("m") ? 60 : 3600))
                hasTime = true
            } else {
                date = calendar.date(byAdding: .day, value: unit.hasPrefix("w") ? n * 7 : n, to: calendar.startOfDay(for: now))
            }
            text = remove(m.range, from: text)
        }

        // "3-4pm", "from 9:30 to 11": keep the start for the detector, remember the length.
        if let m = first(#"\b(?:from\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s*(?:-|–|—|to|until|till)\s*(\d{1,2})(?::(\d{2}))?\s*(am|pm)?(?![\d/])\b"#, in: text) {
            let marked = m.groups[2] != nil || m.groups[3] != nil || m.groups[5] != nil || m.groups[6] != nil
                || m.whole.lowercased().hasPrefix("from")
            let startHour = Int(m.groups[1] ?? "") ?? 99
            let endHour = Int(m.groups[4] ?? "") ?? 99
            if marked && startHour < 25 && endHour < 25 {
                let startMinute = Int(m.groups[2] ?? "") ?? 0
                let endMinute = Int(m.groups[5] ?? "") ?? 0
                let endHalf = m.groups[6]?.lowercased()
                var half = m.groups[3]?.lowercased()
                if half == nil, let e = endHalf {
                    // "11-1pm" starts in the morning, "3-4pm" in the afternoon.
                    let crosses = (startHour % 12) * 60 + startMinute > (endHour % 12) * 60 + endMinute
                    half = crosses ? (e == "pm" ? "am" : "pm") : e
                }
                let start = clock(startHour, startMinute, half)
                var end = clock(endHour, endMinute, endHalf ?? (half != nil && endHour <= 12 ? half : nil))
                if end <= start { end += end + 720 > start && endHalf == nil ? 720 : 1440 }
                minutes = end - start
                let written = String(format: "at %d:%02d", startHour, startMinute) + (half.map { " " + $0 } ?? "")
                text = replace(m.range, in: text, with: written)
            }
        }

        if date == nil { (date, hasTime) = detect(&text, now: now) }

        let isReminder: Bool
        if reminder {
            isReminder = true
        } else if let prefer = prefer, prefer == .reminder || date != nil {
            isReminder = prefer == .reminder
        } else {
            // A time makes it an event; a bare day or no date at all is something to do.
            isReminder = !hasTime
        }
        return QuickAddDraft(kind: isReminder ? .reminder : .event, title: tidy(text), date: date,
                             hasTime: hasTime, minutes: min(max(minutes ?? defaultMinutes, 1), 60 * 24 * 7))
    }

    // MARK: Dates

    private static let timePattern = #"\d{1,2}[:.]\d{2}|\d{1,2}\s*[ap]\.?m\b|\bat\s+\d{1,2}\b|\b(?:noon|midday|midnight|morning|afternoon|evening|tonight)\b"#

    private static func detect(_ text: inout String, now: Date) -> (Date?, Bool) {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return (nil, false) }
        let source = text as NSString
        struct Hit { let range: NSRange; let date: Date; let timed: Bool; let words: String }
        // "Dinner" counts as a time of day for the detector, but it is the title here.
        let meals = try? NSRegularExpression(pattern: #"\b(?:breakfast|brunch|lunch|dinner|supper)\b"#, options: [.caseInsensitive])
        let masked = NSMutableString(string: text)
        for m in meals?.matches(in: text, options: [], range: NSRange(location: 0, length: source.length)) ?? [] {
            masked.replaceCharacters(in: m.range, with: String(repeating: "x", count: m.range.length))
        }
        let hits = detector.matches(in: masked as String, options: [], range: NSRange(location: 0, length: source.length)).compactMap { m -> Hit? in
            guard let d = m.date else { return nil }
            var range = m.range
            // The detector can leave the "at" or "on" behind.
            let before = source.substring(to: range.location)
            if let at = first(#"\b(?:at|on)\s+$"#, in: before) {
                range = NSRange(location: at.range.location, length: NSMaxRange(range) - at.range.location)
            }
            let words = source.substring(with: range)
            return Hit(range: range, date: d, timed: first(timePattern, in: words) != nil, words: words)
        }
        guard !hits.isEmpty else { return (nil, false) }
        let calendar = Calendar.current
        let day = hits.first { !$0.timed }
        let time = hits.first { $0.timed }
        var used = [day, time].compactMap { $0 }.map { $0.range }
        used.sort { $0.location > $1.location }

        var result: Date
        if let time = time {
            var parts = calendar.dateComponents([.hour, .minute], from: time.date)
            // "at 3" with nothing else means the afternoon; "at 03:00" and "at 9" don't.
            let exact = first(#"[ap]\.?m\b|\b0\d|morning|night|noon|midday|afternoon|evening"#, in: time.words) != nil
            if !exact, let h = parts.hour, (1...6).contains(h) { parts.hour = h + 12 }
            let base = day?.date ?? time.date
            result = calendar.date(bySettingHour: parts.hour ?? 9, minute: parts.minute ?? 0, second: 0, of: base) ?? time.date
            // A time on its own that has passed means tomorrow.
            let onlyTime = first(#"^\s*(?:at\s+)?(?:\d{1,2}(?:[:.]\d{2})?\s*(?:[ap]\.?m\.?)?|noon|midday|midnight)\s*$"#, in: time.words) != nil
            if day == nil && onlyTime && result < now {
                result = calendar.date(byAdding: .day, value: 1, to: result) ?? result
            }
        } else {
            result = calendar.startOfDay(for: day?.date ?? now)
        }
        for range in used { text = remove(range, from: text) }
        return (result, time != nil)
    }

    private static func clock(_ hour: Int, _ minute: Int, _ half: String?) -> Int {
        var h = hour
        if half == "pm" && h < 12 { h += 12 }
        if half == "am" && h == 12 { h = 0 }
        return h * 60 + minute
    }

    private static func number(_ text: String?) -> Double {
        Double((text ?? "").replacingOccurrences(of: ",", with: ".")) ?? 1
    }

    // MARK: Title

    private static func tidy(_ text: String) -> String {
        var s = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let junk = CharacterSet(charactersIn: " ,;-–—")
        s = s.trimmingCharacters(in: junk)
        while let m = first(#"\s(?:on|at|for|from|by|this|due|@)$"#, in: s) {
            s = remove(m.range, from: s).trimmingCharacters(in: junk)
        }
        if let m = first(#"^(?:on|at|for|to)\s"#, in: s) { s = remove(m.range, from: s).trimmingCharacters(in: junk) }
        guard let head = s.first else { return "" }
        return head.uppercased() + s.dropFirst()
    }

    // MARK: Regular expressions

    private struct Match {
        let range: NSRange
        let whole: String
        /// Index 0 is the whole match.
        let groups: [String?]
    }

    private static func first(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let source = text as NSString
        guard let m = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: source.length)) else { return nil }
        let groups = (0..<m.numberOfRanges).map { i -> String? in
            m.range(at: i).location == NSNotFound ? nil : source.substring(with: m.range(at: i))
        }
        return Match(range: m.range, whole: source.substring(with: m.range), groups: groups)
    }

    private static func remove(_ range: NSRange, from text: String) -> String {
        replace(range, in: text, with: " ")
    }

    private static func replace(_ range: NSRange, in text: String, with new: String) -> String {
        (text as NSString).replacingCharacters(in: range, with: new)
    }
}
