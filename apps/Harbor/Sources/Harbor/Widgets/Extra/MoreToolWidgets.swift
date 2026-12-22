import AppKit
import SwiftUI

// MARK: - Tip and split

struct TipSplitDetail: View {
    @State private var bill = ""
    @State private var tip = 15.0
    @State private var people = 2

    var body: some View {
        let amount = max(0, Num.parse(bill) ?? 0)
        let tipAmount = amount * tip / 100
        let total = amount + tipAmount
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .tipSplit)
            FieldRow(label: "Bill", text: $bill)
            HStack {
                Text("Tip \(Int(tip))%").font(.system(size: 13)).monospacedDigit().frame(width: 62, alignment: .leading)
                Slider(value: $tip, in: 0...30, step: 1)
            }
            Stepper("People: \(people)", value: $people, in: 1...50)
            VStack(spacing: 6) {
                ResultRow(label: "Each pays", value: Num.money(total / Double(people)), strong: true)
                ResultRow(label: "Tip", value: Num.money(tipAmount))
                ResultRow(label: "Total", value: Num.money(total))
            }
            .rowCard()
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Loan

struct LoanDetail: View {
    @State private var amount = "250000"
    @State private var rate = "5"
    @State private var years = "25"

    /// Monthly payment of a fixed-rate loan.
    static func payment(principal: Double, yearlyRate: Double, months: Double) -> Double {
        let r = yearlyRate / 1200
        if r == 0 { return principal / months }
        return principal * r / (1 - pow(1 + r, -months))
    }

    var body: some View {
        let p = Num.parse(amount) ?? 0
        let r = Num.parse(rate) ?? 0
        let months = (Num.parse(years) ?? 0) * 12
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .loan)
            FieldRow(label: "Amount", text: $amount)
            FieldRow(label: "Interest", text: $rate, unit: "% / yr")
            FieldRow(label: "Term", text: $years, unit: "years")
            if p > 0, r >= 0, r < 1000, months >= 1, months <= 1200 {
                let monthly = LoanDetail.payment(principal: p, yearlyRate: r, months: months)
                VStack(spacing: 6) {
                    ResultRow(label: "Per month", value: Num.money(monthly), strong: true)
                    ResultRow(label: "Total interest", value: Num.money(monthly * months - p))
                    ResultRow(label: "Total paid", value: Num.money(monthly * months))
                }
                .rowCard()
            }
            Text("Fixed rate, equal monthly payments, no fees.").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Decider

@MainActor
final class DeciderStore: ObservableObject {
    static let shared = DeciderStore()
    static let fileName = "decider.json"
    @Published private(set) var options: [String]
    @Published private(set) var pick: String?

    private init() {
        options = Persistence.load([String].self, from: DeciderStore.fileName) ?? ["Yes", "No", "Later"]
    }

    func add(_ text: String) {
        guard !options.contains(text) else { return }
        options.append(text)
        Persistence.save(options, to: DeciderStore.fileName)
    }

    func remove(_ text: String) {
        options.removeAll { $0 == text }
        if pick == text { pick = nil }
        Persistence.save(options, to: DeciderStore.fileName)
    }

    func decide() { pick = options.randomElement() }
}

struct DeciderTile: View {
    let ctx: TileContext
    @ObservedObject private var store = DeciderStore.shared

    var body: some View {
        if let pick = store.pick {
            SimpleTile(ctx: ctx, value: pick, label: "Picked", detail: "From \(store.options.count) options")
        } else {
            ToolTile(ctx: ctx)
        }
    }
}

struct DeciderDetail: View {
    @ObservedObject private var store = DeciderStore.shared

    var body: some View {
        VStack(spacing: 10) {
            WidgetHeader(kind: .decider)
            Text(store.pick ?? "?")
                .font(.system(size: 26, weight: .semibold))
                .lineLimit(2).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, minHeight: 70)
                .rowCard()
            Button("Decide") { store.decide() }
                .buttonStyle(.borderedProminent)
                .disabled(store.options.isEmpty)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(store.options, id: \.self) { option in
                        HStack {
                            Text(option).font(.system(size: 13)).lineLimit(1)
                            Spacer()
                            TrashButton { store.remove(option) }
                        }
                        .rowCard()
                    }
                }
            }
            AddField(prompt: "New option") { store.add($0) }
        }
        .padding(16)
    }
}

// MARK: - Aspect ratio

struct AspectRatioDetail: View {
    @State private var width = "1920"
    @State private var height = "1080"
    @State private var newWidth = "1280"

