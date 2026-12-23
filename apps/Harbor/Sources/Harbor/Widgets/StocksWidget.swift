import SwiftUI

// v1.3 stocks watchlist.
//
// LagoonDock has no live quote source: every free quote feed we found either needs an account or
// API key, or is an unofficial endpoint with no terms that allow it. So the watchlist is
// manual. You add symbols and log prices yourself; the sparkline and the change are drawn
// from the prices you entered. The panel says so plainly; a tile without a price says "No price yet".

struct StockEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var symbol = ""
    /// Prices entered by hand, oldest first (the last 30 are kept).
    var points: [Double] = []

    enum CodingKeys: String, CodingKey { case id, symbol, points }

    init(symbol: String) {
        self.symbol = symbol
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, UUID())
        symbol = c.value(.symbol, "")
        points = c.value(.points, [Double]())
    }

    var last: Double? { points.last }

    /// Change between the last two entered prices, as a fraction.
    var change: Double? {
        guard points.count >= 2 else { return nil }
        let previous = points[points.count - 2]
        guard previous != 0 else { return nil }
        return (points[points.count - 1] - previous) / previous
    }
}

struct StocksFile: Codable {
    var entries: [StockEntry] = []
}

@MainActor
final class StocksStore: ObservableObject {
    static let shared = StocksStore()
    static let fileName = "stocks.json"
    static let maxPoints = 30

    @Published private(set) var entries: [StockEntry] = []

    private init() {
        entries = Persistence.load(StocksFile.self, from: StocksStore.fileName)?.entries ?? []
    }

    private func save() {
        Persistence.save(StocksFile(entries: entries), to: StocksStore.fileName)
    }

    func add(symbol raw: String) {
        let symbol = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !symbol.isEmpty, symbol.count <= 12, !entries.contains(where: { $0.symbol == symbol }) else { return }
        entries.append(StockEntry(symbol: symbol))
        save()
    }

    func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        save()
    }

    func log(price: Double, for id: UUID) {
        guard price.isFinite, price >= 0, let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].points.append(price)
        if entries[i].points.count > StocksStore.maxPoints {
            entries[i].points.removeFirst(entries[i].points.count - StocksStore.maxPoints)
        }
        save()
    }

    static func price(_ value: Double?) -> String {
        guard let value = value else { return "–" }
        return String(format: "%.2f", value)
    }

    static func percent(_ value: Double?) -> String {
        guard let value = value else { return "No data source" }
        return String(format: "%+.2f%%", value * 100)
    }
}

struct StocksTile: View {
    let ctx: TileContext
    @ObservedObject private var store = StocksStore.shared

