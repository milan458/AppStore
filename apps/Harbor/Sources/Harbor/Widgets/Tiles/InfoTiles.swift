import AppKit
import SwiftUI

// MARK: - Weather

extension WeatherService {
    /// Sunrise and sunset for today, in the forecast's own time zone.
    var sunTimes: (Date, Date)? {
        guard let daily = forecast?.daily, let rise = daily.sunrise?.first, let set = daily.sunset?.first else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        if let offset = forecast?.utc_offset_seconds {
            f.timeZone = TimeZone(secondsFromGMT: offset)
        }
        guard let r = f.date(from: rise), let s = f.date(from: set) else { return nil }
        return (r, s)
    }

    /// Up to `count` daily rows: (short day name, code, max, min).
    func days(_ count: Int) -> [(String, Int, Double, Double)] {
        guard let daily = forecast?.daily else { return [] }
        let parse = DateFormatter()
        parse.dateFormat = "yyyy-MM-dd"
        let out = DateFormatter()
        out.dateFormat = "EEE"
        var result: [(String, Int, Double, Double)] = []
        for i in daily.time.indices {
            guard i < daily.weather_code.count, i < daily.temperature_2m_max.count, i < daily.temperature_2m_min.count else { break }
            let name = i == 0 ? "Today" : (parse.date(from: daily.time[i]).map { out.string(from: $0) } ?? daily.time[i])
            result.append((name, daily.weather_code[i], daily.temperature_2m_max[i], daily.temperature_2m_min[i]))
            if result.count >= count { break }
        }
        return result
    }
}

struct WeatherTile: View {
    let base: TileContext
    @ObservedObject private var service = WeatherService.shared
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var ticker = Ticker.shared

    init(ctx: TileContext) { base = ctx }

    /// v1.10: the tile is the sky, so text on it is white whatever the look. Without a tile, or
    /// before there is any weather, it is drawn like the others.
    private var ctx: TileContext {
        guard base.framed, service.forecast?.current != nil else { return base }
        var c = base
        c.scene = .onScene
        return c
    }

