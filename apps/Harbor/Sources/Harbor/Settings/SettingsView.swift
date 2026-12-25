import AppKit
import SwiftUI

/// v1.15: the pages of Settings, in three groups.
enum SettingsSection: String, CaseIterable, Identifiable {
    case looks, material, widgets, docks, items
    case general, displays, panels, presets, automation, permissions
    case maker, license, about

    static let groups: [(String, [SettingsSection])] = [
        ("Your Docks", [.looks, .material, .widgets, .docks, .items]),
        ("Setup", [.general, .displays, .panels, .presets, .automation, .permissions]),
        ("Extras", [.maker, .license, .about])
    ]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .looks: return "Looks"
        case .material: return "Material"
        case .widgets: return "Widgets"
        case .docks: return "Docks"
        case .items: return "Apps and Folders"
        case .general: return "General"
        case .displays: return "Position and Displays"
        case .panels: return "Panels and Previews"
        case .presets: return "macOS Dock Presets"
        case .automation: return "Automation"
        case .permissions: return "Permissions"
        case .maker: return "Style Maker"
        case .license: return "Licence"
        case .about: return "About"
        }
    }

    var blurb: String {
        switch self {
        case .looks: return "Point at one to try it on your dock, click to keep it."
        case .material: return "What the dock and its widgets are made of."
        case .widgets: return "Pick how each widget looks and what it shows."
        case .docks: return "Add docks, and set their size and behaviour."
        case .items: return "What is in the dock, and in which order."
        case .general: return "Startup, shortcuts and your data."
        case .displays: return "Where the dock sits, and on which displays."
        case .panels: return "What opens from the dock, and what stays on the desktop."
        case .presets: return "Saved versions of the macOS Dock."
        case .automation: return "Rules, dock profiles and the Shortcuts app."
        case .permissions: return "What LagoonDock may use on this Mac."
        case .maker: return "Describe a widget style. Claude designs it, LagoonDock draws it."
        case .license: return "Your key and your Macs."
        case .about: return ""
        }
    }

    var symbol: String {
        switch self {
        case .looks: return "paintpalette"
        case .material: return "drop"
        case .widgets: return "square.grid.2x2"
        case .docks: return "dock.rectangle"
        case .items: return "folder"
        case .general: return "gearshape"
        case .displays: return "display"
        case .panels: return "macwindow.on.rectangle"
        case .presets: return "rectangle.stack"
        case .automation: return "wand.and.stars"
        case .permissions: return "hand.raised"
        case .maker: return "paintbrush.pointed"
        case .license: return "key"
        case .about: return "info.circle"
        }
    }

    /// Pages that edit one dock at a time and let you choose which.
    var picksDock: Bool { [.looks, .material, .items, .displays].contains(self) }
    /// Pages with the dock in view at the top.
    var showsDock: Bool { [.looks, .material, .widgets, .items].contains(self) }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var section: SettingsSection = .general
    @Published var selectedDockID: UUID?
    @Published var selectedPresetID: UUID?
    /// The widget shown on the Widgets page.
    @Published var widget: WidgetKind = .clock
    @Published var search = ""

    /// The dock being edited: the chosen one, or the first.
    var dockID: UUID? {
        let docks = HarborStore.shared.state.docks
        return docks.contains { $0.id == selectedDockID } ? selectedDockID : docks.first?.id
    }

    static func binding(for id: UUID) -> Binding<DockConfig> {
        Binding(
            get: { HarborStore.shared.state.docks.first { $0.id == id } ?? DockConfig() },
            set: { value in
                if let i = HarborStore.shared.dockIndex(id) { HarborStore.shared.state.docks[i] = value }
            }
        )
    }
}

/// The look being tried on the real dock, so the one in Settings tries it as well.
@MainActor
final class SettingsTrial: ObservableObject {
    static let shared = SettingsTrial()
    @Published var config: DockConfig?
}

// MARK: - Search

struct SettingsHit: Identifiable {
    let title: String
    let section: SettingsSection
    var kind: WidgetKind? = nil
    /// Other words people may type.
    var words = ""

    var id: String { section.rawValue + "|" + title }

