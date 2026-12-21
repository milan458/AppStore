import AppKit
import SwiftUI

struct EmojiEntry: Identifiable, Hashable {
    let id: String
    let name: String
}

enum EmojiCatalog {
    /// Built once from Unicode scalar properties, so no data file is needed.
    static let all: [EmojiEntry] = {
        var result: [EmojiEntry] = []
        let ranges: [ClosedRange<UInt32>] = [0x1F600...0x1F64F, 0x1F900...0x1F9FF, 0x1F300...0x1F5FF,
                                             0x1F680...0x1F6FF, 0x1FA70...0x1FAFF, 0x2600...0x27BF]
        for range in ranges {
            for value in range {
                guard let scalar = Unicode.Scalar(value) else { continue }
                let props = scalar.properties
                guard props.isEmojiPresentation, !props.isEmojiModifier else { continue }
                let name = (props.name ?? "").lowercased()
                result.append(EmojiEntry(id: String(Character(scalar)), name: name))
            }
        }
        return result
    }()

    static let quickFilters = ["face", "heart", "hand", "cat", "food", "sun", "star", "fire", "check", "party"]
}

@MainActor
final class EmojiStore: ObservableObject {
    static let shared = EmojiStore()
    static let fileName = "emoji-recent.json"

    @Published private(set) var recent: [String] = []

    private init() {
        recent = Persistence.load([String].self, from: EmojiStore.fileName) ?? ["😀", "👍", "🎉", "❤️", "🔥", "✅"]
    }

    func use(_ emoji: String) {
        Clipboard.copy(emoji)
        recent.removeAll { $0 == emoji }
        recent.insert(emoji, at: 0)
        if recent.count > 24 { recent.removeLast(recent.count - 24) }
        Persistence.save(recent, to: EmojiStore.fileName)
    }
}

struct EmojiTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var store = EmojiStore.shared

    var body: some View {
        if wide {
            HStack(spacing: 0) {
                ForEach(Array(store.recent.prefix(3)), id: \.self) { e in
                    Text(e).font(.system(size: tile * 0.34))
                }
            }
        } else {
            Text(store.recent.first ?? "😀").font(.system(size: tile * 0.46))
        }
    }
}

struct EmojiDetail: View {
    @ObservedObject private var store = EmojiStore.shared
    @State private var query = ""
    @State private var copied = ""

    private let columns = Array(repeating: GridItem(.fixed(36), spacing: 4), count: 9)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(kind: .emoji) {
                if !copied.isEmpty {
                    Text("Copied \(copied)").font(.caption).foregroundStyle(.green)
                }
            }
            TextField("Search emoji (e.g. heart, rocket, smile)", text: $query)
                .textFieldStyle(.roundedBorder)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(EmojiCatalog.quickFilters, id: \.self) { f in
                        Button(f) { query = f }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if query.isEmpty && !store.recent.isEmpty {
                        Text("Recent").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
                            ForEach(store.recent, id: \.self) { e in cell(e, name: "") }
                        }
                        Text("All").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
                        ForEach(filtered) { entry in cell(entry.id, name: entry.name) }
                    }
                }
            }
        }
        .padding(14)
    }

    private var filtered: [EmojiEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return EmojiCatalog.all }
        return EmojiCatalog.all.filter { $0.name.contains(q) }
    }

    private func cell(_ emoji: String, name: String) -> some View {
        Text(emoji)
            .font(.system(size: 24))
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 6).fill(copied == emoji ? Color.accentColor.opacity(0.2) : Color.clear))
            .contentShape(Rectangle())
            .onTapGesture {
                store.use(emoji)
                copied = emoji
            }
            .help(name)
    }
}
