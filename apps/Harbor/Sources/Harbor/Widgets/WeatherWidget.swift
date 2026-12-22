import SwiftUI

struct GeoResult: Decodable, Identifiable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
    let country: String?
    let admin1: String?

    var label: String {
        [name, admin1, country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

struct GeoResponse: Decodable {
    let results: [GeoResult]?
}

struct ForecastResponse: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double
        let apparent_temperature: Double?
        let relative_humidity_2m: Double?
        let wind_speed_10m: Double?
        let weather_code: Int
        let is_day: Int?
    }
    struct Hourly: Decodable {
        let time: [String]
        let temperature_2m: [Double]
        let weather_code: [Int]
    }
    struct Daily: Decodable {
        let time: [String]
        let weather_code: [Int]
        let temperature_2m_max: [Double]
        let temperature_2m_min: [Double]
        let precipitation_probability_max: [Int?]?
        let sunrise: [String]?
        let sunset: [String]?
        let uv_index_max: [Double?]?
    }
    let current: Current
    let hourly: Hourly?
    let daily: Daily?
    let utc_offset_seconds: Int?
}

enum WeatherCode {
    static func symbol(_ code: Int, day: Bool = true) -> String {
        switch code {
        case 0: return day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 65, 66, 67, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func text(_ code: Int) -> String {
        switch code {
        case 0: return "Clear"
        case 1: return "Mostly clear"
        case 2: return "Partly cloudy"
        case 3: return "Overcast"
        case 45, 48: return "Fog"
        case 51, 53, 55: return "Drizzle"
        case 56, 57: return "Freezing drizzle"
        case 61, 63, 65: return "Rain"
        case 66, 67: return "Freezing rain"
        case 71, 73, 75, 77: return "Snow"
        case 80, 81, 82: return "Showers"
        case 85, 86: return "Snow showers"
        case 95: return "Thunderstorm"
        case 96, 99: return "Thunderstorm, hail"
        default: return "—"
        }
    }
}

/// Keyless weather from Open-Meteo (open-meteo.com).
@MainActor
final class WeatherService: ObservableObject {
    static let shared = WeatherService()

    @Published private(set) var forecast: ForecastResponse?
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var updated: Date?
    @Published private(set) var searchResults: [GeoResult] = []
    private var timer: Timer?

    var hasLocation: Bool {
        !HarborStore.shared.widgets.weatherCity.isEmpty
    }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1200, repeats: true) { _ in
            MainActor.assumeIsolated { WeatherService.shared.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
    }

    func refresh() {
        let w = HarborStore.shared.widgets
        guard !w.weatherCity.isEmpty else { return }
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        var items = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", w.weatherLatitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", w.weatherLongitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,uv_index_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "6")
        ]
        if w.weatherFahrenheit {
            items.append(URLQueryItem(name: "temperature_unit", value: "fahrenheit"))
            items.append(URLQueryItem(name: "wind_speed_unit", value: "mph"))
        }
        comps.queryItems = items
        guard let url = comps.url else { return }
        loading = true
        Task { [weak self] in
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                let decoded = try JSONDecoder().decode(ForecastResponse.self, from: data)
                self?.forecast = decoded
                self?.error = nil
                self?.updated = Date()
            } catch {
                self?.error = "Couldn't load weather (\(error.localizedDescription))"
            }
            self?.loading = false
        }
    }

    #if DEBUG
    func loadSample() {
        let day = DateFormatter()
        day.dateFormat = "yyyy-MM-dd"
        let days = (0..<6).map { day.string(from: Date().addingTimeInterval(86400 * Double($0))) }
        let hours = days.prefix(2).flatMap { d in (0..<24).map { "\(d)T" + String(format: "%02d:00", $0) } }
        let json: [String: Any] = [
            "current": ["temperature_2m": 2.4, "apparent_temperature": -1.2, "relative_humidity_2m": 89,
                        "wind_speed_10m": 10.4, "weather_code": 2, "is_day": 1] as [String: Any],
            "hourly": ["time": Array(hours), "temperature_2m": hours.indices.map { Double($0 % 9) - 2 },
                       "weather_code": hours.indices.map { [0, 2, 3, 61][$0 / 3 % 4] }] as [String: Any],
            "daily": ["time": days, "weather_code": [2, 3, 61, 71, 0, 1],
                      "temperature_2m_max": [7, 5, 6, 1, 3, 8], "temperature_2m_min": [1, 0, 2, -4, -3, 0],
                      "precipitation_probability_max": [10, 35, 80, 65, 0, 5], "uv_index_max": [1.4, 1, 0.5, 0.6, 1.8, 2],
                      "sunrise": days.map { $0 + "T07:17" }, "sunset": days.map { $0 + "T16:32" }] as [String: Any],
            "utc_offset_seconds": TimeZone.current.secondsFromGMT()
        ]
        HarborStore.shared.state.widgets.weatherCity = "New York"
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return }
        forecast = try? JSONDecoder().decode(ForecastResponse.self, from: data)
        updated = Date()
    }
    #endif

    func searchCities(_ name: String) {
        let q = name.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else {
            searchResults = []
            return
        }
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        comps.queryItems = [URLQueryItem(name: "name", value: q), URLQueryItem(name: "count", value: "6"),
                            URLQueryItem(name: "language", value: "en"), URLQueryItem(name: "format", value: "json")]
        guard let url = comps.url else { return }
        Task { [weak self] in
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                let decoded = try JSONDecoder().decode(GeoResponse.self, from: data)
                self?.searchResults = decoded.results ?? []
            } catch {
                self?.searchResults = []
            }
        }
    }

    func choose(_ place: GeoResult) {
        HarborStore.shared.state.widgets.weatherCity = place.label
        HarborStore.shared.state.widgets.weatherLatitude = place.latitude
        HarborStore.shared.state.widgets.weatherLongitude = place.longitude
        searchResults = []
        refresh()
    }

    var unit: String { HarborStore.shared.widgets.weatherFahrenheit ? "°F" : "°C" }

    /// Next 12 hourly entries from now.
    var upcomingHours: [(String, Double, Int)] {
        guard let hourly = forecast?.hourly else { return [] }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        if let offset = forecast?.utc_offset_seconds {
            f.timeZone = TimeZone(secondsFromGMT: offset)
        }
        let out = DateFormatter()
        out.dateFormat = "HH"
        out.timeZone = f.timeZone
        let now = Date().addingTimeInterval(-3600)
        var result: [(String, Double, Int)] = []
        for i in hourly.time.indices {
            guard let d = f.date(from: hourly.time[i]), d >= now else { continue }
            if i < hourly.temperature_2m.count && i < hourly.weather_code.count {
                result.append((out.string(from: d), hourly.temperature_2m[i], hourly.weather_code[i]))
            }
            if result.count >= 12 { break }
        }
        return result
    }
}

