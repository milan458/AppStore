import Foundation

/// One value a made style can use, with examples for the brief, the checks and the previews.
struct MadeValue: Equatable {
    let name: String
    let about: String
    let example: String
    /// The longest it usually gets.
    var long = ""

    init(_ name: String, _ about: String, _ example: String, long: String = "") {
        self.name = name
        self.about = about
        self.example = example
        self.long = long
    }
}

struct MadeShelf {
    var texts: [MadeValue] = []
    var parts: [MadeValue] = []
    var series: [MadeValue] = []
    var pictures: [String] = []

    static func + (a: MadeShelf, b: MadeShelf) -> MadeShelf {
        MadeShelf(texts: a.texts + b.texts, parts: a.parts + b.parts, series: a.series + b.series, pictures: a.pictures + b.pictures)
    }

    /// Made-up values, for the checks and for previews of widgets with nothing to show yet.
    func sample(long: Bool = false) -> MadeValues {
        var v = MadeValues()
        for t in texts { v.texts[t.name] = long && !t.long.isEmpty ? t.long : t.example }
        for p in parts { v.parts[p.name] = Double(p.example) ?? 0.5 }
        let wave: [Double] = (0..<30).map { i in
            let t = Double(i)
            return 0.45 + 0.3 * sin(t * 0.7) + 0.12 * sin(t * 1.9)
        }
        for s in series { v.series[s.name] = wave }
        return v
    }
}

/// Which values each widget offers. Only these names are ever sent to Claude, never what they hold.
enum MadeCatalog {
    static let widgets = ["clock", "weather", "calendar", "progress", "dateInfo", "reminders", "pomodoro", "timer", "stopwatch", "countdown", "nowPlaying",
                          "water", "habits", "fasting", "moonPhase", "battery", "cpu", "memory", "disk", "network", "systemStats"]

    private static let date = MadeShelf(texts: [
        MadeValue("weekday", "day of the week", "Wednesday"), MadeValue("weekdayShort", "", "Wed"), MadeValue("day", "day of the month", "23", long: "28"),
        MadeValue("month", "", "December", long: "September"), MadeValue("monthShort", "", "Dec"), MadeValue("year", "", "2026")
    ])

    private static let time = MadeShelf(texts: [
        MadeValue("time", "", "9:41", long: "12:58"), MadeValue("hour", "", "9", long: "12"), MadeValue("minute", "always two digits", "41"),
        MadeValue("second", "always two digits", "36"), MadeValue("ampm", "empty when the clock is 24-hour", "AM")
    ], parts: [
        MadeValue("hourTurn", "once round a 12-hour dial", "0.807"), MadeValue("minuteTurn", "once round per hour", "0.683"),
        MadeValue("secondTurn", "once round per minute", "0.6"), MadeValue("dayPart", "how much of the day has gone: 0 at midnight, 0.5 at noon", "0.403")
    ])

    private static func gauge(_ what: String, label: String, detail: String, history: Bool = true) -> MadeShelf {
        MadeShelf(texts: [MadeValue("percent", "", "42%", long: "100%"), MadeValue("detail", "", detail, long: "128.45 GB used"), MadeValue("label", "short name", label)],
                  parts: [MadeValue("level", what, "0.42")],
                  series: history ? [MadeValue("history", "the last minute or so", "")] : [])
    }

