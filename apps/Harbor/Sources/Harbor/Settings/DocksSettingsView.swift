import AppKit
import ApplicationServices
import SwiftUI
import UniformTypeIdentifiers

struct DocksSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $model.selectedDockID) {
                    ForEach(store.state.docks) { dock in
                        HStack(spacing: 8) {
                            Image(systemName: dock.isVertical ? "sidebar.left" : "dock.rectangle")
                                .foregroundStyle(dock.enabled ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(dock.name).lineLimit(1)
                                Text(summary(dock)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { dock.enabled },
                                set: { value in store.updateDock(dock.id) { $0.enabled = value } }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                        }
                        .tag(dock.id)
                        .padding(.vertical, 2)
                    }
                    .onMove { from, to in store.state.docks.move(fromOffsets: from, toOffset: to) }
                }
                .listStyle(.inset)
                Divider()
                HStack(spacing: 2) {
                    Menu {
                        Button("Floating dock") { addDock(template: .floating) }
                        Button("Bottom-edge widget dock") { addDock(template: .widgets) }
                        Button("Dock on every display (apps)") { addDock(template: .everyDisplay) }
                        Button("Vertical side dock") { addDock(template: .side) }
                        Button("Desktop widget board") { addDock(template: .desktop) }
                        Button("Replace my Dock with widgets") { addDock(template: .replaceDock) }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("New dock")
                    Button {
                        duplicateSelected()
                    } label: {
                        Image(systemName: "plus.square.on.square")
                    }
                    .buttonStyle(.borderless)
                    .help("Duplicate dock")
                    .disabled(model.selectedDockID == nil)
                    Button {
                        deleteSelected()
                    } label: {
                        Image(systemName: "minus")
                    }
                    .buttonStyle(.borderless)
                    .help("Delete dock")
                    .disabled(model.selectedDockID == nil)
                    Spacer()
                }
                .padding(8)
            }
            .frame(width: 230)
            Divider()
            if let id = model.selectedDockID, store.dockIndex(id) != nil {
                DockEditorView(dockID: id)
                    .id(id)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "dock.rectangle").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("Select a dock to edit it, or press + to create one.").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if model.selectedDockID == nil {
                model.selectedDockID = store.state.docks.first?.id
            }
        }
    }

    private func summary(_ dock: DockConfig) -> String {
        let place = dock.placement == .floating ? "Floating" : dock.edge.title
        let screens: String
        switch dock.displayMode {
        case .main: screens = "main display"
        case .all: screens = "every display"
        case .specific: screens = "\(dock.displayIDs.count) display(s)"
        }
        return "\(place) · \(dock.items.count) items · \(screens)"
    }

    enum Template { case floating, widgets, everyDisplay, side, desktop, replaceDock }

    private func addDock(template: Template) {
        var dock = DockConfig()
        dock.name = "Dock \(store.state.docks.count + 1)"
        switch template {
        case .floating:
            dock.placement = .floating
        case .widgets:
            dock.edge = .bottom
            dock.alignment = .trailing
            dock.items = [.widget(.clock), .widget(.weather), .widget(.pomodoro)]
        case .everyDisplay:
            dock.displayMode = .all
            dock.edge = .bottom
            dock.alignment = .center
            dock.avoidSystemDock = true
            dock.showRunningApps = true
            dock.name = "Every Display"
            dock.items = SystemDock.pinnedAppItems()
        case .side:
            dock.edge = .left
            dock.alignment = .center
            dock.tileSize = 42
        case .desktop:
            dock.name = "Desktop Widgets"
            dock.placement = .floating
            dock.floatX = 0.04
            dock.floatY = 0.7
            dock.desktopLevel = true
            dock.alwaysOnTop = false
            dock.magnification = false
            dock.widgetMagnification = 1
            dock.showLabels = false
            dock.tileSize = 72
            dock.background = .invisible
            var clock = DockItem.widget(.clock)
            clock.wide = true
            var weather = DockItem.widget(.weather)
            weather.wide = true
            dock.items = [clock, weather, .widget(.calendar), .widget(.systemStats)]
        case .replaceDock:
            // v1.2: takes the macOS Dock's place; the real Dock rises when the pointer hits the bottom edge.
            dock.name = "Widget Dock"
            dock.edge = .bottom
            dock.alignment = .center
            dock.edgeGap = 6
            dock.swapWithSystemDock = true
            dock.magnification = false
            dock.tileSize = 56
            var clock = DockItem.widget(.clock)
            clock.wide = true
            var weather = DockItem.widget(.weather)
            weather.wide = true
            dock.items = [clock, weather, .widget(.calendar), .widget(.systemStats), .widget(.nowPlaying), .widget(.pomodoro)]
        }
        store.state.docks.append(dock)
        model.selectedDockID = dock.id
    }

    private func duplicateSelected() {
        guard let id = model.selectedDockID, let i = store.dockIndex(id) else { return }
        var copy = store.state.docks[i]
        copy.id = UUID()
        copy.name += " copy"
        copy.items = copy.items.map { item in
            var c = item
            c.id = UUID()
            return c
        }
        if copy.placement == .floating {
            copy.floatX = min(0.9, copy.floatX + 0.05)
            copy.floatY = max(0.05, copy.floatY - 0.05)
        }
        store.state.docks.append(copy)
        model.selectedDockID = copy.id
    }

    private func deleteSelected() {
        guard let id = model.selectedDockID, let dock = store.state.docks.first(where: { $0.id == id }) else { return }
        if Prompt.confirm(title: "Delete “\(dock.name)”?", message: "Its items and layout are removed. This can't be undone.", confirm: "Delete") {
            store.state.docks.removeAll { $0.id == id }
            for i in store.state.profiles.indices {
                store.state.profiles[i].enabledDockIDs.removeAll { $0 == id }
            }
            model.selectedDockID = store.state.docks.first?.id
        }
    }
}