    var body: some View {
        if let current = service.forecast?.current {
            let day = (current.is_day ?? 1) == 1
            Group {
                switch ctx.size {
                case .small:
                    VStack(spacing: -1) {
                        symbol(current.weather_code, day: day, scale: 0.4)
                        Text(temp(current.temperature_2m)).font(ctx.number(0.25))
                        Text(shortCity).font(ctx.text(0.115, .semibold)).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .tileFill()
                case .medium:
                    if ctx.resolvedStyle == "sun" {
                        sunArc(current)
                    } else if ctx.resolvedStyle == "hourly" {
                        hourly
                    } else if ctx.resolvedStyle == "days" {
                        days(3)
                    } else {
                        now(current, day: day)
                    }
                case .wide:
                    HStack(spacing: ctx.pad) {
                        HStack(spacing: 4) {
                            symbol(current.weather_code, day: day, scale: 0.6)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(temp(current.temperature_2m)).font(ctx.number(0.32))
                                Text(WeatherCode.text(current.weather_code)).font(ctx.caption).lineLimit(1).minimumScaleFactor(0.7)
                                Text(shortCity).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                        TileDivider()
                        days(4)
                    }
                }
            }
            .tileFill() // The sky behind reaches every edge.
            .foregroundStyle(ctx.ink.primary)
            .environment(\.tileInk, ctx.ink)
            .background {
                if ctx.framed {
                    SkyFill(code: current.weather_code, day: day, deep: ctx.size != .medium || ctx.resolvedStyle != "now").bleed(ctx)
                }
            }
        } else {
            VStack(spacing: 1) {
                WidgetArt(kind: .weather, side: ctx.tile * 0.48)
                Text(service.hasLocation ? (service.loading ? "Loading" : "Offline") : "Set city")
                    .font(ctx.caption).foregroundStyle(ctx.ink.secondary)
            }
            .tileFill()
        }
    }

    /// The temperature over the city, with the sky itself on the right.
    private func now(_ current: ForecastResponse.Current, day: Bool) -> some View {
        ZStack(alignment: .trailing) {
            symbol(current.weather_code, day: day, scale: 0.86)
                .offset(x: ctx.pad * 0.6)
            VStack(alignment: .leading, spacing: 0) {
                Text(temp(current.temperature_2m)).font(ctx.number(0.38)).lineLimit(1)
                Text(shortCity).font(ctx.text(0.16, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: ctx.tile * 1.05, alignment: .leading)
            }
            .tileFill(.leading)
        }
        .tileFill()
    }

    /// The days after today.
    private func days(_ count: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(service.days(count + 1).dropFirst().enumerated()), id: \.offset) { pair in
                VStack(spacing: 0) {
                    Text(pair.element.0).font(ctx.caption).foregroundStyle(ctx.ink.secondary)
                    symbol(pair.element.1, day: true, scale: 0.3)
                    Text("\(Int(pair.element.2.rounded()))° \(Int(pair.element.3.rounded()))°")
                        .font(ctx.number(0.12, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var hourly: some View {
        let hours = Array(service.upcomingHours.prefix(5))
        return HStack(spacing: 0) {
            ForEach(Array(hours.enumerated()), id: \.offset) { pair in
                VStack(spacing: 1) {
                    Text(pair.offset == 0 ? "Now" : pair.element.0).font(ctx.caption)
                        .foregroundStyle(pair.offset == 0 ? ctx.accent : ctx.ink.secondary)
                    symbol(pair.element.2, day: true, scale: 0.3)
                    Text("\(Int(pair.element.1.rounded()))°").font(ctx.number(0.14))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func sunArc(_ current: ForecastResponse.Current) -> some View {
        let times = service.sunTimes
        let now = ticker.now
        var progress = 0.0
        if let t = times, t.1 > t.0 {
            progress = now.timeIntervalSince(t.0) / t.1.timeIntervalSince(t.0)
        }
        return VStack(spacing: 1) {
            ZStack(alignment: .topTrailing) {
                SunArc(progress: progress, tint: ctx.tint(HarborTheme.accentWarn))
                Text(temp(current.temperature_2m)).font(ctx.number(0.17)).foregroundStyle(ctx.ink.secondary)
            }
            HStack {
                Label(times.map { EventFormat.time($0.0) } ?? "–", systemImage: "sunrise.fill")
                Spacer(minLength: 2)
                Label(times.map { EventFormat.time($0.1) } ?? "–", systemImage: "sunset.fill")
            }
            .font(ctx.number(0.12, .medium))
            .foregroundStyle(ctx.ink.secondary)
            .labelStyle(CompactLabelStyle())
            .lineLimit(1)
        }
    }

    private func symbol(_ code: Int, day: Bool, scale: CGFloat) -> some View {
        SkyArt(code: code, day: day, side: max(12, ctx.tile * scale))
    }

    private func temp(_ value: Double) -> String { "\(Int(value.rounded()))°" }

    private var shortCity: String {
        store.state.widgets.weatherCity.components(separatedBy: ",").first ?? ""
    }
}

/// Icon and title with a small gap (Label's default gap is too wide for tiles).
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
            configuration.title
        }
    }
}

// MARK: - Currency

struct CurrencyTile: View {
    let ctx: TileContext
    @ObservedObject private var service = CurrencyService.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        let from = store.state.widgets.currencyFrom
        let to = store.state.widgets.currencyTo
        Group {
            switch ctx.size {
            case .small:
                VStack(spacing: 0) {
                    Text("1 \(from)").font(ctx.caption).foregroundStyle(ctx.ink.secondary)
                    Text(rate(from, to)).font(ctx.number(0.24)).lineLimit(1).minimumScaleFactor(0.4)
                    Text(to).font(ctx.caption).foregroundStyle(ctx.accent)
                }
                .tileFill()
            case .medium:
                pairBlock(from, to)
            case .wide:
                HStack(spacing: ctx.pad) {
                    pairBlock(from, to, stacked: true)
                    TileDivider()
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(others(from, to), id: \.self) { code in
                            HStack {
                                Text(code).foregroundStyle(ctx.ink.secondary)
                                Spacer(minLength: 2)
                                Text(rate(from, code))
                            }
                            .font(ctx.number(0.13, .medium))
                            .lineLimit(1)
                        }
                    }
                    .frame(width: ctx.tile * 1.05)
                }
            }
        }
        .onAppear { service.refreshIfStale() }
    }

    /// `stacked` moves the target code to the first line, for the narrow half of a wide tile.
    private func pairBlock(_ from: String, _ to: String, stacked: Bool = false) -> some View {
        HStack(spacing: ctx.pad) {
            VStack(alignment: .leading, spacing: 0) {
                Text(stacked ? "1 \(from) in \(to)" : "1 \(from) =").font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(rate(from, to)).font(ctx.number(0.3)).lineLimit(1).minimumScaleFactor(0.5)
                    if !stacked {
                        Text(to).font(ctx.caption).foregroundStyle(ctx.accent).fixedSize()
                    }
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            Button {
                store.state.widgets.currencyFrom = to
                store.state.widgets.currencyTo = from
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(ctx.symbol(0.15))
                    .frame(width: ctx.inner * 0.5, height: ctx.inner * 0.5)
                    .background(Circle().fill(ctx.ink.well))
            }
            .buttonStyle(TilePressStyle())
            .help("Swap currencies")
        }
    }

    private func rate(_ from: String, _ to: String) -> String {
        guard let value = service.rates.convert(1, from: from, to: to) else { return "–" }
        return CurrencyService.format(value, code: to)
    }

    private func others(_ from: String, _ to: String) -> [String] {
        Array(store.state.widgets.currencyFavorites.filter { $0 != from && $0 != to }.prefix(3))
    }
}

// MARK: - Colour picker

struct ColorPickerTile: View {
    let ctx: TileContext
    @ObservedObject private var store = ColorStore.shared

    var body: some View {
        switch ctx.size {
        case .small:
            VStack(spacing: 2) {
                if store.colors.isEmpty {
                    WidgetArt(kind: .colorPicker, side: ctx.inner * 0.66)
                } else {
                    swatch(store.colors.first, side: ctx.inner * 0.62)
                }
                Text(store.colors.first ?? "Pick")
                    .font(store.colors.isEmpty ? ctx.caption : .system(size: max(7.5, ctx.tile * 0.12), weight: .medium, design: .monospaced))
                    .foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.6)
            }
            .tileFill()
        case .medium:
            HStack(spacing: ctx.pad) {
                pickButton
                VStack(alignment: .leading, spacing: 0) {
                    Text(store.colors.first ?? "No colour yet")
                        .font(.system(size: max(8, ctx.tile * 0.19), weight: .semibold, design: .monospaced))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    HStack(spacing: 3) {
                        ForEach(Array(store.colors.dropFirst().prefix(3)), id: \.self) { hex in
                            swatch(hex, side: ctx.tile * 0.18)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        case .wide:
            HStack(spacing: 5) {
                pickButton
                ForEach(Array(store.colors.prefix(6)), id: \.self) { hex in
                    Button {
                        store.copy(hex)
                    } label: {
                        VStack(spacing: 1) {
                            swatch(hex, side: ctx.inner * 0.6)
                            Text(hex.replacingOccurrences(of: "#", with: ""))
                                .font(.system(size: max(7, ctx.tile * 0.1), weight: .medium, design: .monospaced))
                                .foregroundStyle(store.lastCopied == hex ? ctx.accent : ctx.ink.tertiary)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(TilePressStyle())
                    .help("Copy \(hex)")
                }
                if store.colors.isEmpty {
                    Text("No colours yet").font(ctx.body).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var pickButton: some View {
        IconToggleButton(symbol: "eyedropper", isOn: true, tint: ctx.accent, diameter: ctx.inner * 0.62, help: "Pick a colour from the screen") {
            store.pick()
        }
    }

    private func swatch(_ hex: String?, side: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
            .fill(hex.map { Color(hex: $0) } ?? ctx.ink.well)
            .frame(width: side, height: side)
            .overlay(RoundedRectangle(cornerRadius: side * 0.28, style: .continuous).strokeBorder(ctx.ink.divider, lineWidth: 0.75))
    }
}

// MARK: - Unit converter

struct ConverterTile: View {
    let ctx: TileContext

    private static let samples: [(String, String)] = {
        func fmt(_ v: Double) -> String { UnitNames.format(v) }
        let km = Measurement(value: 1, unit: UnitLength.miles).converted(to: .kilometers).value
        let kg = Measurement(value: 1, unit: UnitMass.pounds).converted(to: .kilograms).value
        let c = Measurement(value: 70, unit: UnitTemperature.fahrenheit).converted(to: .celsius).value
        return [("1 mi", "\(fmt(km)) km"), ("1 lb", "\(fmt(kg)) kg"), ("70 °F", "\(fmt(c)) °C")]
    }()

    var body: some View {
        switch ctx.size {
        case .small:
            VStack(spacing: 1) {
                WidgetArt(kind: .converter, side: ctx.tile * 0.5)
                Text("Units").font(ctx.caption).foregroundStyle(ctx.ink.secondary)
            }
            .tileFill()
        case .medium:
            VStack(alignment: .leading, spacing: 1) {
                Text("Convert").font(ctx.caption).foregroundStyle(ctx.accent)
                ForEach(Array(ConverterTile.samples.prefix(2).enumerated()), id: \.offset) { pair in
                    row(pair.element)
                }
            }
            .tileFill(.leading)
        case .wide:
            HStack(spacing: ctx.pad) {
                WidgetArt(kind: .converter, side: ctx.tile * 0.6)
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(ConverterTile.samples.enumerated()), id: \.offset) { pair in
                        row(pair.element)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func row(_ pair: (String, String)) -> some View {
        HStack(spacing: 3) {
            Text(pair.0).foregroundStyle(ctx.ink.secondary)
            Text("=").foregroundStyle(ctx.ink.tertiary)
            Text(pair.1)
        }
        .font(ctx.number(0.14, .medium))
        .lineLimit(1)
    }
}

// MARK: - Emoji

struct EmojiTile: View {
    let ctx: TileContext
    @ObservedObject private var store = EmojiStore.shared

    private static let fallback = ["😀", "👍", "🔥", "❤️", "✅", "🎉", "🙏", "😂", "✨", "👀", "💡", "🚀", "😅", "🤔", "👏", "💯"]

    var body: some View {
        switch ctx.size {
        case .small: grid(columns: 2, rows: 2)
        case .medium: grid(columns: 4, rows: 2)
        case .wide: grid(columns: 8, rows: 2)
        }
    }

    private var pool: [String] {
        var list = store.recent
        for e in EmojiTile.fallback where !list.contains(e) { list.append(e) }
        return list
    }

    private func grid(columns: Int, rows: Int) -> some View {
        let items = Array(pool.prefix(columns * rows))
        return VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<columns, id: \.self) { c in
                        let i = r * columns + c
                        if i < items.count {
                            Button {
                                store.use(items[i])
                            } label: {
                                Text(items[i])
                                    .font(.system(size: ctx.inner * 0.36))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(TilePressStyle())
                            .help("Copy \(items[i])")
                        }
                    }
                }
            }
        }
    }
}