    var body: some View {
        if store.entries.isEmpty {
            VStack(spacing: 1) {
                WidgetArt(kind: .stocks, side: ctx.tile * 0.46)
                Text(ctx.size == .small ? "Add symbols" : "Click to add symbols").font(ctx.caption)
                    .foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.6)
            }
            .tileFill()
        } else {
            switch ctx.size {
            case .small:
                quote(store.entries[0], chart: false)
            case .medium:
                quote(store.entries[0], chart: true)
            case .wide:
                HStack(spacing: 0) {
                    ForEach(Array(store.entries.prefix(2).enumerated()), id: \.element.id) { pair in
                        if pair.offset > 0 { TileDivider() }
                        quote(pair.element, chart: true).padding(.horizontal, pair.offset > 0 ? 4 : 0)
                    }
                }
            }
        }
    }

    private func changeColor(_ entry: StockEntry) -> Color {
        guard let change = entry.change else { return ctx.ink.secondary }
        return change < 0 ? ctx.ink.danger : ctx.ink.ok
    }

    /// One metric (last price), one label (symbol, with the change),
    /// and one visual (sparkline of the entered prices).
    @ViewBuilder
    private func quote(_ entry: StockEntry, chart: Bool) -> some View {
        if entry.points.isEmpty { unpriced(entry, wide: chart) } else { priced(entry, chart: chart) }
    }

    /// A symbol with no price yet.
    @ViewBuilder
    private func unpriced(_ entry: StockEntry, wide: Bool) -> some View {
        if wide {
            HStack(spacing: ctx.pad) {
                WidgetArt(kind: .stocks, side: ctx.inner * 0.84)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.symbol).font(ctx.title).lineLimit(1).minimumScaleFactor(0.7)
                    Text("No price yet").font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(spacing: 0) {
                WidgetArt(kind: .stocks, side: ctx.tile * 0.46)
                Text(entry.symbol).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .tileFill()
        }
    }

    private func priced(_ entry: StockEntry, chart: Bool) -> some View {
        HStack(spacing: ctx.pad * 0.8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.symbol).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                Text(StocksStore.price(entry.last)).font(ctx.number(chart ? 0.26 : 0.24)).lineLimit(1).minimumScaleFactor(0.5)
                Text(entry.change == nil ? "Manual" : StocksStore.percent(entry.change))
                    .font(ctx.text(0.12, .semibold))
                    .foregroundStyle(changeColor(entry))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            if chart {
                if entry.points.count >= 2 {
                    Sparkline(values: StocksTile.normalised(entry.points), tint: ctx.tint(changeColor(entry)),
                              lineWidth: 1.6, fill: true, showsBackground: false)
                } else {
                    // No series yet: a flat baseline instead of a made-up chart.
                    Rectangle().fill(ctx.ink.track).frame(height: 1).frame(maxWidth: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// Scales prices into 0.1...0.9 so small moves are still visible.
    static func normalised(_ points: [Double]) -> [Double] {
        guard let low = points.min(), let high = points.max(), high > low else {
            return points.map { _ in 0.5 }
        }
        return points.map { 0.1 + 0.8 * ($0 - low) / (high - low) }
    }
}

struct StocksDetail: View {
    @ObservedObject private var store = StocksStore.shared
    @State private var newSymbol = ""
    @State private var drafts: [UUID: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .stocks)
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(HarborTheme.accentWarn)
                Text("No data source. LagoonDock does not fetch quotes: free feeds need an account or key. Enter prices yourself; the chart and change come from what you enter.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 11))
            HStack(spacing: 6) {
                TextField("Add symbol (e.g. AAPL)", text: $newSymbol)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addSymbol)
                Button("Add", action: addSymbol)
                    .disabled(newSymbol.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if store.entries.isEmpty {
                Text("Your watchlist is empty.").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.entries) { entry in
                            row(entry)
                        }
                    }
                }
            }
        }
        .padding(16)
    }

    private func addSymbol() {
        store.add(symbol: newSymbol)
        newSymbol = ""
    }

    private func logPrice(_ entry: StockEntry) {
        let text = (drafts[entry.id] ?? "").replacingOccurrences(of: ",", with: ".")
        guard let value = Double(text.trimmingCharacters(in: .whitespaces)) else { return }
        store.log(price: value, for: entry.id)
        drafts[entry.id] = ""
    }

    private func row(_ entry: StockEntry) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.symbol).font(.system(size: 13, weight: .semibold))
                Text(entry.points.isEmpty ? "No prices yet" : "\(StocksStore.price(entry.last)) · \(entry.change == nil ? "1 entry" : StocksStore.percent(entry.change))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 110, alignment: .leading)
            if entry.points.count >= 2 {
                Sparkline(values: StocksTile.normalised(entry.points),
                          tint: (entry.change ?? 0) < 0 ? HarborTheme.accentDanger : HarborTheme.accentOK,
                          lineWidth: 1.5, fill: true, showsBackground: false)
                    .frame(width: 56, height: 24)
            } else {
                Color.clear.frame(width: 56, height: 24)
            }
            TextField("Price", text: Binding(
                get: { drafts[entry.id] ?? "" },
                set: { drafts[entry.id] = $0 }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(width: 66)
            .onSubmit { logPrice(entry) }
            Button {
                logPrice(entry)
            } label: {
                Image(systemName: "plus.circle.fill")
            }
            .buttonStyle(.plain)
            .help("Log this price")
            Button {
                store.remove(entry.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Remove \(entry.symbol)")
        }
    }
}
