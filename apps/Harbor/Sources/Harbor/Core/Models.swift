import Foundation
import CoreGraphics

// MARK: - Dock items

enum DockItemKind: String, Codable, CaseIterable {
    case app, folder, file, link, group, separator, spacer, trash, widget
    /// v1.8, never saved: the folder of running apps, and a minimised window.
    case openApps, window
    /// v1.8: opens the strip of controls beside the dock.
    case toolbar
}

struct DockItem: Codable, Identifiable, Equatable, Hashable {
    var id = UUID()
    var kind: DockItemKind = .app
    /// File-system path for app, folder and file items.
    var path: String = ""
    /// Bundle identifier for app items (used to match running apps).
    var bundleID: String = ""
    /// URL string for link items.
    var link: String = ""
    /// Display name. Empty means "derive from path".
    var title: String = ""
    var widget: WidgetKind = .clock
    /// Widgets can take two tiles.
    var wide: Bool = false
    /// Apps inside an app group.
    var children: [DockItem] = []
    /// v1.1: "" (default icon), "sf:<symbol name>", or the path of an image in LagoonDock's icons folder.
    var customIcon: String = ""
    /// v1.1: background colour for SF Symbol icons.
    var iconTint: String = "#0A84FF"
    /// v1.2: widget size variant. nil means "derive from `wide`" (files written by v1.1).
    var size: WidgetSize? = nil
    /// v1.2: per-widget look, e.g. "analog" for the clock. Empty means the widget's default.
    var widgetStyle: String = ""
    /// v1.3: draw the tile background behind this widget. Off leaves only the content
    /// (animated fills are still clipped to the tile's rounded shape).
    var framed: Bool = true

    init(kind: DockItemKind) {
        self.kind = kind
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, path, bundleID, link, title, widget, wide, children, customIcon, iconTint
        case size, widgetStyle, framed
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockItem(kind: .app)
        id = c.value(.id, d.id)
        kind = c.value(.kind, d.kind)
        path = c.value(.path, d.path)
        bundleID = c.value(.bundleID, d.bundleID)
        link = c.value(.link, d.link)
        title = c.value(.title, d.title)
        widget = c.value(.widget, d.widget)
        wide = c.value(.wide, d.wide)
        children = c.value(.children, d.children)
        customIcon = c.value(.customIcon, d.customIcon)
        iconTint = c.value(.iconTint, d.iconTint)
        size = c.value(.size, d.size)
        widgetStyle = c.value(.widgetStyle, d.widgetStyle)
        framed = c.value(.framed, d.framed)
    }

    /// v1.2: the size variant actually shown. Stays in step with the older `wide` flag,
    /// so code (or a v1.1 build) that only toggles `wide` still gets a sensible size.
    var widgetSize: WidgetSize {
        get {
            if let s = size, (s != .small) == wide { return s }
            return wide ? .medium : .small
        }
        set {
            size = newValue
            wide = newValue != .small
        }
    }

    /// v1.2: how many tiles a widget spans along the dock (1 for everything else).
    var widgetSpan: Int {
        kind == .widget ? widget.span(for: widgetSize) : 1
    }

    static func app(url: URL) -> DockItem {
        var item = DockItem(kind: .app)
        item.path = url.path
        item.bundleID = Bundle(url: url)?.bundleIdentifier ?? ""
        return item
    }

    static func fileSystem(url: URL) -> DockItem {
        if url.pathExtension.lowercased() == "app" {
            return .app(url: url)
        }
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        var item = DockItem(kind: isDir.boolValue ? .folder : .file)
        item.path = url.path
        return item
    }

    static func widget(_ kind: WidgetKind) -> DockItem {
        var item = DockItem(kind: .widget)
        item.widget = kind
        item.wide = kind.defaultWide
        return item
    }