    private static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }

    var body: some View {
        let w = Int(width.trimmingCharacters(in: .whitespaces)) ?? 0
        let h = Int(height.trimmingCharacters(in: .whitespaces)) ?? 0
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .aspectRatio)
            FieldRow(label: "Width", text: $width, unit: "px")
            FieldRow(label: "Height", text: $height, unit: "px")
            HStack {
                preset("16:9", 1920, 1080)
                preset("9:16", 1080, 1920)
                preset("4:3", 1600, 1200)
                preset("1:1", 1080, 1080)
            }
            if w > 0, h > 0 {
                let d = AspectRatioDetail.gcd(w, h)
                ResultRow(label: "Ratio", value: "\(w / d):\(h / d)", strong: true).rowCard()
                Divider()
                FieldRow(label: "Scale to width", text: $newWidth, unit: "px")
                if let n = Num.parse(newWidth), n > 0, n < 1_000_000 {
                    CopyRow(label: "New size", value: "\(Int(n)) × \(Int((n * Double(h) / Double(w)).rounded()))")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func preset(_ name: String, _ w: Int, _ h: Int) -> some View {
        Button(name) {
            width = "\(w)"
            height = "\(h)"
        }
        .controlSize(.small)
    }
}

// MARK: - Contrast checker

enum ContrastMath {
    static func luminance(_ color: NSColor) -> Double {
        let c = color.usingColorSpace(.sRGB) ?? color
        func linear(_ v: CGFloat) -> Double {
            let x = Double(v)
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }

    static func ratio(_ a: NSColor, _ b: NSColor) -> Double {
        let la = luminance(a)
        let lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}

struct ContrastDetail: View {
    @State private var text = "#1B2530"
    @State private var background = "#FFFFFF"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .contrast) {
                Button("Swap") {
                    let old = text
                    text = background
                    background = old
                }
                .buttonStyle(.borderless)
            }
            FieldRow(label: "Text (hex)", text: $text)
            FieldRow(label: "Background (hex)", text: $background)
            if let a = NSColor(hex: text), let b = NSColor(hex: background) {
                let ratio = ContrastMath.ratio(a, b)
                VStack(spacing: 2) {
                    Text("Large text").font(.system(size: 22, weight: .semibold))
                    Text("Body text looks like this.").font(.system(size: 13))
                }
                .foregroundStyle(Color(nsColor: a))
                .frame(maxWidth: .infinity, minHeight: 80)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: b)))
                ResultRow(label: "Contrast", value: "\(ratio.formatted(.number.precision(.fractionLength(2)))) : 1", strong: true)
                    .rowCard()
                grade("AA body text", ratio >= 4.5)
                grade("AA large text", ratio >= 3)
                grade("AAA body text", ratio >= 7)
            } else {
                Text("Enter two colours like #1B2530.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func grade(_ name: String, _ pass: Bool) -> some View {
        HStack {
            Image(systemName: pass ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(pass ? HarborTheme.accentOK : HarborTheme.accentDanger)
            Text(name).font(.system(size: 12))
            Spacer()
            Text(pass ? "Pass" : "Fail").font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Gradient maker

struct GradientDetail: View {
    @State private var first = "#0EA5E9"
    @State private var second = "#A78BFA"
    @State private var angle = 135

    private var points: (UnitPoint, UnitPoint, String, String) {
        switch angle {
        case 90: return (.leading, .trailing, ".leading", ".trailing")
        case 180: return (.top, .bottom, ".top", ".bottom")
        case 45: return (.bottomLeading, .topTrailing, ".bottomLeading", ".topTrailing")
        default: return (.topLeading, .bottomTrailing, ".topLeading", ".bottomTrailing")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .gradient)
            FieldRow(label: "From (hex)", text: $first)
            FieldRow(label: "To (hex)", text: $second)
            Picker("", selection: $angle) {
                Text("→").tag(90)
                Text("↓").tag(180)
                Text("↘").tag(135)
                Text("↗").tag(45)
            }
            .pickerStyle(.segmented).labelsHidden()
            if let a = NSColor(hex: first), let b = NSColor(hex: second) {
                let p = points
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [Color(nsColor: a), Color(nsColor: b)], startPoint: p.0, endPoint: p.1))
                    .frame(height: 90)
                CopyRow(label: "CSS", value: "linear-gradient(\(angle)deg, \(a.hexString), \(b.hexString))")
                CopyRow(label: "SwiftUI", value: "LinearGradient(colors: [from, to], startPoint: \(p.2), endPoint: \(p.3))")
            } else {
                Text("Enter two colours like #0EA5E9.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Regex tester

enum RegexRunner {
    /// Matches up to 50 results and gives up after a third of a second on slow patterns.
    static func run(_ pattern: String, on text: String, ignoreCase: Bool) -> (matches: [String], error: String) {
        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : [])
        } catch {
            return ([], "That pattern isn't valid.")
        }
        let input = text as NSString
        let deadline = Date().addingTimeInterval(0.33)
        var out: [String] = []
        var timedOut = false
        regex.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(location: 0, length: input.length)) { match, _, stop in
            if let match = match { out.append(input.substring(with: match.range)) }
            if Date() > deadline {
                timedOut = true
                stop.pointee = true
            }
            if out.count >= 50 { stop.pointee = true }
        }
        return (out, timedOut ? "Stopped: this pattern is very slow on this text." : "")
    }
}

struct RegexDetail: View {
    @State private var pattern = "\\w+@\\w+\\.\\w+"
    @State private var text = "Write to hello@example.com or team@example.org"
    @State private var ignoreCase = true

    var body: some View {
        let result = pattern.isEmpty ? (matches: [String](), error: "") : RegexRunner.run(pattern, on: text, ignoreCase: ignoreCase)
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .regex)
            TextField("Pattern", text: $pattern)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced))
            ToolEditor(text: $text, height: 110)
            Toggle("Ignore case", isOn: $ignoreCase)
            if !result.error.isEmpty {
                Text(result.error).font(.caption).foregroundStyle(HarborTheme.accentDanger)
            }
            Text("\(result.matches.count) matches").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(Array(result.matches.enumerated()), id: \.offset) { pair in
                        CopyRow(label: "Match \(pair.offset + 1)", value: pair.element)
                    }
                }
            }
        }
        .padding(16)
    }
}

