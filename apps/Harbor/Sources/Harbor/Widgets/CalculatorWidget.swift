import AppKit
import SwiftUI

/// A small, safe arithmetic parser: + − × ÷ % ^, parentheses, unary minus, decimals.
/// (NSExpression is avoided on purpose: it raises Objective-C exceptions on bad input.)
struct CalcParser {
    private let chars: [Character]
    private var pos = 0

    init(_ text: String) {
        let normalized = text
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: ",", with: ".")
        chars = Array(normalized.filter { !$0.isWhitespace })
    }

    static func evaluate(_ text: String) -> Double? {
        var parser = CalcParser(text)
        guard !parser.chars.isEmpty, let value = parser.expression(), parser.pos == parser.chars.count,
              value.isFinite else { return nil }
        return value
    }

    private var current: Character? { pos < chars.count ? chars[pos] : nil }

    private mutating func expression() -> Double? {
        guard var value = term() else { return nil }
        while let c = current, c == "+" || c == "-" {
            pos += 1
            guard let rhs = term() else { return nil }
            value = c == "+" ? value + rhs : value - rhs
        }
        return value
    }

    private mutating func term() -> Double? {
        guard var value = power() else { return nil }
        while let c = current, c == "*" || c == "/" {
            pos += 1
            guard let rhs = power() else { return nil }
            if c == "*" {
                value *= rhs
            } else {
                guard rhs != 0 else { return nil }
                value /= rhs
            }
        }
        return value
    }

    private mutating func power() -> Double? {
        guard let base = unary() else { return nil }
        if current == "^" {
            pos += 1
            guard let exponent = power() else { return nil }
            return pow(base, exponent)
        }
        return base
    }

    private mutating func unary() -> Double? {
        if current == "-" {
            pos += 1
            guard let v = unary() else { return nil }
            return -v
        }
        if current == "+" {
            pos += 1
            return unary()
        }
        return postfix()
    }

    private mutating func postfix() -> Double? {
        guard var value = primary() else { return nil }
        while current == "%" {
            pos += 1
            value /= 100
        }
        return value
    }

    private mutating func primary() -> Double? {
        if current == "(" {
            pos += 1
            guard let v = expression(), current == ")" else { return nil }
            pos += 1
            return v
        }
        var text = ""
        while let c = current, c.isNumber || c == "." {
            text.append(c)
            pos += 1
        }
        return Double(text)
    }
}

struct CalcEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var expression: String
    var result: String
}

@MainActor
final class CalculatorModel: ObservableObject {
    static let shared = CalculatorModel()
    static let fileName = "calculator.json"

    @Published var expression = ""
    @Published private(set) var history: [CalcEntry] = []

    private init() {
        history = Persistence.load([CalcEntry].self, from: CalculatorModel.fileName) ?? []
    }

    var preview: String {
        guard let v = CalcParser.evaluate(expression) else { return "" }
        return CalculatorModel.format(v)
    }

    var lastResult: String { history.first?.result ?? "0" }

    static func format(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 {
            return String(format: "%.0f", value)
        }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = false
        f.decimalSeparator = "."
        f.maximumFractionDigits = 10
        if abs(value) >= 1e15 || abs(value) < 1e-9 { return String(format: "%.6g", value) }
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    func press(_ key: String) {
        switch key {
        case "C":
            expression = ""
        case "⌫":
            if !expression.isEmpty { expression.removeLast() }
        case "=":
            evaluate()
        case "( )":
            // One key for both: close a group when one is open and a value was just typed.
            let opens = expression.filter { $0 == "(" }.count
            let closes = expression.filter { $0 == ")" }.count
            let last = expression.last
            let afterValue = last.map { $0.isNumber || $0 == ")" || $0 == "%" } ?? false
            expression += (opens > closes && afterValue) ? ")" : "("
        case "±":
            if let v = CalcParser.evaluate(expression) {
                expression = CalculatorModel.format(-v)
            }
        default:
            // Start a new calculation after "=" when a digit is typed; keep going after an operator.
            expression += key
        }
    }

    func evaluate() {
        guard let v = CalcParser.evaluate(expression) else {
            NSSound.beep()
            return
        }
        let result = CalculatorModel.format(v)
        history.insert(CalcEntry(expression: expression, result: result), at: 0)
        if history.count > 20 { history.removeLast(history.count - 20) }
        Persistence.save(history, to: CalculatorModel.fileName)
        expression = result
    }

    func clearHistory() {
        history = []
        Persistence.save(history, to: CalculatorModel.fileName)
    }
}

struct CalculatorTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var model = CalculatorModel.shared

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "plus.forwardslash.minus")
                .font(.system(size: tile * (wide ? 0.26 : 0.34), weight: .semibold))
                .frame(width: tile * 0.7)
            if wide {
                Text(model.lastResult)
                    .font(.system(size: tile * 0.2, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: 0)
            }
        }
    }
}

struct CalculatorDetail: View {
    @ObservedObject private var model = CalculatorModel.shared
    @FocusState private var focused: Bool

    private let rows: [[String]] = [
        ["C", "±", "%", "÷"],
        ["7", "8", "9", "×"],
        ["4", "5", "6", "−"],
        ["1", "2", "3", "+"],
        ["( )", "0", ".", "="]
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .calculator) {
                Button {
                    model.press("⌫")
                } label: {
                    Image(systemName: "delete.left")
                }
                .buttonStyle(.borderless)
                .help("Delete")
            }
            VStack(alignment: .trailing, spacing: 2) {
                TextField("0", text: $model.expression)
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, weight: .medium, design: .rounded))
                    .multilineTextAlignment(.trailing)
                    .focused($focused)
                    .onSubmit { model.evaluate() }
                Text(model.preview.isEmpty ? " " : "= \(model.preview)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
            VStack(spacing: 6) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { key in
                            keyButton(key)
                        }
                    }
                }
            }
            HStack {
                Text("History").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if !model.history.isEmpty {
                    Button("Clear") { model.clearHistory() }.buttonStyle(.borderless).font(.caption)
                }
            }
            ScrollView {
                VStack(alignment: .trailing, spacing: 3) {
                    ForEach(model.history) { entry in
                        HStack {
                            Text(entry.expression).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Text(entry.result).fontWeight(.semibold).monospacedDigit()
                        }
                        .font(.system(size: 11))
                        .contentShape(Rectangle())
                        .onTapGesture { Clipboard.copy(entry.result) }
                        .help("Click to copy the result")
                    }
                }
            }
        }
        .padding(14)
        .onAppear { focused = true }
    }

    private func keyButton(_ key: String) -> some View {
        let isOperator = ["÷", "×", "−", "+", "="].contains(key)
        let isFunction = ["C", "±", "%", "( )"].contains(key)
        return Button {
            model.press(key)
        } label: {
            Text(key)
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isOperator ? Color.orange : (isFunction ? Color.primary.opacity(0.16) : Color.primary.opacity(0.08)))
                )
                .foregroundStyle(isOperator ? Color.white : Color.primary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