    var displayName: String {
        if !title.isEmpty { return title }
        switch kind {
        case .app:
            let name = (path as NSString).lastPathComponent
            return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        case .folder, .file:
            return FileManager.default.displayName(atPath: path)
        case .link:
            return URL(string: link)?.host ?? link
        case .group:
            return "App Group"
        case .separator:
            return "Separator"
        case .spacer:
            return "Spacer"
        case .trash:
            return "Trash"
        case .widget:
            return widget.title
        case .openApps:
            return "Running Apps"
        case .window:
            return "Window"
        case .toolbar:
            return "Toolbar"
        }
    }
}

// MARK: - Dock configuration

/// v1.2: what a top-edge dock does where it meets the camera notch.
enum NotchMode: String, Codable, CaseIterable, Identifiable {
    case hang, belowMenuBar
    var id: String { rawValue }
    var title: String { self == .hang ? "Hang from notch" : "Below the menu bar" }
}

/// v1.3: what an edge dock does when the macOS Dock is always visible on the same edge.
enum SystemDockClash: String, Codable, CaseIterable, Identifiable {
    case above, beside, overlap
    var id: String { rawValue }
    var title: String {
        switch self {
        case .above: return "Sit above it"
        case .beside: return "Sit beside it"
        case .overlap: return "Allow overlap"
        }
    }
}

enum DockPlacement: String, Codable, CaseIterable, Identifiable {
    case edge, floating
    var id: String { rawValue }
    var title: String { self == .edge ? "Screen edge" : "Floating" }
}

enum DockEdge: String, Codable, CaseIterable, Identifiable {
    case bottom, top, left, right
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var isVertical: Bool { self == .left || self == .right }
}

enum DockAlignment: String, Codable, CaseIterable, Identifiable {
    case leading, center, trailing
    var id: String { rawValue }
    func title(vertical: Bool) -> String {
        switch self {
        case .leading: return vertical ? "Top" : "Left"
        case .center: return "Center"
        case .trailing: return vertical ? "Bottom" : "Right"
        }
    }
}

enum DisplayMode: String, Codable, CaseIterable, Identifiable {
    case main, all, specific
    var id: String { rawValue }
    var title: String {
        switch self {
        case .main: return "Main display"
        case .all: return "Every display"
        case .specific: return "Chosen displays"
        }
    }
}

enum SpaceMode: String, Codable, CaseIterable, Identifiable {
    case allSpaces, currentSpace
    var id: String { rawValue }
    var title: String { self == .allSpaces ? "All Spaces" : "Only the Space it opened on" }
}

enum DockBackground: String, Codable, CaseIterable, Identifiable {
    /// v1.3: `theme` follows the widget theme (Dark Glass by default) and is the default.
    case theme, glass, tinted, image, invisible
    var id: String { rawValue }
    var title: String {
        switch self {
        case .theme: return "Match Theme"
        case .glass: return "Glass"
        case .tinted: return "Colour"
        case .image: return "Picture"
        case .invisible: return "Invisible"
        }
    }
}

enum IndicatorStyle: String, Codable, CaseIterable, Identifiable {
    case dot, line, none
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct DockConfig: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "Dock"
    var enabled = true
    var items: [DockItem] = []

    // Placement
    var placement: DockPlacement = .edge
    var edge: DockEdge = .bottom
    var alignment: DockAlignment = .leading
    var edgeGap: Double = 4
    var alongOffset: Double = 8
    var avoidSystemDock = false
    /// Bottom edge only: sit just left of the macOS Dock (needs Accessibility to find it).
    var besideSystemDock = false
    var floatX: Double = 0.35
    var floatY: Double = 0.45
    var floatVertical = false

    // Displays and Spaces
    var displayMode: DisplayMode = .main
    var displayIDs: [String] = []
    var spaceMode: SpaceMode = .allSpaces

    // Appearance
    var tileSize: Double = 48
    var spacing: Double = 6
    var padding: Double = 8
    var cornerRadius: Double = 22
    var background: DockBackground = .theme
    var tintHex = "#1C1C1E"
    var tintOpacity: Double = 0.6
    var showBorder = true
    var showShadow = true
    var magnification = true
    var magnificationScale: Double = 1.45
    /// v1.3: Dock-style magnification for widget tiles. 1.0 turns it off; gentler than app icons.
    var widgetMagnification: Double = 1.15
    var showLabels = true
    var indicator: IndicatorStyle = .dot

