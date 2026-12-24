import AppKit
import SwiftUI

/// Settings › Looks: glass, looks (v1.10), palettes, palettes from a picture, and ready-made docks.
struct DockLooksEditor: View {
    @Binding var dock: DockConfig
    /// Changes go to every dock, not only this one.
    var every = false
    @ObservedObject private var store = HarborStore.shared
    @State private var filter: LooksFilter = .all
    @State private var before: HarborThemeSwitch.Before?
    @State private var made: [Palette] = []
    @State private var source = ""
    @State private var problem = ""
    @State private var hovered: String?

    private let swatches = [GridItem(.adaptive(minimum: 118), spacing: 10)]
    private let cards = [GridItem(.adaptive(minimum: 250), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Picker("Show", selection: $filter) {
                    ForEach(LooksFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if filter.shows(.glass) { group("Glass", "Apple's glass for the dock, its widgets and its panels.") {
                    LazyVGrid(columns: cards, spacing: 12) {
                        ForEach(GlassLook.all) { glassCard($0) }
                    }
                } }
                if dock.hasLightAndDark && filter == .all {
                    LightPicker(dock: Binding(get: { dock }, set: { next in change { $0 = next } }))
                        .frame(maxWidth: 420, alignment: .leading)
                }
                if filter.shows(.dark) || filter.shows(.light) { group("Looks", "Colours, type, surface and glow that belong together. Point at one to see it on your dock.") {
                    LazyVGrid(columns: cards, spacing: 12) {
                        ForEach(Look.all.filter { filter.shows($0.isDark ? .dark : .light) }) { card($0) }
                    }
                }
                HStack(alignment: .top, spacing: 28) {
                    choice("Widget colours", mode.blurb, Binding(get: { mode }, set: setMode), AccentMode.allCases.map { ($0, $0.title) })
                        .disabled(dock.plate.mode != .color && dock.plate.mode != .glass)
                    choice("Shape", dock.shape.blurb, Binding(get: { dock.shape }, set: { shape in change { $0.shape = shape } }),
                           DockShape.allCases.map { ($0, $0.title) })
                } }
                if filter.shows(.themes) { themes }
                if filter.shows(.palettes) { group("Palettes", "Colours for this dock and its widgets.") {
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
                }
                if filter.shows(.ready) { group("Ready-made docks", "Swaps this dock's widgets and colours. Your apps, folders and widget data stay.") {
                    LazyVGrid(columns: cards, spacing: 12) {
                        ForEach(DockSetup.all) { setup in
                            SetupCard(setup: setup, use: { change(onlyThis: true) { setup.apply(to: &$0) } }, add: { addDock(setup) })
                        }
                    }
                } }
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
                            config.tone = nil
                        }
                    }
                    .disabled(targets.allSatisfy { $0.background == .theme && $0.plate.mode == .theme })
                    Spacer()
                    if let old = before {
                        Button("Undo") {
                            undo(old)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
            .background(.bar)
        }
        .onChange(of: dock.id) { _, _ in
            before = nil
            DockManager.shared.tryOn(nil, now: true)
        }
        .onDisappear { DockManager.shared.tryOn(nil, now: true) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            DockManager.shared.tryOn(nil, now: true)
        }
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
            PaletteSwatch(palette: palette, selected: used { palette.isUsed(by: $0) })
        }
        .buttonStyle(.plain)
        .accessibilityLabel(palette.name)
        .onHover { hover("palette-" + palette.name, $0) { palette.apply(to: &$0) } }
    }

    private func glassCard(_ look: GlassLook) -> some View {
        Button { change { look.apply(to: &$0) } } label: {
            GlassLookCard(look: look, selected: used { look.isUsed(by: $0) }, trying: dock.enabled && hovered == "glass-" + look.name)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(look.name)
        .onHover { hover("glass-" + look.name, $0) { look.apply(to: &$0) } }
    }

    private func card(_ look: Look) -> some View {
        Button { change { look.apply(to: &$0) } } label: {
            LookCard(look: look, mode: mode, selected: used { look.isUsed(by: $0) }, trying: dock.enabled && hovered == "look-" + look.name)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(look.name)
        .onHover { hover("look-" + look.name, $0) { look.apply(to: &$0) } }
    }

    /// Puts what the pointer is on onto the real dock, and takes it off again.
    private func hover(_ id: String, _ inside: Bool, _ edit: (inout DockConfig) -> Void) {
        if inside {
            hovered = id
            var next = dock
            edit(&next)
            DockManager.shared.tryOn(next)
        } else if hovered == id {
            hovered = nil
            DockManager.shared.tryOn(nil)
        }
    }

    private var mode: AccentMode { dock.toneInUse.mode }

    private func setMode(_ mode: AccentMode) {
        change { config in
            var tone = config.toneInUse
            tone.mode = mode
            config.tone = tone
        }
    }

    private func choice<V: Hashable>(_ title: String, _ text: String, _ value: Binding<V>, _ options: [(V, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold))
            Picker(title, selection: value) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The docks a click changes.
    private var targets: [DockConfig] { every && !store.state.docks.isEmpty ? store.state.docks : [dock] }
    private func used(_ test: (DockConfig) -> Bool) -> Bool { targets.allSatisfy(test) }

    private func change(onlyThis: Bool = false, _ edit: (inout DockConfig) -> Void) {
        let old = HarborThemeSwitch.Before(theme: store.state.widgets.theme, docks: every ? store.state.docks : [dock])
        if every && !onlyThis {
            var docks = store.state.docks
            for i in docks.indices { edit(&docks[i]) }
            guard docks != store.state.docks else { return }
            store.state.docks = docks
        } else {
            var next = dock
            edit(&next)
            guard next != dock else { return }
            dock = next
        }
        before = old
        DockManager.shared.tryOn(nil, now: true)
    }

    private func undo(_ old: HarborThemeSwitch.Before) {
        for was in old.docks {
            if was.id == dock.id { dock = was }
            if let i = store.dockIndex(was.id) { store.state.docks[i] = was }
        }
        HarborThemeSwitch.restore(old)
        before = nil
    }

    private var themes: some View {
        group("Themes", "A theme also changes every dock that has no look of its own.") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                ForEach(HarborThemeID.current) { themeButton($0) }
            }
            DisclosureGroup("Older themes") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                    ForEach(HarborThemeID.legacy) { themeButton($0) }
                }
                .padding(.top, 8)
            }
        }
    }

    private func themeButton(_ theme: HarborThemeID) -> some View {
        Button {
            let old = HarborThemeSwitch.Before(theme: store.state.widgets.theme, docks: every ? store.state.docks : [dock])
            if !every { dock.wearTheme() }
            HarborThemeSwitch.select(theme, everyDock: every)
            before = old
        } label: {
            ThemePreviewCard(theme: theme, selected: store.state.widgets.theme == theme && used { $0.background == .theme && $0.plate.mode == .theme })
        }
        .buttonStyle(.plain)
        .help(theme.blurb)
    }

    private func addDock(_ setup: DockSetup) {
        var fresh = DockConfig()
        fresh.name = setup.name
        fresh.alignment = .center
        setup.apply(to: &fresh)
        HarborStore.shared.state.docks.append(fresh)
        AppDelegate.shared?.settingsModel.selectedDockID = fresh.id
        AppDelegate.shared?.settingsModel.section = .docks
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

enum LooksFilter: String, CaseIterable, Identifiable {
    case all, glass, dark, light, themes, palettes, ready
    var id: String { rawValue }
    var title: String { self == .ready ? "Ready-made" : rawValue.capitalized }
    func shows(_ part: LooksFilter) -> Bool { self == .all || self == part }
}

/// Automatic, Light or Dark, for docks whose look has both sides.
struct LightPicker: View {
    @Binding var dock: DockConfig

    private var shown: DockLight {
        if dock.light != .designed { return dock.light }
        if dock.wornLook?.tone.finish == .sky { return .automatic }
        return (dock.wornLook?.isDark ?? true) ? .dark : .light
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Light and dark", selection: Binding(get: { shown }, set: { dock.light = $0 })) {
                ForEach([DockLight.automatic, .light, .dark]) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Text(dock.wornLook?.tone.finish == .sky && shown != .light && shown != .dark ? "Follows day and night outside." : shown == .automatic ? "Changes with your Mac's Light and Dark Mode." : "Stays \(shown.rawValue) in both Light and Dark Mode.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// A glass dock over a little wallpaper, so there is something to see through it.
struct GlassLookCard: View {
    let look: GlassLook
    let selected: Bool
    let trying: Bool

    private static let widgets: [(WidgetKind, WidgetSize)] = [(.clock, .medium), (.weather, .medium), (.calendar, .small)]

    private var config: DockConfig {
        var c = DockConfig()
        look.apply(to: &c)
        return c.resolved(dark: SystemLook.isDark)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                ForEach(Array(GlassLookCard.widgets.enumerated()), id: \.offset) { index, entry in
                    let span = CGFloat(entry.0.span(for: entry.1))
                    WidgetTile(kind: entry.0, size: entry.1, tile: 40, isPreview: true, slot: index)
                        .frame(width: 40 * span + 5 * (span - 1), height: 40)
                }
            }
            .environment(\.dockLook, config.look)
            .allowsHitTesting(false)
            .padding(7)
            .background(DockBackgroundView(config: config, targeted: false))
            .frame(maxWidth: .infinity)
            .frame(height: 78)
            .background(MiniWallpaper())
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(look.name).font(.system(size: 12, weight: .semibold))
                    Text(trying && !selected ? "On your dock now. Click to keep it." : look.blurb)
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
            }
        }
        .padding(10)
        .background(shape.fill(Color.primary.opacity(trying ? 0.09 : 0.04)))
        .overlay(shape.strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1))
        .contentShape(shape)
    }
}

/// Dusk over the sea, drawn in a few shapes.
struct MiniWallpaper: View {
    var body: some View {
        Canvas { context, size in
            let all = Path(CGRect(origin: .zero, size: size))
            context.fill(all, with: .linearGradient(Gradient(colors: [Color(hex: "#2B4C9B"), Color(hex: "#E08A92"), Color(hex: "#FFC790")]),
                                                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.7)))
            context.fill(Path(ellipseIn: CGRect(x: size.width * 0.68, y: size.height * 0.2, width: 34, height: 34)), with: .color(Color(hex: "#FFE9BF")))
            var hills = Path()
            hills.move(to: CGPoint(x: 0, y: size.height * 0.62))
            hills.addCurve(to: CGPoint(x: size.width, y: size.height * 0.5), control1: CGPoint(x: size.width * 0.35, y: size.height * 0.2),
                           control2: CGPoint(x: size.width * 0.6, y: size.height * 0.85))
            hills.addLine(to: CGPoint(x: size.width, y: size.height))
            hills.addLine(to: CGPoint(x: 0, y: size.height))
            hills.closeSubpath()
            context.fill(hills, with: .color(Color(hex: "#574C8A")))
            context.fill(Path(CGRect(x: 0, y: size.height * 0.68, width: size.width, height: size.height * 0.32)), with: .color(Color(hex: "#1D5480")))
            // Sun on the water, and bands of lighter and darker sea.
            for row in 0..<9 {
                let y = size.height * (0.71 + CGFloat(row) * 0.034)
                let wide = size.width * (0.05 + CGFloat(row % 4) * 0.035)
                let left = size.width * (0.72 - CGFloat(row % 3) * 0.025)
                context.fill(Path(roundedRect: CGRect(x: left, y: y, width: wide, height: size.height * 0.013), cornerRadius: 2),
                             with: .color(Color(hex: "#FFD9A0").opacity(0.85)))
                let start = size.width * CGFloat((row * 37) % 60) / 100
                context.fill(Path(roundedRect: CGRect(x: start, y: y, width: size.width * 0.17, height: size.height * 0.011), cornerRadius: 2),
                             with: .color(Color(hex: row % 2 == 0 ? "#4FA3C7" : "#123B5E")))
            }
        }
    }
}

/// A look, drawn as a small dock with real widgets.
struct LookCard: View {
    let look: Look
    let mode: AccentMode
    let selected: Bool
    let trying: Bool

