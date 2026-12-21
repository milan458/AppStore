import SwiftUI

enum ClockFormat {
    static func time(_ date: Date, zone: TimeZone = .current, h24: Bool, seconds: Bool) -> String {
        let f = DateFormatter()
        f.timeZone = zone
        if h24 {
            f.dateFormat = seconds ? "HH:mm:ss" : "HH:mm"
        } else {
            f.dateFormat = seconds ? "h:mm:ss" : "h:mm"
        }
        return f.string(from: date)
    }

    static func ampm(_ date: Date, zone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.timeZone = zone
        f.dateFormat = "a"
        return f.string(from: date)
    }

    static func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE d"
        return f.string(from: date).uppercased()
    }

    static func city(for identifier: String) -> String {
        let last = identifier.split(separator: "/").last.map(String.init) ?? identifier
        return last.replacingOccurrences(of: "_", with: " ")
    }

    static func offsetText(for zone: TimeZone, at date: Date) -> String {
        let diff = zone.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)
        if diff == 0 { return "Same time" }
        let hours = Double(diff) / 3600
        let sign = hours > 0 ? "+" : "−"
        let value = abs(hours)
        let text = value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
        return "\(sign)\(text)h"
    }
}

struct ClockTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var ticker = Ticker.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        let w = store.state.widgets
        let now = ticker.now
        if wide {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(ClockFormat.shortDate(now))
                        .font(.system(size: tile * 0.16, weight: .semibold))
                        .opacity(0.8)
                    Text(ClockFormat.time(now, h24: w.clock24Hour, seconds: false))
                        .font(.system(size: tile * 0.34, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                }
                Spacer(minLength: 0)
                if let first = w.worldClocks.first, let zone = TimeZone(identifier: first) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(ClockFormat.city(for: first))
                            .font(.system(size: tile * 0.15, weight: .medium))
                            .lineLimit(1)
                            .opacity(0.8)
                        Text(ClockFormat.time(now, zone: zone, h24: w.clock24Hour, seconds: false))
                            .font(.system(size: tile * 0.22, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                }
            }
            .padding(.horizontal, 3)
        } else {
            VStack(spacing: 0) {
                Text(ClockFormat.shortDate(now))
                    .font(.system(size: tile * 0.15, weight: .semibold))
                    .opacity(0.8)
                Text(ClockFormat.time(now, h24: w.clock24Hour, seconds: false))
                    .font(.system(size: tile * 0.27, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }
        }
    }
}

struct ClockDetail: View {
    @ObservedObject private var ticker = Ticker.shared
    @ObservedObject private var store = HarborStore.shared
    @State private var query = ""

    var body: some View {
        let w = store.state.widgets
        let now = ticker.now
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .clock) {
                Toggle("24h", isOn: $store.state.widgets.clock24Hour)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(ClockFormat.time(now, h24: w.clock24Hour, seconds: true))
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                if !w.clock24Hour {
                    Text(ClockFormat.ampm(now)).font(.title3).foregroundStyle(.secondary)
                }
            }
            Text(now.formatted(date: .complete, time: .omitted))
                .foregroundStyle(.secondary)
            Divider()
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(w.worldClocks, id: \.self) { id in
                        if let zone = TimeZone(identifier: id) {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(ClockFormat.city(for: id)).font(.system(size: 13, weight: .medium))
                                    Text(ClockFormat.offsetText(for: zone, at: now))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(ClockFormat.time(now, zone: zone, h24: w.clock24Hour, seconds: false) + (w.clock24Hour ? "" : " " + ClockFormat.ampm(now, zone: zone)))
                                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                Button {
                                    store.state.widgets.worldClocks.removeAll { $0 == id }
                                } label: {
                                    Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            HStack {
                TextField("Add city (e.g. Paris, Kolkata)", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addZone)
                Button("Add", action: addZone).disabled(match == nil)
            }
            if let m = match {
                Text("Adds \(ClockFormat.city(for: m)) · \(m)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }

    private var match: String? {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: " ", with: "_")
        guard q.count >= 2 else { return nil }
        let ids = TimeZone.knownTimeZoneIdentifiers
        return ids.first { ClockFormat.city(for: $0).lowercased().replacingOccurrences(of: " ", with: "_").hasPrefix(q) }
            ?? ids.first { $0.lowercased().contains(q) }
    }

    private func addZone() {
        guard let m = match, !store.state.widgets.worldClocks.contains(m) else { return }
        store.state.widgets.worldClocks.append(m)
        query = ""
    }
}

// MARK: - Day & year progress

enum ProgressMath {
    static func fraction(of component: Calendar.Component, at date: Date) -> Double {
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: component, for: date) else { return 0 }
        return date.timeIntervalSince(interval.start) / interval.duration
    }

    static func daysLeftInYear(_ date: Date) -> Int {
        let cal = Calendar.current
        guard let interval = cal.dateInterval(of: .year, for: date) else { return 0 }
        return cal.dateComponents([.day], from: date, to: interval.end).day ?? 0
    }
}

struct ProgressTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let day = ProgressMath.fraction(of: .day, at: ticker.now)
        let year = ProgressMath.fraction(of: .year, at: ticker.now)
        if wide {
            VStack(alignment: .leading, spacing: 3) {
                row("Day", day)
                row("Year", year)
            }
            .padding(.horizontal, 3)
        } else {
            ZStack {
                RingView(progress: year, lineWidth: tile * 0.07)
                    .padding(tile * 0.04)
                VStack(spacing: -2) {
                    Text("\(Int(year * 100))%")
                        .font(.system(size: tile * 0.22, weight: .bold, design: .rounded))
                    Text("YEAR").font(.system(size: tile * 0.11, weight: .semibold)).opacity(0.75)
                }
            }
        }
    }

    private func row(_ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text(label).font(.system(size: tile * 0.15, weight: .semibold))
                Spacer()
                Text("\(Int(value * 100))%").font(.system(size: tile * 0.15, weight: .bold)).monospacedDigit()
            }
            MeterBar(value: value, tint: .white, height: tile * 0.08)
        }
    }
}

struct ProgressDetail: View {
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let now = ticker.now
        VStack(alignment: .leading, spacing: 14) {
            WidgetHeader(kind: .progress)
            item("Today", ProgressMath.fraction(of: .day, at: now))
            item("This week", ProgressMath.fraction(of: .weekOfYear, at: now))
            item("This month", ProgressMath.fraction(of: .month, at: now))
            item("This year", ProgressMath.fraction(of: .year, at: now))
            Text("\(ProgressMath.daysLeftInYear(now)) days left in \(Calendar.current.component(.year, from: now))")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(16)
    }

    private func item(_ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.system(size: 13, weight: .medium))
                Spacer()
                Text(String(format: "%.1f%%", value * 100)).monospacedDigit().foregroundStyle(.secondary)
            }
            MeterBar(value: value, tint: .accentColor, height: 8)
        }
    }
}
