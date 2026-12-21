import AppKit
import SwiftUI
import CryptoKit
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Password generator

enum PasswordMaker {
    /// Look-alike characters (l, 1, I, O, 0) are left out so passwords are easy to read back.
    static func make(length: Int, upper: Bool, digits: Bool, symbols: Bool) -> String {
        var pool = Array("abcdefghijkmnopqrstuvwxyz")
        if upper { pool += Array("ABCDEFGHJKLMNPQRSTUVWXYZ") }
        if digits { pool += Array("23456789") }
        if symbols { pool += Array("!@#%^&*-_=+?") }
        var rng = SystemRandomNumberGenerator()
        var out = ""
        for _ in 0..<max(4, length) {
            if let c = pool.randomElement(using: &rng) {
                out.append(c)
            }
        }
        return out
    }
}

struct PasswordDetail: View {
    @State private var password = ""
    @State private var length: Double = 20
    @State private var upper = true
    @State private var digits = true
    @State private var symbols = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .password)
            Text(password)
                .font(.system(size: 15, weight: .medium, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(3)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            HStack {
                Text("Length \(Int(length))").font(.caption).frame(width: 70, alignment: .leading)
                Slider(value: $length, in: 8...64, step: 1)
            }
            Toggle("Uppercase letters", isOn: $upper)
            Toggle("Digits", isOn: $digits)
            Toggle("Symbols", isOn: $symbols)
            HStack {
                Button("New") { generate() }
                Spacer()
                Button("Copy") { Clipboard.copy(password) }.buttonStyle(.borderedProminent)
            }
            Spacer(minLength: 0)
        }
        .toggleStyle(.checkbox)
        .padding(16)
        .onAppear { generate() }
        .onChange(of: length) { generate() }
        .onChange(of: upper) { generate() }
        .onChange(of: digits) { generate() }
        .onChange(of: symbols) { generate() }
    }

    private func generate() {
        password = PasswordMaker.make(length: Int(length), upper: upper, digits: digits, symbols: symbols)
    }
}

// MARK: - QR code

enum QRMaker {
    static func image(_ text: String, side: CGFloat = 480) -> NSImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage, output.extent.width > 0 else { return nil }
        let scale = side / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: side, height: side))
    }
}

struct QRCodeDetail: View {
    @State private var text = ""

    var body: some View {
        let image = QRMaker.image(text)
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .qrCode)
            TextField("Text or link", text: $text)
                .textFieldStyle(.roundedBorder)
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.white)
                if let image = image {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(12)
                } else {
                    Text("Type something to make a code").font(.callout).foregroundStyle(Color.gray)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 270)
            HStack {
                Button("Paste") {
                    text = NSPasteboard.general.string(forType: .string) ?? text
                }
                Spacer()
                Button("Copy Image") {
                    if let image = image {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.writeObjects([image])
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(image == nil)
            }
        }
        .padding(16)
    }
}

// MARK: - Text tools

struct TextToolsDetail: View {
    @State private var text = ""