    private static let widgets: [(WidgetKind, WidgetSize)] = [(.clock, .medium), (.calendar, .small), (.battery, .small), (.pomodoro, .medium)]

    private var config: DockConfig {
        var c = DockConfig()
        look.apply(to: &c)
        c.tone?.mode = mode
        c.cornerRadius = look.corner * 0.92
        return c
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let tile: CGFloat = 50
                let width = 6 * tile + 5 * 6 + 18
                HStack(spacing: 6) {
                    ForEach(Array(LookCard.widgets.enumerated()), id: \.offset) { index, entry in
                        let span = CGFloat(entry.0.span(for: entry.1))
                        WidgetTile(kind: entry.0, size: entry.1, tile: tile, isPreview: true, slot: index)
                            .frame(width: tile * span + 6 * (span - 1), height: tile)
                    }
                }
                .environment(\.dockLook, config.look)
                .allowsHitTesting(false)
                .frame(width: width, height: tile + 18)
                .background(DockBackgroundView(config: config, targeted: false))
                .scaleEffect(min(0.9, (geo.size.width - 12) / width))
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(height: 66)
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(look.name).font(.system(size: 12, weight: .semibold))
                    Text(trying && !selected ? "On your dock now. Click to keep it." : look.blurb)
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
            }
        }
        .padding(10)
        .background(shape.fill(Color.primary.opacity(trying ? 0.09 : 0.04)))
        .overlay(shape.strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1))
        .contentShape(shape)
    }
}

/// A small dock in the palette's colours.
struct PaletteSwatch: View {
    let palette: Palette
    let selected: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let colors = ToneColors(palette.tone, on: [RGB(hex: palette.tile), RGB(hex: palette.tile2)])
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                ForEach(["9", "sun.max.fill", "chart.bar.fill"], id: \.self) { mark in
                    ColorFill(hex: palette.tile, hex2: palette.tile2)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay {
                            Group {
                                if mark == "9" { Text("9:41").font(.system(size: 9, weight: .semibold)).monospacedDigit() } else { Image(systemName: mark).font(.system(size: 11)) }
                            }
                            .foregroundStyle(mark == "9" ? colors.ink.color : colors.accent.color)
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
