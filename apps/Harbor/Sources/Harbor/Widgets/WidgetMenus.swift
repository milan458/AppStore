import AppKit
import SwiftUI

// MARK: - Actions on widget items

@MainActor
enum WidgetActions {
    static func update(_ itemID: UUID, inDock dockID: UUID, _ change: (inout DockItem) -> Void) {
        HarborStore.shared.updateDock(dockID) { dock in
            if let i = dock.items.firstIndex(where: { $0.id == itemID }) {
                change(&dock.items[i])
            }
        }
    }

    static func setSize(_ size: WidgetSize, item itemID: UUID, dock dockID: UUID) {
        update(itemID, inDock: dockID) { $0.widgetSize = size }
    }

    /// The look a dock wears, for the styles it brings.
    static func look(_ dockID: UUID) -> String? { HarborStore.shared.state.docks.first { $0.id == dockID }?.look.worn }

    /// An empty style follows the look.
    static func setStyle(_ style: String, item itemID: UUID, dock dockID: UUID) {
        update(itemID, inDock: dockID) { $0.widgetStyle = style }
    }

    /// The same style for every widget of this kind, in every dock.
    static func setStyleEverywhere(_ style: String, kind: WidgetKind) {
        for dock in HarborStore.shared.state.docks {
            for item in dock.items where item.kind == .widget && item.widget == kind {
                setStyle(style, item: item.id, dock: dock.id)
            }
        }
    }

    /// Adds a widget to a dock, before `targetID` if given, otherwise at the end.
    static func insert(_ kind: WidgetKind, size: WidgetSize?, style: String = "", toDock dockID: UUID, near targetID: UUID?) {
        var item = DockItem.widget(kind)
        item.widgetSize = size ?? kind.defaultSize
        item.widgetStyle = style
        HarborStore.shared.updateDock(dockID) { dock in
            if let t = targetID, let i = dock.items.firstIndex(where: { $0.id == t }) {
                dock.items.insert(item, at: i)
            } else {
                dock.items.append(item)
            }
        }
        NSSound(named: NSSound.Name("Pop"))?.play()
    }

    static func openApp(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    static func showQuickSettings(item: DockItem, dockID: UUID, display: DisplayItem, controller: DockController?) {
        guard let controller = controller else { return }
        let view = WidgetQuickSettings(itemID: item.id, dockID: dockID)
        controller.showPopover(view, size: CGSize(width: 290, height: WidgetQuickSettings.height(for: item.widget)),
                               forItem: display.id, activate: true)
    }
}

/// Drag payloads from the gallery ride on the dock-item drag type as "widget:<kind>:<size>".
enum WidgetDrag {
    static let prefix = "widget:"

    static func provider(kind: WidgetKind, size: WidgetSize) -> NSItemProvider {
        let provider = NSItemProvider()
        let text = "\(prefix)\(kind.rawValue):\(size.rawValue)"
        provider.registerDataRepresentation(forTypeIdentifier: DockDrag.typeID, visibility: .ownProcess) { completion in
            completion(text.data(using: .utf8), nil)
            return nil
        }
        return provider
    }

    /// Returns true if `text` was a widget payload (and adds the widget).
    @MainActor
    static func drop(_ text: String, toDock dockID: UUID, near targetID: UUID?) -> Bool {
        guard text.hasPrefix(prefix) else { return false }
        let parts = text.dropFirst(prefix.count).split(separator: ":").map(String.init)
        guard let first = parts.first, let kind = WidgetKind(rawValue: first) else { return true }
        let size = parts.count > 1 ? WidgetSize(rawValue: parts[1]) : nil
        WidgetActions.insert(kind, size: size, toDock: dockID, near: targetID)
        WidgetGallery.shared.noteAdded(kind, dockID: dockID)
        return true
    }
}

// MARK: - The "+" tile at the end of widget docks

extension DisplayItem {
    static let addWidgetID = "harbor.add-widget"
    private static let addWidgetItemID = UUID(uuidString: "00000000-0000-0000-0000-00000000AD00") ?? UUID()

    var isAddWidget: Bool { id == DisplayItem.addWidgetID }

    /// The "+" tile, for docks that already hold a widget (and only if the setting is on).
    @MainActor
    static func addWidgetTile(for config: DockConfig) -> DisplayItem? {
        guard HarborStore.shared.widgets.showAddWidgetTile,
              config.items.contains(where: { $0.kind == .widget }) else { return nil }
        var item = DockItem(kind: .spacer)
        item.id = addWidgetItemID
        item.title = "Add Widget"
        return DisplayItem(id: addWidgetID, item: item, isRunningExtra: true, isPlaceholder: false)
    }
}

struct AddWidgetTile: View {
    let tile: CGFloat
    let vertical: Bool
    @State private var hover = false