/// A weather symbol whose clouds, sun and rain can be seen on light panels too: the system's
/// multicolour version draws clouds in white.
struct WeatherGlyph: View {
    let symbol: String

    private static let cloud = HarborTheme.adaptive(dark: 0xF5F5F7, light: 0x64748B)
    private static let sun = HarborTheme.adaptive(dark: 0xFACC15, light: 0xD97706)
    private static let moon = HarborTheme.adaptive(dark: 0xCBD5E1, light: 0x4F46E5)

    var body: some View {
        let image = Image(systemName: symbol).symbolRenderingMode(.palette)
        switch symbol {
        case "sun.max.fill":
            image.foregroundStyle(WeatherGlyph.sun, WeatherGlyph.sun)
        case "moon.stars.fill":
            image.foregroundStyle(WeatherGlyph.moon, WeatherGlyph.sun)
        case "cloud.sun.fill":
            image.foregroundStyle(WeatherGlyph.cloud, WeatherGlyph.sun)
        case "cloud.moon.fill":
            image.foregroundStyle(WeatherGlyph.cloud, WeatherGlyph.moon)
        case "cloud.bolt.rain.fill":
            image.foregroundStyle(WeatherGlyph.cloud, WeatherGlyph.sun, HarborTheme.accentWater)
        case "cloud.fill", "cloud.fog.fill":
            image.foregroundStyle(WeatherGlyph.cloud, WeatherGlyph.cloud)
        default:
            image.foregroundStyle(WeatherGlyph.cloud, HarborTheme.accentWater)
        }
    }
}