/// One dock's name, size and behaviour. Its looks, items and place have pages of their own.
struct DockEditorView: View {
    let dockID: UUID
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        let dock = SettingsModel.binding(for: dockID)
        VStack(spacing: 0) {
            HStack {
                TextField("Dock name", text: dock.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .semibold))
                Spacer()
                Toggle("Enabled", isOn: dock.enabled).toggleStyle(.switch)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            Divider()
            Form {
                DockSizeSection(dock: dock)
                DockBehaviorSections(dock: dock)
                DockLabelsSection(dock: dock)
            }
            .formStyle(.grouped)
        }
    }
}

// MARK: - Items

struct DockItemsEditor: View {
    @Binding var dock: DockConfig
    @ObservedObject private var running = RunningAppsMonitor.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Menu {
                    Button("Applications…") { addApps() }
                    Menu("Running App") {
                        ForEach(running.apps, id: \.processIdentifier) { app in
                            Button(app.localizedName ?? "App") {
                                if let url = app.bundleURL { dock.items.append(.app(url: url)) }
                            }
                        }
                    }
                    Button("Folder…") { addFileSystem(directories: true) }
                    Button("File…") { addFileSystem(directories: false) }
                    Button("Web Link") {
                        var link = DockItem(kind: .link)
                        link.link = "https://"
                        link.title = "Link"
                        dock.items.append(link)
                    }
                    Button("App Group") {
                        var group = DockItem(kind: .group)
                        group.title = "Group"
                        dock.items.append(group)
                    }
                    Divider()
                    Button("Separator") { dock.items.append(DockItem(kind: .separator)) }
                    Button("Spacer") { dock.items.append(DockItem(kind: .spacer)) }
                    Button("Trash") { dock.items.append(DockItem(kind: .trash)) }
                    Button("Toolbar") { dock.items.append(DockItem(kind: .toolbar)) }
                        .disabled(dock.items.contains { $0.kind == .toolbar })
                    Divider()
                    Button("Copy Apps from macOS Dock") { importSystemDock() }
                } label: {
                    Label("Add Item", systemImage: "plus")
                }
                .fixedSize()
                Menu {
                    ForEach(WidgetKind.categories, id: \.self) { category in
                        Section(category) {
                            ForEach(WidgetKind.allCases.filter { $0.category == category }) { kind in
                                Button {
                                    dock.items.append(.widget(kind))
                                } label: {
                                    Label { Text(kind.title) } icon: { Image(nsImage: HarborIcons.menuImage(kind)) }
                                }
                            }
                        }
                    }
                } label: {
                    Label("Add Widget", systemImage: "square.grid.2x2")
                }
                .fixedSize()
                Spacer()
                Text("Drag to reorder · drop apps or files on the dock itself")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            List {
                ForEach($dock.items) { $item in
                    DockItemRow(item: $item) {
                        let id = item.id
                        dock.items.removeAll { $0.id == id }
                    }
                }
                .onMove { from, to in dock.items.move(fromOffsets: from, toOffset: to) }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                DropLoader.loadFileURLs(providers) { urls in
                    for url in urls { dock.items.append(DockItem.fileSystem(url: url)) }
                }
                return true
            }
        }
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        if panel.runModal() == .OK {
            for url in panel.urls { dock.items.append(.app(url: url)) }
        }
    }

    private func addFileSystem(directories: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directories
        panel.canChooseFiles = !directories
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        if panel.runModal() == .OK {
            for url in panel.urls { dock.items.append(.fileSystem(url: url)) }
        }
    }

    private func importSystemDock() {
        let tiles = SystemDock.tiles(from: SystemDock.persistentApps)
        for tile in tiles where tile.kind == .app && tile.path.hasSuffix(".app") {
            let url = URL(fileURLWithPath: tile.path)
            if !dock.items.contains(where: { $0.path == url.path }) {
                dock.items.append(.app(url: url))
            }
        }
    }
}