    static func shelf(_ widget: String) -> MadeShelf? {
        switch widget {
        case "clock": return time + date
        case "progress", "dateInfo":
            return date + MadeShelf(texts: [
                MadeValue("dayPercent", "", "40%", long: "100%"), MadeValue("monthPercent", "", "72%", long: "100%"), MadeValue("yearPercent", "", "97%", long: "100%"),
                MadeValue("week", "week number", "52"), MadeValue("yearDay", "day of the year", "357")
            ], parts: [MadeValue("dayPart", "how much of the day has gone", "0.403"), MadeValue("monthPart", "", "0.72"), MadeValue("yearPart", "", "0.975")])
        case "weather":
            return MadeShelf(texts: [
                MadeValue("temp", "now", "21°", long: "-12°"), MadeValue("high", "today", "24°", long: "-10°"), MadeValue("low", "tonight", "15°", long: "-18°"),
                MadeValue("city", "", "Lisbon", long: "San Francisco"), MadeValue("condition", "", "Partly cloudy", long: "Thunderstorm"),
                MadeValue("icon", "SF Symbols name, for an icon layer only", "cloud.sun.fill"), MadeValue("rain", "chance of rain", "20%", long: "100%"),
                MadeValue("sunrise", "", "7:48 AM", long: "10:48 AM"), MadeValue("sunset", "", "5:20 PM", long: "10:20 PM")
            ], parts: [
                MadeValue("tempPart", "where it is between today's low and high", "0.66"), MadeValue("sunPart", "0 at sunrise, 1 at sunset", "0.35"),
                MadeValue("daylight", "1 by day, 0 at night", "1"), MadeValue("rainPart", "chance of rain", "0.2")
            ])
        case "calendar":
            return date + MadeShelf(texts: [MadeValue("next", "title of the next event", "Design review", long: "Quarterly planning with the team"), MadeValue("nextTime", "when it starts", "in 25 min", long: "11:30 AM"),
                                            MadeValue("count", "events still to come today", "3", long: "12")],
                                    parts: [MadeValue("dayPart", "how much of the day has gone", "0.403"), MadeValue("hasNext", "1 when there is a next event", "1")])
        case "reminders":
            return MadeShelf(texts: [MadeValue("count", "still to do", "4", long: "23"), MadeValue("overdue", "how many are late", "1", long: "12"),
                                     MadeValue("next", "the first one", "Book the dentist", long: "Send the signed papers back")],
                             parts: [MadeValue("hasAny", "1 when something is left to do", "1"), MadeValue("isLate", "1 when something is late", "1")])
        case "pomodoro":
            return MadeShelf(texts: [MadeValue("left", "time left", "18:24"), MadeValue("phase", "", "Focus", long: "Short Break"), MadeValue("done", "sessions finished today", "3", long: "12")],
                             parts: [MadeValue("part", "how much of this session has gone", "0.26"), MadeValue("running", "1 while running, 0 when paused", "1"), MadeValue("isFocus", "1 for focus, 0 for a break", "1")])
        case "timer":
            return MadeShelf(texts: [MadeValue("left", "time left", "3:12", long: "59:59")],
                             parts: [MadeValue("part", "how much has gone", "0.36"), MadeValue("running", "1 while running", "1")])
        case "stopwatch":
            return MadeShelf(texts: [MadeValue("elapsed", "", "2:07", long: "59:59"), MadeValue("laps", "", "2", long: "12")],
                             parts: [MadeValue("secondTurn", "once round per minute", "0.12"), MadeValue("minuteTurn", "once round per hour", "0.035"), MadeValue("running", "1 while running", "1")])
        case "countdown":
            return MadeShelf(texts: [MadeValue("days", "", "12", long: "365"), MadeValue("title", "", "Lisbon trip", long: "Grandma's birthday"), MadeValue("words", "", "days to go", long: "days to go"),
                                     MadeValue("date", "", "4 Jan")],
                             parts: [MadeValue("near", "0 when 60 days or more away, 1 on the day", "0.8")])
        case "nowPlaying":
            return MadeShelf(texts: [MadeValue("title", "", "Harbour Lights", long: "The Long Way Back Home Again"), MadeValue("artist", "", "The Tides", long: "Northern Coastal Orchestra")],
                             parts: [MadeValue("playing", "1 while playing, 0 when paused", "1"), MadeValue("volume", "", "0.6")], pictures: ["artwork"])
        case "water":
            return MadeShelf(texts: [MadeValue("count", "glasses drunk today", "5", long: "12"), MadeValue("goal", "", "8", long: "12"), MadeValue("left", "glasses to go", "3", long: "12")],
                             parts: [MadeValue("part", "how much of the goal is done", "0.625")])
        case "habits":
            return MadeShelf(texts: [MadeValue("done", "done today", "3", long: "10"), MadeValue("total", "", "5", long: "12"), MadeValue("left", "", "2", long: "10")],
                             parts: [MadeValue("part", "how many are done", "0.6")])
        case "fasting":
            return MadeShelf(texts: [MadeValue("elapsed", "", "9h 20m", long: "16h 45m"), MadeValue("goal", "hours", "16h"), MadeValue("state", "", "Fasting", long: "Not started")],
                             parts: [MadeValue("part", "how much of the goal is done", "0.58"), MadeValue("running", "1 while fasting", "1")])
        case "moonPhase":
            return MadeShelf(texts: [MadeValue("name", "", "Waxing Gibbous", long: "Waning Crescent"), MadeValue("percent", "how much is lit", "78%", long: "100%"), MadeValue("fullIn", "days to the next full moon", "4", long: "29")],
                             parts: [MadeValue("age", "0 new, 0.5 full, 1 new again", "0.36"), MadeValue("lit", "how much is lit", "0.78")])
        case "battery":
            return MadeShelf(texts: [MadeValue("percent", "", "76%", long: "100%"), MadeValue("state", "", "On battery", long: "Charging")],
                             parts: [MadeValue("level", "charge", "0.76"), MadeValue("charging", "1 while charging", "0")])
        case "cpu": return gauge("processor load", label: "CPU", detail: "10 cores")
        case "memory": return gauge("memory in use", label: "Memory", detail: "11.2 GB used")
        case "disk": return gauge("disk space in use", label: "Disk", detail: "218 GB free", history: false)
        case "network":
            return MadeShelf(texts: [MadeValue("down", "download speed", "2.4 MB/s", long: "128.4 MB/s"), MadeValue("up", "upload speed", "180 KB/s", long: "128.4 MB/s")],
                             series: [MadeValue("downHistory", "", ""), MadeValue("upHistory", "", "")])
        case "systemStats":
            return MadeShelf(texts: [MadeValue("cpu", "", "18%", long: "100%"), MadeValue("ram", "", "64%", long: "100%"), MadeValue("disk", "space used", "71%", long: "100%"), MadeValue("battery", "", "76%", long: "100%")],
                             parts: [MadeValue("cpuPart", "", "0.18"), MadeValue("ramPart", "", "0.64"), MadeValue("diskPart", "", "0.71"), MadeValue("batteryPart", "", "0.76")],
                             series: [MadeValue("cpuHistory", "", ""), MadeValue("ramHistory", "", "")])
        default: return nil
        }
    }
}