struct WeatherDetail: View {
    @ObservedObject private var service = WeatherService.shared
    @ObservedObject private var store = HarborStore.shared
    @State private var query = ""
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .weather) {
                Picker("", selection: Binding(
                    get: { store.state.widgets.weatherFahrenheit },
                    set: { value in
                        store.state.widgets.weatherFahrenheit = value
                        service.refresh()
                    }
                )) {
                    Text("°C").tag(false)
                    Text("°F").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 80)
                Button { editing.toggle() } label: { Image(systemName: "location.magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Change city")
            }
            if editing || !service.hasLocation {
                citySearch
            }
            if let f = service.forecast {
                let day = (f.current.is_day ?? 1) == 1
                HStack(spacing: 12) {
                    WeatherGlyph(symbol: WeatherCode.symbol(f.current.weather_code, day: day))
                        .font(.system(size: 44))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Int(f.current.temperature_2m.rounded()))\(service.unit)")
                            .font(.system(size: 34, weight: .bold))
                        Text("\(WeatherCode.text(f.current.weather_code)) · \(store.state.widgets.weatherCity)")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                factGrid(f)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(service.upcomingHours.enumerated()), id: \.offset) { pair in
                            VStack(spacing: 4) {
                                Text(pair.element.0).font(.system(size: 10)).foregroundStyle(.secondary)
                                WeatherGlyph(symbol: WeatherCode.symbol(pair.element.2))
                                Text("\(Int(pair.element.1.rounded()))°").font(.system(size: 11, weight: .semibold))
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                Divider()
                if let daily = f.daily {
                    VStack(spacing: 5) {
                        ForEach(daily.time.indices, id: \.self) { i in
                            if i < daily.weather_code.count && i < daily.temperature_2m_max.count && i < daily.temperature_2m_min.count {
                                HStack {
                                    Text(dayName(daily.time[i], index: i)).frame(width: 70, alignment: .leading)
                                    WeatherGlyph(symbol: WeatherCode.symbol(daily.weather_code[i])).frame(width: 24)
                                    if let probs = daily.precipitation_probability_max, i < probs.count, let p = probs[i], p > 0 {
                                        Text("\(p)%").font(.system(size: 10)).foregroundStyle(HarborTheme.accentWater).frame(width: 32)
                                    } else {
                                        Spacer().frame(width: 32)
                                    }
                                    Spacer()
                                    Text("\(Int(daily.temperature_2m_min[i].rounded()))°").foregroundStyle(.secondary)
                                    Text("\(Int(daily.temperature_2m_max[i].rounded()))°").fontWeight(.semibold)
                                }
                                .font(.system(size: 12))
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack {
                    if let updated = service.updated {
                        Text("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                    }
                    Spacer()
                    Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                }
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            } else if service.loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = service.error {
                Text(error).font(.caption).foregroundStyle(HarborTheme.accentWarn)
                Button("Retry") { service.refresh() }
            }
        }
        .padding(14)
        .onAppear {
            if service.forecast == nil { service.refresh() }
        }
    }

    /// Six facts about today, two rows of three.
    private func factGrid(_ f: ForecastResponse) -> some View {
        let c = f.current
        let rain = f.daily?.precipitation_probability_max?.first ?? nil
        let uv = f.daily?.uv_index_max?.first ?? nil
        let windUnit = store.state.widgets.weatherFahrenheit ? "mph" : "km/h"
        let sun = [f.daily?.sunrise?.first, f.daily?.sunset?.first].compactMap { $0 }.map(clock)
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                fact("Feels like", c.apparent_temperature.map { "\(Int($0.rounded()))°" })
                fact("Humidity", c.relative_humidity_2m.map { "\(Int($0))%" })
                fact("Chance of rain", rain.map { "\($0)%" })
            }
            HStack(spacing: 6) {
                fact("Wind", c.wind_speed_10m.map { "\(Int($0.rounded())) \(windUnit)" })
                fact("UV, peak", uv.map { "\(Int($0.rounded()))" })
                fact("Sun up, down", sun.count == 2 ? sun.joined(separator: " – ") : nil)
            }
        }
    }

    private func fact(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
            Text(value ?? "–").font(.system(size: 12, weight: .semibold)).minimumScaleFactor(0.75)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
        .accessibilityElement(children: .combine)
    }

    /// "2026-12-22T07:17" (the city's own time) in the clock widget's 12 or 24-hour style.
    private func clock(_ iso: String) -> String {
        let parts = iso.suffix(5).split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return "–" }
        let hour = store.state.widgets.clock24Hour ? parts[0] : (parts[0] % 12 == 0 ? 12 : parts[0] % 12)
        return String(format: "%d:%02d", hour, parts[1])
    }

    private var citySearch: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Search a city", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit { service.searchCities(query) }
                .onChange(of: query) { _, value in service.searchCities(value) }
            ForEach(service.searchResults) { place in
                Button {
                    service.choose(place)
                    editing = false
                    query = ""
                } label: {
                    HStack {
                        Image(systemName: "mappin.circle")
                        Text(place.label).lineLimit(1)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
            }
        }
    }

    private func dayName(_ iso: String, index: Int) -> String {
        if index == 0 { return "Today" }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: iso) else { return iso }
        let out = DateFormatter()
        out.dateFormat = "EEEE"
        return out.string(from: d)
    }
}