struct DockItemRow: View {
    @Binding var item: DockItem
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
            icon.frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                switch item.kind {
                case .link:
                    TextField("Title", text: $item.title).textFieldStyle(.plain).font(.system(size: 13, weight: .medium))
                    TextField("https://example.com", text: $item.link).textFieldStyle(.roundedBorder).font(.caption)
                case .group:
                    TextField("Group name", text: $item.title).textFieldStyle(.plain).font(.system(size: 13, weight: .medium))
                    Text("\(item.children.count) apps").font(.caption).foregroundStyle(.secondary)
                default:
                    Text(item.displayName).font(.system(size: 13, weight: .medium))
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            if item.kind == .widget {
                Picker("Size", selection: $item.widgetSize) {
                    ForEach(WidgetSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .help("Widget size: small (1 tile), medium (2) or wide (\(item.widget.wideSpan))")
            }
            if CustomIcons.canCustomize(item.kind) {
                Menu {
                    IconMenuItems(item: item) { value, tint in
                        let old = item.customIcon
                        item.customIcon = value
                        if let tint = tint { item.iconTint = tint }
                        if old != value { CustomIcons.discard(old) }
                    }
                } label: {
                    Image(systemName: "paintbrush")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Change this item's icon")
            }
            if item.kind == .group {
                Button("Add Apps…") { addGroupApps() }.controlSize(.small)
                if !item.children.isEmpty {
                    Button("Clear") { item.children.removeAll() }.controlSize(.small)
                }
            }
            Button(action: onRemove) {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove from dock")
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private var icon: some View {
        if !item.customIcon.isEmpty && CustomIcons.canCustomize(item.kind) {
            CustomIconView(value: item.customIcon, tint: item.iconTint)
        } else {
            defaultIcon
        }
    }

    @ViewBuilder
    private var defaultIcon: some View {
        switch item.kind {
        case .app, .folder, .file:
            Image(nsImage: IconCache.icon(forPath: item.path)).resizable()
        case .widget:
            GlyphWell(kind: item.widget, tint: item.widget.accent, side: 24)
        case .link: Image(systemName: "link.circle.fill").resizable().foregroundStyle(Color.accentColor)
        case .group: Image(systemName: "square.grid.2x2.fill").resizable().foregroundStyle(Color.accentColor)
        case .separator: Image(systemName: "poweron").resizable().aspectRatio(contentMode: .fit).foregroundStyle(.secondary)
        case .spacer: Image(systemName: "arrow.left.and.right").resizable().aspectRatio(contentMode: .fit).foregroundStyle(.secondary)
        case .trash: Image(nsImage: NSImage(named: NSImage.trashEmptyName) ?? NSImage()).resizable()
        case .toolbar: Image(systemName: "slider.horizontal.3").resizable().aspectRatio(contentMode: .fit).foregroundStyle(Color.accentColor)
        case .openApps, .window: EmptyView()
        }
    }

    private var subtitle: String {
        switch item.kind {
        case .app, .folder, .file: return item.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        case .widget: return "Widget · \(item.widget.category)"
        case .separator: return "Thin divider"
        case .spacer: return "Empty gap"
        case .trash: return "Drop files on it, or click to put things back"
        case .toolbar: return "Opens volume, brightness and commands for the app in front"
        default: return ""
        }
    }

    private func addGroupApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add to Group"
        if panel.runModal() == .OK {
            for url in panel.urls { item.children.append(.app(url: url)) }
        }
    }
}

// MARK: - Position

struct DockPositionEditor: View {
    @Binding var dock: DockConfig

    var body: some View {
        Form {
            Section("Placement") {
                Picker("Placement", selection: $dock.placement) {
                    ForEach(DockPlacement.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if dock.placement == .edge {
                    Picker("Screen edge", selection: $dock.edge) {
                        ForEach(DockEdge.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Alignment", selection: $dock.alignment) {
                        ForEach(DockAlignment.allCases) { Text($0.title(vertical: dock.edge.isVertical)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    LabeledSlider(title: "Distance from edge", value: $dock.edgeGap, range: 0...120, unit: "pt")
                    LabeledSlider(title: "Offset along edge", value: $dock.alongOffset, range: -600...600, unit: "pt")
                    Toggle("Stay clear of the macOS Dock and menu bar", isOn: $dock.avoidSystemDock)
                    if dock.edge == .top && !dock.avoidSystemDock {
                        // v1.2 notch hang
                        Picker("Around the notch", selection: $dock.notchMode) {
                            ForEach(NotchMode.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Text(dock.notchMode == .hang
                             ? "On a MacBook with a camera notch, the dock hangs from the notch like a wider camera housing. Elsewhere it sits flush with the top, over the menu bar."
                             : "Where the dock would meet the notch it sits just below the menu bar. Elsewhere it sits flush with the top, over the menu bar.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if dock.edge != .top && !(dock.edge == .bottom && dock.swapWithSystemDock) {
                        // v1.3: never under a visible macOS Dock
                        Picker("When the macOS Dock is visible", selection: $dock.whenSystemDockVisible) {
                            ForEach(SystemDockClash.allCases) { Text($0.title).tag($0) }
                        }
                        Text("Applies when the macOS Dock is on this edge with auto-hide off. “Sit beside it” needs Accessibility to find the Dock's ends; without it (or without room) the dock sits above.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if dock.edge == .bottom && dock.swapWithSystemDock {
                        Text("Centred in the macOS Dock's place while “Swap with the macOS Dock” is on (Settings › Docks).")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if dock.edge == .bottom && !dock.avoidSystemDock && !dock.swapWithSystemDock {
                        Toggle("Sit right beside the macOS Dock", isOn: $dock.besideSystemDock)
                        if dock.besideSystemDock && !AXIsProcessTrusted() {
                            Text("Needs Accessibility to find the macOS Dock; until then the alignment above is used.")
                                .font(.caption).foregroundStyle(HarborTheme.accentWarn)
                        }
                    }
                } else {
                    Toggle("Vertical layout", isOn: $dock.floatVertical)
                    LabeledSlider(title: "Horizontal position", value: $dock.floatX, range: 0...1, unit: "%", percent: true)
                    LabeledSlider(title: "Vertical position", value: $dock.floatY, range: 0...1, unit: "%", percent: true)
                    Text("Tip: drag the dock by its rim to move it anywhere.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Displays") {
                Picker("Show on", selection: $dock.displayMode) {
                    ForEach(DisplayMode.allCases) { Text($0.title).tag($0) }
                }
                if dock.displayMode == .specific {
                    ForEach(NSScreen.screens, id: \.harborID) { screen in
                        Toggle(isOn: Binding(
                            get: { dock.displayIDs.contains(screen.harborID) },
                            set: { on in
                                if on {
                                    if !dock.displayIDs.contains(screen.harborID) { dock.displayIDs.append(screen.harborID) }
                                } else {
                                    dock.displayIDs.removeAll { $0 == screen.harborID }
                                }
                            }
                        )) {
                            VStack(alignment: .leading) {
                                Text(screen.localizedName)
                                Text("\(Int(screen.frame.width))×\(Int(screen.frame.height))\(screen.isBuiltIn ? " · built-in" : "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text("Docks assigned to a disconnected display reappear when it reconnects.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Picker("Spaces", selection: $dock.spaceMode) {
                    ForEach(SpaceMode.allCases) { Text($0.title).tag($0) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var unit: String = ""
    var percent: Bool = false
    var step: Double? = nil

    private var label: String {
        if percent { return "\(Int((value * 100).rounded()))\(unit)" }
        if unit == "×" { return String(format: "%.2f×", value) }
        if unit == "s" { return String(format: "%.1f s", value) }
        return "\(Int(value))\(unit.isEmpty ? "" : " " + unit)"
    }

    var body: some View {
        LabeledContent(title) {
            HStack {
                if let step = step {
                    Slider(value: $value, in: range, step: step)
                } else {
                    Slider(value: $value, in: range)
                }
                Text(label)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
        }
    }
}

// MARK: - Appearance

struct DockSizeSection: View {
    @Binding var dock: DockConfig

    var body: some View {
        Group {
            Section("Size") {
                LabeledSlider(title: "Icon size", value: $dock.tileSize, range: 24...112, unit: "pt", step: 1)
                LabeledSlider(title: "Spacing", value: $dock.spacing, range: 0...24, unit: "pt", step: 1)
                LabeledSlider(title: "Padding", value: $dock.padding, range: 2...24, unit: "pt", step: 1)
                Toggle("Magnify icons on hover", isOn: $dock.magnification)
                if dock.magnification {
                    LabeledSlider(title: "Magnification", value: $dock.magnificationScale, range: 1.1...2.2, unit: "×")
                }
                // v1.3: widgets magnify on their own, gentler scale
                LabeledSlider(title: "Widget magnification", value: $dock.widgetMagnification, range: 1.0...1.3, unit: "×")
                Text(dock.widgetMagnification < 1.005
                     ? "Off. Widgets stay the same size under the pointer."
                     : "The widget under the pointer grows and its neighbours make room. Off at 1.00×; not used with Reduce Motion.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct DockLabelsSection: View {
    @Binding var dock: DockConfig

    var body: some View {
        Group {
            Section("Labels & indicators") {
                Toggle("Show name on hover", isOn: $dock.showLabels)
                Picker("Running indicator", selection: $dock.indicator) {
                    ForEach(IndicatorStyle.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Show notification badges", isOn: $dock.showBadges)
                if dock.showBadges && !AXIsProcessTrusted() {
                    Text("Badges are read from the macOS Dock and need Accessibility permission.")
                        .font(.caption).foregroundStyle(HarborTheme.accentWarn)
                }
            }
        }
    }
}

struct DockAppearanceEditor: View {
    @Binding var dock: DockConfig
    @State private var before: HarborThemeSwitch.Before?

    private func useEverywhere() {
        let store = HarborStore.shared
        let old = HarborThemeSwitch.Before(theme: store.state.widgets.theme, docks: store.state.docks)
        var docks = store.state.docks
        for i in docks.indices { docks[i].takeLook(from: dock) }
        guard docks != store.state.docks else { return }
        before = old
        store.state.docks = docks
    }

    private var tileHex: Binding<String> {
        Binding(get: { dock.plate.hex }, set: { value in
            guard value != dock.plate.hex else { return }
            var next = dock
            next.plate.hex = value
            next.retone()
            dock = next
        })
    }

    private var tileHex2: Binding<String> {
        Binding(get: { dock.plate.hex2 }, set: { value in
            guard value != dock.plate.hex2 else { return }
            var next = dock
            next.plate.hex2 = value
            next.retone()
            dock = next
        })
    }

    private func tone<V>(_ path: WritableKeyPath<DockTone, V>) -> Binding<V> {
        Binding(get: { dock.toneInUse[keyPath: path] }, set: { value in
            var next = dock.toneInUse
            next[keyPath: path] = value
            dock.tone = next
        })
    }

    var body: some View {
        Form {
            Section("Background") {
                Picker("Shape", selection: $dock.shape) {
                    ForEach(DockShape.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(dock.shape.blurb).font(.caption).foregroundStyle(.secondary)
                Picker("Style", selection: $dock.background) {
                    ForEach(DockBackground.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if dock.background == .theme {
                    Text("Follows the theme in Settings › Looks (Dark Glass by default): its colour, blur and corner radius.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Border", isOn: $dock.showBorder)
                    Toggle("Shadow", isOn: $dock.showShadow)
                } else if dock.background != .invisible {
                    if dock.background == .image {
                        PictureRow(path: $dock.imagePath)
                        LabeledSlider(title: "Darken", value: $dock.imageDim, range: 0...0.8, unit: "%", percent: true)
                    } else if dock.background == .glass {
                        Picker("Material", selection: $dock.glass) {
                            ForEach(GlassKind.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        if dock.glass == .tinted {
                            HexPicker(title: "Tint", hex: $dock.tintHex)
                            LabeledSlider(title: "Strength", value: $dock.tintOpacity, range: 0.1...1, unit: "%", percent: true)
                        } else {
                            LightPicker(dock: $dock)
                        }
                        if !GlassBar.isReal {
                            Text("Apple's glass needs macOS 26. This Mac shows a blur instead.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        HexPicker(title: "Colour", hex: $dock.tintHex)
                        if dock.background == .tinted { GradientRow(first: dock.tintHex, second: $dock.tintHex2) }
                        LabeledSlider(title: "Strength", value: $dock.tintOpacity, range: 0...1, unit: "%", percent: true)
                    }
                    LabeledSlider(title: "Corner radius", value: $dock.cornerRadius, range: 0...40, unit: "pt", step: 1)
                    Toggle("Border", isOn: $dock.showBorder)
                    Toggle("Shadow", isOn: $dock.showShadow)
                } else {
                    Text("Invisible docks show only their icons, with no background.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Widget background") {
                Picker("Style", selection: $dock.plate.mode) {
                    ForEach(PlateMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                switch dock.plate.mode {
                case .theme:
                    Text("Widgets look the way the theme draws them. The Looks page has ready-made colours.")
                        .font(.caption).foregroundStyle(.secondary)
                case .glass:
                    Text("Light panes on the dock's glass, or pieces of glass when the dock has no bar.")
                        .font(.caption).foregroundStyle(.secondary)
                case .color:
                    HexPicker(title: "Colour", hex: tileHex)
                    GradientRow(first: dock.plate.hex, second: tileHex2)
                    LabeledSlider(title: "Strength", value: $dock.plate.opacity, range: 0.4...1, unit: "%", percent: true)
                case .image:
                    PictureRow(path: $dock.plate.image)
                    LabeledSlider(title: "Darken", value: $dock.plate.dim, range: 0.2...0.8, unit: "%", percent: true)
                }
            }
            if dock.plate.mode == .color {
                Section("Text and accent") {
                    Picker("Widget colours", selection: tone(\.mode)) {
                        ForEach(AccentMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(dock.toneInUse.mode.blurb).font(.caption).foregroundStyle(.secondary)
                    if dock.toneInUse.mode == .matched { HexPicker(title: "Accent", hex: tone(\.accent)) }
                    HexPicker(title: "Text", hex: tone(\.ink))
                    Picker("Typeface", selection: tone(\.font)) {
                        ForEach(LookFont.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledSlider(title: "Tile roundness", value: tone(\.radius), range: 0.1...0.5, unit: "%", percent: true)
                    if dock.background == .tinted {
                        Picker("Surface", selection: tone(\.finish)) {
                            ForEach(LookFinish.allCases) { Text($0.title).tag($0) }
                        }
                        if dock.toneInUse.finish.moves {
                            Toggle("Moving light", isOn: $dock.movingLight)
                            Text("The surface drifts slowly. It stays still in Low Power Mode and with Reduce Motion.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text("Colours that would be hard to read on the tile are adjusted when drawn.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                HStack {
                    Text("Put these colours, shape and glass on your other docks too.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if let old = before {
                        Button("Undo") {
                            HarborThemeSwitch.restore(old)
                            before = nil
                        }
                    }
                    Button("Use on Every Dock") { useEverywhere() }
                        .disabled(HarborStore.shared.state.docks.count < 2)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct HexPicker: View {
    let title: String
    @Binding var hex: String

    var body: some View {
        ColorPicker(title, selection: Binding(get: { Color(hex: hex) }, set: { hex = NSColor($0).hexString }), supportsOpacity: false)
    }
}

/// Turns a flat colour into a gradient.
struct GradientRow: View {
    let first: String
    @Binding var second: String

    var body: some View {
        Toggle("Fade into a second colour", isOn: Binding(get: { !second.isEmpty }, set: { second = $0 ? first : "" }))
        if !second.isEmpty { HexPicker(title: "Second colour", hex: $second) }
    }
}

struct PictureRow: View {
    @Binding var path: String

    var body: some View {
        LabeledContent("Picture") {
            HStack {
                if let image = BackgroundImages.image(path) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: 54, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                Button(path.isEmpty ? "Choose…" : "Change…") {
                    if let chosen = BackgroundImages.choose() { path = chosen }
                }
            }
        }
    }
}

// MARK: - Behavior

struct DockBehaviorSections: View {
    @Binding var dock: DockConfig

    var body: some View {
        Group {
            Section("Visibility") {
                if dock.placement == .edge && dock.edge == .bottom {
                    // v1.2 swap mode
                    Toggle("Swap with the macOS Dock", isOn: $dock.swapWithSystemDock)
                    if dock.swapWithSystemDock {
                        Text("This dock takes the macOS Dock's place. Push the pointer to the bottom edge and it slides away while the macOS Dock rises; it slides back when the Dock hides. LagoonDock turns on Dock auto-hide for this and puts your setting back when you turn this off or quit LagoonDock.")
                            .font(.caption).foregroundStyle(.secondary)
                        if SystemDock.orientation != "bottom" {
                            Text("Your macOS Dock is on the \(SystemDock.orientation) edge. Move it to the bottom (System Settings › Desktop & Dock) for the swap to work.")
                                .font(.caption).foregroundStyle(HarborTheme.accentWarn)
                        }
                    }
                }
                let swapping = dock.swapsWithSystemDock
                Toggle("Collapse to a small handle until the pointer reaches it", isOn: $dock.collapse)
                    .disabled(swapping)
                Toggle("Automatically hide and show", isOn: $dock.autoHide)
                    .disabled(dock.collapse || swapping)
                if swapping && (dock.collapse || dock.autoHide) {
                    Text("Swapping with the macOS Dock replaces collapse and auto-hide while it's on.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if dock.collapse && dock.autoHide {
                    Text("Collapse replaces auto-hide while it's on.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Hide when an app is full screen", isOn: $dock.hideInFullScreen)
                if dock.placement == .edge && !dock.desktopLevel {
                    Picker("When a window fills the screen", selection: $dock.bigWindows) {
                        ForEach(BigWindowRule.allCases) { Text($0.title).tag($0) }
                    }
                    .disabled(dock.autoHide || dock.collapse || swapping)
                    if dock.bigWindows == .shrinkWindow {
                        Text(AXIsProcessTrusted()
                             ? "If an app puts its window back to full size, the dock hides for that window instead."
                             : "LagoonDock needs Accessibility permission to resize windows. Until then the dock hides instead.")
                            .font(.caption).foregroundStyle(AXIsProcessTrusted() ? Color.secondary : HarborTheme.accentWarn)
                    }
                }
                Toggle("Desktop widget mode (sit on the wallpaper, behind windows)", isOn: $dock.desktopLevel)
                Toggle("Keep above other windows", isOn: $dock.alwaysOnTop)
                    .disabled(dock.desktopLevel)
                if dock.desktopLevel {
                    Text("Windows cover this dock. Use Show Desktop (Mission Control gesture or F11) or click the wallpaper to reach it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Apps") {
                Picker("Running apps", selection: Binding(
                    get: { dock.showRunningApps ? (dock.runningAppsFolder ? 2 : 1) : 0 },
                    set: { value in
                        dock.showRunningApps = value > 0
                        dock.runningAppsFolder = value == 2
                    }
                )) {
                    Text("Only the ones I pinned").tag(0)
                    Text("Add the others to the dock").tag(1)
                    Text("Keep them all in one folder").tag(2)
                }
                Toggle("Show minimised windows", isOn: $dock.showMinimized)
                if dock.showMinimized && !AXIsProcessTrusted() {
                    Text("LagoonDock needs Accessibility permission to find minimised windows.")
                        .font(.caption).foregroundStyle(HarborTheme.accentWarn)
                }
                Toggle("Window previews on hover", isOn: $dock.windowPreviews)
                if dock.windowPreviews && !CGPreflightScreenCaptureAccess() {
                    Text("Thumbnails need Screen Recording permission. Without it LagoonDock lists window titles (with Accessibility).")
                        .font(.caption).foregroundStyle(HarborTheme.accentWarn)
                }
            }
        }
    }
}