    var body: some View {
        let r = min(14, tile * 0.25)
        ZStack {
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.14 : 0.06))
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            Image(systemName: "plus")
                .font(.system(size: tile * 0.24, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(hover ? 0.95 : 0.6))
        }
        .padding(vertical ? .horizontal : .vertical, tile * 0.12)
        .onHover { hover = $0 }
        .help("Add a widget")
    }
}

// MARK: - Context menu

/// The widget part of a dock tile's right-click menu: widget actions, Size ▸, look, Customize…
struct WidgetContextMenuItems: View {
    let item: DockItem
    let dockID: UUID
    let display: DisplayItem
    let controller: DockController?

    var body: some View {
        Button(item.widget == .water ? "Reminders & Goal…" : (item.widget == .github ? "Show GitHub Panel" : "Open \(item.widget.title)")) {
            DockActions.openDetail(display, controller: controller)
        }
        Button("Place on Desktop") { PulledWidgets.shared.placeOnDesktop(display, from: controller) }
        WidgetKindMenuItems(kind: item.widget, item: item, dockID: dockID, display: display, controller: controller)
        Divider()
        Menu("Size") {
            ForEach(WidgetSize.allCases) { size in
                Toggle(sizeTitle(size), isOn: Binding(
                    get: { item.widgetSize == size },
                    set: { on in if on { WidgetActions.setSize(size, item: item.id, dock: dockID) } }
                ))
            }
        }
        let styles = item.widget.styleOptions(for: item.widgetSize)
        if !styles.isEmpty {
            Menu(item.widget == .progress ? "Show" : "Style") {
                Toggle("Follow the Look", isOn: Binding(
                    get: { item.widgetStyle.isEmpty },
                    set: { on in if on { WidgetActions.setStyle("", item: item.id, dock: dockID) } }
                ))
                Divider()
                ForEach(styles) { option in
                    Toggle(option.title, isOn: Binding(
                        get: { !item.widgetStyle.isEmpty && item.widget.styleInUse(item.widgetStyle, size: item.widgetSize) == option.id },
                        set: { on in if on { WidgetActions.setStyle(option.id, item: item.id, dock: dockID) } }
                    ))
                }
                Divider()
                Button("Use This Style in Every Dock") {
                    WidgetActions.setStyleEverywhere(item.widget.styleInUse(item.widgetStyle, size: item.widgetSize, look: WidgetActions.look(dockID)), kind: item.widget)
                }
            }
        }
        Toggle("Tile Background", isOn: Binding(
            get: { item.framed },
            set: { on in WidgetActions.update(item.id, inDock: dockID) { $0.framed = on } }
        ))
        Button("Customize…") {
            WidgetActions.showQuickSettings(item: item, dockID: dockID, display: display, controller: controller)
        }
        if item.widget == .github {
            Button("Account…") { GitHubActions.showAccount() }
        }
        Button("Widget Gallery…") {
            WidgetGallery.shared.show(dockID: dockID, controller: controller)
        }
    }

    private func sizeTitle(_ size: WidgetSize) -> String {
        let span = item.widget.span(for: size)
        return span == 1 ? "\(size.title) (1 tile)" : "\(size.title) (\(span) tiles)"
    }
}

