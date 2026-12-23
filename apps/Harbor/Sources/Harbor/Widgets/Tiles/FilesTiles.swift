import AppKit
import SwiftUI

/// Small "big number over a word" layout used by several small tiles.
struct CountGlyph: View {
    /// Tonight's moon (0 new, 0.5 full) instead of the widget's own icon.
    var moon: Double? = nil
    let count: String
    let label: String
    let ctx: TileContext
    var labelTint: Color? = nil

    var body: some View {
        VStack(spacing: -1) {
            if let moon = moon {
                MoonDisc(phase: moon, ctx: ctx).frame(width: ctx.tile * 0.28, height: ctx.tile * 0.28)
            } else {
                WidgetArt(kind: ctx.kind, side: ctx.tile * 0.38)
            }
            Text(count).font(ctx.number(0.23)).lineLimit(1).minimumScaleFactor(0.5)
            Text(label).font(ctx.text(0.13, .semibold)).foregroundStyle(labelTint ?? ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .tileFill()
    }
}

// MARK: - Clipboard

struct ClipboardTile: View {
    let ctx: TileContext
    @ObservedObject private var store = ClipboardStore.shared

    var body: some View {
        switch ctx.size {
        case .small:
            CountGlyph(count: "\(store.entries.count)", label: "clips", ctx: ctx)
        case .medium:
            HStack(spacing: ctx.pad * 0.8) {
            WidgetArt(kind: .clipboard, side: ctx.inner * 0.84)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 3) {
                    if let first = store.entries.first {
                        Text(first.date.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                            .foregroundStyle(ctx.accent).lineLimit(1)
                    } else {
                        Text("Clipboard").foregroundStyle(ctx.ink.secondary).lineLimit(1)
                    }
                }
                .font(ctx.caption)
                Text(clean(store.entries.first?.text) ?? "Copy something")
                    .font(ctx.body)
                    .lineLimit(2)
            }
            .tileFill(.leading)
            }
        case .wide:
            HStack(spacing: 4) {
                WidgetArt(kind: .clipboard, side: ctx.inner * 0.84)
                if store.entries.isEmpty {
                    Text("Nothing copied yet").font(ctx.body).foregroundStyle(ctx.ink.secondary).tileFill()
                }
                ForEach(Array(store.entries.prefix(3))) { entry in
                    Button {
                        store.use(entry)
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(clean(entry.text) ?? "").font(ctx.caption).foregroundStyle(ctx.ink.primary).lineLimit(2)
                            Spacer(minLength: 0)
                            HStack(spacing: 2) {
                                if entry.pinned { Image(systemName: "pin.fill").foregroundStyle(ctx.accent) }
                                Text(entry.sourceApp.isEmpty ? "Copied" : entry.sourceApp).lineLimit(1)
                            }
                            .font(ctx.text(0.11, .semibold))
                            .foregroundStyle(ctx.ink.tertiary)
                        }
                        .padding(4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: ctx.radius * 0.45, style: .continuous).fill(ctx.ink.well))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TilePressStyle())
                    .help("Copy again")
                }
            }
        }
    }

    private func clean(_ text: String?) -> String? {
        guard let text = text else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
    }
}

// MARK: - File shelf

struct ShelfTile: View {
    let ctx: TileContext
    @ObservedObject private var shelf = ShelfStore.shared

    var body: some View {
        if shelf.items.isEmpty {
            HStack(spacing: 4) {
                WidgetArt(kind: .shelf, side: ctx.inner * (ctx.size == .small ? 0.92 : 0.84))
                if ctx.size != .small {
                    Text("Drop files here").font(ctx.body).foregroundStyle(ctx.ink.secondary)
                }
            }
            .tileFill()
        } else {
            switch ctx.size {
            case .small:
                ZStack(alignment: .topTrailing) {
                    stack(2).tileFill()
                    badge
                }
            case .medium:
                HStack(spacing: ctx.pad) {
                    stack(3)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(shelf.items.count)").font(ctx.number(0.28))
                        Text(shelf.items.count == 1 ? "file" : "files").font(ctx.caption).foregroundStyle(ctx.ink.secondary)
                    }
                    Spacer(minLength: 0)
                }
            case .wide:
                HStack(spacing: 4) {
                    ForEach(Array(shelf.items.prefix(5))) { item in
                        VStack(spacing: 0) {
                            Image(nsImage: IconCache.icon(forPath: item.path))
                                .resizable()
                                .frame(width: ctx.inner * 0.66, height: ctx.inner * 0.66)
                            Text((item.path as NSString).lastPathComponent)
                                .font(ctx.text(0.11, .medium)).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .onDrag { NSItemProvider(contentsOf: URL(fileURLWithPath: item.path)) ?? NSItemProvider() }
                        .help((item.path as NSString).lastPathComponent)
                    }
                    if shelf.items.count > 5 {
                        Text("+\(shelf.items.count - 5)").font(ctx.number(0.16)).foregroundStyle(ctx.ink.secondary)
                    }
                }
            }
        }
    }

    private func stack(_ n: Int) -> some View {
        HStack(spacing: -ctx.inner * 0.32) {
            ForEach(Array(shelf.items.prefix(n))) { item in
                Image(nsImage: IconCache.icon(forPath: item.path))
                    .resizable()
                    .frame(width: ctx.inner * 0.66, height: ctx.inner * 0.66)
                    .shadow(color: .black.opacity(0.4), radius: 1.5)
            }
        }
    }

