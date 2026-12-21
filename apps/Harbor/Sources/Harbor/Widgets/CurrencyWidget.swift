import AppKit
import SwiftUI

/// Euro-based reference rates (ECB, via Frankfurter), cached in currency-rates.json.
struct CurrencyRates: Codable, Equatable {
    var base = "EUR"
    /// The ECB publication date, e.g. "2026-12-18".
    var date = ""
    var rates: [String: Double] = [:]
    var fetchedAt = Date.distantPast

    enum CodingKeys: String, CodingKey { case base, date, rates, fetchedAt }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        base = c.value(.base, "EUR")
        date = c.value(.date, "")
        rates = c.value(.rates, [String: Double]())
        fetchedAt = c.value(.fetchedAt, Date.distantPast)
    }

    /// Every currency code the rates cover, including the base.
    var codes: [String] {
        (Array(rates.keys) + [base]).sorted()
    }

    func rate(_ code: String) -> Double? {
        code == base ? 1 : rates[code]
    }

    func convert(_ amount: Double, from: String, to: String) -> Double? {
        guard let f = rate(from), let t = rate(to), f > 0 else { return nil }
        return amount / f * t
    }
}

/// The API's reply ({"amount":1,"base":"EUR","date":"…","rates":{…}}).
private struct FrankfurterReply: Decodable {
    var base: String
    var date: String
    var rates: [String: Double]
}

@MainActor
final class CurrencyService: ObservableObject {
    static let shared = CurrencyService()
    static let fileName = "currency-rates.json"

    @Published private(set) var rates = CurrencyRates()
    @Published private(set) var loading = false
    @Published private(set) var lastError: String?
    private var timer: Timer?

    private init() {
        if let cached = Persistence.load(CurrencyRates.self, from: CurrencyService.fileName) {
            rates = cached
        }
    }

    var hasRates: Bool { !rates.rates.isEmpty }

    /// Refreshes at most twice a day; the ECB publishes once each working day.
    var isStale: Bool { Date().timeIntervalSince(rates.fetchedAt) > 12 * 3600 }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 30 * 60, repeats: true) { _ in
            MainActor.assumeIsolated {
                let service = CurrencyService.shared
                if HarborStore.shared.hasWidget(.currency) && service.isStale {
                    service.refresh()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if HarborStore.shared.hasWidget(.currency) && isStale { refresh() }
    }

    func refreshIfStale() {
        if isStale || !hasRates { refresh() }
    }

    func refresh() {
        guard !loading else { return }
        loading = true
        Task {
            let endpoints = [
                "https://api.frankfurter.dev/v1/latest?base=EUR",
                "https://api.frankfurter.app/latest?from=EUR"
            ]
            var result: CurrencyRates?
            var failure = "No connection"
            for endpoint in endpoints {
                guard let url = URL(string: endpoint) else { continue }
                var request = URLRequest(url: url)
                request.timeoutInterval = 15
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                        failure = "Rates service returned \(http.statusCode)"
                        continue
                    }
                    let reply = try JSONDecoder().decode(FrankfurterReply.self, from: data)
                    guard !reply.rates.isEmpty else { continue }
                    var r = CurrencyRates()
                    r.base = reply.base
                    r.date = reply.date
                    r.rates = reply.rates
                    r.fetchedAt = Date()
                    result = r
                    break
                } catch {
                    failure = error.localizedDescription
                }
            }
            let finalResult = result
            let finalFailure = failure
            await MainActor.run {
                let service = CurrencyService.shared
                service.loading = false
                if let r = finalResult {
                    service.rates = r
                    service.lastError = nil
                    Persistence.save(r, to: CurrencyService.fileName)
                } else {
                    service.lastError = finalFailure
                }
            }
        }
    }

    static func name(_ code: String) -> String {
        Locale.current.localizedString(forCurrencyCode: code) ?? code
    }

    static func format(_ value: Double, code: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        let magnitude = abs(value)
        f.minimumFractionDigits = magnitude >= 1000 ? 0 : 2
        f.maximumFractionDigits = magnitude < 1 ? 4 : 2
        return f.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    static func symbol(_ code: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = code
        return f.currencySymbol ?? code
    }
}

