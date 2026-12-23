import SwiftUI

struct WidgetsSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var store = HarborStore.shared
    @AppStorage("themeEveryDock") private var everyDock = true
    @State private var before: HarborThemeSwitch.Before?

    /// v1.4: the GitHub account (token sign-in, username-only mode, Enterprise URL).
    private var githubSection: some View {
        Section("GitHub") {
            GitHubAccountView()
            Toggle("Use GitHub green for the contribution grid", isOn: $store.state.widgets.githubGreen)
            Text("Off: the grid uses the theme's accent, in four steps. The widget refreshes every 5 minutes while it is in a dock that is showing, and when you open its panel.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func themeButton(_ theme: HarborThemeID) -> some View {
        Button {
            if let old = HarborThemeSwitch.select(theme, everyDock: everyDock) { before = old }
        } label: {
            ThemePreviewCard(theme: theme, selected: store.state.widgets.theme == theme)
        }
        .buttonStyle(.plain)
        .help(theme.blurb)
    }

    var body: some View {
        Form {
            if model.widgetsFocus == "github" {
                githubSection
            }
            Section("Tiles") {
                Text("Apple Glass, on every dock").font(.system(size: 13, weight: .medium))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10)], spacing: 10) {
                    ForEach(GlassLook.all) { glass in
                        Button {
                            if let old = HarborThemeSwitch.wear(glass) { before = old }
                        } label: {
                            GlassLookCard(look: glass, selected: !store.state.docks.isEmpty && store.state.docks.allSatisfy { glass.isUsed(by: $0) }, trying: false)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("Themes").font(.system(size: 13, weight: .medium))
                Picker("Use the theme on", selection: $everyDock) {
                    Text("Every dock").tag(true)
                    Text("Docks without their own colours").tag(false)
                }
                if let old = before {
                    HStack {
                        Text("Your docks changed colours.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Undo") {
                            HarborThemeSwitch.restore(old)
                            before = nil
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                    ForEach(HarborThemeID.current) { theme in
                        themeButton(theme)
                    }
                }
                DisclosureGroup("Legacy looks") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                        ForEach(HarborThemeID.legacy) { theme in
                            themeButton(theme)
                        }
                    }
                }
                Text("A theme sets tile surfaces, text, accents, corner radii and number weight, plus the background of the docks it is used on. To give one dock its own look again, choose one under Docks › Looks.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Show a “+” tile at the end of docks with widgets", isOn: Binding(
                    get: { store.state.widgets.showAddWidgetTile },
                    set: { value in
                        store.state.widgets.showAddWidgetTile = value
                        for controller in DockManager.shared.allControllers { controller.relayout() }
                    }
                ))
                HStack {
                    Text("Browse every widget with live previews of each size, then click or drag to add.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Widget Gallery…") { WidgetGallery.shared.show(dockID: nil, controller: nil) }
                }
                Text("Right-click a widget in a dock for its actions, Size (small, medium, wide), Style and Customize…. Sizes can also be changed per item under Docks › Items.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if model.widgetsFocus != "github" {
                githubSection
            }

            Section("Widget gallery") {
                Text("Add any widget to a dock. Click a widget in the dock to open its panel; right-click for its size, style and actions.")
                    .font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                    ForEach(WidgetKind.allCases) { kind in
                        WidgetGalleryCell(kind: kind)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Clock") {
                Toggle("24-hour time", isOn: $store.state.widgets.clock24Hour)
                Text("World clocks: \(store.state.widgets.worldClocks.map { ClockFormat.city(for: $0) }.joined(separator: ", "))")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Pomodoro") {
                Stepper("Focus: \(Int(store.state.widgets.pomodoroWork)) min", value: $store.state.widgets.pomodoroWork, in: 1...120, step: 1)
                Stepper("Short break: \(Int(store.state.widgets.pomodoroShortBreak)) min", value: $store.state.widgets.pomodoroShortBreak, in: 1...60, step: 1)
                Stepper("Long break: \(Int(store.state.widgets.pomodoroLongBreak)) min", value: $store.state.widgets.pomodoroLongBreak, in: 1...90, step: 1)
                Stepper("Long break every \(store.state.widgets.pomodoroRoundsBeforeLong) sessions", value: $store.state.widgets.pomodoroRoundsBeforeLong, in: 2...8)
                Toggle("Start the next phase automatically", isOn: $store.state.widgets.pomodoroAutoStartNext)
                Toggle("Play a sound when a phase ends", isOn: $store.state.widgets.pomodoroSound)
            }

            Section("Clipboard") {
                Stepper("Keep \(store.state.widgets.clipboardMaxItems) items", value: $store.state.widgets.clipboardMaxItems, in: 10...500, step: 10)
                Toggle("Ignore passwords and concealed items", isOn: $store.state.widgets.clipboardIgnoreConcealed)
                Toggle("Paste into the front app on click (needs Accessibility)", isOn: $store.state.widgets.clipboardPasteOnClick)
            }

            WidgetsExtraSettings()
        }
        .formStyle(.grouped)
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

/// Settings for widgets added in later batches.
struct WidgetsExtraSettings: View {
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
        Section("Weather") {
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
        Section("Drink water") {
            Stepper("Daily goal: \(store.state.widgets.waterGoalGlasses) glasses", value: $store.state.widgets.waterGoalGlasses, in: 1...20)
            Stepper("Glass size: \(store.state.widgets.waterGlassML) ml", value: $store.state.widgets.waterGlassML, in: 100...1000, step: 50)
            Toggle("Remind me to drink", isOn: $store.state.widgets.waterRemindersOn)
            Stepper("Every \(store.state.widgets.waterReminderMinutes) minutes", value: $store.state.widgets.waterReminderMinutes, in: 15...240, step: 15)
                .disabled(!store.state.widgets.waterRemindersOn)
        }
        Section("Calendar & downloads") {
            Stepper("Show events for \(store.state.widgets.calendarDaysAhead) days", value: $store.state.widgets.calendarDaysAhead, in: 1...14)
            Stepper("List \(store.state.widgets.downloadsCount) recent downloads", value: $store.state.widgets.downloadsCount, in: 5...50, step: 1)
        }
        Section("Screenshots") {
            LabeledContent("Folder") {
                Text(ScreenshotsService.shared.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .foregroundStyle(.secondary)
            }
            Stepper("Show \(store.state.widgets.screenshotsCount) recent screenshots", value: $store.state.widgets.screenshotsCount, in: 6...60, step: 3)
            Text("LagoonDock follows the folder set in the Screenshot app (⇧⌘5 › Options › Save to). On the Desktop it shows only screen captures.")
                .font(.caption).foregroundStyle(.secondary)
        }
        Section("Currency") {
            TextField("Quick list (currency codes)", text: $currencyText)
                .onAppear { currencyText = store.state.widgets.currencyFavorites.joined(separator: ", ") }
                .onSubmit { saveCurrencies() }
            Button("Save Quick List") { saveCurrencies() }
                .controlSize(.small)
            Text("Rates are the European Central Bank's daily reference rates via Frankfurter (no account or key). They're saved, so the converter works offline with the last rates.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
