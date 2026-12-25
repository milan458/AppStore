import SwiftUI

/// Settings › Widgets: one widget at a time, with its styles, where it is used, and its own settings.
struct WidgetsSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var store = HarborStore.shared

    /// The widgets in your docks, in order, each once.
    private var used: [WidgetKind] {
        var seen: [WidgetKind] = []
        for dock in store.state.docks {
            for item in dock.items where item.kind == .widget && !seen.contains(item.widget) { seen.append(item.widget) }
        }
        return seen
    }

    var body: some View {
        VStack(spacing: 0) {
            chooser
            Divider()
            Form {
                WidgetStyleSection(kind: model.widget, dockID: model.dockID) {
                    StyleMaker.shared.choose(model.widget)
                    model.section = .maker
                }
                WidgetPlacesSection(kind: model.widget)
                WidgetKindSettings(kind: model.widget)
                Section("All widgets") {
                    Toggle("Show a “+” tile at the end of docks with widgets", isOn: Binding(
                        get: { store.state.widgets.showAddWidgetTile },
                        set: { value in
                            store.state.widgets.showAddWidgetTile = value
                            for controller in DockManager.shared.allControllers { controller.relayout() }
                        }
                    ))
                    HStack {
                        Text("See every widget in each size, then click or drag to add.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Widget Gallery…") { WidgetGallery.shared.show(dockID: model.dockID, controller: nil) }
                    }
                }
            }
            .formStyle(.grouped)
            .id(model.widget)
        }
    }

    private var chooser: some View {
        let kinds = used
        let row = kinds.contains(model.widget) ? kinds : [model.widget] + kinds
        return HStack(spacing: 10) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(row) { kind in chip(kind).id(kind) }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear { reader.scrollTo(model.widget) }
                .onChange(of: model.widget) { _, kind in reader.scrollTo(kind) }
            }
            Menu("All \(WidgetKind.allCases.count) Widgets") {
                ForEach(WidgetKind.categories, id: \.self) { category in
                    Menu(category) {
                        ForEach(WidgetKind.allCases.filter { $0.category == category }) { kind in
                            Button { model.widget = kind } label: {
                                Label { Text(kind.title) } icon: { Image(nsImage: HarborIcons.menuImage(kind)) }
                            }
                        }
                    }
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
    }

    private func chip(_ kind: WidgetKind) -> some View {
        let on = kind == model.widget
        return Button { model.widget = kind } label: {
            Text(kind.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(on ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Capsule().fill(on ? Color.accentColor : Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The styles of one widget, drawn in the dock's own look. A click changes it everywhere.
private struct WidgetStyleSection: View {
    let kind: WidgetKind
    let dockID: UUID?
    let make: () -> Void
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var made = MadeStyles.shared

    private var places: [DockItem] {
        (store.state.docks.flatMap { $0.items } + store.state.floating.map { $0.item }).filter { $0.kind == .widget && $0.widget == kind }
    }

    private var config: DockConfig {
        (store.state.docks.first { $0.id == dockID } ?? DockConfig()).resolved(dark: SystemLook.isDark)
    }

    /// The first size that draws this style.
    private func size(for style: String) -> WidgetSize {
        [WidgetSize.medium, .small, .wide].first { kind.styleOptions(for: $0).contains { $0.id == style } } ?? kind.defaultSize
    }

    var body: some View {
        Section {
            let options = kind.allStyleOptions
            if options.isEmpty {
                HStack {
                    Spacer()
                    sample(style: "", size: kind.defaultSize)
                    Spacer()
                }
                .padding(.vertical, 6)
                Text("This widget has one style. Its colours follow the dock's look.").font(.caption).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
                    followCard
                    ForEach(options) { card($0) }
                }
                .padding(.vertical, 4)
                Text(places.isEmpty ? "Not in a dock yet. Add it below, then pick a style."
                     : "A click changes it in every dock and on the desktop. For one place only, use the list below.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if MadeCatalog.shelf(kind.rawValue) != nil {
                HStack {
                    Text("Want something else? Describe it and Claude designs it.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Make a New Style…", action: make)
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                Text(kind.blurb).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func card(_ option: WidgetStyleOption) -> some View {
        choice(option.title, style: option.id, size: size(for: option.id),
               on: !places.isEmpty && places.allSatisfy { !$0.widgetStyle.isEmpty && kind.styleInUse($0.widgetStyle, size: $0.widgetSize) == option.id })
    }

    /// No style of its own: the one the dock's look brings, or the first.
    private var followCard: some View {
        choice("Follow the Look", style: "", size: kind.styleOptions(for: .medium).isEmpty ? kind.defaultSize : .medium,
               on: !places.isEmpty && places.allSatisfy { $0.widgetStyle.isEmpty })
    }

    private func choice(_ title: String, style: String, size: WidgetSize, on: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button {
            WidgetActions.setStyleEverywhere(style, kind: kind)
            for i in store.state.floating.indices where store.state.floating[i].item.widget == kind {
                store.state.floating[i].item.widgetStyle = style
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                sample(style: style, size: size)
                    .frame(maxWidth: .infinity)
                    .frame(height: 92)
                    .background(MiniWallpaper())
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                HStack {
                    Text(title).font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                }
            }
            .padding(10)
            .background(shape.fill(Color.primary.opacity(0.04)))
            .overlay(shape.strokeBorder(on ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: on ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(places.isEmpty)
        .accessibilityLabel(title)
    }

    private func sample(style: String, size: WidgetSize) -> some View {
        let tile: CGFloat = 54, span = CGFloat(kind.span(for: size)), config = self.config
        return WidgetTile(kind: kind, size: size, style: style, tile: tile, isPreview: true)
            .frame(width: tile * span + 6 * (span - 1), height: tile)
            .padding(8)
            .background(DockBackgroundView(config: config, targeted: false))
            .environment(\.dockLook, config.look)
            .environment(\.colorScheme, config.colorScheme(store.state.widgets.theme))
            .allowsHitTesting(false)
    }
}

/// Each place the widget is used, with its own size and style.
private struct WidgetPlacesSection: View {
    let kind: WidgetKind
    @ObservedObject private var store = HarborStore.shared

    private struct Place: Identifiable {
        let id: UUID
        let dock: DockConfig
        let item: DockItem
    }

    private var places: [Place] {
        store.state.docks.flatMap { dock in
            dock.items.filter { $0.kind == .widget && $0.widget == kind }.map { Place(id: $0.id, dock: dock, item: $0) }
        }
    }

    var body: some View {
        Section("In your docks") {
            ForEach(places) { place in
                HStack(spacing: 10) {
                    Text(place.dock.name).lineLimit(1)
                    Spacer()
                    Toggle("Tile background", isOn: Binding(
                        get: { place.item.framed },
                        set: { on in WidgetActions.update(place.id, inDock: place.dock.id) { $0.framed = on } }
                    ))
                    .toggleStyle(.checkbox)
                    Picker("Size", selection: Binding(
                        get: { place.item.widgetSize },
                        set: { WidgetActions.setSize($0, item: place.id, dock: place.dock.id) }
                    )) {
                        ForEach(WidgetSize.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    let options = kind.styleOptions(for: place.item.widgetSize)
                    if !options.isEmpty {
                        Picker("Style", selection: Binding(
                            get: { place.item.widgetStyle.isEmpty ? "" : kind.styleInUse(place.item.widgetStyle, size: place.item.widgetSize) },
                            set: { WidgetActions.setStyle($0, item: place.id, dock: place.dock.id) }
                        )) {
                            Text("Follow the Look").tag("")
                            ForEach(options) { Text($0.title).tag($0.id) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }
            HStack {
                if places.isEmpty { Text("Not in a dock yet.").foregroundStyle(.secondary) }
                Spacer()
                Menu("Add to a Dock") {
                    ForEach(store.state.docks) { dock in
                        Button(dock.name) { store.updateDock(dock.id) { $0.items.append(.widget(kind)) } }
                    }
                }
                .fixedSize()
                .disabled(store.state.docks.isEmpty)
            }
        }
    }
}

/// What one widget lets you set. Widgets without settings add nothing.
struct WidgetKindSettings: View {
    let kind: WidgetKind
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var weather = WeatherService.shared
    @State private var cityQuery = ""
    @State private var currencyText = ""

    private func saveCurrencies() {
        let codes = currencyText.uppercased()
            .split(whereSeparator: { $0 == "," || $0 == " " })
            .map { String($0) }
            .filter { $0.count == 3 }
        store.state.widgets.currencyFavorites = codes
        currencyText = codes.joined(separator: ", ")
    }

    var body: some View {
        switch kind {
        case .clock:
            Section("Settings") {
                Toggle("24-hour time", isOn: $store.state.widgets.clock24Hour)
                Toggle("Show seconds", isOn: $store.state.widgets.clockShowSeconds)
                Text("World clocks: \(store.state.widgets.worldClocks.map { ClockFormat.city(for: $0) }.joined(separator: ", "))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .pomodoro:
            Section("Settings") {
                Stepper("Focus: \(Int(store.state.widgets.pomodoroWork)) min", value: $store.state.widgets.pomodoroWork, in: 1...120, step: 1)
                Stepper("Short break: \(Int(store.state.widgets.pomodoroShortBreak)) min", value: $store.state.widgets.pomodoroShortBreak, in: 1...60, step: 1)
                Stepper("Long break: \(Int(store.state.widgets.pomodoroLongBreak)) min", value: $store.state.widgets.pomodoroLongBreak, in: 1...90, step: 1)
                Stepper("Long break every \(store.state.widgets.pomodoroRoundsBeforeLong) sessions", value: $store.state.widgets.pomodoroRoundsBeforeLong, in: 2...8)
                Toggle("Start the next phase automatically", isOn: $store.state.widgets.pomodoroAutoStartNext)
                Toggle("Play a sound when a phase ends", isOn: $store.state.widgets.pomodoroSound)
            }
        case .clipboard:
            Section("Settings") {
                Stepper("Keep \(store.state.widgets.clipboardMaxItems) items", value: $store.state.widgets.clipboardMaxItems, in: 10...500, step: 10)
                Toggle("Ignore passwords and concealed items", isOn: $store.state.widgets.clipboardIgnoreConcealed)
                Toggle("Paste into the front app on click (needs Accessibility)", isOn: $store.state.widgets.clipboardPasteOnClick)
            }
        case .weather:
            weatherSection
        case .water:
            Section("Settings") {
                Stepper("Daily goal: \(store.state.widgets.waterGoalGlasses) glasses", value: $store.state.widgets.waterGoalGlasses, in: 1...20)
                Stepper("Glass size: \(store.state.widgets.waterGlassML) ml", value: $store.state.widgets.waterGlassML, in: 100...1000, step: 50)
                Toggle("Remind me to drink", isOn: $store.state.widgets.waterRemindersOn)
                Stepper("Every \(store.state.widgets.waterReminderMinutes) minutes", value: $store.state.widgets.waterReminderMinutes, in: 15...240, step: 15)
                    .disabled(!store.state.widgets.waterRemindersOn)
            }
        case .calendar:
            Section("Settings") {
                Stepper("Show events for \(store.state.widgets.calendarDaysAhead) days", value: $store.state.widgets.calendarDaysAhead, in: 1...14)
            }
        case .downloads:
            Section("Settings") {
                Stepper("List \(store.state.widgets.downloadsCount) recent downloads", value: $store.state.widgets.downloadsCount, in: 5...50, step: 1)
            }
        case .screenshots:
            Section("Settings") {
                LabeledContent("Folder") {
                    Text(ScreenshotsService.shared.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .foregroundStyle(.secondary)
                }
                Stepper("Show \(store.state.widgets.screenshotsCount) recent screenshots", value: $store.state.widgets.screenshotsCount, in: 6...60, step: 3)
                Text("LagoonDock follows the folder set in the Screenshot app (⇧⌘5 › Options › Save to). On the Desktop it shows only screen captures.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .currency:
            Section("Settings") {
                TextField("Quick list (currency codes)", text: $currencyText)
                    .onAppear { currencyText = store.state.widgets.currencyFavorites.joined(separator: ", ") }
                    .onSubmit { saveCurrencies() }
                Button("Save Quick List") { saveCurrencies() }
                    .controlSize(.small)
                Text("Rates are the European Central Bank's daily reference rates via Frankfurter (no account or key). They're saved, so the converter works offline with the last rates.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .github:
            Section("Account") {
                GitHubAccountView()
                Toggle("Use GitHub green for the contribution grid", isOn: $store.state.widgets.githubGreen)
                Text("Off: the grid uses the theme's accent, in four steps. The widget refreshes every 5 minutes while it is in a dock that is showing, and when you open its panel.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .agents:
            AgentsSettings()
        default:
            EmptyView()
        }
    }

    private var weatherSection: some View {
        Section("Settings") {
            LabeledContent("City") {
                Text(store.state.widgets.weatherCity.isEmpty ? "Not set" : store.state.widgets.weatherCity)
                    .foregroundStyle(.secondary)
            }
            TextField("Search a city", text: $cityQuery)
                .onChange(of: cityQuery) { _, value in weather.searchCities(value) }
            ForEach(weather.searchResults) { place in
                Button(place.label) {
                    weather.choose(place)
                    cityQuery = ""
                }
            }
            Toggle("Use Fahrenheit", isOn: Binding(
                get: { store.state.widgets.weatherFahrenheit },
                set: { value in
                    store.state.widgets.weatherFahrenheit = value
                    weather.refresh()
                }
            ))
            Text("Weather data by Open-Meteo.com. No account or API key needed.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct WidgetGalleryCell: View {
    let kind: WidgetKind
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        HStack(spacing: 8) {
            // v1.3.1: the live small tile in the active theme, instead of the v1.1 coloured icon.
            WidgetTile(kind: kind, size: .small, tile: 40, isPreview: true)
                .frame(width: 40, height: 40)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.title).font(.system(size: 12, weight: .medium))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(kind.category).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(store.state.docks) { dock in
                    Button("Add to “\(dock.name)”") {
                        store.updateDock(dock.id) { $0.items.append(.widget(kind)) }
                    }
                }
            } label: {
                Image(systemName: "plus.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }
}
