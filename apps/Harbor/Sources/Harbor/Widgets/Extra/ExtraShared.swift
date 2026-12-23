import AppKit
import SwiftUI

// Small pieces shared by the v1.5 widgets.

extension View {
    /// The rounded row every popover list uses.
    func rowCard() -> some View {
        padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }
}

/// Local calendar day as "yyyy-MM-dd", used as a key in the JSON files.
enum DayKey {
    static func string(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func daysAgo(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -n, to: Date()) ?? Date()
    }

    /// Days in a row ending today (or yesterday, so a streak is not lost before today's entry).
    static func streak(_ has: (String) -> Bool) -> Int {
        var count = 0
        var offset = has(string()) ? 0 : 1
        while offset < 3650, has(string(daysAgo(offset))) {
            count += 1
            offset += 1
        }
        return count
    }
}

enum Span {
    /// "45s", "12m" or "3h 05m".
    static func short(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return String(format: "%dh %02dm", s / 3600, (s % 3600) / 60)
    }
}

enum Num {
    static func parse(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    static var currencyCode: String { Locale.current.currency?.identifier ?? "USD" }

    static func money(_ value: Double) -> String {
        value.formatted(.currency(code: currencyCode))
    }
}

/// Label on the left, a short text field on the right.
struct FieldRow: View {
    let label: String
    @Binding var text: String
    var unit: String = ""

    var body: some View {
        HStack {
            Text(label).font(.system(size: 13))
            Spacer()
            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 110)
            if !unit.isEmpty {
                Text(unit).font(.caption).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
            }
        }
    }
}

/// Label and a value, for results.
struct ResultRow: View {
    let label: String
    let value: String
    var strong = false

    var body: some View {
        HStack {
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: strong ? 18 : 13, weight: strong ? .semibold : .medium))
                .monospacedDigit()
                .textSelection(.enabled)
        }
    }
}

/// Text field with an Add button, clearing itself after each add.
struct AddField: View {
    let prompt: String
    let onAdd: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack {
            TextField(prompt, text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit { add() }
            Button("Add") { add() }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func add() {
        let value = text.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return }
        onAdd(value)
        text = ""
    }
}

struct TrashButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "trash")
        }
        .buttonStyle(.borderless)
        .help("Delete")
    }
}

/// Tile for tools that have nothing live to show: the widget's icon and its name.
struct ToolTile: View {
    let ctx: TileContext

    var body: some View {
        switch ctx.size {
        case .small:
            VStack(spacing: 0) {
                WidgetArt(kind: ctx.kind, side: ctx.tile * 0.52)
                Text(ExtraWidgetTile.shortName(ctx.kind))
                    .font(ctx.caption)
                    .foregroundStyle(ctx.ink.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .tileFill()
        default:
            HStack(spacing: ctx.pad) {
                GlyphWell(kind: ctx.kind, tint: ctx.accent, side: ctx.inner * 0.84)
                if ctx.size == .medium {
                    // The description never fits here, so the name gets both lines.
                    Text(ctx.kind.title).font(ctx.title)
                        .lineLimit(ctx.kind.title.contains(" ") ? 2 : 1) // One word would break in the middle.
                        .minimumScaleFactor(0.55)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ctx.kind.title).font(ctx.title).lineLimit(1).minimumScaleFactor(0.7)
                        Text(ctx.kind.blurb)
                            .font(ctx.caption)
                            .foregroundStyle(ctx.ink.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}
