import SwiftUI

enum ConverterCategory: String, CaseIterable, Identifiable {
    case length, mass, temperature, volume, speed, area, data, time

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var units: [Dimension] {
        switch self {
        case .length:
            return [UnitLength.meters, UnitLength.kilometers, UnitLength.centimeters, UnitLength.millimeters,
                    UnitLength.miles, UnitLength.yards, UnitLength.feet, UnitLength.inches, UnitLength.nauticalMiles]
        case .mass:
            return [UnitMass.kilograms, UnitMass.grams, UnitMass.milligrams, UnitMass.pounds, UnitMass.ounces, UnitMass.stones, UnitMass.metricTons]
        case .temperature:
            return [UnitTemperature.celsius, UnitTemperature.fahrenheit, UnitTemperature.kelvin]
        case .volume:
            return [UnitVolume.liters, UnitVolume.milliliters, UnitVolume.gallons, UnitVolume.quarts, UnitVolume.pints,
                    UnitVolume.cups, UnitVolume.fluidOunces, UnitVolume.tablespoons, UnitVolume.teaspoons, UnitVolume.cubicMeters]
        case .speed:
            return [UnitSpeed.kilometersPerHour, UnitSpeed.milesPerHour, UnitSpeed.metersPerSecond, UnitSpeed.knots]
        case .area:
            return [UnitArea.squareMeters, UnitArea.squareKilometers, UnitArea.squareFeet, UnitArea.squareMiles,
                    UnitArea.acres, UnitArea.hectares, UnitArea.squareInches]
        case .data:
            return [UnitInformationStorage.bytes, UnitInformationStorage.kilobytes, UnitInformationStorage.megabytes,
                    UnitInformationStorage.gigabytes, UnitInformationStorage.terabytes, UnitInformationStorage.bits,
                    UnitInformationStorage.megabits, UnitInformationStorage.gibibytes]
        case .time:
            return [UnitDuration.seconds, UnitDuration.minutes, UnitDuration.hours, UnitDuration.milliseconds]
        }
    }

    var defaultPair: (Int, Int) {
        switch self {
        case .length: return (1, 4)
        case .mass: return (0, 3)
        case .temperature: return (0, 1)
        case .volume: return (0, 2)
        case .speed: return (0, 1)
        case .area: return (0, 2)
        case .data: return (3, 2)
        case .time: return (2, 1)
        }
    }
}

enum UnitNames {
    static func name(_ unit: Dimension) -> String {
        let f = MeasurementFormatter()
        f.unitStyle = .long
        f.unitOptions = .providedUnit
        return f.string(from: unit)
    }

    static func symbol(_ unit: Dimension) -> String {
        unit.symbol
    }

    static func convert(_ value: Double, from: Dimension, to: Dimension) -> Double {
        let m = Measurement<Dimension>(value: value, unit: from)
        return m.converted(to: to).value
    }

    static func format(_ value: Double) -> String {
        if value == 0 { return "0" }
        let magnitude = abs(value)
        if magnitude >= 1e12 || magnitude < 1e-6 { return String(format: "%.4g", value) }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = magnitude < 1 ? 6 : 4
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }
}

struct ConverterTile: View {
    let wide: Bool
    let tile: CGFloat

    var body: some View {
        VStack(spacing: 1) {
            Image(systemName: "arrow.left.arrow.right").font(.system(size: tile * 0.3, weight: .semibold))
            if wide {
                Text("Convert").font(.system(size: tile * 0.15, weight: .semibold))
            }
        }
    }
}

struct ConverterDetail: View {
    @State private var category: ConverterCategory = .length
    @State private var input = "1"
    @State private var fromIndex = 1
    @State private var toIndex = 4

    var body: some View {
        let units = category.units
        let from = units[min(fromIndex, units.count - 1)]
        let to = units[min(toIndex, units.count - 1)]
        let value = Double(input.replacingOccurrences(of: ",", with: ".")) ?? 0
        let result = UnitNames.convert(value, from: from, to: to)
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .converter)
            Picker("Category", selection: $category) {
                ForEach(ConverterCategory.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: category) { _, newValue in
                fromIndex = newValue.defaultPair.0
                toIndex = newValue.defaultPair.1
            }
            HStack {
                TextField("Value", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                Picker("", selection: $fromIndex) {
                    ForEach(units.indices, id: \.self) { i in Text(UnitNames.name(units[i])).tag(i) }
                }
                .labelsHidden()
            }
            HStack {
                Button {
                    let f = fromIndex
                    fromIndex = toIndex
                    toIndex = f
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .help("Swap units")
                Picker("", selection: $toIndex) {
                    ForEach(units.indices, id: \.self) { i in Text(UnitNames.name(units[i])).tag(i) }
                }
                .labelsHidden()
            }
            HStack(alignment: .firstTextBaseline) {
                Text(UnitNames.format(result))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .textSelection(.enabled)
                Text(to.symbol).foregroundStyle(.secondary)
                Spacer()
                Button("Copy") { Clipboard.copy(UnitNames.format(result)) }.controlSize(.small)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(units.indices, id: \.self) { i in
                        if i != fromIndex {
                            HStack {
                                Text(UnitNames.name(units[i])).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(UnitNames.format(UnitNames.convert(value, from: from, to: units[i]))) \(units[i].symbol)")
                                    .monospacedDigit()
                            }
                            .font(.system(size: 11))
                        }
                    }
                }
            }
        }
        .padding(16)
    }
}