/// Actions specific to one kind of widget.
struct WidgetKindMenuItems: View {
    let kind: WidgetKind
    let item: DockItem
    let dockID: UUID
    let display: DisplayItem
    let controller: DockController?
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        switch kind {
        case .clock:
            Toggle("24-Hour Time", isOn: $store.state.widgets.clock24Hour)
            Toggle("Show Seconds", isOn: $store.state.widgets.clockShowSeconds)
        case .weather:
            Button("Refresh Weather") { WeatherService.shared.refresh() }
            Toggle("Fahrenheit", isOn: Binding(
                get: { store.state.widgets.weatherFahrenheit },
                set: { store.state.widgets.weatherFahrenheit = $0; WeatherService.shared.refresh() }
            ))
            Button("Change City…") { DockActions.primaryClick(display, controller: controller) }
        case .systemStats:
            Button("Open Activity Monitor") { WidgetActions.openApp("com.apple.ActivityMonitor") }
        case .nowPlaying:
            let np = NowPlayingService.shared
            Button(np.isPlaying ? "Pause" : "Play") { np.command("playpause") }
            Button("Next Track") { np.command("next track") }
            Button("Previous Track") { np.command("previous track") }
            Button("Open Player") { np.openPlayer() }
        case .calendar:
            if let next = CalendarService.shared.nextEvent, let url = next.meetingURL {
                Button("Join “\(next.title)”") { NSWorkspace.shared.open(url) }
            }
            Button("Open Calendar") { WidgetActions.openApp("com.apple.iCal") }
        case .reminders:
            Button("New Reminder…") { DockActions.primaryClick(display, controller: controller) }
            Button("Open Reminders") { WidgetActions.openApp("com.apple.reminders") }
        case .pomodoro:
            let timer = PomodoroTimer.shared
            Button(timer.isRunning ? "Pause" : (timer.phase == .work ? "Start Focus" : "Start Break")) { timer.toggle() }
            Button("Skip to Next Phase") { timer.skip() }
            Button("Reset Timer") { timer.reset() }
        case .clipboard:
            Button("Clear History (Keep Pinned)") { ClipboardStore.shared.clearUnpinned() }
        case .shelf:
            Button("Clear Shelf") { ShelfStore.shared.clear() }
        case .notes:
            Button("New Note") {
                NotesStore.shared.add()
                DockActions.primaryClick(display, controller: controller)
            }
        case .toggles:
            ForEach(QuickToggle.allCases) { t in
                Toggle(t.title, isOn: Binding(
                    get: { TogglesService.shared.isOn(t) },
                    set: { _ in TogglesService.shared.toggle(t) }
                ))
            }
        case .audio:
            let audio = AudioService.shared
            Button(audio.muted ? "Unmute" : "Mute") { audio.toggleMute() }
            Menu("Output") {
                ForEach(audio.devices) { device in
                    Toggle(device.name, isOn: Binding(
                        get: { audio.current == device.id },
                        set: { on in if on { audio.select(device.id) } }
                    ))
                }
            }
        case .progress:
            EmptyView()
        case .water:
            Button("Add a Glass") { WaterStore.shared.add(1) }
            Button("Remove a Glass") { WaterStore.shared.add(-1) }
            Button("Reset Today") { WaterStore.shared.resetToday() }
            Toggle("Remind Me to Drink", isOn: $store.state.widgets.waterRemindersOn)
            Button("Set Interval…") {
                WidgetActions.showQuickSettings(item: item, dockID: dockID, display: display, controller: controller)
            }
            Button("Reset Reminder") { WaterStore.shared.resetReminder() }
        case .colorPicker:
            Button("Pick a Colour") { ColorStore.shared.pick() }
            if let hex = ColorStore.shared.colors.first {
                Button("Copy \(hex)") { ColorStore.shared.copy(hex) }
            }
        case .converter, .search:
            EmptyView()
        case .emoji:
            Button("Emoji & Symbols…") { NSApp.orderFrontCharacterPalette(nil) }
        case .downloads:
            Button("Open Downloads Folder") { NSWorkspace.shared.open(DownloadsService.shared.folder) }
            if let first = DownloadsService.shared.entries.first {
                Button("Open “\(first.url.lastPathComponent)”") { NSWorkspace.shared.open(first.url) }
                Button("Show Latest in Finder") { NSWorkspace.shared.activateFileViewerSelecting([first.url]) }
            }
        case .screenshots:
            Button("Take Screenshot…") { ScreenshotsService.shared.openScreenshotApp() }
            Button("Open Screenshots Folder") { NSWorkspace.shared.open(ScreenshotsService.shared.folder) }
        case .voiceMemo:
            let memo = VoiceMemoStore.shared
            Button(memo.isRecording ? "Stop Recording" : "Start Recording") { memo.toggleRecording() }
            Button("Show Memos in Finder") { NSWorkspace.shared.open(memo.folder) }
        case .bookmarks:
            Button("Open Dogear") { BookmarksService.shared.openDogear() }
        case .currency:
            Button("Swap Currencies") {
                let from = store.state.widgets.currencyFrom
                store.state.widgets.currencyFrom = store.state.widgets.currencyTo
                store.state.widgets.currencyTo = from
            }
            Button("Refresh Rates") { CurrencyService.shared.refresh() }
        case .calculator:
            Button("Copy Last Result") { Clipboard.copy(CalculatorModel.shared.lastResult) }
            Button("Clear History") { CalculatorModel.shared.clearHistory() }
        case .bluetooth:
            Button("Refresh Batteries") { BluetoothBatteryService.shared.refresh(full: true) }
        case .stopwatch:
            let watch = StopwatchModel.shared
            Button(watch.isRunning ? "Stop" : "Start") { watch.toggle() }
            Button("Lap") { watch.lap() }.disabled(!watch.isRunning)
            Button("Reset") { watch.reset() }
        case .stocks:
            Button("Edit Watchlist…") { DockActions.openDetail(display, controller: controller) }
        case .github:
            Button("Open GitHub") { GitHubActions.open(GitHubService.shared.profileURL) }
            Button("Open Notifications") { GitHubActions.open(GitHubService.shared.notificationsURL) }
            Button("Refresh") { GitHubService.shared.refresh() }
                .disabled(!GitHubService.shared.isConfigured)
        case .agents:
            Button("Stop Every Task") { for task in AgentCenter.shared.working { AgentCenter.shared.stop(task.id) } }
                .disabled(AgentCenter.shared.working.isEmpty)
        default:
            EmptyView()
        }
    }
}