    // Behavior
    var autoHide = false
    var hideInFullScreen = true
    var showRunningApps = false
    var showBadges = true
    var windowPreviews = true
    var alwaysOnTop = true
    /// v1.1: shrink to a small pill and expand when the pointer reaches it.
    var collapse = false
    /// v1.1: sit at desktop level, behind every window (a widget board on the wallpaper).
    var desktopLevel = false
    // v1.2 dock behaviour
    /// Top edge on a notched display: hang from the notch, or sit below the menu bar.
    var notchMode: NotchMode = .hang
    /// Bottom edge: take the macOS Dock's place and slide away when it rises.
    var swapWithSystemDock = false
    /// v1.3: never draw under a visible macOS Dock unless the user allows it.
    var whenSystemDockVisible: SystemDockClash = .above
    // v1.8
    /// Running apps that aren't pinned: one folder of all of them instead of a tile each.
    var runningAppsFolder = false
    var bigWindows: BigWindowRule = .ignore
    /// Second colour of a gradient; empty for a flat colour.
    var tintHex2 = ""
    var imagePath = ""
    var imageDim: Double = 0.25
    /// What this dock's widgets are drawn on.
    var plate = TilePlate()
    /// v1.10: text, accent, type and surface that go with the colours. nil works them out from the colours.
    var tone: DockTone?
    var shape: DockShape = .bar
    /// v1.11: surfaces such as water and stars drift slowly.
    var movingLight = true
    /// v1.13: the material when the background is Glass, and which side of the look is worn.
    var glass: GlassKind = .frosted
    var light: DockLight = .designed
    var showMinimized = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case id, name, enabled, items, placement, edge, alignment, edgeGap, alongOffset, avoidSystemDock, besideSystemDock
        case floatX, floatY, floatVertical, displayMode, displayIDs, spaceMode
        case tileSize, spacing, padding, cornerRadius, background, tintHex, tintOpacity, showBorder, showShadow
        case magnification, magnificationScale, widgetMagnification, showLabels, indicator
        case autoHide, hideInFullScreen, showRunningApps, showBadges, windowPreviews, alwaysOnTop
        case collapse, desktopLevel
        case notchMode, swapWithSystemDock, whenSystemDockVisible
        case runningAppsFolder, showMinimized, bigWindows, tintHex2, imagePath, imageDim, plate, tone, shape, movingLight, glass, light
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockConfig()
        id = c.value(.id, d.id)
        name = c.value(.name, d.name)
        enabled = c.value(.enabled, d.enabled)
        items = c.value(.items, d.items)
        placement = c.value(.placement, d.placement)
        edge = c.value(.edge, d.edge)
        alignment = c.value(.alignment, d.alignment)
        edgeGap = c.value(.edgeGap, d.edgeGap)
        alongOffset = c.value(.alongOffset, d.alongOffset)
        avoidSystemDock = c.value(.avoidSystemDock, d.avoidSystemDock)
        besideSystemDock = c.value(.besideSystemDock, d.besideSystemDock)
        floatX = c.value(.floatX, d.floatX)
        floatY = c.value(.floatY, d.floatY)
        floatVertical = c.value(.floatVertical, d.floatVertical)
        displayMode = c.value(.displayMode, d.displayMode)
        displayIDs = c.value(.displayIDs, d.displayIDs)
        spaceMode = c.value(.spaceMode, d.spaceMode)
        tileSize = c.value(.tileSize, d.tileSize)
        spacing = c.value(.spacing, d.spacing)
        padding = c.value(.padding, d.padding)
        cornerRadius = c.value(.cornerRadius, d.cornerRadius)
        background = c.value(.background, d.background)
        tintHex = c.value(.tintHex, d.tintHex)
        tintOpacity = c.value(.tintOpacity, d.tintOpacity)
        showBorder = c.value(.showBorder, d.showBorder)
        showShadow = c.value(.showShadow, d.showShadow)
        magnification = c.value(.magnification, d.magnification)
        magnificationScale = c.value(.magnificationScale, d.magnificationScale)
        widgetMagnification = c.value(.widgetMagnification, d.widgetMagnification)
        showLabels = c.value(.showLabels, d.showLabels)
        indicator = c.value(.indicator, d.indicator)
        autoHide = c.value(.autoHide, d.autoHide)
        hideInFullScreen = c.value(.hideInFullScreen, d.hideInFullScreen)
        showRunningApps = c.value(.showRunningApps, d.showRunningApps)
        showBadges = c.value(.showBadges, d.showBadges)
        windowPreviews = c.value(.windowPreviews, d.windowPreviews)
        alwaysOnTop = c.value(.alwaysOnTop, d.alwaysOnTop)
        collapse = c.value(.collapse, d.collapse)
        desktopLevel = c.value(.desktopLevel, d.desktopLevel)
        notchMode = c.value(.notchMode, d.notchMode)
        swapWithSystemDock = c.value(.swapWithSystemDock, d.swapWithSystemDock)
        whenSystemDockVisible = c.value(.whenSystemDockVisible, d.whenSystemDockVisible)
        runningAppsFolder = c.value(.runningAppsFolder, d.runningAppsFolder)
        showMinimized = c.value(.showMinimized, d.showMinimized)
        bigWindows = c.value(.bigWindows, d.bigWindows)
        tintHex2 = c.value(.tintHex2, d.tintHex2)
        imagePath = c.value(.imagePath, d.imagePath)
        imageDim = c.value(.imageDim, d.imageDim)
        plate = c.value(.plate, d.plate)
        tone = (try? c.decodeIfPresent(DockTone.self, forKey: .tone)) ?? nil
        shape = c.value(.shape, d.shape)
        movingLight = c.value(.movingLight, d.movingLight)
        light = c.value(.light, d.light)
        glass = c.value(.glass, d.glass)
        // Before v1.13 Glass was a dark blur with a faint tint of the chosen colour.
        if background == .glass && !c.contains(.glass) {
            glass = .tinted
            tintOpacity *= 0.5
        }
    }

    /// Orientation of the item row.
    var isVertical: Bool {
        placement == .edge ? edge.isVertical : floatVertical
    }

    /// v1.2: swap mode only applies to bottom-edge docks.
    var swapsWithSystemDock: Bool {
        swapWithSystemDock && placement == .edge && edge == .bottom
    }
}

