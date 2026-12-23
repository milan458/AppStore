import AppKit
import SwiftUI

// MARK: - Now playing

struct NowPlayingTile: View {
    private let base: TileContext
    @ObservedObject private var service = NowPlayingService.shared

    init(ctx: TileContext) { base = ctx }

    /// v1.11: the artwork fills a medium or wide tile, with the words on it.
    private var onCover: Bool { base.framed && base.size != .small && base.resolvedStyle == "cover" }
    private var isRecord: Bool { base.resolvedStyle == "record" }

    private var ctx: TileContext {
        guard onCover else { return base }
        var c = base
        c.scene = .onScene
        return c
    }

    var body: some View {
        if onCover {
            tile
                .tileFill()
                .foregroundStyle(ctx.ink.primary)
                .environment(\.tileInk, ctx.ink)
                .background {
                    CoverFill(image: service.artwork, artSide: 0)
                        // Dark enough for white words on any artwork.
                        .overlay(LinearGradient(colors: [Color.black.opacity(0.72), Color.black.opacity(0.5)], startPoint: .leading, endPoint: .trailing))
                        .bleed(ctx)
                }
        } else {
            tile
        }
    }

    @ViewBuilder
    private var tile: some View {
        switch ctx.size {
        case .small:
            ZStack {
                if isRecord {
                    RecordDisc(image: service.artwork, side: ctx.tile - ctx.pad)
                } else {
                    CoverFill(image: service.artwork, artSide: ctx.inner * 0.9).bleed(ctx)
                }
                if service.hasPlayer {
                    Button {
                        service.command("playpause")
                    } label: {
                        Image(systemName: service.isPlaying ? "pause.fill" : "play.fill")
                            .font(ctx.symbol(0.18))
                            .foregroundStyle(Color.white)
                            .frame(width: ctx.inner * 0.5, height: ctx.inner * 0.5)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                    }
                    .buttonStyle(TilePressStyle())
                }
            }
            .tileFill()
        case .medium:
            HStack(spacing: ctx.pad) {
                cover
                VStack(alignment: .leading, spacing: 1) {
                    titles
                    controls(small: true)
                }
                Spacer(minLength: 0)
            }
        case .wide:
            HStack(spacing: ctx.pad) {
                cover
                VStack(alignment: .leading, spacing: 1) {
                    titles
                    if service.hasPlayer {
                        HStack(spacing: 3) {
                            Image(systemName: service.isPlaying ? "waveform" : "pause")
                                .foregroundStyle(ctx.accent)
                            Text(service.player).foregroundStyle(ctx.ink.tertiary).lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .font(ctx.caption)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                controls(small: false)
            }
        }
    }

    /// Runs to the tile's top, bottom and leading edges.
    @ViewBuilder
    private var cover: some View {
        if isRecord {
            RecordDisc(image: service.artwork, side: ctx.inner)
        } else if !onCover {
            CoverFill(image: service.artwork, artSide: ctx.inner * 0.9)
                .frame(width: ctx.tile * 0.86 + max(0, ctx.padX - ctx.pad))
                .padding(.vertical, -ctx.pad)
                .padding(.leading, -ctx.padX)
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(service.hasPlayer ? service.title : "Nothing playing").font(ctx.body.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            Text(service.hasPlayer ? service.artist : "Music or Spotify").font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
    }

    @ViewBuilder
    private func controls(small: Bool) -> some View {
        if small {
            HStack(spacing: ctx.tile * 0.1) {
                plainButton("backward.fill", "previous track")
                IconToggleButton(symbol: service.isPlaying ? "pause.fill" : "play.fill", isOn: true, tint: ctx.accent,
                                 diameter: ctx.tile * 0.27, help: service.isPlaying ? "Pause" : "Play") {
                    service.command("playpause")
                }
                plainButton("forward.fill", "next track")
            }
            .font(ctx.text(0.15, .semibold))
            .disabled(!service.hasPlayer)
        } else {
            HStack(spacing: 4) {
                plainButton("backward.fill", "previous track").font(ctx.text(0.17, .semibold))
                IconToggleButton(symbol: service.isPlaying ? "pause.fill" : "play.fill", isOn: true, tint: ctx.accent,
                                 diameter: ctx.inner * 0.62, help: service.isPlaying ? "Pause" : "Play") {
                    service.command("playpause")
                }
                plainButton("forward.fill", "next track").font(ctx.text(0.17, .semibold))
            }
            .disabled(!service.hasPlayer)
        }
    }

    private func plainButton(_ symbol: String, _ verb: String) -> some View {
        Button {
            service.command(verb)
        } label: {
            Image(systemName: symbol).foregroundStyle(ctx.ink.primary).contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
    }
}

/// Album artwork, or a record on a dusky gradient while nothing plays.
struct CoverFill: View {
    let image: NSImage?
    let artSide: CGFloat

    var body: some View {
        if let image = image {
            Color.clear
                .overlay(Image(nsImage: image).resizable().interpolation(.medium).aspectRatio(contentMode: .fill))
                .clipped()
        } else {
            LinearGradient(colors: [HarborTheme.rgb(0xF5, 0x8A, 0x6B), HarborTheme.rgb(0xB8, 0x3B, 0x7C), HarborTheme.rgb(0x4B, 0x23, 0x6E)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(WidgetArt(kind: .nowPlaying, side: artSide))
        }
    }
}

// MARK: - Voice memo

/// Mirrored level bars, newest on the right.
struct WaveformBars: View {
    let levels: [Double]
    var tint: Color
    var bars: Int = 24
    @Environment(\.tileInk) private var ink

    var body: some View {
        let ink = self.ink
        return Canvas { context, size in
            let slot = size.width / CGFloat(bars)
            let w = max(1.2, slot * 0.5)
            let recent = Array(levels.suffix(bars))
            let pad = bars - recent.count
            for i in 0..<bars {
                let v = i >= pad ? recent[i - pad] : 0
                let h = max(w, size.height * CGFloat(0.12 + 0.88 * v))
                let rect = CGRect(x: CGFloat(i) * slot + (slot - w) / 2, y: (size.height - h) / 2, width: w, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: w / 2), with: .color(i >= pad ? tint : ink.track))
            }
        }
    }
}

struct VoiceMemoTile: View {
    let ctx: TileContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var store = VoiceMemoStore.shared

    var body: some View {
        Group {
            switch ctx.size {
            case .small:
                VStack(spacing: 1) {
                    ZStack {
                        Circle().fill(store.isRecording ? ctx.fill : ctx.ink.well)
                            .scaleEffect(store.isRecording && !reduceMotion ? 1 + store.level * 0.2 : 1)
                        Image(systemName: store.isRecording ? "stop.fill" : "mic.fill")
                            .font(ctx.symbol(0.18))
                            .foregroundStyle(store.isRecording ? ctx.onFill : ctx.accent)
                    }
                    .frame(width: ctx.inner * 0.62, height: ctx.inner * 0.62)
                    Text(store.isRecording ? Format.duration(Int(store.elapsed)) : "\(store.memos.count) memos")
                        .font(ctx.number(0.13, .medium)).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                }
                .tileFill()
            case .medium:
                HStack(spacing: ctx.pad) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.isRecording ? Format.duration(Int(store.elapsed)) : "Voice Memo")
                            .font(store.isRecording ? ctx.number(0.24) : ctx.body.weight(.semibold))
                            .lineLimit(1)
                        WaveformBars(levels: store.isRecording && !reduceMotion ? store.levelHistory : [], tint: ctx.accent, bars: 16)
                    }
                    recordButton
                }
            case .wide:
                HStack(spacing: ctx.pad) {
                    recordButton
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(store.isRecording ? "Recording" : "Voice Memo").foregroundStyle(store.isRecording ? ctx.accent : ctx.ink.secondary)
                            Spacer(minLength: 2)
                            Text(store.isRecording ? Format.duration(Int(store.elapsed)) : "\(store.memos.count) saved")
                                .monospacedDigit().foregroundStyle(ctx.ink.secondary)
                        }
                        .font(ctx.caption)
                        WaveformBars(levels: store.isRecording && !reduceMotion ? store.levelHistory : [], tint: ctx.accent, bars: 32)
                    }
                }
            }
        }
        .onAppear { store.reload() }
    }

    private var recordButton: some View {
        IconToggleButton(symbol: store.isRecording ? "stop.fill" : "mic.fill", isOn: true,
                         tint: store.isRecording ? ctx.ink.danger : ctx.accent,
                         diameter: ctx.inner * 0.66, help: store.isRecording ? "Stop recording" : "Record") {
            store.toggleRecording()
        }
    }
}

// MARK: - Screenshots

struct ScreenshotsTile: View {
    let ctx: TileContext
    @ObservedObject private var service = ScreenshotsService.shared

    var body: some View {
        Group {
            switch ctx.size {
            case .small:
                if let first = service.entries.first {
                    thumb(first, index: 0, side: ctx.inner).tileFill()
                } else {
                    empty
                }
            case .medium:
                HStack(spacing: 4) {
                    ForEach(Array(service.entries.prefix(2).enumerated()), id: \.element.id) { pair in
                        thumb(pair.element, index: pair.offset, side: ctx.inner)
                    }
                    if service.entries.isEmpty { empty }
                    Spacer(minLength: 0)
                    if let first = service.entries.first {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(service.entries.count)").font(ctx.number(0.22))
                            Text(first.created.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
                                .font(ctx.caption).foregroundStyle(ctx.ink.secondary).lineLimit(1)
                        }
                    }
                }
            case .wide:
                HStack(spacing: 4) {
                    IconToggleButton(symbol: "camera.viewfinder", isOn: true, tint: ctx.accent, diameter: ctx.inner * 0.66,
                                     help: "Take a screenshot") {
                        service.openScreenshotApp()
                    }
                    ForEach(Array(service.entries.prefix(4).enumerated()), id: \.element.id) { pair in
                        thumb(pair.element, index: pair.offset, side: ctx.inner)
                    }
                    if service.entries.isEmpty {
                        Text("No screenshots yet").font(ctx.caption).foregroundStyle(ctx.ink.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .onAppear { service.reload() }
    }

    private var empty: some View {
        VStack(spacing: 1) {
            WidgetArt(kind: .screenshots, side: ctx.tile * 0.5)
            Text("None").font(ctx.caption).foregroundStyle(ctx.ink.secondary)
        }
        .tileFill()
    }

    private func thumb(_ entry: ScreenshotEntry, index: Int, side: CGFloat) -> some View {
        Button {
            QuickLook.shared.show(service.entries.map { $0.url }, index: index)
        } label: {
            ZStack(alignment: .bottomTrailing) {
                ArtworkThumb(image: service.thumbnails[entry.id] != nil ? service.image(for: entry) : nil,
                             symbol: entry.isMovie ? "video" : "photo", side: side, radius: ctx.radius * 0.45)
                if entry.isMovie {
                    Image(systemName: "play.fill").font(ctx.symbol(0.1)).padding(2)
                        .background(Circle().fill(Color.black.opacity(0.5))).padding(2)
                }
            }
        }
        .buttonStyle(TilePressStyle())
        .help(entry.url.lastPathComponent)
    }
}