// MARK: - JWT decoder

enum JWTDecoder {
    static func json(_ part: String) -> [String: Any]? {
        var text = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let data = Data(base64Encoded: text) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func pretty(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

struct JWTDetail: View {
    @State private var token = ""

    var body: some View {
        let parts = token.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".").map(String.init)
        let header = parts.count >= 2 ? JWTDecoder.json(parts[0]) : nil
        let payload = parts.count >= 2 ? JWTDecoder.json(parts[1]) : nil
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .jwt) {
                Button("Paste") { token = NSPasteboard.general.string(forType: .string) ?? token }.controlSize(.small)
            }
            ToolEditor(text: $token, height: 80)
            if let header = header, let payload = payload {
                if let exp = payload["exp"] as? Double {
                    let date = Date(timeIntervalSince1970: exp)
                    Text(date < Date() ? "Expired \(date.formatted())" : "Valid until \(date.formatted())")
                        .font(.callout)
                        .foregroundStyle(date < Date() ? HarborTheme.accentDanger : HarborTheme.accentOK)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        block("Header", JWTDecoder.pretty(header))
                        block("Payload", JWTDecoder.pretty(payload))
                    }
                }
            } else if !token.isEmpty {
                Text("That isn't a readable token.").font(.caption).foregroundStyle(HarborTheme.accentDanger)
            }
            Spacer(minLength: 0)
            Text("Decoded on this Mac and never stored. The signature isn't checked.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
    }

    private func block(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Copy") { Clipboard.copy(text) }.buttonStyle(.borderless).controlSize(.small)
            }
            Text(text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
        }
        .rowCard()
    }
}

// MARK: - HTTP status codes

struct HTTPStatusCode: Identifiable {
    let id: Int
    let name: String
    let note: String