// MARK: - LagoonDock dock profiles (which LagoonDock docks are on)

struct DockProfile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "Profile"
    var symbol = "square.stack.3d.up"
    var enabledDockIDs: [UUID] = []
}

// MARK: - Window preview options (v1.1)

enum PreviewLayout: String, Codable, CaseIterable, Identifiable {
    case auto, thumbnails, list
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Automatic"
        case .thumbnails: return "Thumbnails"
        case .list: return "Compact list"
        }
    }
}

enum PreviewSort: String, Codable, CaseIterable, Identifiable {
    case recent, title
    var id: String { rawValue }
    var title: String { self == .recent ? "Most recent first" : "By title" }
}

// MARK: - App settings

struct AppSettings: Codable, Equatable {
    var onboardingDone = false
    var docksHidden = false
    var hotkeysEnabled = true
    var clickFrontmostAppHides = false
    var previewHoverDelay: Double = 0.45
    var previewCurrentSpaceOnly = false
    var previewSize: Double = 200
    var confirmBeforeApplyingPreset = false
    var restartDockQuietly = true
    // v1.1 window previews
    var previewLayout: PreviewLayout = .auto
    /// In automatic layout, apps with more windows than this get the compact list.
    var previewCompactThreshold = 6
    var previewSort: PreviewSort = .recent
    var previewShowMinimized = true
    var previewShowHiddenApps = true
    var previewExcludedBundleIDs: [String] = []
    // v1.6 hover panels
    /// Widgets open their panel when the pointer rests on them (off: a click opens a popover).
    var widgetHoverPanels = true
    var widgetHoverDelay: Double = 0.3
    // v1.8 toolbar
    var toolbarOpen = false
    /// Controls the user took off the toolbar (`SystemControl` raw values).
    var toolbarHidden: [String] = []
    // v1.11
    /// Docks and panels stay out of screenshots and screen sharing.
    var hiddenFromCapture = false
    /// v1.14: widgets come out of the dock like out of water. Off, they are simply placed.
    var waterEffect = true
    /// v1.18: what LagoonDock looks like in the menu bar.
    var menuBarIcon: MenuBarIcon = .dock
    var menuBarInk: SpiderInk = .automatic
    // v1.19
    /// The Agents spider's colour, on the dock and (if chosen) in the menu bar.
    var spiderHex = SpiderLook.colors[0].1
    /// Off, it stays in its bubble.
    var spiderComesOut = true
    // v1.23
    /// It also comes out for Claude chats LagoonDock did not start.
    var spiderTellsChats = true
    /// Reads the Claude app's notifications, which is how it hears from chats in the cloud.
    var readsClaudeNotices = false
    // v1.24
    /// Keeps a Claude Code session connected to list the chats in the cloud.
    var listsCloudChats = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case onboardingDone, docksHidden, hotkeysEnabled, clickFrontmostAppHides, previewHoverDelay
        case previewCurrentSpaceOnly, previewSize, confirmBeforeApplyingPreset, restartDockQuietly
        case previewLayout, previewCompactThreshold, previewSort, previewShowMinimized, previewShowHiddenApps
        case previewExcludedBundleIDs, widgetHoverPanels, widgetHoverDelay, toolbarOpen, toolbarHidden, hiddenFromCapture, waterEffect, menuBarInk, spiderComesOut, spiderTellsChats, readsClaudeNotices, listsCloudChats
        // The spider moved to the dock in 1.19, so the menu bar starts again from the plain symbol.
        case menuBarIcon = "menuBarSymbol", spiderHex = "menuBarHex"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        onboardingDone = c.value(.onboardingDone, d.onboardingDone)
        docksHidden = c.value(.docksHidden, d.docksHidden)
        hotkeysEnabled = c.value(.hotkeysEnabled, d.hotkeysEnabled)
        clickFrontmostAppHides = c.value(.clickFrontmostAppHides, d.clickFrontmostAppHides)
        previewHoverDelay = c.value(.previewHoverDelay, d.previewHoverDelay)
        previewCurrentSpaceOnly = c.value(.previewCurrentSpaceOnly, d.previewCurrentSpaceOnly)
        previewSize = c.value(.previewSize, d.previewSize)
        confirmBeforeApplyingPreset = c.value(.confirmBeforeApplyingPreset, d.confirmBeforeApplyingPreset)
        restartDockQuietly = c.value(.restartDockQuietly, d.restartDockQuietly)
        previewLayout = c.value(.previewLayout, d.previewLayout)
        previewCompactThreshold = c.value(.previewCompactThreshold, d.previewCompactThreshold)
        previewSort = c.value(.previewSort, d.previewSort)
        previewShowMinimized = c.value(.previewShowMinimized, d.previewShowMinimized)
        previewShowHiddenApps = c.value(.previewShowHiddenApps, d.previewShowHiddenApps)
        previewExcludedBundleIDs = c.value(.previewExcludedBundleIDs, d.previewExcludedBundleIDs)
        widgetHoverPanels = c.value(.widgetHoverPanels, d.widgetHoverPanels)
        widgetHoverDelay = c.value(.widgetHoverDelay, d.widgetHoverDelay)
        toolbarOpen = c.value(.toolbarOpen, d.toolbarOpen)
        toolbarHidden = c.value(.toolbarHidden, d.toolbarHidden)
        hiddenFromCapture = c.value(.hiddenFromCapture, d.hiddenFromCapture)
        waterEffect = c.value(.waterEffect, d.waterEffect)
        menuBarIcon = c.value(.menuBarIcon, d.menuBarIcon)
        menuBarInk = c.value(.menuBarInk, d.menuBarInk)
        spiderHex = c.value(.spiderHex, d.spiderHex)
        spiderComesOut = c.value(.spiderComesOut, d.spiderComesOut)
        spiderTellsChats = c.value(.spiderTellsChats, d.spiderTellsChats)
        readsClaudeNotices = c.value(.readsClaudeNotices, d.readsClaudeNotices)
        listsCloudChats = c.value(.listsCloudChats, d.listsCloudChats)
    }
}