    static func find(_ text: String) -> [SettingsHit] {
        let parts = text.lowercased().split(separator: " ").map(String.init)
        guard !parts.isEmpty else { return [] }
        func score(_ hit: SettingsHit) -> Int? {
            let title = hit.title.lowercased(), all = title + " " + hit.words.lowercased() + " " + hit.section.title.lowercased()
            guard parts.allSatisfy({ all.contains($0) }) else { return nil }
            return title.hasPrefix(parts[0]) ? 0 : (title.contains(parts[0]) ? 1 : 2)
        }
        return all.compactMap { hit in score(hit).map { (hit, $0) } }
            .enumerated()
            .sorted { $0.element.1 == $1.element.1 ? $0.offset < $1.offset : $0.element.1 < $1.element.1 }
            .map { $0.element.0 }
    }

    static let all: [SettingsHit] = {
        var hits = SettingsSection.allCases.map { SettingsHit(title: $0.title, section: $0, words: $0.blurb) }
        func add(_ section: SettingsSection, _ entries: [(String, String)]) {
            hits += entries.map { SettingsHit(title: $0.0, section: section, words: $0.1) }
        }
        add(.looks, [("Apple Glass", "clear frosted tinted transparent"), ("Light and dark", "automatic mode night day"), ("Widget colours", "matched vivid accent"),
                     ("Shape", "islands bar"), ("Themes", "dark glass older"), ("Palettes", "colours"), ("Colours from a picture", "photo wallpaper"),
                     ("Ready-made docks", "setups templates")])
        add(.looks, Look.all.map { ($0.name, "look " + $0.blurb) })
        add(.material, [("Background", "style colour picture image gradient invisible"), ("Glass material", "tint strength"), ("Corner radius", "round"),
                        ("Border and shadow", ""), ("Widget background", "tile plate"), ("Text and accent", "typeface font"), ("Moving light", "surface water"),
                        ("Use on every dock", "copy")])
        add(.widgets, [("“+” tile at the end of docks", "add button"), ("Widget Gallery", "browse add")])
        add(.docks, [("Add, copy or delete a dock", "new duplicate remove"), ("Icon size", "tile"), ("Spacing and padding", ""), ("Magnification", "magnify zoom hover"),
                     ("Hide and show", "auto-hide collapse handle"), ("Swap with the macOS Dock", "replace"), ("Full screen", "window fills"),
                     ("Keep above other windows", "level desktop widget mode"), ("Running apps", "indicator dot minimised"), ("Names on hover", "labels"),
                     ("Notification badges", "count red"), ("Window previews on hover", "")])
        add(.items, [("Add apps, folders and links", "file web group"), ("Separator and spacer", "divider gap"), ("Trash", "bin"), ("Toolbar", "volume brightness"),
                     ("Change an icon", "custom"), ("Copy apps from the macOS Dock", "import")])
        add(.general, [("Open at login", "startup launch"), ("Updates", "check version"), ("Hide all docks", ""), ("Menu bar icon", "spider pixel symbol colour color"), ("Screenshots and screen sharing", "privacy capture hidden zoom"),
                       ("Auto-hide the macOS Dock", ""), ("Keyboard shortcuts", "hotkey global"), ("Export and import", "backup data folder"), ("Reset docks", "defaults")])
        add(.displays, [("Screen edge", "bottom top left right floating"), ("Alignment", "centre offset distance"), ("Around the notch", "camera menu bar"),
                        ("When the macOS Dock is visible", "beside above"), ("Show on displays", "monitor screen"), ("Spaces", "")])
        add(.panels, [("Open widgets when you point at them", "hover delay"), ("Water effect", "pull out desktop"), ("Widgets on the desktop", "put back"),
                      ("Window previews", "thumbnail width layout order"), ("Never preview an app", "exclude")])
        add(.automation, [("Rules", "app launch time wi-fi display"), ("Dock profiles", "work focus"), ("Shortcuts app and Focus", "url link")])
        add(.permissions, [("GitHub access", "token account"), ("Accessibility", ""), ("Screen Recording", "")])
        add(.maker, [("Make a widget style", "claude ai describe design generate custom prompt"), ("Styles you made", "rename delete copy share paste")])
        add(.license, [("Licence key", "activate buy macs deactivate")])
        let words: [WidgetKind: String] = [
            .clock: "24-hour time seconds world clocks", .pomodoro: "focus short long break sound sessions", .clipboard: "items passwords paste",
            .weather: "city fahrenheit celsius units", .water: "daily goal glass size remind", .calendar: "events days", .downloads: "recent",
            .screenshots: "folder recent", .currency: "quick list codes rates", .github: "account token contribution green enterprise",
            .agents: "ai claude code codex coding agent task terminal spider pet colour color"
        ]
        hits += WidgetKind.allCases.map { SettingsHit(title: $0.title, section: .widgets, kind: $0, words: "widget style " + $0.blurb + " " + (words[$0] ?? "")) }
        return hits
    }()
}

