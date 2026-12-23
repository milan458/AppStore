import AppKit
import SwiftUI

/// v1.8, Settings › Docks › Looks: palettes, palettes from a picture, and ready-made docks.
struct DockLooksEditor: View {
    @Binding var dock: DockConfig
    @State private var before: DockConfig?
    @State private var made: [Palette] = []
    @State private var source = ""
    @State private var problem = ""

    private let swatches = [GridItem(.adaptive(minimum: 118), spacing: 10)]
    private let cards = [GridItem(.adaptive(minimum: 250), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                group("Palettes", "Colours for this dock and its widgets.") {
                    LazyVGrid(columns: swatches, spacing: 10) {
                        ForEach(Palette.all) { swatch($0) }
                    }
                }
                group("From a picture", "Takes the main colours of a photo or your wallpaper. The picture itself isn't used.") {
                    HStack {
                        Button("Choose a Photo…") { fromPhoto() }
                        Button("Use My Wallpaper") { fromWallpaper() }
                        if !source.isEmpty { Text(source).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    if !problem.isEmpty { Text(problem).font(.caption).foregroundStyle(HarborTheme.accentWarn) }
                    if !made.isEmpty {
                        LazyVGrid(columns: swatches, spacing: 10) {
                            ForEach(made) { swatch($0) }
                        }
                    }
                }
                group("Ready-made docks", "Swaps this dock's widgets and colours. Your apps, folders and widget data stay.") {
                    LazyVGrid(columns: cards, spacing: 12) {
                        ForEach(DockSetup.all) { setup in
                            SetupCard(setup: setup, use: { change { setup.apply(to: &$0) } }, add: { addDock(setup) })
                        }
                    }
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                HStack {
                    Button("Back to the Theme's Colours") {
                        change { config in
                            config.background = .theme
                            config.plate.mode = .theme
                        }
                    }
                    .disabled(dock.background == .theme && dock.plate.mode == .theme)
                    Spacer()
                    if let old = before {
                        Button("Undo") {
                            dock = old
                            before = nil
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
            .background(.bar)
        }
        .onChange(of: dock.id) { _, _ in before = nil }
    }

    private func group<C: View>(_ title: String, _ text: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text).font(.caption).foregroundStyle(.secondary)
            }
            content()
        }
    }

    private func swatch(_ palette: Palette) -> some View {
        Button { change { palette.apply(to: &$0) } } label: {
            PaletteSwatch(palette: palette, selected: palette.isUsed(by: dock))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(palette.name)
    }

    private func change(_ edit: (inout DockConfig) -> Void) {
        var next = dock
        edit(&next)
        guard next != dock else { return }
        before = dock
        dock = next
    }

    private func addDock(_ setup: DockSetup) {
        var fresh = DockConfig()
        fresh.name = setup.name
        fresh.alignment = .center
        setup.apply(to: &fresh)
        HarborStore.shared.state.docks.append(fresh)
        AppDelegate.shared?.settingsModel.selectedDockID = fresh.id
    }

    private func fromPhoto() {
        guard let url = BackgroundImages.pickFile(prompt: "Use Its Colours") else { return }
        use(BackgroundImages.thumbnail(url, side: 240), name: url.lastPathComponent, failure: "LagoonDock can't read this picture.")
    }

    private func fromWallpaper() {
        use(PaletteMaker.wallpaper(for: NSScreen.main), name: "Your wallpaper",
            failure: "macOS doesn't share the current wallpaper as a picture (it may be a moving one). Choose a photo instead.")
    }

    private func use(_ image: CGImage?, name: String, failure: String) {
        let found = image.map { PaletteMaker.palettes(from: $0) } ?? []
        made = found
        source = found.isEmpty ? "" : name
        problem = found.isEmpty ? failure : ""
    }
}

/// A small dock in the palette's colours.
struct PaletteSwatch: View {
    let palette: Palette
    let selected: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let dark = RGB.prefersDarkText([RGB(hex: palette.tile), RGB(hex: palette.tile2)])
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                ForEach(["9", "sun.max.fill", "chart.bar.fill"], id: \.self) { mark in
                    ColorFill(hex: palette.tile, hex2: palette.tile2)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay {
                            Group {
                                if mark == "9" { Text("9:41").font(.system(size: 9, weight: .semibold)).monospacedDigit() } else { Image(systemName: mark).font(.system(size: 11)) }
                            }
                            .foregroundStyle(dark ? HarborTheme.rgb(0x14, 0x16, 0x1A) : Color.white)
                        }
                        .frame(width: 28, height: 28)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(ColorFill(hex: palette.dock, hex2: palette.dock2).clipShape(shape))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
            .overlay {
                if selected { shape.inset(by: -3).strokeBorder(Color.accentColor, lineWidth: 2) }
            }
            Text(palette.name).font(.system(size: 11, weight: selected ? .semibold : .regular)).lineLimit(1)
        }
        .padding(3)
        .contentShape(Rectangle())
    }
}

/// A ready-made dock, drawn with its real widgets.
struct SetupCard: View {
    let setup: DockSetup
    let use: () -> Void
    let add: () -> Void

    private var config: DockConfig {
        var c = DockConfig()
        Palette.named(setup.palette).apply(to: &c)
        return c
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let palette = Palette.named(setup.palette)
        let spans = setup.widgets.reduce(0) { $0 + $1.0.span(for: $1.1) }
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                // Drawn at a dock's real size and scaled to fit, so nothing in the tiles gets squeezed.
                let tile: CGFloat = 48
                let width = CGFloat(spans) * tile + CGFloat(max(0, spans - 1)) * 6 + 16
                HStack(spacing: 6) {
                    ForEach(Array(setup.widgets.enumerated()), id: \.offset) { index, entry in
                        let span = CGFloat(entry.0.span(for: entry.1))
                        WidgetTile(kind: entry.0, size: entry.1, tile: tile, isPreview: true, slot: index)
                            .frame(width: tile * span + 6 * (span - 1), height: tile)
                    }
                }
                .environment(\.dockLook, config.look)
                .allowsHitTesting(false)
                .frame(width: width, height: 64)
                .background(ColorFill(hex: palette.dock, hex2: palette.dock2).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)))
                .scaleEffect(min(0.75, geo.size.width / width))
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(height: 48)
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(setup.name).font(.system(size: 12, weight: .semibold))
                    Text(setup.blurb).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("Use", action: use)
                Button(action: add) { Image(systemName: "plus") }.help("Add as a new dock")
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(shape.fill(Color.primary.opacity(0.04)))
        .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}