// MARK: - Widget settings

struct WidgetSettings: Codable, Equatable {
    // Weather
    var weatherCity = ""
    var weatherLatitude: Double = 0
    var weatherLongitude: Double = 0
    var weatherFahrenheit = false
    // Pomodoro
    var pomodoroWork: Double = 25
    var pomodoroShortBreak: Double = 5
    var pomodoroLongBreak: Double = 15
    var pomodoroRoundsBeforeLong = 4
    var pomodoroAutoStartNext = false
    var pomodoroSound = true
    // Water
    var waterGoalGlasses = 8
    var waterGlassML = 250
    var waterReminderMinutes = 60
    var waterRemindersOn = false
    // Clock
    var worldClocks: [String] = ["America/New_York", "Europe/London", "Asia/Tokyo"]
    var clock24Hour = false
    var clockShowSeconds = false
    // Clipboard
    var clipboardMaxItems = 50
    var clipboardIgnoreConcealed = true
    var clipboardPasteOnClick = false
    // Downloads
    var downloadsCount = 12
    // Calendar
    var calendarDaysAhead = 3
    // v1.1: Currency
    var currencyFrom = WidgetSettings.localCurrency
    var currencyTo = WidgetSettings.localCurrency == "EUR" ? "USD" : "EUR"
    var currencyFavorites: [String] = ["USD", "EUR", "GBP", "JPY", "INR", "CNY"]
    // v1.1: Screenshots
    var screenshotsCount = 24
    // v1.2: widget tiles
    var tileSurface: TileSurfaceStyle = .dark
    var showAddWidgetTile = true
    // v1.3: theme (absorbs `tileSurface`, which is still written for v1.2 builds)
    var theme: HarborThemeID = .darkGlass
    // v1.4: GitHub widget. Nothing secret here: the token itself lives only in the Keychain.
    /// The connected login, or the username for public-data mode. Empty = not connected.
    var githubLogin = ""
    /// True while a token is stored in the Keychain (so LagoonDock never touches the Keychain otherwise).
    var githubTokenStored = false
    var githubBaseURL = "https://api.github.com"
    /// Draw the contribution grid in GitHub's green instead of the theme's accent.
    var githubGreen = false

