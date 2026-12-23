import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PresetsSettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var manager = PresetManager.shared

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $model.selectedPresetID) {
                    ForEach(Array(store.state.presets.enumerated()), id: \.element.id) { index, preset in
                        HStack(spacing: 8) {
                            Image(systemName: preset.symbol).frame(width: 18).foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(preset.name).lineLimit(1)
                                Text("\(preset.tiles.count) items\(index < 9 ? " · ⌃⌥⌘\(index + 1)" : "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if manager.activePresetID == preset.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(HarborTheme.accentOK)
                            }
                        }
                        .tag(preset.id)
                    }
                    .onMove { from, to in store.state.presets.move(fromOffsets: from, toOffset: to) }
                }
                .listStyle(.inset)
                Divider()
                HStack(spacing: 6) {
                    Button {
                        if let name = Prompt.text(title: "Save macOS Dock Preset", message: "Saves the apps and folders in your Dock right now.", placeholder: "e.g. Coding") {
                            let preset = manager.saveCurrentDock(named: name)
                            model.selectedPresetID = preset.id
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help("Save the current macOS Dock as a preset")
                    Button {
                        guard let id = model.selectedPresetID else { return }
                        if Prompt.confirm(title: "Delete this preset?", message: "This can't be undone.", confirm: "Delete") {
                            store.state.presets.removeAll { $0.id == id }
                            model.selectedPresetID = store.state.presets.first?.id
                        }
                    } label: {
                        Image(systemName: "minus")
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.selectedPresetID == nil)
                    Spacer()
                    Button {
                        manager.undoLastSwitch()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(.borderless)
                    .help("Undo the last Dock switch (LagoonDock keeps the last 10 Dock layouts)")
                }
                .padding(8)
            }
            .frame(width: 240)
            Divider()
            if let id = model.selectedPresetID, store.state.presets.contains(where: { $0.id == id }) {
                PresetEditorView(presetID: id).id(id)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "rectangle.stack").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("Presets save the real macOS Dock.").font(.headline)
                    Text("Arrange your Dock for a task (coding, design, meetings), press + to save it, then switch with one click, a shortcut, a Shortcuts URL or an automation rule.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 380)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if model.selectedPresetID == nil { model.selectedPresetID = store.state.presets.first?.id }
        }
    }
}

struct PresetEditorView: View {
    let presetID: UUID
    @ObservedObject private var store = HarborStore.shared
    @ObservedObject private var manager = PresetManager.shared

    private var preset: Binding<SystemDockPreset> {
        Binding(
            get: { HarborStore.shared.state.presets.first { $0.id == presetID } ?? SystemDockPreset() },
            set: { value in
                if let i = HarborStore.shared.state.presets.firstIndex(where: { $0.id == presetID }) {
                    HarborStore.shared.state.presets[i] = value
                }
            }
        )
    }