    private var badge: some View {
        Text("\(shelf.items.count)")
            .font(ctx.number(0.13, .bold))
            .padding(.horizontal, 4)
            .background(Capsule().fill(ctx.fill))
            .foregroundStyle(ctx.onFill)
    }
}

// MARK: - Downloads

struct DownloadsTile: View {
    let ctx: TileContext
    @ObservedObject private var service = DownloadsService.shared

    var body: some View {
        Group {
            switch ctx.size {
            case .small:
                CountGlyph(count: "\(service.recentCount)", label: "today", ctx: ctx)
            case .medium:
                if let first = service.entries.first {
                    HStack(spacing: ctx.pad) {
                        fileIcon(first, side: ctx.inner * 0.86)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(first.url.lastPathComponent).font(ctx.body.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                            Text(detail(first)).font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    emptyText
                }
            case .wide:
                HStack(spacing: 4) {
                    if service.entries.isEmpty { emptyText }
                    ForEach(Array(service.entries.prefix(4))) { entry in
                        Button {
                            NSWorkspace.shared.open(entry.url)
                        } label: {
                            VStack(spacing: 0) {
                                fileIcon(entry, side: ctx.inner * 0.66)
                                Text(entry.url.lastPathComponent).font(ctx.text(0.11, .medium))
                                    .foregroundStyle(ctx.ink.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TilePressStyle())
                        .onDrag { NSItemProvider(contentsOf: entry.url) ?? NSItemProvider() }
                        .help(entry.url.lastPathComponent)
                    }
                }
            }
        }
        .onAppear { service.reload() }
    }

    private var emptyText: some View {
        HStack(spacing: ctx.pad) {
            WidgetArt(kind: .downloads, side: ctx.inner * 0.84)
            Text(service.accessDenied ? "Allow Downloads access" : "No downloads")
                .font(ctx.body).foregroundStyle(ctx.ink.secondary).lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
    }

    private func fileIcon(_ entry: DownloadEntry, side: CGFloat) -> some View {
        Image(nsImage: IconCache.icon(forPath: entry.url.path))
            .resizable()
            .frame(width: side, height: side)
    }

    private func detail(_ entry: DownloadEntry) -> String {
        let size = entry.size > 0 ? Format.bytes(Double(entry.size)) + " · " : ""
        return size + entry.added.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
    }
}

// MARK: - Bookmarks (from Dogear)

struct FaviconLetter: View {
    let host: String
    let side: CGFloat

    var body: some View {
        let hue = Double(host.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 360 }) / 360
        Text(String(host.prefix(1)).uppercased())
            .font(.system(size: side * 0.55, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
                .fill(Color(hue: hue, saturation: 0.55, brightness: 0.7)))
    }
}

struct BookmarksTile: View {
    let ctx: TileContext
    @ObservedObject private var service = BookmarksService.shared

    var body: some View {
        Group {
            if !service.found {
                VStack(spacing: 1) {
                    WidgetArt(kind: .bookmarks, side: ctx.tile * 0.46)
                    Text("Dogear").font(ctx.caption).foregroundStyle(ctx.ink.secondary)
                }
                .tileFill()
            } else {
                switch ctx.size {
                case .small:
                    CountGlyph(count: "\(service.pinned.count)", label: "pinned", ctx: ctx)
                case .medium:
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(list.prefix(2))) { b in row(b) }
                    }
                    .tileFill(.leading)
                case .wide:
                    let items = Array(list.prefix(4))
                    HStack(alignment: .top, spacing: ctx.pad) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(items.prefix(2))) { b in row(b) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(items.dropFirst(2))) { b in row(b) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .tileFill()
                }
            }
        }
        .onAppear { service.reload() }
    }

    private var list: [DogearBookmark] {
        service.pinned.isEmpty ? service.recent : service.pinned
    }

    private func row(_ b: DogearBookmark) -> some View {
        Button {
            service.open(b)
        } label: {
            HStack(spacing: 4) {
                FaviconLetter(host: b.host, side: ctx.tile * 0.28)
                VStack(alignment: .leading, spacing: -1) {
                    Text(b.displayTitle).font(ctx.caption).foregroundStyle(ctx.ink.primary).lineLimit(1)
                    Text(b.host).font(ctx.text(0.11)).foregroundStyle(ctx.ink.tertiary).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .help(b.url)
    }
}

// MARK: - Search

struct SearchTile: View {
    let ctx: TileContext

    var body: some View {
        if ctx.size == .small {
            WidgetArt(kind: .search, side: ctx.inner * 0.9)
                .tileFill()
        } else {
            HStack(spacing: 5) {
                WidgetArt(kind: .search, side: ctx.tile * 0.4)
                Text(ctx.size == .wide ? "Search apps and files…" : "Search…").foregroundStyle(ctx.ink.tertiary).lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "arrow.right.circle.fill").foregroundStyle(ctx.accent)
            }
            .font(ctx.body)
            .padding(.horizontal, ctx.pad)
            .frame(maxWidth: .infinity)
            .frame(height: ctx.inner * 0.72)
            .background(Capsule().fill(ctx.ink.well))
            .overlay(Capsule().strokeBorder(ctx.ink.divider, lineWidth: 0.75))
            .tileFill()
        }
    }
}