    static var localCurrency: String {
        Locale.current.currency?.identifier ?? "USD"
    }

    init() {}

    enum CodingKeys: String, CodingKey {
        case weatherCity, weatherLatitude, weatherLongitude, weatherFahrenheit
        case pomodoroWork, pomodoroShortBreak, pomodoroLongBreak, pomodoroRoundsBeforeLong, pomodoroAutoStartNext, pomodoroSound
        case waterGoalGlasses, waterGlassML, waterReminderMinutes, waterRemindersOn
        case worldClocks, clock24Hour, clockShowSeconds
        case clipboardMaxItems, clipboardIgnoreConcealed, clipboardPasteOnClick
        case downloadsCount, calendarDaysAhead
        case currencyFrom, currencyTo, currencyFavorites, screenshotsCount
        case tileSurface, showAddWidgetTile, theme
        case githubLogin, githubTokenStored, githubBaseURL, githubGreen
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WidgetSettings()
        weatherCity = c.value(.weatherCity, d.weatherCity)
        weatherLatitude = c.value(.weatherLatitude, d.weatherLatitude)
        weatherLongitude = c.value(.weatherLongitude, d.weatherLongitude)
        weatherFahrenheit = c.value(.weatherFahrenheit, d.weatherFahrenheit)
        pomodoroWork = c.value(.pomodoroWork, d.pomodoroWork)
        pomodoroShortBreak = c.value(.pomodoroShortBreak, d.pomodoroShortBreak)
        pomodoroLongBreak = c.value(.pomodoroLongBreak, d.pomodoroLongBreak)
        pomodoroRoundsBeforeLong = c.value(.pomodoroRoundsBeforeLong, d.pomodoroRoundsBeforeLong)
        pomodoroAutoStartNext = c.value(.pomodoroAutoStartNext, d.pomodoroAutoStartNext)
        pomodoroSound = c.value(.pomodoroSound, d.pomodoroSound)
        waterGoalGlasses = c.value(.waterGoalGlasses, d.waterGoalGlasses)
        waterGlassML = c.value(.waterGlassML, d.waterGlassML)
        waterReminderMinutes = c.value(.waterReminderMinutes, d.waterReminderMinutes)
        waterRemindersOn = c.value(.waterRemindersOn, d.waterRemindersOn)
        worldClocks = c.value(.worldClocks, d.worldClocks)
        clock24Hour = c.value(.clock24Hour, d.clock24Hour)
        clockShowSeconds = c.value(.clockShowSeconds, d.clockShowSeconds)
        clipboardMaxItems = c.value(.clipboardMaxItems, d.clipboardMaxItems)
        clipboardIgnoreConcealed = c.value(.clipboardIgnoreConcealed, d.clipboardIgnoreConcealed)
        clipboardPasteOnClick = c.value(.clipboardPasteOnClick, d.clipboardPasteOnClick)
        downloadsCount = c.value(.downloadsCount, d.downloadsCount)
        calendarDaysAhead = c.value(.calendarDaysAhead, d.calendarDaysAhead)
        currencyFrom = c.value(.currencyFrom, d.currencyFrom)
        currencyTo = c.value(.currencyTo, d.currencyTo)
        currencyFavorites = c.value(.currencyFavorites, d.currencyFavorites)
        screenshotsCount = c.value(.screenshotsCount, d.screenshotsCount)
        tileSurface = c.value(.tileSurface, d.tileSurface)
        showAddWidgetTile = c.value(.showAddWidgetTile, d.showAddWidgetTile)
        // v1.3: files written by v1.2 have no theme; carry their tile surface over.
        var fallback = HarborThemeID.darkGlass
        if tileSurface == .glass { fallback = .smokedGlass }
        if tileSurface == .colorful { fallback = .colorful }
        theme = c.value(.theme, fallback)
        githubLogin = c.value(.githubLogin, d.githubLogin)
        githubTokenStored = c.value(.githubTokenStored, d.githubTokenStored)
        githubBaseURL = c.value(.githubBaseURL, d.githubBaseURL)
        githubGreen = c.value(.githubGreen, d.githubGreen)
    }
}