// MARK: - Inline settings popover

/// Small popover above a tile with the settings that matter for that widget.
struct WidgetQuickSettings: View {
    let itemID: UUID
    let dockID: UUID
    @ObservedObject private var store = HarborStore.shared

    static func height(for kind: WidgetKind) -> CGFloat {
        let base: CGFloat = 162
        let rows = (kind.allStyleOptions.count + ChipRow.perRow - 1) / ChipRow.perRow
        var extra: CGFloat = rows == 0 ? 0 : 52 + CGFloat(rows - 1) * 28
        switch kind {
        case .water: extra += 220
        case .pomodoro: extra += 150
        case .clock: extra += 60
        case .weather: extra += 60
        case .calendar: extra += 44
        case .github: extra += 64
        default: break
        }
        return base + extra
    }

    private var item: DockItem? {
        store.state.docks.first { $0.id == dockID }?.items.first { $0.id == itemID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let item = item {
                HStack(spacing: 8) {
                    GlyphWell(kind: item.widget, tint: item.widget.accent, side: 24)
                    Text(item.widget.title).font(.headline)
                    Spacer()
                }
                section("Size") {
                    ChipRow(options: WidgetSize.allCases.map { ($0.rawValue, $0.title) },
                            selection: item.widgetSize.rawValue,
                            tint: item.widget.accent) { raw in
                        if let s = WidgetSize(rawValue: raw) { WidgetActions.setSize(s, item: itemID, dock: dockID) }
                    }
                }
                if !item.widget.styleOptions(for: item.widgetSize).isEmpty {
                    section(item.widget == .progress ? "Show" : "Style") {
                        ChipRow(options: item.widget.styleOptions(for: item.widgetSize).map { ($0.id, $0.title) },
                                selection: item.widget.styleInUse(item.widgetStyle, size: item.widgetSize, look: WidgetActions.look(dockID)),
                                tint: item.widget.accent) { id in
                            WidgetActions.setStyle(id, item: itemID, dock: dockID)
                        }
                    }
                }
                Toggle("Tile background", isOn: Binding(
                    get: { item.framed },
                    set: { on in WidgetActions.update(itemID, inDock: dockID) { $0.framed = on } }
                ))
                kindSettings(item.widget)
            } else {
                Text("This widget was removed.").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
    }

    @ViewBuilder
    private func kindSettings(_ kind: WidgetKind) -> some View {
        let accent = kind.accent
        switch kind {
        case .water:
            section("Remind me every") {
                ChipRow(options: [15, 20, 30, 45, 60].map { ("\($0)", "\($0)m") },
                        selection: "\(store.state.widgets.waterReminderMinutes)", tint: accent) { raw in
                    store.state.widgets.waterReminderMinutes = Int(raw) ?? 60
                    store.state.widgets.waterRemindersOn = true
                    WaterStore.shared.resetReminder()
                }
            }
            Stepper("Every \(store.state.widgets.waterReminderMinutes) min",
                    value: $store.state.widgets.waterReminderMinutes, in: 15...60, step: 5)
                .font(.system(size: 12))
                .monospacedDigit()
            Toggle("Reminders on", isOn: $store.state.widgets.waterRemindersOn)
            PlusMinusRow(title: "Daily goal", value: "\(store.state.widgets.waterGoalGlasses) glasses") {
                store.state.widgets.waterGoalGlasses = max(1, store.state.widgets.waterGoalGlasses - 1)
            } plus: {
                store.state.widgets.waterGoalGlasses = min(20, store.state.widgets.waterGoalGlasses + 1)
            }
            Button("Reset Today") { WaterStore.shared.resetToday() }
                .controlSize(.small)
        case .pomodoro:
            PlusMinusRow(title: "Focus", value: "\(Int(store.state.widgets.pomodoroWork)) min") {
                store.state.widgets.pomodoroWork = max(1, store.state.widgets.pomodoroWork - 5)
                PomodoroTimer.shared.resetIfIdle()
            } plus: {
                store.state.widgets.pomodoroWork = min(120, store.state.widgets.pomodoroWork + 5)
                PomodoroTimer.shared.resetIfIdle()
            }
            PlusMinusRow(title: "Short break", value: "\(Int(store.state.widgets.pomodoroShortBreak)) min") {
                store.state.widgets.pomodoroShortBreak = max(1, store.state.widgets.pomodoroShortBreak - 1)
                PomodoroTimer.shared.resetIfIdle()
            } plus: {
                store.state.widgets.pomodoroShortBreak = min(60, store.state.widgets.pomodoroShortBreak + 1)
                PomodoroTimer.shared.resetIfIdle()
            }
            Toggle("Start the next phase automatically", isOn: $store.state.widgets.pomodoroAutoStartNext)
            Toggle("Sound when a phase ends", isOn: $store.state.widgets.pomodoroSound)
        case .clock:
            Toggle("24-hour time", isOn: $store.state.widgets.clock24Hour)
            Toggle("Show seconds", isOn: $store.state.widgets.clockShowSeconds)
        case .weather:
            section("Units") {
                ChipRow(options: [("c", "°C"), ("f", "°F")],
                        selection: store.state.widgets.weatherFahrenheit ? "f" : "c", tint: accent) { raw in
                    store.state.widgets.weatherFahrenheit = raw == "f"
                    WeatherService.shared.refresh()
                }
            }
        case .calendar:
            PlusMinusRow(title: "Look ahead", value: "\(store.state.widgets.calendarDaysAhead) days") {
                store.state.widgets.calendarDaysAhead = max(1, store.state.widgets.calendarDaysAhead - 1)
                CalendarService.shared.reload()
            } plus: {
                store.state.widgets.calendarDaysAhead = min(14, store.state.widgets.calendarDaysAhead + 1)
                CalendarService.shared.reload()
            }
        case .github:
            Toggle("GitHub green grid", isOn: $store.state.widgets.githubGreen)
            Button("Account…") { GitHubActions.showAccount() }
                .controlSize(.small)
        default:
            EmptyView()
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

/// A row of selectable capsules.
struct ChipRow: View {
    let options: [(String, String)]
    let selection: String
    var tint: Color
    let onSelect: (String) -> Void

    var body: some View {
        // Long lists wrap instead of being cut off at the panel's edge.
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(stride(from: 0, to: options.count, by: ChipRow.perRow)), id: \.self) { start in
                row(Array(options[start..<min(options.count, start + ChipRow.perRow)]))
            }
        }
    }

    static let perRow = 3

    private func row(_ options: [(String, String)]) -> some View {
        HStack(spacing: 5) {
            ForEach(Array(options.enumerated()), id: \.offset) { pair in
                let option = pair.element
                let selected = option.0 == selection
                Button {
                    onSelect(option.0)
                } label: {
                    Text(option.1)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .foregroundStyle(selected ? HarborTheme.onAccent : Color.primary.opacity(0.8))
                        .background(Capsule().fill(selected ? tint : Color.primary.opacity(0.08)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// "Title   – value +" row.
struct PlusMinusRow: View {
    let title: String
    let value: String
    let minus: () -> Void
    let plus: () -> Void

    init(title: String, value: String, minus: @escaping () -> Void, plus: @escaping () -> Void) {
        self.title = title
        self.value = value
        self.minus = minus
        self.plus = plus
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button(action: minus) { Image(systemName: "minus") }
                .buttonStyle(.bordered).controlSize(.small)
            Text(value).monospacedDigit().frame(minWidth: 64)
            Button(action: plus) { Image(systemName: "plus") }
                .buttonStyle(.bordered).controlSize(.small)
        }
        .font(.system(size: 12))
    }
}
