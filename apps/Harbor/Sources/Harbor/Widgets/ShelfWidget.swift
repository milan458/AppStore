import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ShelfItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var path: String
    var addedAt = Date()
}

/// Temporary holding area for files: drop in, drag out later.
@MainActor
final class ShelfStore: ObservableObject {
    static let shared = ShelfStore()
    static let fileName = "shelf.json"

    @Published private(set) var items: [ShelfItem] = []

    private init() {
        items = Persistence.load([ShelfItem].self, from: ShelfStore.fileName) ?? []
        prune()
    }

    func add(_ urls: [URL]) {
        for url in urls where !items.contains(where: { $0.path == url.path }) {
            items.insert(ShelfItem(path: url.path), at: 0)
        }
        save()
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        items.removeAll()
        save()
    }

    func prune() {
        let before = items.count
        items.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
        if items.count != before { save() }
    }

    var urls: [URL] { items.map { URL(fileURLWithPath: $0.path) } }

    private func save() {
        Persistence.save(items, to: ShelfStore.fileName)
    }
}

struct ShelfTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var shelf = ShelfStore.shared

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if shelf.items.isEmpty {
                VStack(spacing: 1) {
                    Image(systemName: "tray")
                        .font(.system(size: tile * 0.34, weight: .semibold))
                    if wide {
                        Text("Drop files").font(.system(size: tile * 0.15, weight: .medium)).opacity(0.85)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: -tile * 0.18) {
                    ForEach(Array(shelf.items.prefix(wide ? 4 : 2))) { item in
                        Image(nsImage: IconCache.icon(forPath: item.path))
                            .resizable()
                            .frame(width: tile * 0.55, height: tile * 0.55)
                            .shadow(radius: 1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text("\(shelf.items.count)")
                    .font(.system(size: tile * 0.16, weight: .bold))
                    .padding(.horizontal, 4)
                    .background(Capsule().fill(Color.black.opacity(0.35)))
            }
        }
    }
}

struct ShelfDetail: View {
    @ObservedObject private var shelf = ShelfStore.shared
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .shelf) {
                if !shelf.items.isEmpty {
                    Button {
                        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: shelf.urls)
                    } label: {
                        Image(systemName: "airplayaudio")
                    }
                    .help("AirDrop all")
                    .buttonStyle(.borderless)
                    Button("Clear") { shelf.clear() }
                        .controlSize(.small)
                }
            }
            if shelf.items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 34)).foregroundStyle(.secondary)
                    Text("Drop files here or on the Shelf tile").foregroundStyle(.secondary)
                    Text("Drag them out again into any app or folder.").font(.caption).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(shelf.items) { item in
                            ShelfRow(item: item)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(targeted ? Color.accentColor : Color.clear, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .padding(4)
        )
        .onDrop(of: [UTType.fileURL], isTargeted: $targeted) { providers in
            DropLoader.loadFileURLs(providers) { urls in ShelfStore.shared.add(urls) }
            return true
        }
    }
}

struct ShelfRow: View {
    let item: ShelfItem

    var body: some View {
        let url = URL(fileURLWithPath: item.path)
        HStack(spacing: 8) {
            Image(nsImage: IconCache.icon(forPath: item.path))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent).lineLimit(1).font(.system(size: 12, weight: .medium))
                Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                ShelfStore.shared.remove(item)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Copy Path") { Clipboard.copy(url.path) }
            Divider()
            Button("Remove from Shelf") { ShelfStore.shared.remove(item) }
        }
    }
}