struct CurrencyTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var service = CurrencyService.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        let from = store.state.widgets.currencyFrom
        let to = store.state.widgets.currencyTo
        HStack(spacing: 4) {
            if wide {
                VStack(alignment: .leading, spacing: 1) {
                    Text("1 \(from) =").font(.system(size: tile * 0.13)).opacity(0.85)
                    if let value = service.rates.convert(1, from: from, to: to) {
                        Text("\(CurrencyService.format(value, code: to)) \(to)")
                            .font(.system(size: tile * 0.18, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    } else {
                        Text(to).font(.system(size: tile * 0.18, weight: .bold, design: .rounded))
                    }
                }
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 1) {
                    Text(CurrencyService.symbol(to))
                        .font(.system(size: tile * 0.3, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(to).font(.system(size: tile * 0.13, weight: .semibold))
                }
            }
        }
        .onAppear { service.refreshIfStale() }
    }
}

struct CurrencyDetail: View {
    @ObservedObject private var service = CurrencyService.shared
    @ObservedObject private var store = HarborStore.shared
    @State private var amountText = "1"

    var body: some View {
        let from = store.state.widgets.currencyFrom
        let to = store.state.widgets.currencyTo
        let amount = Double(amountText.replacingOccurrences(of: ",", with: ".").filter { "0123456789.-".contains($0) }) ?? 0
        let codes = service.rates.codes
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .currency) {
                Button {
                    service.refresh()
                } label: {
                    if service.loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.borderless)
                .help("Refresh rates")
            }
            if !service.hasRates {
                VStack(spacing: 8) {
                    Image(systemName: "wifi.exclamationmark").font(.system(size: 28)).foregroundStyle(.secondary)
                    Text(service.loading ? "Loading exchange rates…" : "No exchange rates yet")
                        .foregroundStyle(.secondary)
                    if let error = service.lastError {
                        Text(error).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
                    }
                    Button("Try Again") { service.refresh() }.disabled(service.loading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack {
                    TextField("Amount", text: $amountText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                    currencyPicker(selection: $store.state.widgets.currencyFrom, codes: codes)
                }
                HStack {
                    Button {
                        let f = store.state.widgets.currencyFrom
                        store.state.widgets.currencyFrom = store.state.widgets.currencyTo
                        store.state.widgets.currencyTo = f
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .help("Swap currencies")
                    currencyPicker(selection: $store.state.widgets.currencyTo, codes: codes)
                }
                if let result = service.rates.convert(amount, from: from, to: to) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(CurrencyService.format(result, code: to))
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .textSelection(.enabled)
                        Text(to).foregroundStyle(.secondary)
                        Spacer()
                        Button("Copy") { Clipboard.copy(CurrencyService.format(result, code: to)) }.controlSize(.small)
                    }
                }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(store.state.widgets.currencyFavorites.filter { $0 != from }, id: \.self) { code in
                            HStack {
                                Text(code).font(.system(size: 11, weight: .semibold)).frame(width: 36, alignment: .leading)
                                Text(CurrencyService.name(code)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                if let value = service.rates.convert(amount, from: from, to: code) {
                                    Text(CurrencyService.format(value, code: code)).font(.system(size: 11)).monospacedDigit()
                                } else {
                                    Text("—").font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { store.state.widgets.currencyTo = code }
                        }
                    }
                }
                footer
            }
        }
        .padding(16)
        .onAppear { service.refreshIfStale() }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("ECB reference rates via Frankfurter\(service.rates.date.isEmpty ? "" : " · " + service.rates.date)")
            if service.lastError != nil {
                Text("Offline: showing the last saved rates.").foregroundStyle(.orange)
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func currencyPicker(selection: Binding<String>, codes: [String]) -> some View {
        Picker("", selection: selection) {
            if !codes.contains(selection.wrappedValue) {
                Text(selection.wrappedValue).tag(selection.wrappedValue)
            }
            ForEach(codes, id: \.self) { code in
                Text("\(code) · \(CurrencyService.name(code))").tag(code)
            }
        }
        .labelsHidden()
    }
}