// MARK: - The window

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        NavigationSplitView {
            SettingsMenu(model: model)
                .navigationSplitViewColumnWidth(min: 210, ideal: 224, max: 280)
        } detail: {
            VStack(spacing: 0) {
                SettingsHeader(model: model)
                SettingsPage(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle("")
        }
        .frame(minWidth: 900, minHeight: 600)
    }
}

private struct SettingsMenu: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search settings", text: $model.search).textFieldStyle(.plain)
                if !model.search.isEmpty {
                    Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.07)))
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 4)
            if model.search.trimmingCharacters(in: .whitespaces).isEmpty { menu } else { results }
        }
    }

    private var menu: some View {
        List(selection: Binding<SettingsSection?>(
            get: { model.section },
            set: { if let v = $0 { model.section = v } }
        )) {
            ForEach(SettingsSection.groups, id: \.0) { group in
                Section(group.0) {
                    ForEach(group.1) { section in
                        Label(section.title, systemImage: section.symbol).tag(section)
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private var results: some View {
        let hits = Array(SettingsHit.find(model.search).prefix(40))
        return ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                if hits.isEmpty {
                    Text("Nothing found").foregroundStyle(.secondary).padding(10)
                }
                ForEach(hits) { hit in
                    Button {
                        if let kind = hit.kind { model.widget = kind }
                        model.section = hit.section
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: hit.section.symbol).frame(width: 18).foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(hit.title).font(.system(size: 13)).lineLimit(1)
                                Text(hit.section.title).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
        }
    }
}

/// The page's name, which dock it is about, and that dock.
private struct SettingsHeader: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var store = HarborStore.shared
    @AppStorage("themeEveryDock") private var everyDock = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.section.title).font(.system(size: 22, weight: .bold))
                    if !model.section.blurb.isEmpty { Text(model.section.blurb).foregroundStyle(.secondary) }
                }
                Spacer()
                if model.section.picksDock && !store.state.docks.isEmpty { picker }
            }
            if model.section.showsDock, let dock = store.state.docks.first(where: { $0.id == model.dockID }) {
                SettingsDockPreview(dock: dock)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    private var picker: some View {
        let looks = model.section == .looks
        return Picker("Dock", selection: Binding<UUID?>(
            get: { looks && everyDock ? nil : model.dockID },
            set: { id in
                if looks { everyDock = id == nil }
                if let id = id { model.selectedDockID = id }
            }
        )) {
            if looks {
                Text("All docks").tag(UUID?.none)
                Divider()
            }
            ForEach(store.state.docks) { Text($0.name).tag(UUID?.some($0.id)) }
        }
        .labelsHidden()
        .fixedSize()
    }
}

/// A dock as it is now, over a small wallpaper. It tries looks on together with the real one.
struct SettingsDockPreview: View {
    let dock: DockConfig
    @ObservedObject private var trial = SettingsTrial.shared
    @ObservedObject private var live = LiveLooks.shared
    @ObservedObject private var store = HarborStore.shared
    private let tile: CGFloat = 52
    private let gap: CGFloat = 6

    private var config: DockConfig {
        var c = dock
        if let worn = trial.config, worn.id == dock.id { c.takeLook(from: worn) }
        return c.resolved(dark: SystemLook.isDark)
    }

    private func width(_ item: DockItem) -> CGFloat {
        switch item.kind {
        case .widget:
            let span = CGFloat(item.widgetSpan)
            return tile * span + gap * (span - 1)
        case .separator: return 10
        case .spacer: return 20
        default: return tile
        }
    }

    /// As many items as there is room for.
    private func shown(_ room: CGFloat) -> [DockItem] {
        var used: CGFloat = 20
        var out: [DockItem] = []
        for item in dock.items {
            used += width(item) + gap
            if used > room { break }
            out.append(item)
        }
        return out
    }

    var body: some View {
        let config = self.config
        GeometryReader { geo in
            let items = shown((geo.size.width - 40) / 0.85)
            let all = items.reduce(CGFloat(20)) { $0 + width($1) + gap } - gap
            HStack(spacing: gap) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    picture(item, slot: index).frame(width: width(item), height: tile)
                }
                if items.isEmpty { Text("This dock is empty").font(.callout).padding(.horizontal, 20) }
            }
            .padding(10)
            .frame(height: tile + 20)
            .background(DockBackgroundView(config: config, targeted: false))
            .environment(\.dockLook, config.look)
            .environment(\.colorScheme, config.colorScheme(store.state.widgets.theme))
            .scaleEffect(min(1, (geo.size.width - 40) / max(1, all)))
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: 112)
        .background(MiniWallpaper())
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(dock.name), as it looks now")
    }

    @ViewBuilder
    private func picture(_ item: DockItem, slot: Int) -> some View {
        if !item.customIcon.isEmpty && CustomIcons.canCustomize(item.kind) {
            CustomIconView(value: item.customIcon, tint: item.iconTint)
        } else {
            switch item.kind {
            case .app, .folder, .file: Image(nsImage: IconCache.icon(forPath: item.path)).resizable()
            case .widget: WidgetTile(item: item, tile: tile, vertical: false, slot: slot)
            case .separator: Capsule().fill(Color.primary.opacity(0.3)).frame(width: 1.5, height: tile * 0.6)
            case .trash: Image(nsImage: NSImage(named: NSImage.trashEmptyName) ?? NSImage()).resizable()
            case .link: symbol("link")
            case .group: symbol("square.grid.2x2.fill")
            case .toolbar: symbol("slider.horizontal.3")
            default: Color.clear
            }
        }
    }

    private func symbol(_ name: String) -> some View {
        RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.primary.opacity(0.12))
            .overlay(Image(systemName: name).font(.system(size: 20, weight: .medium)))
            .padding(3)
    }
}

