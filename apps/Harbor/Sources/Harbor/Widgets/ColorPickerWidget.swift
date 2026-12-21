import AppKit
import SwiftUI

@MainActor
final class ColorStore: ObservableObject {
    static let shared = ColorStore()
    static let fileName = "colors.json"

    @Published private(set) var colors: [String] = []
    @Published var lastCopied = ""
    private var sampler: NSColorSampler?

    private init() {
        colors = Persistence.load([String].self, from: ColorStore.fileName) ?? []
    }

    func pick() {
        PopoverController.shared.close()
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { color in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let store = ColorStore.shared
                    store.sampler = nil
                    guard let color = color else { return }
                    store.add(color.hexString)
                    store.copy(color.hexString)
                }
            }
        }
    }

    func add(_ hex: String) {
        colors.removeAll { $0 == hex }
        colors.insert(hex, at: 0)
        if colors.count > 30 { colors.removeLast(colors.count - 30) }
        Persistence.save(colors, to: ColorStore.fileName)
    }

    func remove(_ hex: String) {
        colors.removeAll { $0 == hex }
        Persistence.save(colors, to: ColorStore.fileName)
    }

    func copy(_ text: String) {
        Clipboard.copy(text)
        lastCopied = text
    }

    static func formats(_ hex: String) -> [ColorValue] {
        guard let c = NSColor(hex: hex)?.usingColorSpace(.sRGB) else { return [] }
        let r = Int(round(c.redComponent * 255)), g = Int(round(c.greenComponent * 255)), b = Int(round(c.blueComponent * 255))
        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
        // HSL from RGB
        let rf = c.redComponent, gf = c.greenComponent, bf = c.blueComponent
        let maxV = max(rf, gf, bf), minV = min(rf, gf, bf)
        let l = (maxV + minV) / 2
        let d = maxV - minV
        let sl = d == 0 ? 0 : d / (1 - abs(2 * l - 1))
        return [
            ColorValue(label: "HEX", value: hex),
            ColorValue(label: "RGB", value: "rgb(\(r), \(g), \(b))"),
            ColorValue(label: "HSL", value: "hsl(\(Int(round(h * 360))), \(Int(round(sl * 100)))%, \(Int(round(l * 100)))%)"),
            ColorValue(label: "SwiftUI", value: String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", rf, gf, bf)),
            ColorValue(label: "NSColor", value: String(format: "NSColor(srgbRed: %.3f, green: %.3f, blue: %.3f, alpha: 1)", rf, gf, bf))
        ]
    }
}

struct ColorValue: Identifiable {
    let label: String
    let value: String
    var id: String { label }
}

struct ColorPickerTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var store = ColorStore.shared

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                if let first = store.colors.first {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(hex: first))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.5)))
                        .frame(width: tile * 0.62, height: tile * 0.62)
                }
                Image(systemName: "eyedropper")
                    .font(.system(size: tile * 0.26, weight: .semibold))
                    .shadow(radius: 2)
            }
            .frame(width: tile * 0.8)
            if wide {
                Text(store.colors.first ?? "Pick")
                    .font(.system(size: tile * 0.17, weight: .bold, design: .monospaced))
                Spacer(minLength: 0)
            }
        }
    }
}

struct ColorPickerDetail: View {
    @ObservedObject private var store = ColorStore.shared
    @State private var selected: String?

    private let columns = Array(repeating: GridItem(.fixed(30), spacing: 6), count: 8)

    var body: some View {
        let current = selected ?? store.colors.first
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .colorPicker) {
                Button {
                    store.pick()
                } label: {
                    Label("Pick", systemImage: "eyedropper")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            if let hex = current {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: hex))
                        .frame(width: 56, height: 56)
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.2)))
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(ColorStore.formats(hex)) { pair in
                            Button {
                                store.copy(pair.value)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(pair.label).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
                                    Text(pair.value).font(.system(size: 11, design: .monospaced)).lineLimit(1)
                                    if store.lastCopied == pair.value {
                                        Image(systemName: "checkmark").font(.system(size: 9)).foregroundStyle(.green)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Text("Click a value to copy it.").font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("Press Pick, then click anywhere on screen. The HEX value is copied automatically.")
                    .foregroundStyle(.secondary)
            }
            Divider()
            Text("History").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                    ForEach(store.colors, id: \.self) { hex in
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(hex: hex))
                            .frame(width: 30, height: 30)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(hex == current ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: hex == current ? 2 : 1))
                            .onTapGesture { selected = hex }
                            .help(hex)
                            .contextMenu {
                                Button("Copy \(hex)") { store.copy(hex) }
                                Button("Remove") { store.remove(hex) }
                            }
                    }
                }
            }
        }
        .padding(16)
    }
}