extension DockConfig {
    /// v1.3: a dock that matches the theme takes the theme's dock radius (22 pt on Dark Glass).
    func effectiveCornerRadius(_ theme: HarborThemeID) -> CGFloat {
        background == .theme ? HarborTheme.dockCornerRadius(theme) : CGFloat(cornerRadius)
    }
}

// MARK: - System Dock presets (the real macOS Dock)

enum PresetTileKind: String, Codable {
    case app, spacer, smallSpacer, other
}

struct PresetTile: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: PresetTileKind = .app
    var label = ""
    var path = ""
    /// The original tile dictionary from com.apple.dock, as a binary plist.
    var raw: Data? = nil
}

struct SystemDockPreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "Preset"
    var symbol = "dock.rectangle"
    var tiles: [PresetTile] = []
    /// Right-hand side of the Dock (folders, stacks), as a binary plist array.
    var others: Data? = nil
    var includeOthers = true
    // Optional Dock settings applied with the preset.
    var applySettings = false
    var autohide = false
    var tileSize: Double = 48
    var magnification = false
    var orientation = "bottom"
    var showRecents = false
    // Extras
    var launchApps: [String] = []
    var wallpaperPath = ""
    var harborProfileID: UUID? = nil
    var createdAt = Date()

    init() {}

    enum CodingKeys: String, CodingKey {
        case id, name, symbol, tiles, others, includeOthers, applySettings, autohide, tileSize, magnification
        case orientation, showRecents, launchApps, wallpaperPath, harborProfileID, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SystemDockPreset()
        id = c.value(.id, d.id)
        name = c.value(.name, d.name)
        symbol = c.value(.symbol, d.symbol)
        tiles = c.value(.tiles, d.tiles)
        others = c.value(.others, d.others)
        includeOthers = c.value(.includeOthers, d.includeOthers)
        applySettings = c.value(.applySettings, d.applySettings)
        autohide = c.value(.autohide, d.autohide)
        tileSize = c.value(.tileSize, d.tileSize)
        magnification = c.value(.magnification, d.magnification)
        orientation = c.value(.orientation, d.orientation)
        showRecents = c.value(.showRecents, d.showRecents)
        launchApps = c.value(.launchApps, d.launchApps)
        wallpaperPath = c.value(.wallpaperPath, d.wallpaperPath)
        harborProfileID = c.value(.harborProfileID, d.harborProfileID)
        createdAt = c.value(.createdAt, d.createdAt)
    }
}