    private let symbols = ["dock.rectangle", "chevron.left.forwardslash.chevron.right", "paintbrush", "video", "briefcase",
                           "gamecontroller", "music.note", "book", "house", "moon", "airplane", "clock.arrow.circlepath"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(symbols, id: \.self) { s in
                        Button {
                            preset.wrappedValue.symbol = s
                        } label: {
                            Image(systemName: s)
                        }
                    }
                } label: {
                    Image(systemName: preset.wrappedValue.symbol)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                TextField("Preset name", text: preset.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 18, weight: .semibold))
                Spacer()
                Button("Update from Current Dock") { manager.updateFromCurrentDock(presetID) }
                Button("Apply Now") { manager.apply(id: presetID) }
                    .buttonStyle(.borderedProminent)
            }
            .padding(16)
            Divider()
            Form {
                Section {
                    PresetTilesStrip(tiles: preset.wrappedValue.tiles)
                        .frame(height: 64)
                    List {
                        ForEach(preset.tiles) { $tile in
                            HStack(spacing: 8) {
                                if tile.kind == .app {
                                    Image(nsImage: IconCache.icon(forPath: tile.path)).resizable().frame(width: 22, height: 22)
                                } else {
                                    Image(systemName: "arrow.left.and.right").frame(width: 22)
                                }
                                Text(tile.label.isEmpty ? tile.path : tile.label)
                                Spacer()
                                if tile.kind == .app && !FileManager.default.fileExists(atPath: tile.path) {
                                    Text("Missing").font(.caption).foregroundStyle(HarborTheme.accentWarn)
                                }
                                Button {
                                    let id = tile.id
                                    preset.wrappedValue.tiles.removeAll { $0.id == id }
                                } label: {
                                    Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .onMove { from, to in preset.wrappedValue.tiles.move(fromOffsets: from, toOffset: to) }
                    }
                    .frame(minHeight: 180)
                    HStack {
                        Button("Add Apps…") { addApps() }
                        Button("Add Spacer") { preset.wrappedValue.tiles.append(SystemDock.spacerTile(small: false)) }
                        Button("Add Small Spacer") { preset.wrappedValue.tiles.append(SystemDock.spacerTile(small: true)) }
                        Spacer()
                    }
                    Toggle("Also restore the right side of the Dock (folders and stacks)", isOn: preset.includeOthers)
                } header: {
                    Text("Apps in this preset")
                }

                Section("Dock settings") {
                    Toggle("Apply these Dock settings too", isOn: preset.applySettings)
                    if preset.wrappedValue.applySettings {
                        Toggle("Automatically hide the Dock", isOn: preset.autohide)
                        LabeledSlider(title: "Icon size", value: preset.tileSize, range: 16...128, unit: "pt", step: 1)
                        Toggle("Magnification", isOn: preset.magnification)
                        Picker("Position", selection: preset.orientation) {
                            Text("Bottom").tag("bottom")
                            Text("Left").tag("left")
                            Text("Right").tag("right")
                        }
                        .pickerStyle(.segmented)
                        Toggle("Show suggested and recent apps", isOn: preset.showRecents)
                    }
                }

                Section("When applied, also…") {
                    LabeledContent("Open apps, files or projects") {
                        VStack(alignment: .trailing) {
                            ForEach(preset.wrappedValue.launchApps, id: \.self) { path in
                                HStack {
                                    Text((path as NSString).lastPathComponent)
                                    Button {
                                        preset.wrappedValue.launchApps.removeAll { $0 == path }
                                    } label: {
                                        Image(systemName: "minus.circle")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                            Button("Choose…") { chooseLaunchApps() }.controlSize(.small)
                        }
                    }
                    LabeledContent("Wallpaper") {
                        HStack {
                            Text(preset.wrappedValue.wallpaperPath.isEmpty ? "Unchanged" : (preset.wrappedValue.wallpaperPath as NSString).lastPathComponent)
                                .foregroundStyle(.secondary)
                            Button("Choose…") { chooseWallpaper() }.controlSize(.small)
                            if !preset.wrappedValue.wallpaperPath.isEmpty {
                                Button("Clear") { preset.wrappedValue.wallpaperPath = "" }.controlSize(.small)
                            }
                        }
                    }
                    Picker("Dock profile", selection: preset.harborProfileID) {
                        Text("Unchanged").tag(UUID?.none)
                        ForEach(store.state.profiles) { p in
                            Text(p.name).tag(UUID?.some(p.id))
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK {
            for url in panel.urls { preset.wrappedValue.tiles.append(SystemDock.makeTile(appURL: url)) }
        }
    }

    private func chooseLaunchApps() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose apps, documents or project folders to open when this preset is applied."
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK {
            for url in panel.urls where !preset.wrappedValue.launchApps.contains(url.path) {
                preset.wrappedValue.launchApps.append(url.path)
            }
        }
    }

    private func chooseWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.directoryURL = URL(fileURLWithPath: "/System/Library/Desktop Pictures")
        if panel.runModal() == .OK, let url = panel.url {
            preset.wrappedValue.wallpaperPath = url.path
        }
    }
}

/// Mini preview of a preset's Dock.
struct PresetTilesStrip: View {
    let tiles: [PresetTile]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(tiles) { tile in
                    if tile.kind == .app {
                        Image(nsImage: IconCache.icon(forPath: tile.path))
                            .resizable()
                            .frame(width: 40, height: 40)
                            .help(tile.label)
                    } else {
                        Color.clear.frame(width: tile.kind == .smallSpacer ? 10 : 30, height: 40)
                    }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        }
    }
}