    static let all: [HTTPStatusCode] = [
        HTTPStatusCode(id: 100, name: "Continue", note: "Keep sending the request body"),
        HTTPStatusCode(id: 101, name: "Switching Protocols", note: "For example, upgrading to WebSocket"),
        HTTPStatusCode(id: 200, name: "OK", note: "It worked"),
        HTTPStatusCode(id: 201, name: "Created", note: "A new resource exists"),
        HTTPStatusCode(id: 202, name: "Accepted", note: "Queued, not finished yet"),
        HTTPStatusCode(id: 204, name: "No Content", note: "It worked, with an empty body"),
        HTTPStatusCode(id: 206, name: "Partial Content", note: "Part of a file, for range requests"),
        HTTPStatusCode(id: 301, name: "Moved Permanently", note: "Use the new address from now on"),
        HTTPStatusCode(id: 302, name: "Found", note: "Temporarily somewhere else"),
        HTTPStatusCode(id: 303, name: "See Other", note: "Fetch the result with GET"),
        HTTPStatusCode(id: 304, name: "Not Modified", note: "Your cached copy is still good"),
        HTTPStatusCode(id: 307, name: "Temporary Redirect", note: "Repeat with the same method elsewhere"),
        HTTPStatusCode(id: 308, name: "Permanent Redirect", note: "Like 301, keeping the method"),
        HTTPStatusCode(id: 400, name: "Bad Request", note: "The server can't read the request"),
        HTTPStatusCode(id: 401, name: "Unauthorized", note: "Sign in, or the credentials are wrong"),
        HTTPStatusCode(id: 403, name: "Forbidden", note: "Known, but not allowed"),
        HTTPStatusCode(id: 404, name: "Not Found", note: "Nothing at this address"),
        HTTPStatusCode(id: 405, name: "Method Not Allowed", note: "Wrong verb for this address"),
        HTTPStatusCode(id: 406, name: "Not Acceptable", note: "No version matches the Accept headers"),
        HTTPStatusCode(id: 408, name: "Request Timeout", note: "The client took too long"),
        HTTPStatusCode(id: 409, name: "Conflict", note: "Clashes with the current state"),
        HTTPStatusCode(id: 410, name: "Gone", note: "Removed for good"),
        HTTPStatusCode(id: 412, name: "Precondition Failed", note: "An If- header didn't match"),
        HTTPStatusCode(id: 413, name: "Content Too Large", note: "The body is over the limit"),
        HTTPStatusCode(id: 415, name: "Unsupported Media Type", note: "Check the Content-Type header"),
        HTTPStatusCode(id: 418, name: "I'm a Teapot", note: "An April Fools' joke from 1998"),
        HTTPStatusCode(id: 422, name: "Unprocessable Content", note: "Readable, but fails validation"),
        HTTPStatusCode(id: 429, name: "Too Many Requests", note: "Rate limited; see Retry-After"),
        HTTPStatusCode(id: 500, name: "Internal Server Error", note: "The server broke"),
        HTTPStatusCode(id: 501, name: "Not Implemented", note: "The server doesn't support this"),
        HTTPStatusCode(id: 502, name: "Bad Gateway", note: "A proxy got a bad answer upstream"),
        HTTPStatusCode(id: 503, name: "Service Unavailable", note: "Down or overloaded, try later"),
        HTTPStatusCode(id: 504, name: "Gateway Timeout", note: "A proxy gave up waiting upstream")
    ]
}

struct HTTPStatusDetail: View {
    @State private var query = ""

    var body: some View {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let list = HTTPStatusCode.all.filter { q.isEmpty || "\($0.id) \($0.name) \($0.note)".lowercased().contains(q) }
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .httpStatus)
            TextField("Search code or meaning", text: $query).textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(list) { code in
                        HStack(spacing: 10) {
                            Text(String(code.id))
                                .font(.system(size: 14, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(color(code.id))
                            VStack(alignment: .leading, spacing: 0) {
                                Text(code.name).font(.system(size: 12, weight: .medium))
                                Text(code.note).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .rowCard()
                    }
                }
            }
        }
        .padding(16)
    }

    private func color(_ code: Int) -> Color {
        if code >= 500 { return HarborTheme.accentDanger }
        if code >= 400 { return HarborTheme.accentWarn }
        if code >= 200 && code < 300 { return HarborTheme.accentOK }
        return Color.secondary
    }
}

// MARK: - Unicode inspector

struct UnicodeDetail: View {
    @State private var text = "é→👋"

    var body: some View {
        let scalars = Array(text.unicodeScalars.prefix(40))
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .unicode)
            TextField("Type or paste characters", text: $text).textFieldStyle(.roundedBorder)
            Text("\(text.count) characters, \(text.unicodeScalars.count) code points, \(text.utf8.count) bytes")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(Array(scalars.enumerated()), id: \.offset) { pair in
                        let code = String(format: "U+%04X", pair.element.value)
                        HStack(spacing: 10) {
                            Text(String(Character(pair.element))).font(.system(size: 20)).frame(width: 30)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(code).font(.system(size: 12, weight: .medium, design: .monospaced))
                                Text((pair.element.properties.name ?? "Unnamed").capitalized)
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Button("Copy") { Clipboard.copy(code) }.controlSize(.small)
                        }
                        .rowCard()
                    }
                }
            }
        }
        .padding(16)
    }
}