// MARK: - Automation rules

enum RuleTrigger: String, Codable, CaseIterable, Identifiable {
    case appLaunched, appActivated, externalDisplayConnected, externalDisplayDisconnected, time
    var id: String { rawValue }
    var title: String {
        switch self {
        case .appLaunched: return "When an app launches"
        case .appActivated: return "When an app comes to the front"
        case .externalDisplayConnected: return "When an external display connects"
        case .externalDisplayDisconnected: return "When the last external display disconnects"
        case .time: return "At a time of day"
        }
    }
}

struct AutomationRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var enabled = true
    var trigger: RuleTrigger = .appLaunched
    var appBundleID = ""
    var appName = ""
    var hour = 9
    var minute = 0
    /// 1 = Sunday ... 7 = Saturday (Calendar weekday numbers).
    var weekdays: [Int] = [2, 3, 4, 5, 6]
    var presetID: UUID? = nil
    var profileID: UUID? = nil
}

// MARK: - Whole persisted state

/// v1.14: a widget that was pulled out of a dock and left on the desktop.
struct FloatingWidget: Codable, Identifiable, Equatable {
    var id = UUID()
    var item: DockItem
    /// The dock it came from, whose colours it keeps.
    var dockID: UUID
    var displayID: String
    /// Its middle, from the top left of the display.
    var x: Double
    var y: Double
    /// Its whole panel instead of the small widget.
    var expanded = false
    /// In front of other windows instead of on the desktop.
    var above = false
}

struct HarborState: Codable, Equatable {
    var settings = AppSettings()
    var docks: [DockConfig] = []
    var profiles: [DockProfile] = []
    var activeProfileID: UUID? = nil
    var presets: [SystemDockPreset] = []
    var rules: [AutomationRule] = []
    var widgets = WidgetSettings()
    var floating: [FloatingWidget] = []

    init() {}

    enum CodingKeys: String, CodingKey {
        case settings, docks, profiles, activeProfileID, presets, rules, widgets, floating
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = HarborState()
        settings = c.value(.settings, d.settings)
        docks = c.value(.docks, d.docks)
        profiles = c.value(.profiles, d.profiles)
        activeProfileID = c.value(.activeProfileID, d.activeProfileID)
        presets = c.value(.presets, d.presets)
        rules = c.value(.rules, d.rules)
        widgets = c.value(.widgets, d.widgets)
        floating = c.value(.floating, d.floating)
    }
}