private struct SettingsPage: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject private var store = HarborStore.shared
    @AppStorage("themeEveryDock") private var everyDock = true

    var body: some View {
        switch model.section {
        case .looks: forDock { DockLooksEditor(dock: SettingsModel.binding(for: $0), every: everyDock) }
        case .material: forDock { DockAppearanceEditor(dock: SettingsModel.binding(for: $0)) }
        case .widgets: WidgetsSettingsView(model: model)
        case .docks: DocksSettingsView(model: model)
        case .items: forDock { DockItemsEditor(dock: SettingsModel.binding(for: $0)) }
        case .general: GeneralSettingsView()
        case .displays: forDock { DockPositionEditor(dock: SettingsModel.binding(for: $0)) }
        case .panels: PanelsSettingsView()
        case .presets: PresetsSettingsView(model: model)
        case .automation: AutomationSettingsView()
        case .maker: StyleMakerPage(model: model)
        case .permissions: PermissionsSettingsView()
        case .license: LicenseSettingsView()
        case .about: AboutView()
        }
    }

    @ViewBuilder
    private func forDock<C: View>(@ViewBuilder _ page: (UUID) -> C) -> some View {
        if let id = model.dockID {
            page(id).id(id)
        } else {
            VStack(spacing: 10) {
                Text("You have no docks yet.").foregroundStyle(.secondary)
                Button("Add a Dock") { model.section = .docks }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct PermissionsSettingsView: View {
    @ObservedObject private var permissions = PermissionCenter.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("LagoonDock is distributed outside the Mac App Store, so it can use these macOS permissions. Each one unlocks specific features; everything else works without them.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(PermissionKind.allCases) { kind in
                    PermissionRow(kind: kind)
                }
                Text("Accounts").font(.system(size: 13, weight: .semibold)).padding(.top, 6)
                GitHubPermissionRow()
                Text("After rebuilding or updating LagoonDock, macOS may ask again: unsigned test builds get a new identity each time. If a switch already looks on in System Settings but LagoonDock says it is missing, remove LagoonDock from the list with − and add it again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
        }
        .onAppear { permissions.startPolling() }
        .onDisappear { permissions.stopPolling() }
    }
}

struct AboutView: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.2, green: 0.45, blue: 0.95), Color(red: 0.1, green: 0.22, blue: 0.6)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 96, height: 96)
                Image(systemName: "dock.rectangle").font(.system(size: 46, weight: .semibold)).foregroundStyle(.white)
            }
            Text("LagoonDock").font(.system(size: 28, weight: .bold))
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                .foregroundStyle(.secondary)
            Text("Extra docks on every display, live widgets, and instant macOS Dock presets.")
                .multilineTextAlignment(.center)
            Text("© 2026 Inertia Projects")
                .font(.caption)
                .foregroundStyle(.secondary)
            Link("Weather data by Open-Meteo.com (CC BY 4.0)", destination: URL(string: "https://open-meteo.com/")!)
                .font(.caption)
            HStack {
                Button("Reveal Data Folder") {
                    NSWorkspace.shared.open(Persistence.directory)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(30)
    }
}