    var body: some View {
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        let lines = text.isEmpty ? 0 : text.components(separatedBy: .newlines).count
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .textTools)
            ToolEditor(text: $text, height: 170)
            Text("\(text.count) characters · \(words) words · \(lines) lines")
                .font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                tool("UPPERCASE") { $0.uppercased() }
                tool("lowercase") { $0.lowercased() }
                tool("Title Case") { $0.capitalized }
                tool("Trim") { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                tool("Sort Lines") { $0.components(separatedBy: .newlines).sorted().joined(separator: "\n") }
                tool("Reverse") { String($0.reversed()) }
            }
            HStack {
                Button("Paste") { text = NSPasteboard.general.string(forType: .string) ?? text }
                Button("Clear") { text = "" }
                Spacer()
                Button("Copy") { Clipboard.copy(text) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }

    private func tool(_ title: String, _ transform: @escaping (String) -> String) -> some View {
        Button {
            text = transform(text)
        } label: {
            Text(title).font(.system(size: 11)).frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Randomizer

struct RandomDetail: View {
    @State private var die = 6
    @State private var coin = "Heads"
    @State private var low = "1"
    @State private var high = "100"
    @State private var number = "–"
    @State private var uuid = UUID().uuidString

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .random)
            HStack(spacing: 10) {
                card(symbol: "die.face.\(die)", title: "Roll") { die = Int.random(in: 1...6) }
                card(symbol: coin == "Heads" ? "h.circle" : "t.circle", title: coin) {
                    coin = Bool.random() ? "Heads" : "Tails"
                }
            }
            HStack(spacing: 6) {
                TextField("From", text: $low).textFieldStyle(.roundedBorder).frame(width: 64)
                Text("to").foregroundStyle(.secondary)
                TextField("To", text: $high).textFieldStyle(.roundedBorder).frame(width: 64)
                Button("Pick") { pick() }
                Spacer()
                Text(number).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
            }
            CopyRow(label: "UUID", value: uuid)
            Button("New UUID") { uuid = UUID().uuidString }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func pick() {
        let a = Int(low.trimmingCharacters(in: .whitespaces)) ?? 1
        let b = Int(high.trimmingCharacters(in: .whitespaces)) ?? 100
        number = "\(Int.random(in: min(a, b)...max(a, b)))"
    }

    private func card(symbol: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 40))
                Text(title).font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Lorem ipsum

enum Lorem {
    static let words = ["lorem", "ipsum", "dolor", "sit", "amet", "consectetur", "adipiscing", "elit", "sed", "do",
                        "eiusmod", "tempor", "incididunt", "ut", "labore", "et", "dolore", "magna", "aliqua", "enim",
                        "ad", "minim", "veniam", "quis", "nostrud", "exercitation", "ullamco", "laboris", "nisi",
                        "aliquip", "ex", "ea", "commodo", "consequat", "duis", "aute", "irure", "in", "reprehenderit",
                        "voluptate", "velit", "esse", "cillum", "fugiat", "nulla", "pariatur", "excepteur", "sint",
                        "occaecat", "cupidatat", "non", "proident", "sunt", "culpa", "qui", "officia", "deserunt",
                        "mollit", "anim", "id", "est", "laborum"]

    static func sentence() -> String {
        let count = Int.random(in: 7...14)
        var parts: [String] = []
        for _ in 0..<count {
            parts.append(words.randomElement() ?? "lorem")
        }
        let text = parts.joined(separator: " ")
        return text.prefix(1).uppercased() + String(text.dropFirst()) + "."
    }

    static func paragraphs(_ count: Int) -> String {
        var out: [String] = []
        for i in 0..<max(1, count) {
            var sentences: [String] = []
            for _ in 0..<Int.random(in: 3...5) {
                sentences.append(sentence())
            }
            var paragraph = sentences.joined(separator: " ")
            if i == 0 {
                paragraph = "Lorem ipsum dolor sit amet, consectetur adipiscing elit. " + paragraph
            }
            out.append(paragraph)
        }
        return out.joined(separator: "\n\n")
    }
}

struct LoremDetail: View {
    @State private var count = 2
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .lorem)
            ScrollView {
                Text(text)
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            HStack {
                Stepper("\(count) paragraph\(count == 1 ? "" : "s")", value: $count, in: 1...10)
                Spacer()
                Button("New") { text = Lorem.paragraphs(count) }
                Button("Copy") { Clipboard.copy(text) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .onAppear { text = Lorem.paragraphs(count) }
        .onChange(of: count) { text = Lorem.paragraphs(count) }
    }
}

// MARK: - Unix time

enum UnixTime {
    /// Accepts seconds or milliseconds.
    static func date(from text: String) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let value = Double(trimmed) else { return nil }
        return Date(timeIntervalSince1970: abs(value) > 100_000_000_000 ? value / 1000 : value)
    }

    static func utc(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }
}

struct TimestampTile: View {
    let ctx: TileContext
    @ObservedObject private var ticker = Ticker.shared

    var body: some View {
        let seconds = Int(ticker.now.timeIntervalSince1970)
        SimpleTile(ctx: ctx, symbol: "clock.arrow.2.circlepath",
                   value: ctx.size == .small ? "Unix" : "\(seconds)",
                   label: ctx.size == .small ? "time" : "Unix time",
                   detail: UnixTime.utc(ticker.now))
    }
}

struct TimestampDetail: View {
    @ObservedObject private var ticker = Ticker.shared
    @State private var input = ""

    var body: some View {
        let now = ticker.now
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .timestamp)
            CopyRow(label: "Now (seconds)", value: "\(Int(now.timeIntervalSince1970))")
            CopyRow(label: "Now (UTC)", value: UnixTime.utc(now))
            Divider()
            TextField("Timestamp in seconds or milliseconds", text: $input)
                .textFieldStyle(.roundedBorder)
            if let date = UnixTime.date(from: input) {
                CopyRow(label: "Local", value: date.formatted(date: .abbreviated, time: .standard))
                CopyRow(label: "UTC", value: UnixTime.utc(date))
            } else if !input.isEmpty {
                Text("That isn't a number.").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Hash

enum HashMaker {
    static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    static func md5(_ text: String) -> String { hex(Insecure.MD5.hash(data: Data(text.utf8))) }
    static func sha1(_ text: String) -> String { hex(Insecure.SHA1.hash(data: Data(text.utf8))) }
    static func sha256(_ text: String) -> String { hex(SHA256.hash(data: Data(text.utf8))) }
}

struct HashDetail: View {
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .hash)
            ToolEditor(text: $text, height: 100)
            CopyRow(label: "MD5", value: text.isEmpty ? "" : HashMaker.md5(text))
            CopyRow(label: "SHA-1", value: text.isEmpty ? "" : HashMaker.sha1(text))
            CopyRow(label: "SHA-256", value: text.isEmpty ? "" : HashMaker.sha256(text))
            Button("Paste") { text = NSPasteboard.general.string(forType: .string) ?? text }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - JSON formatter

enum JSONTool {
    static func format(_ text: String, pretty: Bool) -> (output: String?, error: String?) {
        let data = Data(text.utf8)
        do {
            let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            var options: JSONSerialization.WritingOptions = [.fragmentsAllowed]
            if pretty {
                options.insert(.prettyPrinted)
                options.insert(.sortedKeys)
            }
            let out = try JSONSerialization.data(withJSONObject: object, options: options)
            return (String(data: out, encoding: .utf8), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }
}

struct JSONFormatDetail: View {
    @State private var text = ""
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .jsonFormat)
            ToolEditor(text: $text, height: 290)
            if !message.isEmpty {
                Text(message).font(.caption).foregroundStyle(.red).lineLimit(2)
            }
            HStack {
                Button("Paste") { text = NSPasteboard.general.string(forType: .string) ?? text }
                Button("Pretty") { run(pretty: true) }
                Button("Minify") { run(pretty: false) }
                Spacer()
                Button("Copy") { Clipboard.copy(text) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }

    private func run(pretty: Bool) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let result = JSONTool.format(text, pretty: pretty)
        if let output = result.output {
            text = output
            message = ""
        } else {
            message = result.error ?? "Not valid JSON"
        }
    }
}

// MARK: - Number base

struct NumberBaseDetail: View {
    @State private var input = ""
    @State private var base = 10

    var body: some View {
        let cleaned = input.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: "")
        let value = Int(cleaned, radix: base)
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .numberBase)
            Picker("", selection: $base) {
                Text("Binary").tag(2)
                Text("Octal").tag(8)
                Text("Decimal").tag(10)
                Text("Hex").tag(16)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            TextField("Number", text: $input)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced))
            if let v = value {
                CopyRow(label: "Decimal", value: String(v, radix: 10))
                CopyRow(label: "Hex", value: String(v, radix: 16).uppercased())
                CopyRow(label: "Binary", value: String(v, radix: 2))
                CopyRow(label: "Octal", value: String(v, radix: 8))
            } else if !cleaned.isEmpty {
                Text("Not a valid number in this base.").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

// MARK: - Encode / decode

struct EncoderDetail: View {
    @State private var text = ""
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .encoder)
            ToolEditor(text: $text, height: 200)
            if !message.isEmpty {
                Text(message).font(.caption).foregroundStyle(.red)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
                Button("Base64 Encode") { apply(Data(text.utf8).base64EncodedString()) }
                Button("Base64 Decode") {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    apply(Data(base64Encoded: trimmed).flatMap { String(data: $0, encoding: .utf8) })
                }
                Button("URL Encode") { apply(text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)) }
                Button("URL Decode") { apply(text.removingPercentEncoding) }
            }
            HStack {
                Button("Paste") { text = NSPasteboard.general.string(forType: .string) ?? text }
                Spacer()
                Button("Copy") { Clipboard.copy(text) }.buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }

    private func apply(_ result: String?) {
        if let result = result {
            text = result
            message = ""
        } else {
            message = "That input can't be decoded."
        }
    }
}
