#if DEBUG
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Debug builds only: checks and pictures for the v1.8 features, run by `SnapshotRenderer`.
extension SnapshotRenderer {
    static func dockChecks(looks: Bool, live: Bool) async {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("dock-check \(ok ? "ok  " : "FAIL") \(name)")
            if !ok { failures += 1 }
        }
        if looks {
            trashChecks(check)
            colourChecks(check)
            renameChecks(check)
            await licenseChecks(check)
            windowChecks(check)
            check("keys: t, [ and right are found", KeySender.keyCode("t") == 17 && KeySender.keyCode("[") == 33 && KeySender.keyCode("right") == 124)
            SystemControls.shared.refresh(devices: true)
            print("dock-check info controls here: " + SystemControls.shared.available.map { $0.rawValue }.joined(separator: " "))
            await lookSheets()
            await lookDocks(check)
        }
        if live {
            SystemControls.shared.refresh(devices: true)
            await liveChecks(check)
            await settingsChecks(check)
            await sheets()
        }
        print("dock-check failures: \(failures)")
    }

    // MARK: Licence

    private final class MemoryLicense: LicenseStore {
        var record: LicenseRecord?
        func load() -> LicenseRecord? { record }
        func save(_ record: LicenseRecord) -> Bool { self.record = record; return true }
        func remove() { record = nil }
    }

    private final class FakeLicenses: LicenseServer {
        var valid: Bool? = true
        var freed: [String] = []
        func activate(key: String, device: String) async throws -> LicenseActivation {
            if key == "full" { return try DodoLicenseServer.activation(Data(), status: 422) }
            let product = key == "wrong-app" ? "FileCaddy · 2 Macs" : "LagoonDock · 2 Macs"
            return try DodoLicenseServer.activation(Data("{\"id\":\"lki_1\",\"product\":{\"product_id\":\"p\",\"name\":\"\(product)\"}}".utf8), status: 201)
        }
        func validate(key: String, instance: String) async throws -> Bool {
            guard let valid = valid else { throw LicenseError(text: "offline") }
            return valid
        }
        func deactivate(key: String, instance: String) async throws {
            if valid == nil { throw LicenseError(text: "offline") }
            freed.append(key)
        }
    }

    private static func licenseChecks(_ check: (String, Bool) -> Void) async {
        let server = FakeLicenses(), store = MemoryLicense()
        var today = Date()
        func center() -> LicenseCenter { LicenseCenter(server: server, store: store, testBuild: false, now: { today }) }
        let c = center()
        check("licence: locked without a key", !c.isUnlocked && c.state == .unlicensed)
        await c.activate("wrong-app")
        check("licence: another app's key is refused and freed", !c.isUnlocked && server.freed == ["wrong-app"] && store.record == nil)
        await c.activate("full")
        check("licence: a full key says so", !c.isUnlocked && c.message?.contains("all of its Macs") == true)
        await c.activate("  good-key-1234\n")
        check("licence: a good key unlocks", c.isUnlocked && c.state == .licensed(maskedKey: "••••1234") && store.record?.key == "good-key-1234")
        check("licence: it is still there after a restart", center().isUnlocked)
        server.valid = nil
        today = today.addingTimeInterval(59 * 86_400)
        await c.refreshIfDue()
        check("licence: works offline for 30 days after a check is due", c.isUnlocked && center().isUnlocked)
        await c.deactivate()
        check("licence: deactivating offline keeps the licence", c.isUnlocked && store.record != nil)
        today = today.addingTimeInterval(2 * 86_400)
        await c.refreshIfDue()
        check("licence: then it locks", !c.isUnlocked)
        server.valid = true
        await c.refreshIfDue()
        check("licence: and comes back once online", c.isUnlocked)
        today = today.addingTimeInterval(31 * 86_400)
        server.valid = false
        await c.refreshIfDue()
        check("licence: a refunded key locks", !c.isUnlocked && store.record == nil)
        server.valid = true
        await c.activate("good-key-1234")
        await c.deactivate()
        check("licence: deactivating frees the Mac", !c.isUnlocked && server.freed.last == "good-key-1234")
        check("licence: a test build runs without one", LicenseCenter(server: server, store: MemoryLicense(), testBuild: true).isUnlocked)
        check("licence: every plan has a test checkout", LicensePlan.all.allSatisfy { $0.checkout != nil })
    }

    // MARK: Settings from Harbor

    private static func renameChecks(_ check: (String, Bool) -> Void) {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent("rename-\(ProcessInfo.processInfo.processIdentifier)")
        let old = base.appendingPathComponent(FormerName.bundleID), new = base.appendingPathComponent(Persistence.bundleID)
        try? files.createDirectory(at: old.appendingPathComponent("icons"), withIntermediateDirectories: true)
        try? Data([1, 2, 3]).write(to: old.appendingPathComponent("icons/a.png"))
        var state = HarborStore.shared.state
        if state.docks.isEmpty { state.docks = [DockConfig()] } // the sample data can be empty here
        state.docks[0].name = "Carried over"
        state.docks[0].imagePath = old.appendingPathComponent("icons/a.png").path
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? encoder.encode(state).write(to: old.appendingPathComponent("state.json"))
        check("rename: files are copied", FormerName.copyFiles(from: old, to: new))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let copy = (try? Data(contentsOf: new.appendingPathComponent("state.json"))).flatMap { try? decoder.decode(HarborState.self, from: $0) }
        check("rename: docks come along", copy?.docks.count == state.docks.count && copy?.docks.first?.name == "Carried over")
        let picture = copy?.docks.first?.imagePath ?? ""
        check("rename: pictures point at the new folder", picture == new.appendingPathComponent("icons/a.png").path && files.fileExists(atPath: picture))
        check("rename: Harbor's own files stay", files.fileExists(atPath: old.appendingPathComponent("state.json").path))
        try? files.removeItem(at: base)
    }

    // MARK: Trash

    /// A record the way Finder writes it.
    private static func record(_ file: String, _ code: String, _ value: String) -> Data {
        func number(_ n: Int) -> Data { Data([UInt8(n >> 24 & 255), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)]) }
        func text(_ s: String) -> Data { Data(s.utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 255)] }) }
        return number(file.utf16.count) + text(file) + Data(code.utf8) + Data("ustr".utf8) + number(value.utf16.count) + text(value)
    }

    private static func trashChecks(_ check: (String, Bool) -> Void) {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent("harbor-trash-\(ProcessInfo.processInfo.processIdentifier)")
        let bin = base.appendingPathComponent("bin", isDirectory: true)
        let home = base.appendingPathComponent("home", isDirectory: true)
        try? files.createDirectory(at: bin, withIntermediateDirectories: true)
        try? files.createDirectory(at: home, withIntermediateDirectories: true)
        setenv("HARBOR_TRASH_DIR", bin.path, 1)
        let store = TrashStore.shared
        store.checkFull()
        check("trash: an empty folder reads as empty", !store.isFull)
        try? Data("one".utf8).write(to: bin.appendingPathComponent("Plan 2.txt"))
        try? Data("two".utf8).write(to: bin.appendingPathComponent("Loose.txt"))
        let folder = String(home.path.dropFirst()) + "/"
        var ds = Data(repeating: 0, count: 40)
        ds += record("Plan 2.txt", "ptbL", folder) + record("Plan 2.txt", "ptbN", "Plan.txt") + Data(repeating: 0, count: 9)
        ds += record("Größe.txt", "ptbL", "Users/me/Desktop/")
        try? ds.write(to: bin.appendingPathComponent(".DS_Store"))
        let parsed = TrashRecords.parse(ds)
        check("trash: reads Finder's records", parsed.count == 2 && parsed["Plan 2.txt"]?.name == "Plan.txt" && parsed["Größe.txt"]?.folder == "Users/me/Desktop/")
        store.checkFull()
        check("trash: a full folder reads as full", store.isFull)
        store.reload()
        check("trash: lists both files", store.entries.count == 2)
        try? Data("in the way".utf8).write(to: home.appendingPathComponent("Plan.txt"))
        let entry = store.entries.first { $0.url.lastPathComponent == "Plan 2.txt" }
        let back = entry.flatMap { store.putBack($0) }
        check("trash: puts back without overwriting", back?.lastPathComponent == "Plan 2.txt" && files.fileExists(atPath: home.appendingPathComponent("Plan 2.txt").path)
              && (try? String(contentsOf: home.appendingPathComponent("Plan.txt"), encoding: .utf8)) == "in the way")
        check("trash: no Put Back when the place is unknown", store.entries.count == 1 && store.entries.first?.origin == nil)
        try? files.removeItem(at: bin.appendingPathComponent("Loose.txt"))
        store.checkFull()
        check("trash: empty again, .DS_Store doesn't count", !store.isFull)

        // What this Mac's own Trash does (information only: it depends on the runner's permissions).
        unsetenv("HARBOR_TRASH_DIR")
        let real = home.appendingPathComponent("LagoonDock sample.txt")
        try? Data("x".utf8).write(to: real)
        let failed = store.add([real])
        store.reload()
        let found = store.entries.first { $0.url.lastPathComponent.hasPrefix("LagoonDock sample") }
        print("dock-check info real trash: failed \(failed), denied \(store.denied), full \(store.isFull), origin known \(found?.origin != nil)")
        if let found = found {
            let returned = store.putBack(found)
            print("dock-check info real trash: put back \(returned != nil)")
        }
        try? files.removeItem(at: base)
    }

    // MARK: Colours

    private static func colourChecks(_ check: (String, Bool) -> Void) {
        func worst(_ p: Palette) -> Double {
            let colors = [RGB(hex: p.tile), RGB(hex: p.tile2)]
            let text = RGB.prefersDarkText(colors) ? RGB.ink : RGB.white
            return colors.map { RGB.contrast($0, text) }.min() ?? 0
        }
        check("colours: text is readable on every palette's panels", Palette.all.allSatisfy { palette in
            var dock = DockConfig()
            palette.apply(to: &dock)
            let skin = dock.panelSkin(.clearGlass)
            return skin.hex.map { RGB.contrast(RGB(hex: $0), skin.theme.isLight ? .ink : .white) >= 7.5 } ?? false
        })
        check("colours: text is readable on every palette", Palette.all.allSatisfy { worst($0) >= 4.5 })
        var ok = true
        for h in stride(from: 0.0, to: 1.0, by: 0.05) {
            for s in [0.0, 0.3, 0.7, 1.0] {
                for v in [0.05, 0.4, 0.75, 1.0] {
                    let made = PaletteMaker.palettes(RGB.hsb(h, s, v), RGB.hsb(h + 0.4, s, v))
                    if made.count != 4 || made.contains(where: { worst($0) < 4.5 }) { ok = false }
                }
            }
        }
        check("colours: text is readable on palettes from any picture", ok)
        if let image = picture() {
            let main = PaletteMaker.mainColors(image)
            print("dock-check info picture colours: " + main.map { $0.hex }.joined(separator: " "))
            check("colours: finds the orange and the blue", main.count == 2 && main.contains { $0.hsb.h < 0.12 } && main.contains { $0.hsb.h > 0.55 && $0.hsb.h < 0.7 })
        }
        print("dock-check info wallpaper readable: \(PaletteMaker.wallpaper(for: NSScreen.main) != nil)")

        toneChecks(check)

        var dock = DockConfig()
        dock.tone = Look.named("Coral").tone
        dock.shape = .islands
        dock.items = [.app(url: URL(fileURLWithPath: "/System/Applications/Calculator.app")), DockItem(kind: .separator), .widget(.clock)]
        DockSetup.all[0].apply(to: &dock)
        DockSetup.all[1].apply(to: &dock)
        let widgets = dock.items.filter { $0.kind == .widget }.map { $0.widget }
        check("setups: swap the widgets and keep the apps", dock.items.first?.kind == .app && widgets == DockSetup.all[1].widgets.map { $0.0 }
              && dock.items.filter { $0.kind == .separator }.count == 1)
        var themed = DockConfig()
        Look.named("Coral").apply(to: &themed)
        themed.shape = .islands
        let worn = themed
        themed.wearTheme()
        check("theme: replaces a look's colours and keeps the shape", themed.background == .theme && themed.plate.mode == .theme && themed.shape == .islands)
        themed.takeLook(from: worn)
        check("theme: undo brings the look back", themed == worn)
        let list = GitHubSnapshot.fullSample
        check("github: lists everything, not the first five", list.groups(.all, search: "").map { $0.items.count } == [4, 12, 6])
        check("github: filters to failing checks", !list.groups(.failing, search: "").isEmpty && list.groups(.failing, search: "").allSatisfy { $0.items.allSatisfy { $0.ci == "failure" } })
        check("github: search finds a number", list.groups(.all, search: "#175").flatMap { $0.items }.map { $0.number } == [175])
        check("styles: none are offered where they do nothing", WidgetKind.clock.styleOptions(for: .wide).isEmpty && WidgetKind.weather.styleOptions(for: .small).isEmpty
              && WidgetKind.calendar.styleOptions(for: .small).count == 2 && WidgetKind.calendar.styleInUse("month", size: .small) == "next")
        check("styles: thirty widgets have a choice, each with its own names", WidgetKind.allCases.filter { !$0.styleOptions.isEmpty }.count == 30
              && WidgetKind.allCases.allSatisfy { Set($0.styleOptions.map { $0.id }).count == $0.styleOptions.count })
        var coral = worn
        check("light and dark: docks from before stay as they are", coral.resolved(dark: true) == coral && coral.resolved(dark: false) == coral)
        coral.light = .automatic
        let day = coral.resolved(dark: false), night = coral.resolved(dark: true)
        check("light and dark: Coral follows the Mac", day.tintHex == worn.tintHex && night.tintHex != worn.tintHex
              && day.lightBackdrop == true && night.lightBackdrop == false)
        GlassLook.all[0].apply(to: &coral)
        check("glass: clear follows the Mac too", coral.resolved(dark: false).glassIsLight && !coral.resolved(dark: true).glassIsLight)
        Look.named("Lagoon").apply(to: &coral)
        check("glass: a look takes over again", coral.background == .tinted && Look.named("Lagoon").isUsed(by: coral) && coral.tone?.mode == .matched)
        GlassLook.all[1].apply(to: &dock)
        dock.bigWindows = .shrinkWindow
        dock.imagePath = "/a.jpg"
        let copy = (try? JSONEncoder().encode(dock)).flatMap { try? JSONDecoder().decode(DockConfig.self, from: $0) }
        check("settings: new fields survive saving", copy == dock)
    }

    /// Text and accents, on every look, palette and a spread of hand-picked colours, in every mode.
    private static func toneChecks(_ check: (String, Bool) -> Void) {
        func readable(_ tone: DockTone, _ surface: [String]) -> Bool {
            let on = surface.map { RGB(hex: $0) }
            let c = ToneColors(tone, on: on)
            func worst(_ x: RGB) -> Double { on.map { RGB.contrast(x, $0) }.min() ?? 0 }
            return worst(c.ink) >= 7 - 0.01 && [c.soft, c.faint, c.accent, c.warn, c.danger].allSatisfy { worst($0) >= 4.49 }
                && RGB.contrast(c.accent, c.onAccent) >= 4.49
        }
        for look in Look.all where !readable(look.tone, [look.tile]) { print("dock-check info hard to read: \(look.name)") }
        check("looks: twenty-six, with text and accents that can be read", Look.all.count == 26 && Set(Look.all.map { $0.name }).count == 26 && Look.all.allSatisfy { readable($0.tone, [$0.tile]) })
        for look in Look.all {
            guard let other = look.opposite, other.isDark != look.isDark, readable(other.tone, [other.tile]) else {
                check("looks: \(look.name) has another side that can be read", false)
                continue
            }
        }
        // The looks that change by themselves, in every state they can be in.
        var live = LiveNow()
        var states: [(String, Look)] = []
        for sky in SkyKind.allCases {
            for day in [true, false] {
                live.sky = sky
                live.day = day
                if let look = live.worn(Look.named("Weatherglass"), light: .designed) {
                    check("weatherglass: \(sky.rawValue) \(day ? "day" : "night") is \(day ? "light" : "dark")", look.isDark != day)
                    states.append((sky.rawValue, look))
                }
            }
        }
        for h in stride(from: 0.0, to: 1.0, by: 0.1) {
            for s in [0.0, 0.4, 1.0] {
                live.album = [RGB.hsb(h, s, 0.7), RGB.hsb(h + 0.35, s, 0.9)]
                for light in [DockLight.designed, .light] {
                    if let look = live.worn(Look.named("Record Sleeve"), light: light) {
                        if look.isDark == (light == .light) { print("dock-check info sleeve side: \(h) \(s) \(look.dock) \(look.dock2)") }
                        states.append(("album", look))
                    }
                }
            }
        }
        check("live looks: ten skies and sixty album covers can be read", states.count == 70 && states.allSatisfy { readable($0.1.tone, [$0.1.tile]) })
        var glass = DockConfig()
        Look.named("Weatherglass").apply(to: &glass)
        check("live looks: what is saved stays", glass.resolved(dark: false) != glass && glass.wornLook?.name == "Weatherglass")
        check("styles: the look suggests, a choice wins", WidgetKind.clock.styleInUse("", size: .medium, look: "Terminal") == "digital"
              && WidgetKind.clock.styleInUse("flip", size: .medium, look: "Terminal") == "flip" && WidgetKind.clock.styleInUse("", size: .medium) == "analog")
        for p in Palette.all where !readable(p.tone, [p.tile, p.tile2]) { print("dock-check info hard to read: \(p.name)") }
        check("looks: text and accents can be read on every palette", Palette.all.allSatisfy { readable($0.tone, [$0.tile, $0.tile2]) })
        var bad = 0
        for h in stride(from: 0.0, to: 1.0, by: 0.05) {
            for s in [0.0, 0.3, 0.7, 1.0] {
                for v in [0.05, 0.3, 0.5, 0.7, 0.85, 1.0] {
                    let hex = RGB.hsb(h, s, v).hex
                    let on = RGB(hex: hex)
                    let c = ToneColors(.derived(from: [on]), on: [on])
                    // A mid-tone can't give 7:1 to anything, so hand-picked colours are held to 4.5.
                    if [c.ink, c.soft, c.accent, c.warn, c.danger].contains(where: { RGB.contrast($0, on) < 4.49 }) { bad += 1 }
                }
            }
        }
        check("looks: text and accents can be read on hand-picked tiles (\(bad) bad)", bad == 0)
        // Agents has its spider, made of pixels.
        check("looks: every widget has a drawing that parses", WidgetKind.allCases.filter { $0 != .agents }.allSatisfy { kind in
            let lines = (WidgetArtData.all[kind] ?? "").split(separator: "\n").count
            return lines > 0 && ArtLibrary.shapes(kind).count == lines
        } && SkyArtData.all.allSatisfy { ArtLibrary.sky($0.key).count == $0.value.split(separator: "\n").count })

        let words = [(0, 1, "twelve o'clock"), (9, 14, "quarter past nine"), (11, 58, "twelve o'clock"), (12, 35, "twenty-five to one"), (23, 30, "half past eleven")]
        check("clock: the time in words", words.allSatisfy { ClockWords.lines(hour: $0.0, minute: $0.1).joined(separator: " ") == $0.2 })

        // Islands: surfaces that don't touch and hold every item.
        var dock = DockConfig()
        dock.shape = .islands
        dock.magnification = false
        dock.items = [.app(url: URL(fileURLWithPath: "/System/Applications/Calculator.app")), .app(url: URL(fileURLWithPath: "/System/Applications/Notes.app")),
                      .widget(.clock), .widget(.weather), DockItem(kind: .separator), .widget(.battery)]
        let items = dock.items.map { DisplayItem(id: $0.id.uuidString, item: $0, isRunningExtra: false, isPlaceholder: false) }
        for edge in [DockEdge.bottom, .left] {
            dock.edge = edge
            let m = DockMetrics.compute(config: dock, items: items)
            let rects = m.islandRects
            let gaps = zip(rects, rects.dropFirst()).map { edge == .left ? $1.minY - $0.maxY : $1.minX - $0.maxX }
            check("islands \(edge.rawValue): three, 10 pt apart, inside the band", rects.count == 3 && gaps.allSatisfy { abs($0 - 10) < 0.01 }
                  && rects.allSatisfy { m.bandRect.insetBy(dx: -0.01, dy: -0.01).contains($0) })
        }
        dock.shape = .bar
        check("islands: a bar has none", DockMetrics.compute(config: dock, items: items).islandRects.isEmpty)
    }

    /// Two thirds orange, one third blue.
    private static func picture() -> CGImage? {
        let image = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { rect in
            NSColor(srgbRed: 0.93, green: 0.45, blue: 0.12, alpha: 1).setFill()
            rect.fill()
            NSColor(srgbRed: 0.12, green: 0.32, blue: 0.85, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 300, height: 66).fill()
            return true
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    // MARK: Big windows

    private static func windowChecks(_ check: (String, Bool) -> Void) {
        let area = CGRect(x: 0, y: 25, width: 1440, height: 875)
        check("windows: a filled window counts, a half one doesn't",
              BigWindows.fills(CGRect(x: 8, y: 33, width: 1424, height: 859), area) && !BigWindows.fills(CGRect(x: 0, y: 25, width: 720, height: 875), area))
        let bottom = BigWindows.fitted(area, band: CGRect(x: 400, y: 830, width: 600, height: 66), side: .bottom)
        let left = BigWindows.fitted(area, band: CGRect(x: 4, y: 200, width: 66, height: 500), side: .left)
        check("windows: end 6 pt before the dock", bottom == CGRect(x: 0, y: 25, width: 1440, height: 799) && left == CGRect(x: 76, y: 25, width: 1364, height: 875))
        check("windows: one that already fits is left alone", BigWindows.fitted(CGRect(x: 0, y: 25, width: 1440, height: 700), band: CGRect(x: 400, y: 830, width: 600, height: 66), side: .bottom) == nil)
    }

    // MARK: A real dock

    private static func liveChecks(_ check: (String, Bool) -> Void) async {
        let store = HarborStore.shared
        guard let screen = NSScreen.screens.first else { return }
        store.state.settings.widgetHoverPanels = true
        let backdrop = makeBackdrop(screen)
        let apps = ["Calculator", "Notes", "Music", "Maps", "Mail"].map { URL(fileURLWithPath: "/System/Applications/\($0).app") }
        let sample = [("Budget 2026", "Notes"), ("Trip photos", "Maps")].map { title, app -> MinimizedWindows.Entry in
            var item = DockItem(kind: .window)
            item.path = "/System/Applications/\(app).app"
            item.title = title
            return MinimizedWindows.Entry(pid: 0, title: title, frame: .zero,
                                          display: DisplayItem(id: "window-\(title)", item: item, isRunningExtra: true, isPlaceholder: false))
        }
        let looks: [(String, DockEdge, HarborThemeID, (inout DockConfig) -> Void)] = [
            ("theme", .bottom, .darkGlass, { _ in }),
            ("deepsea", .bottom, .darkGlass, { Palette.named("Deep Sea").apply(to: &$0) }),
            ("peach", .bottom, .clearGlass, { Palette.named("Peach").apply(to: &$0) }),
            ("picture", .bottom, .darkGlass, { config in
                config.background = .image
                config.imagePath = picturePath()
                config.plate.mode = .image
                config.plate.image = picturePath()
            }),
            ("left", .left, .frostedBlue, { Palette.named("Lilac").apply(to: &$0) })
        ]
        for (name, edge, theme, style) in looks {
            store.state.widgets.theme = theme
            store.state.settings.toolbarOpen = false
            var dock = DockConfig()
            dock.name = "Checks"
            dock.edge = edge
            dock.alignment = .center
            dock.tileSize = 52
            dock.magnification = false
            dock.showRunningApps = true
            dock.runningAppsFolder = true
            dock.showMinimized = true
            var group = DockItem(kind: .group)
            group.title = "Studio"
            group.children = apps.map { DockItem.app(url: $0) }
            var folder = DockItem(kind: .folder)
            folder.path = "/System/Library/Desktop Pictures"
            dock.items = [.app(url: apps[0]), group, folder, .widget(.clock), .widget(.weather), .widget(.battery), DockItem(kind: .trash), DockItem(kind: .toolbar)]
            style(&dock)
            store.state.docks = [dock]
            let away = NSPoint(x: screen.frame.midX + (edge == .left ? 500 : 0), y: screen.frame.maxY - 60)
            DockManager.debugMouse = away
            await wait(1.2)
            MinimizedWindows.shared.debugSet(sample)
            await wait(0.6)
            guard let controller = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID) else {
                check("\(name): dock exists", false)
                continue
            }
            func display(_ kind: DockItemKind) -> DisplayItem? { controller.model.items.first { $0.item.kind == kind } }
            await shootScreen("dock-\(name)")
            store.state.settings.toolbarOpen = true
            await wait(0.8)
            let band = controller.bandOnScreen
            if let strip = controller.debugStrip {
                check("\(name): toolbar is on the display and clear of the dock", screen.frame.contains(strip) && !strip.intersects(band))
            } else {
                check("\(name): toolbar opens", false)
            }
            check("\(name): toolbar has an app to give commands to", RunningAppsMonitor.shared.workingApp != nil)
            await shootScreen("dock-\(name)-toolbar")
            store.state.settings.toolbarOpen = false
            await wait(0.4)
            check("\(name): toolbar closes", controller.debugStrip == nil)
            guard name == "theme" || name == "peach" else { continue }

            for kind in [DockItemKind.openApps, .folder, .group] {
                guard let tile = display(kind) else {
                    check("\(name): \(kind.rawValue) is in the dock", false)
                    continue
                }
                DockActions.primaryClick(tile, controller: controller)
                await wait(1.1)
                check("\(name): \(kind.rawValue) opens", DockFlyout.shared.isShowing(tile.id, for: controller))
                await shootScreen("dock-\(name)-\(kind.rawValue)")
                PopoverController.shared.close()
                await wait(1)
            }
            if let tile = display(.group) {
                let r = controller.screenRect(forItem: tile.id) ?? .zero
                DockManager.debugMouse = NSPoint(x: r.midX, y: r.midY)
                DockActions.springOpen(tile, controller: controller)
                await wait(0.8)
                check("\(name): a held file opens the group", DockFlyout.shared.isShowing(tile.id, for: controller) && !DockFlyout.shared.pinned)
                DockManager.debugMouse = away
                await wait(1.4)
                check("\(name): it closes when the file leaves", !DockFlyout.shared.isOpen)
                let extra = URL(fileURLWithPath: "/System/Applications/Chess.app")
                DockActions.drop([extra], onGroup: tile, dockID: dock.id, controller: controller)
                check("\(name): an app dropped on a group joins it", store.state.docks[0].items[1].children.count == 6)
                DockActions.drop([URL(fileURLWithPath: "/tmp/Quarterly report.pdf")], onGroup: tile, dockID: dock.id, controller: controller)
                await wait(1.1)
                await shootScreen("dock-\(name)-openwith")
                PopoverController.shared.close()
                await wait(1)
            }
            if name == "theme" {
                await trashPicture(controller, display(.trash))
                await bigWindowCheck(check, controller, dock.id, screen)
            }
        }
        MinimizedWindows.shared.debugSet([])
        backdrop.orderOut(nil)
        store.state.settings.widgetHoverPanels = false
        store.state.docks = []
        DockManager.debugMouse = nil
    }

    private static func trashPicture(_ controller: DockController, _ tile: DisplayItem?) async {
        guard let tile = tile else { return }
        let bin = FileManager.default.temporaryDirectory.appendingPathComponent("harbor-bin", isDirectory: true)
        try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        var ds = Data(repeating: 0, count: 16)
        for name in ["Invoice March.pdf", "Old logo.png", "Meeting notes.txt"] {
            try? Data(name.utf8).write(to: bin.appendingPathComponent(name))
            if name != "Old logo.png" { ds += record(name, "ptbL", String(NSHomeDirectory().dropFirst()) + "/Desktop/") }
        }
        try? ds.write(to: bin.appendingPathComponent(".DS_Store"))
        setenv("HARBOR_TRASH_DIR", bin.path, 1)
        DockActions.primaryClick(tile, controller: controller)
        await wait(1.2)
        await shootScreen("dock-theme-trash")
        PopoverController.shared.close()
        unsetenv("HARBOR_TRASH_DIR")
        await wait(1)
    }

    private static func bigWindowCheck(_ check: (String, Bool) -> Void, _ controller: DockController, _ id: UUID, _ screen: NSScreen) async {
        BigWindows.includeOwn = true
        HarborStore.shared.updateDock(id) { $0.bigWindows = .hideDock }
        let window = NSWindow(contentRect: screen.visibleFrame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .windowBackgroundColor
        window.setFrame(screen.visibleFrame, display: true)
        window.orderFrontRegardless()
        await wait(3)
        check("windows: the dock hides behind a filled window", controller.isHidden)
        let r = controller.bandOnScreen
        let old = DockManager.debugMouse
        DockManager.debugMouse = NSPoint(x: r.midX, y: screen.frame.minY + 1)
        await wait(0.8)
        check("windows: it comes back for the pointer", !controller.isHidden)
        DockManager.debugMouse = old
        await wait(1.5)
        window.orderOut(nil)
        await wait(2.2)
        check("windows: it stays once the window is gone", !controller.isHidden)
        HarborStore.shared.updateDock(id) { $0.bigWindows = .shrinkWindow }
        print("dock-check info can resize windows here: \(WindowAX.isTrusted)")
        BigWindows.includeOwn = false
    }

    private static func picturePath() -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("harbor-picture.tiff")
        if !FileManager.default.fileExists(atPath: url.path) {
            let image = NSImage(size: NSSize(width: 1200, height: 500), flipped: false) { rect in
                NSGradient(colors: [NSColor(srgbRed: 0.98, green: 0.62, blue: 0.35, alpha: 1), NSColor(srgbRed: 0.75, green: 0.25, blue: 0.45, alpha: 1),
                                    NSColor(srgbRed: 0.15, green: 0.2, blue: 0.5, alpha: 1)])?.draw(in: rect, angle: -35)
                NSColor(white: 1, alpha: 0.18).setFill()
                for i in 0..<9 { NSBezierPath(ovalIn: NSRect(x: CGFloat(i) * 140, y: CGFloat(i % 3) * 120, width: 160, height: 160)).fill() }
                return true
            }
            try? image.tiffRepresentation?.write(to: url)
        }
        return url.path
    }

    // MARK: Looks

    /// Every widget on every look, then the other colour modes and the settings page.
    private static func lookSheets() async {
        func config(_ look: Look, _ mode: AccentMode = .matched) -> DockConfig {
            var c = DockConfig()
            look.apply(to: &c)
            c.tone?.mode = mode
            return c
        }
        for look in Look.all {
            let name = look.name.lowercased().replacingOccurrences(of: " ", with: "")
            await shoot("look-\(name)", PlateSheet(config: config(look)), look: nil)
            await shoot("lookwide-\(name)", PlateSheet(config: config(look), wide: true), look: nil)
            if let other = look.opposite { await shoot("other-\(name)", PlateSheet(config: config(other)), look: nil) }
        }
        for name in ["Kelp", "Coral"] {
            for mode in [AccentMode.vivid, .single] {
                await shoot("mode-\(name.lowercased())-\(mode.rawValue)", PlateSheet(config: config(Look.named(name), mode)), look: nil)
            }
        }
        for (name, filter) in [("all", GitHubFilter.all), ("failing", .failing)] {
            await shoot("github-list-\(name)", GitHubListSheet(filter: filter), look: nil)
        }
        await shoot("looks-page", LookSheet().frame(width: 700, height: 3500), look: nil)
        for name in ["Lagoon", "Coral", "Obsidian", "Quarry"] {
            await shoot("styles-\(name.lowercased())", StyleSheet(config: config(Look.named(name))), look: nil)
        }
    }

    /// The looks and shapes on a real dock, trying one on, and a panel growing from islands.
    private static func lookDocks(_ check: (String, Bool) -> Void) async {
        let store = HarborStore.shared
        guard let screen = NSScreen.screens.first else { return }
        for window in NSApp.windows where window.styleMask.contains(.titled) { window.orderOut(nil) }
        store.state.settings.widgetHoverPanels = true
        store.state.widgets.theme = .darkGlass
        let backdrop = makeBackdrop(screen)
        var dock = DockConfig()
        dock.name = "Looks"
        dock.edge = .bottom
        dock.alignment = .center
        dock.tileSize = 56
        dock.magnification = false
        let app = { (name: String) in DockItem.app(url: URL(fileURLWithPath: "/System/Applications/\(name).app")) }
        func widget(_ kind: WidgetKind, _ size: WidgetSize = .small) -> DockItem {
            var item = DockItem.widget(kind)
            item.widgetSize = size
            return item
        }
        dock.items = [app("Notes"), app("Music"), widget(.clock, .medium), widget(.weather, .medium), widget(.calendar), DockItem(kind: .separator),
                      widget(.pomodoro, .medium), widget(.battery), widget(.notes), widget(.moonPhase), widget(.water)]
        let away = NSPoint(x: screen.frame.midX, y: screen.frame.maxY - 60)
        DockManager.debugMouse = away
        for look in Look.all {
            look.apply(to: &dock)
            for shape in DockShape.allCases where shape == .bar || ["Lagoon", "Shell"].contains(look.name) {
                dock.shape = shape
                store.state.docks = [dock]
                await wait(0.9)
                await shootScreen("live-\(look.name.lowercased().replacingOccurrences(of: " ", with: ""))-\(shape.rawValue)")
                guard look.name == "Lagoon", let controller = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID) else { continue }
                let r = controller.screenRect(forItem: dock.items[3].id.uuidString) ?? .zero
                DockManager.debugMouse = NSPoint(x: r.midX, y: r.midY)
                await wait(1.8)
                check("\(shape.rawValue): a panel opens", DockFlyout.shared.isOpen)
                await shootScreen("live-lagoon-\(shape.rawValue)-panel")
                DockManager.debugMouse = away
                await wait(1)
            }
        }
        dock.shape = .bar
        LiveLooks.shared.frozen = true
        let before = LiveNow.current
        Look.named("Weatherglass").apply(to: &dock)
        store.state.docks = [dock]
        for sky in SkyKind.allCases {
            for day in [true, false] {
                var next = LiveNow()
                next.sky = sky
                next.day = day
                LiveLooks.shared.show(next)
                await wait(0.7)
                await shootScreen("live-sky-\(sky.rawValue)-\(day ? "day" : "night")")
            }
        }
        Look.named("Record Sleeve").apply(to: &dock)
        store.state.docks = [dock]
        for (name, a, b) in [("blue", "#1C5FA8", "#F2A33A"), ("green", "#2F7D4A", "#D9C26A"), ("grey", "#8A8A8A", "#3A3A3A")] {
            var next = LiveNow()
            next.album = [RGB(hex: a), RGB(hex: b)]
            LiveLooks.shared.show(next)
            await wait(0.7)
            await shootScreen("live-album-\(name)")
        }
        if let controller = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID) {
            check("record sleeve: the dock takes the album's colours", controller.model.config.tintHex != Look.named("Record Sleeve").dock && store.state.docks[0] == dock)
        }
        LiveLooks.shared.show(before)
        Look.named("Boat Deck").apply(to: &dock)
        dock.edge = .left
        store.state.docks = [dock]
        await wait(0.9)
        await shootScreen("live-boatdeck-left")
        dock.edge = .bottom
        store.state.docks = [dock]
        await wait(0.9)
        if let controller = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID) {
            let r = controller.screenRect(forItem: dock.items[3].id.uuidString) ?? .zero
            DockManager.debugMouse = NSPoint(x: r.midX, y: r.midY)
            await wait(1.8)
            check("boat deck: a panel opens", DockFlyout.shared.isOpen)
            await shootScreen("live-boatdeck-panel")
            DockManager.debugMouse = away
            await wait(1)
        }
        Look.named("Lagoon").apply(to: &dock)
        store.state.docks = [dock]
        await wait(0.6)
        if let controller = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID) {
            var worn = dock
            Look.named("Coral").apply(to: &worn)
            DockManager.shared.tryOn(worn)
            await wait(0.5)
            check("try on: the dock wears it, nothing is saved", controller.model.config.tintHex == Look.named("Coral").dock && store.state.docks[0] == dock)
            DockManager.shared.tryOn(nil)
            await wait(0.5)
            check("try on: it comes off again", controller.model.config == dock)
        } else {
            check("try on: dock exists", false)
        }
        await pullChecks(check, dock, screen, backdrop)
        await petChecks(check, dock, screen)
        await glassDocks(check, dock, screen, backdrop)
        // Moving light: two pictures a moment apart differ, and nothing moves once it is switched off.
        guard let first = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID)?.screenRect(forItem: dock.items[0].id.uuidString)
        else { return check("moving light: dock exists", false) }
        // The strip of dock between the first icon and the top edge, from the top left of the display.
        let strip = CGRect(x: first.minX, y: screen.frame.maxY - first.maxY - 6, width: 300, height: 5)
        func surface(_ name: String) async -> Data? {
            await shootScreen(name)
            return pixels(name, in: strip, of: screen)
        }
        // The test Mac has Reduce Motion on, so it is told otherwise here.
        HarborMotion.debugReduced = false
        MotionBudget.shared.refresh()
        print("dock-check info moving light allowed here: \(MotionBudget.shared.allowed)")
        for (name, moves) in [("on", true), ("off", false)] {
            dock.movingLight = moves
            store.state.docks = [dock]
            await wait(0.8)
            let a = await surface("moving-\(name)-1")
            await wait(3)
            let b = await surface("moving-\(name)-2")
            check("moving light \(name)", a != nil && b != nil && (a != b) == moves)
        }
        var still = 0
        for _ in 0..<6 {
            dock.movingLight = false
            store.state.docks = [dock]
            await wait(0.4)
            dock.movingLight = true
            store.state.docks = [dock]
            await wait(1)
            let a = await surface("moving-again-1")
            await wait(1.5)
            let b = await surface("moving-again-2")
            if a == nil || a == b { still += 1 }
        }
        check("moving light: starts every time (still \(still) of 6)", still == 0)
        let film = Process()
        film.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        film.arguments = ["-x", "-V", "24", folder.appendingPathComponent("moving.mov").path]
        try? film.run()
        for name in ["Lagoon", "Northern Lights", "Monsoon", "Night Swim"] {
            Look.named(name).apply(to: &dock)
            store.state.docks = [dock]
            await wait(6)
        }
        _ = await finish(film, within: 20)
        HarborMotion.debugReduced = nil
        MotionBudget.shared.refresh()

        // Kept out of screenshots, and out of the screen capture that video calls use.
        Look.named("Lagoon").apply(to: &dock)
        store.state.docks = [dock]
        await wait(1)
        var shown: [Data?] = [], hidden: [Data?] = [], empty: [Data?] = []
        func capture(_ word: String) async -> [Data?] {
            let still = await surface("capture-\(word)-screenshot")
            await sharedScreen("capture-\(word)-sharing")
            return [still, pixels("capture-\(word)-sharing", in: strip, of: screen)]
        }
        shown = await capture("shown")
        store.state.settings.hiddenFromCapture = true
        await wait(1)
        hidden = await capture("hidden")
        store.state.settings.hiddenFromCapture = false
        store.state.docks = []
        await wait(1)
        empty = await capture("empty")
        for (i, way) in ["screenshots", "screen sharing"].enumerated() {
            if let a = shown[i], let b = hidden[i], let c = empty[i] {
                check("kept out of \(way)", a != c && b == c)
            } else {
                print("dock-check info kept out of \(way): could not be captured here")
            }
        }

        backdrop.orderOut(nil)
        store.state.settings.widgetHoverPanels = false
        store.state.docks = []
        DockManager.debugMouse = nil
    }

    /// Pulling widgets out of the dock: the water by itself, then on a real dock with real mouse events.
    private static func pullChecks(_ check: (String, Bool) -> Void, _ base: DockConfig, _ screen: NSScreen, _ backdrop: NSWindow) async {
        let bar = CGRect(x: 100, y: 700, width: 900, height: 72)
        func body() -> PullWater.Body {
            PullWater.Body(a: 400, o: -36, ta: 400, to: -36, small: CGSize(width: 55, height: 26), big: CGSize(width: 84, height: 45),
                           radius: 26, rootA: 400, rootO: -36)
        }
        for (side, band) in [(AnchorSide.bottom, bar), (.top, CGRect(x: 100, y: 8, width: 900, height: 72)),
                             (.left, CGRect(x: 8, y: 20, width: 72, height: 700)), (.right, CGRect(x: 1100, y: 20, width: 72, height: 700))] {
            let shore = WaterShore(side: side, band: band, radius: 24)
            let p = CGPoint(x: 321, y: 87)
            let back = shore.inward(shore.outward(p))
            check("water \(side): there and back is the same place", hypot(back.x - p.x, back.y - p.y) < 0.01)
            var water = PullWater(shore: shore, display: CGSize(width: 1180, height: 800))
            water.put(body())
            water.pull(to: CGPoint(x: 430, y: 40))
            for _ in 0..<40 { water.advance(1 / 60) }
            check("water \(side): a short pull holds on", water.snaps == 0 && water.body?.joined == true)
            check("water \(side): and is drawn as one piece", !water.outline().isEmpty)
            check("water \(side): and goes back", !water.release(settleAt: .zero))
            for _ in 0..<300 where !water.sunk { water.advance(1 / 60) }
            check("water \(side): and sinks in", water.sunk && water.body == nil)
            water.put(body())
            var rippled: CGFloat = 0
            for i in 0..<120 {
                water.pull(to: CGPoint(x: 430, y: min(420, CGFloat(i) * 8)))
                water.advance(1 / 60)
                if water.landings > 0 { rippled = max(rippled, water.heights.map { abs($0) }.max() ?? 0) }
            }
            check("water \(side): a long pull breaks free once", water.snaps == 1 && water.body?.joined == false)
            check("water \(side): the drops land and ripple the dock (\(water.landings), \(Int(rippled)))", water.landings >= 5 && rippled > 1.5)
            check("water \(side): and stays where it is put", water.release(settleAt: CGPoint(x: 430, y: 420)))
            var frames = 0
            while !water.calm && frames < 600 { water.advance(1 / 60); frames += 1 }
            check("water \(side): then everything comes to rest (\(frames) frames)", frames < 420)
        }
        var clock = PullWater(shore: WaterShore(side: .bottom, band: bar, radius: 24), display: CGSize(width: 1180, height: 800))
        clock.put(body())
        let began = Date()
        for i in 0..<60 { clock.pull(to: CGPoint(x: 430, y: CGFloat(i) * 8)); clock.advance(1 / 60); _ = clock.outline() }
        print("dock-check info water: \(Int(Date().timeIntervalSince(began) / 60 * 10000)) tenths of a ms a frame")

        // On a real dock.
        let store = HarborStore.shared
        let pulled = PulledWidgets.shared
        let away = DockManager.debugMouse
        HarborMotion.debugReduced = false
        defer { HarborMotion.debugReduced = nil; HarborMotion.speed = 1 }
        store.state.floating = []
        store.state.settings.waterEffect = true
        var dock = base
        // Where a wallpaper is: behind the widgets on the desktop.
        let level = backdrop.level
        backdrop.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        backdrop.orderFrontRegardless()
        defer { backdrop.level = level; backdrop.orderFrontRegardless() }
        guard let controller = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID) else { return check("pull: dock exists", false) }
        func center(_ i: Int) -> NSPoint {
            let r = controller.screenRect(forItem: dock.items[i].id.uuidString) ?? .zero
            return NSPoint(x: r.midX, y: r.midY)
        }
        func send(_ type: NSEvent.EventType, _ p: NSPoint, _ window: NSWindow) {
            guard let e = NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: p), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) else { return }
            NSApp.postEvent(e, atStart: false)
        }
        func drag(_ from: NSPoint, _ to: NSPoint, _ window: NSWindow, seconds: Double, letGo: Bool = true, press: Bool = true) async {
            if press { send(.leftMouseDown, from, window) }
            await wait(0.05)
            let n = max(4, Int(seconds * 60))
            for i in 1...n {
                let u = CGFloat(i) / CGFloat(n), t = u * u * (3 - 2 * u)
                send(.leftMouseDragged, NSPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t), window)
                await wait(1 / 60)
            }
            if letGo { send(.leftMouseUp, to, window) }
        }
        let clockAt = center(2)

        // The film: a widget out, a panel out, the widget back, and once more slowly.
        let film = Process()
        film.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        film.arguments = ["-x", "-V", "38", folder.appendingPathComponent("pull.mov").path]
        try? film.run()
        await wait(2)
        pulled.debugFrames = 0
        pulled.debugWork = 0
        let pullBegan = Date()
        await drag(clockAt, NSPoint(x: clockAt.x + 20, y: clockAt.y + 390), controller.panel, seconds: 1)
        print("dock-check info pull: \(Int(Double(pulled.debugFrames) / Date().timeIntervalSince(pullBegan))) frames a second, "
              + "\(Int(pulled.debugWork / Double(max(1, pulled.debugFrames)) * 10000)) tenths of a ms of work in each")
        await wait(2.6)
        DockManager.debugMouse = center(3)
        await wait(1.8)
        let shown = DockFlyout.shared.frame
        if let window = NSApp.windows.first(where: { $0.windowNumber == DockFlyout.shared.debugWindowNumber }) {
            let grip = NSPoint(x: shown.midX - 40, y: shown.maxY - 20)
            DockManager.debugMouse = grip
            await wait(0.1)
            await drag(grip, NSPoint(x: grip.x + 260, y: grip.y + 130), window, seconds: 1.1)
            DockManager.debugMouse = away
        }
        await wait(2.6)
        if let id = store.state.floating.first?.id, let frame = pulled.debugFrame(id),
           let window = NSApp.windows.first(where: { ($0 as? PulledPanel)?.cardID == id }) {
            await drag(NSPoint(x: frame.midX, y: frame.midY), NSPoint(x: clockAt.x, y: clockAt.y + 70), window, seconds: 0.9)
        }
        await wait(2.2)
        HarborMotion.speed = 0.3
        await drag(clockAt, NSPoint(x: clockAt.x + 20, y: clockAt.y + 390), controller.panel, seconds: 3.2)
        await wait(6)
        HarborMotion.speed = 1
        _ = await finish(film, within: 40)
        await wait(0.5)
        check("pull: the film left two on the desktop", store.state.floating.count == 2 && !pulled.isActive)
        check("pull: both can be seen (\(store.state.floating.filter { pulled.debugSeen($0.id) }.count))", store.state.floating.allSatisfy { pulled.debugSeen($0.id) })
        await shootScreen("pull-0-desktop")
        store.state.floating = []
        await wait(0.5)

        // Held halfway, for a look at the neck; then let go.
        await drag(clockAt, NSPoint(x: clockAt.x + 20, y: clockAt.y + 175), controller.panel, seconds: 0.6, letGo: false)
        await wait(0.5)
        check("pull: the mouse pulls it, still joined", pulled.isActive && pulled.debugWater?.body?.joined == true)
        await shootScreen("pull-1-neck")
        send(.leftMouseUp, NSPoint(x: clockAt.x + 20, y: clockAt.y + 175), controller.panel)
        await wait(2.5)
        check("pull: a short pull goes back", store.state.floating.isEmpty && !pulled.isActive && pulled.debugCount == 0)
        check("pull: the dock is itself again", !controller.model.flyoutJoined && controller.model.water.heights.isEmpty)

        await drag(clockAt, NSPoint(x: clockAt.x + 60, y: clockAt.y + 400), controller.panel, seconds: 0.8)
        HarborMotion.speed = 0.15
        await wait(0.25)
        await shootScreen("pull-2-drops")
        await wait(1.2)
        await shootScreen("pull-3-ripples")
        HarborMotion.speed = 1
        await wait(3)
        check("pull: it stays on the desktop", store.state.floating.count == 1 && pulled.debugCount == 1 && !pulled.isActive)
        check("pull: the dock keeps its own", store.state.docks[0] == dock)
        let first = store.state.floating.first
        if let first = first, let frame = pulled.debugFrame(first.id) {
            check("pull: near where it was let go", hypot(frame.midX - clockAt.x - 60, frame.midY - clockAt.y - 400) < 40)
            check("pull: rests behind windows", pulled.debugLevel(first.id) < 0)
            check("pull: and can be seen there", pulled.debugSeen(first.id))
            pulled.change(first.id) { $0.above = true }
            await wait(0.3)
            check("pull: comes in front when asked", pulled.debugLevel(first.id) >= NSWindow.Level.floating.rawValue)
        }
        await shootScreen("pull-4-rest")

        // Sideways is still the dock's own dragging.
        send(.leftMouseDown, clockAt, controller.panel)
        await wait(0.05)
        send(.leftMouseDragged, NSPoint(x: clockAt.x + 9, y: clockAt.y), controller.panel)
        await wait(0.1)
        check("pull: sideways does not pull", !pulled.isActive)
        send(.leftMouseUp, clockAt, controller.panel)
        await wait(0.3)

        // A whole panel, by its top.
        let weatherAt = center(3)
        DockManager.debugMouse = weatherAt
        await wait(1.8)
        let open = DockFlyout.shared.frame
        if DockFlyout.shared.showsWidget, let window = NSApp.windows.first(where: { $0.windowNumber == DockFlyout.shared.debugWindowNumber }) {
            let grip = NSPoint(x: open.midX - 40, y: open.maxY - 20)
            DockManager.debugMouse = grip
            await wait(0.1)
            await drag(grip, NSPoint(x: grip.x + 90, y: grip.y + 60), window, seconds: 0.5, letGo: false)
            await wait(0.4)
            await shootScreen("pull-5-panel-neck")
            // No higher than a hand could go on this small display.
            await drag(NSPoint(x: grip.x + 90, y: grip.y + 60), NSPoint(x: grip.x + 260, y: grip.y + 130), window, seconds: 0.5, press: false)
            DockManager.debugMouse = away
            await wait(3)
            check("pull: a whole panel comes out", store.state.floating.contains { $0.expanded && $0.item.widget == .weather && pulled.debugSeen($0.id) })
            await shootScreen("pull-6-panel")
        } else {
            check("pull: the weather panel opened", false)
        }

        // Saved, and back after a restart.
        let saved = (try? JSONEncoder().encode(store.state)).flatMap { try? JSONDecoder().decode(HarborState.self, from: $0) }
        check("pull: saved with the settings", saved?.floating == store.state.floating && !store.state.floating.isEmpty)

        // Dragged back.
        if let first = first, let frame = pulled.debugFrame(first.id), let window = NSApp.windows.first(where: { ($0 as? PulledPanel)?.cardID == first.id }) {
            await drag(NSPoint(x: frame.midX, y: frame.midY), NSPoint(x: clockAt.x, y: clockAt.y + 60), window, seconds: 0.8)
            await wait(0.12)
            await shootScreen("pull-7-back")
            await wait(3)
            check("pull: dragged back, it sinks in", !store.state.floating.contains { $0.id == first.id } && !pulled.isActive)
        }
        store.state.floating = []
        await wait(0.4)

        // By the menu, and without the water.
        if let display = controller.model.items.first(where: { $0.id == dock.items[6].id.uuidString }) {
            pulled.placeOnDesktop(display, from: controller)
            await wait(5)
            check("pull: Place on Desktop does the same", store.state.floating.count == 1 && !pulled.isActive)
        }
        store.state.settings.waterEffect = false
        await drag(clockAt, NSPoint(x: clockAt.x - 80, y: clockAt.y + 300), controller.panel, seconds: 0.4)
        await wait(0.6)
        check("pull: works with the water off", store.state.floating.count == 2 && pulled.debugWater == nil && !controller.model.flyoutJoined)
        store.state.settings.waterEffect = true
        store.state.floating = []

        // The other edges, and glass.
        for (edge, look) in [(DockEdge.left, "Coral"), (.top, "Night Swim")] {
            dock.edge = edge
            Look.named(look).apply(to: &dock)
            store.state.docks = [dock]
            await wait(1)
            guard let c = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID),
                  let display = c.model.items.first(where: { $0.id == dock.items[2].id.uuidString }), let r = c.screenRect(forItem: display.id) else { continue }
            let from = NSPoint(x: r.midX, y: r.midY)
            pulled.grab(display, from: c, at: from, panel: nil)
            pulled.move(to: NSPoint(x: from.x + (edge == .left ? 190 : 20), y: from.y - (edge == .left ? 20 : 175)))
            await wait(0.8)
            await shootScreen("pull-\(edge.rawValue)")
            pulled.drop()
            await wait(2.5)
            check("pull: \(edge.rawValue) goes back too", store.state.floating.isEmpty && !pulled.isActive)
        }
        dock = base
        GlassLook.all[1].apply(to: &dock)
        store.state.docks = [dock]
        await wait(1)
        if let c = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID),
           let display = c.model.items.first(where: { $0.id == dock.items[2].id.uuidString }), let r = c.screenRect(forItem: display.id) {
            pulled.grab(display, from: c, at: NSPoint(x: r.midX, y: r.midY), panel: nil)
            pulled.move(to: NSPoint(x: r.midX + 30, y: r.midY + 175))
            await wait(0.8)
            await shootScreen("pull-glass-neck")
            pulled.move(to: NSPoint(x: r.midX + 30, y: r.midY + 380))
            await wait(1.2)
            pulled.drop()
            await wait(3)
            await shootScreen("pull-glass-rest")
        }
        store.state.floating = []
        store.state.docks = [base]
        await wait(1)
    }

    /// Glass on a real dock: every material, with and without a bar, with a panel, over a backdrop that changes.
    private static func glassDocks(_ check: (String, Bool) -> Void, _ base: DockConfig, _ screen: NSScreen, _ backdrop: NSWindow) async {
        let store = HarborStore.shared
        let away = DockManager.debugMouse
        let appearance = NSApp.appearance
        print("dock-check info real glass here: \(GlassBar.isReal)")
        // Something with edges in it, so bending and blurring can be seen.
        let gradient = backdrop.contentView
        backdrop.contentView = NSHostingView(rootView: MiniWallpaper().ignoresSafeArea())
        defer { backdrop.contentView = gradient }
        if #available(macOS 26, *) {
            store.state.docks = []
            await wait(0.6)
            let lab = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            lab.isReleasedWhenClosed = false
            lab.isOpaque = false
            lab.backgroundColor = .clear
            lab.level = .floating
            lab.contentView = NSHostingView(rootView: GlassLab())
            lab.setFrame(screen.frame, display: true)
            lab.orderFrontRegardless()
            await wait(1.5)
            await shootScreen("glass-lab")
            lab.close()
        }
        for (index, glass) in GlassLook.all.enumerated() {
            var dock = base
            glass.apply(to: &dock)
            for shape in DockShape.allCases where shape == .bar || index == 0 {
                dock.shape = shape
                store.state.docks = [dock]
                await wait(1)
                await shootScreen("glass-\(glass.name.lowercased().replacingOccurrences(of: " ", with: ""))-\(shape.rawValue)")
            }
            dock.shape = .bar
            store.state.docks = [dock]
            await wait(0.6)
            guard let controller = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID) else { continue }
            let r = controller.screenRect(forItem: dock.items[3].id.uuidString) ?? .zero
            DockManager.debugMouse = NSPoint(x: r.midX, y: r.midY)
            await wait(1.8)
            await shootScreen("glass-\(glass.name.lowercased().replacingOccurrences(of: " ", with: ""))-panel")
            DockManager.debugMouse = away
            await wait(1)
        }
        // Clear follows the Mac, and what is behind the glass shows through and keeps up when it changes.
        var dock = base
        GlassLook.all[0].apply(to: &dock)
        store.state.docks = [dock]
        for dark in [false, true] {
            NSApp.appearance = NSAppearance(named: dark ? NSAppearance.Name.darkAqua : NSAppearance.Name.aqua)
            await wait(1)
            let worn = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID)?.model.config
            check("glass: changes with \(dark ? "Dark" : "Light") Mode", worn?.glassIsLight == !dark)
            await shootScreen("glass-clear-\(dark ? "dark" : "light")mode")
        }
        if let first = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID)?.screenRect(forItem: dock.items[0].id.uuidString) {
            let strip = CGRect(x: first.minX, y: screen.frame.maxY - first.maxY - 6, width: 300, height: 5)
            let old = backdrop.contentView
            var seen: [Data?] = []
            for color in [NSColor.systemRed, NSColor.systemBlue, NSColor.white, NSColor.black] {
                let plain = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
                plain.wantsLayer = true
                plain.layer?.backgroundColor = color.cgColor
                backdrop.contentView = plain
                await wait(1)
                let name = "glass-over-\(seen.count)"
                await shootScreen(name)
                seen.append(pixels(name, in: strip, of: screen))
            }
            check("glass: shows what is behind it, live", seen[0] != nil && seen[0] != seen[1])
            // The hardest case for each: light text over white, dark text over black.
            for (index, glass) in GlassLook.all.enumerated() {
                for (name, color) in [("white", NSColor.white), ("black", NSColor.black)] {
                    var dock = base
                    glass.apply(to: &dock)
                    store.state.docks = [dock]
                    let plain = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
                    plain.wantsLayer = true
                    plain.layer?.backgroundColor = color.cgColor
                    backdrop.contentView = plain
                    await wait(1)
                    await shootScreen("glass-hard-\(index)-\(name)")
                }
            }
            backdrop.contentView = old
        }
        for name in ["Lagoon", "Coral", "Driftwood"] {
            for light in [DockLight.light, .dark] {
                var dock = base
                Look.named(name).apply(to: &dock)
                dock.light = light
                store.state.docks = [dock]
                await wait(0.9)
                await shootScreen("daynight-\(name.lowercased())-\(light.rawValue)")
            }
        }
        NSApp.appearance = appearance
        store.state.docks = [base]
        await wait(0.8)
    }

    /// The colours of one part of a saved picture of the display.
    private static func pixels(_ name: String, in part: CGRect, of screen: NSScreen) -> Data? {
        let file = folder.appendingPathComponent(name + ".png")
        guard let image = NSImage(contentsOf: file), let whole = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = CGFloat(whole.width) / screen.frame.width
        let area = CGRect(x: part.minX * scale, y: part.minY * scale, width: part.width * scale, height: part.height * scale).integral
        guard let cut = whole.cropping(to: area) else { return nil }
        var bytes = [UInt8](repeating: 0, count: cut.width * cut.height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: &bytes, width: cut.width, height: cut.height, bitsPerComponent: 8, bytesPerRow: cut.width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(cut, in: CGRect(x: 0, y: 0, width: cut.width, height: cut.height))
        context.flush()
        return Data(bytes)
    }

    /// Saves the display as a video call would capture it.
    private static func sharedScreen(_ name: String) async {
        guard CGPreflightScreenCaptureAccess() else { return print("dock-check info no permission to capture the screen here") }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else { return }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let options = SCStreamConfiguration()
            options.width = display.width
            options.height = display.height
            options.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: options)
            let bitmap = NSBitmapImageRep(cgImage: image)
            try bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        } catch {
            print("dock-check info capture failed: \(error.localizedDescription)")
        }
    }

    // MARK: Sheets

    /// The settings window: every page, the search, and that a page changes the docks it says it does.
    private static func settingsChecks(_ report: (String, Bool) -> Void) async {
        func check(_ name: String, _ ok: Bool) { report("settings: " + name, ok) }
        let store = HarborStore.shared
        let old = store.state
        check("every page is in the menu once", SettingsSection.groups.flatMap { $0.1 }.map { $0.rawValue }.sorted() == SettingsSection.allCases.map { $0.rawValue }.sorted())
        check("every page can be found", SettingsSection.allCases.allSatisfy { page in SettingsHit.find(page.title).contains { $0.section == page } })
        check("every widget can be found", WidgetKind.allCases.allSatisfy { kind in SettingsHit.find(kind.title).contains { $0.kind == kind } })
        for (words, page) in [("corner radius", SettingsSection.material), ("daily goal", .widgets), ("login", .general), ("thumbnail", .panels),
                              ("notch", .displays), ("magnif", .docks), ("Lagoon", .looks), ("profile", .automation), ("water effect", .panels)] {
            check("“\(words)” leads to \(page.title)", SettingsHit.find(words).contains { $0.section == page })
        }
        check("nonsense finds nothing", SettingsHit.find("zzqx").isEmpty)

        var first = DockConfig(), second = DockConfig()
        first.name = "Main Dock"
        first.enabled = false
        first.items = [.widget(.clock), .widget(.weather), .widget(.calendar), .widget(.pomodoro), .widget(.battery), .widget(.water)]
        for i in 0..<2 { first.items[i].widgetSize = .medium }
        first.items.insert(DockItem(kind: .separator), at: 3)
        first.items.insert(contentsOf: ["/System/Applications/Notes.app", "/System/Applications/Music.app"].map { .app(url: URL(fileURLWithPath: $0)) }, at: 0)
        second.name = "Side Dock"
        second.enabled = false
        second.items = [.widget(.clock), .widget(.github)]
        Look.named("Lagoon").apply(to: &first)
        Look.named("Coral").apply(to: &second)
        store.state.docks = [first, second]
        WidgetActions.setStyleEverywhere("flip", kind: .clock)
        check("a style reaches every dock", store.state.docks.allSatisfy { $0.items.filter { $0.kind == .widget && $0.widget == .clock }.allSatisfy { $0.widgetStyle == "flip" } })

        for dark in [false, true] {
            NSApp.appearance = NSAppearance(named: dark ? NSAppearance.Name.darkAqua : NSAppearance.Name.aqua)
            for page in SettingsSection.allCases {
                let model = SettingsModel()
                model.section = page
                model.selectedDockID = first.id
                await shoot("settings-\(page.rawValue)-\(dark ? "dark" : "light")", SettingsView(model: model).frame(width: 1000, height: 720), look: nil)
            }
        }
        let model = SettingsModel()
        model.section = .widgets
        model.selectedDockID = first.id
        model.widget = .github
        await shoot("settings-widget-github", SettingsView(model: model).frame(width: 1000, height: 720), look: nil)
        model.widget = .moonPhase
        model.search = "size"
        await shoot("settings-search", SettingsView(model: model).frame(width: 1000, height: 720), look: nil)
        store.state = old
    }

    private static func sheets() async {
        for dark in [false, true] {
            NSApp.appearance = NSAppearance(named: dark ? NSAppearance.Name.darkAqua : NSAppearance.Name.aqua)
            let mode = dark ? "sysdark" : "syslight"
            HarborStore.shared.state.widgets.theme = .darkGlass
            await shoot("looks-\(mode)", LookSheet().frame(width: 700, height: 3100), look: nil)
            await shoot("editor-\(mode)", EditorSheet(), look: nil)
            let locked = LicenseCenter(server: FakeLicenses(), store: MemoryLicense(), testBuild: false)
            await shoot("licence-locked-\(mode)", LicenseSettingsView(license: locked).frame(width: 700, height: 560), look: nil)
            await locked.activate("wrong-app")
            await shoot("licence-error-\(mode)", LicenseSettingsView(license: locked).frame(width: 700, height: 560), look: nil)
            await locked.activate("good-key-1234")
            await shoot("licence-active-\(mode)", LicenseSettingsView(license: locked).frame(width: 700, height: 560), look: nil)
        }
        for name in ["Ember", "Sky"] {
            var config = DockConfig()
            Palette.named(name).apply(to: &config)
            await shoot("plates-\(name.lowercased())", PlateSheet(config: config), look: nil)
        }
        var photo = DockConfig()
        photo.background = .image
        photo.imagePath = picturePath()
        photo.plate.mode = .image
        photo.plate.image = picturePath()
        await shoot("plates-picture", PlateSheet(config: photo), look: nil)
    }
}

private struct LookSheet: View {
    @State private var dock: DockConfig = {
        var c = DockConfig()
        Look.named("Kelp").apply(to: &c)
        return c
    }()

    var body: some View {
        DockLooksEditor(dock: $dock).background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct EditorSheet: View {
    @State private var dock: DockConfig = {
        var c = DockConfig()
        Palette.named("Rust").apply(to: &c)
        c.showRunningApps = true
        c.showMinimized = true
        c.bigWindows = .shrinkWindow
        return c
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            DockAppearanceEditor(dock: $dock).frame(width: 640, height: 1200)
            Form {
                DockSizeSection(dock: $dock)
                DockBehaviorSections(dock: $dock)
                DockLabelsSection(dock: $dock)
            }
            .formStyle(.grouped)
            .frame(width: 640, height: 1500)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct GitHubListSheet: View {
    @State var filter: GitHubFilter
    @State var search = ""

    var body: some View {
        GitHubWorkList(data: .fullSample, tint: .blue, filter: $filter, search: $search, link: { _ in nil })
            .padding(16)
            .frame(width: 420, height: 960, alignment: .top)
            .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// Every style of every widget that has more than one.
private struct StyleSheet: View {
    let config: DockConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(WidgetKind.allCases.filter { !$0.styleOptions.isEmpty }, id: \.self) { kind in
                HStack(spacing: 14) {
                    ForEach(kind.styleOptions) { option in
                        HStack(spacing: 6) {
                            WidgetTile(kind: kind, size: .small, style: option.id, tile: 60, vertical: false).frame(width: 60, height: 60)
                            WidgetTile(kind: kind, size: .medium, style: option.id, tile: 60, vertical: false).frame(width: 126, height: 60)
                        }
                    }
                }
            }
            HStack(spacing: 14) {
                BatteryStyles(charging: false, level: 0.64)
                BatteryStyles(charging: true, level: 0.18)
                WidgetTile(kind: .nowPlaying, size: .wide, style: "cover", tile: 60, vertical: false).frame(width: 192, height: 60)
                WidgetTile(kind: .nowPlaying, size: .wide, style: "record", tile: 60, vertical: false).frame(width: 192, height: 60)
                WidgetTile(kind: .notes, size: .wide, style: "paper", tile: 60, vertical: false).frame(width: 192, height: 60)
            }
        }
        .environment(\.dockLook, config.look)
        .padding(16)
        .background(ColorFill(hex: config.tintHex, hex2: config.tintHex2))
    }
}

/// The test Mac has no battery, so the cells are drawn by hand.
private struct BatteryStyles: View {
    let charging: Bool
    let level: Double
    @Environment(\.dockLook) private var look

    var body: some View {
        HStack(spacing: 6) {
            ForEach([WidgetSize.small, .medium], id: \.self) { size in
                let ctx = TileContext(kind: .battery, size: size, tile: 60, style: "cells", look: look)
                TileChrome(ctx: ctx) { BatteryCells(ctx: ctx, level: level, charging: charging) }
                    .frame(width: size == .small ? 60 : 126, height: 60)
            }
        }
    }
}

private struct PlateSheet: View {
    let config: DockConfig
    var wide = false

    var body: some View {
        let kinds = WidgetKind.allCases
        let columns = wide ? 5 : 7
        let rows = (kinds.count + columns - 1) / columns
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 12) {
                    ForEach(Array((row * columns)..<min(kinds.count, (row + 1) * columns)), id: \.self) { i in
                        if wide {
                            let span = CGFloat(kinds[i].span(for: .wide))
                            WidgetTile(kind: kinds[i], size: .wide, tile: 60)
                                .frame(width: 60 * span + 6 * (span - 1), height: 60)
                                .frame(width: 258, alignment: .leading)
                        } else {
                            HStack(spacing: 6) {
                                WidgetTile(kind: kinds[i], size: .small, tile: 60).frame(width: 60, height: 60)
                                WidgetTile(kind: kinds[i], size: .medium, tile: 60).frame(width: 126, height: 60)
                            }
                        }
                    }
                }
            }
        }
        .environment(\.dockLook, config.look)
        .padding(14)
        .background {
            if config.background == .image {
                PictureFill(path: config.imagePath, dim: config.imageDim)
            } else {
                ColorFill(hex: config.tintHex, hex2: config.tintHex2)
                if let tone = config.surfaceTone {
                    LookFinishView(finish: tone.finish, accent: tone.accent, light: config.lightBackdrop ?? false)
                }
            }
        }
    }
}

/// Recipes for glass side by side, to choose from by eye.
@available(macOS 26, *)
private struct GlassLab: View {
    private struct Recipe {
        var name: String
        var regular = false
        var light = true
        var blur: NSVisualEffectView.Material?
        var blurLight = true
        var glass = true
        var veil = Color.clear
        var tint = 0.0
        var fade = 1.0
    }

    private let recipes: [Recipe] = [
        Recipe(name: "1 clear"),
        Recipe(name: "2 clear dark", light: false),
        Recipe(name: "3 regular"),
        Recipe(name: "4 regular dark", light: false),
        Recipe(name: "5 clear white .42", veil: Color.white.opacity(0.42)),
        Recipe(name: "6 clear black .42", veil: Color.black.opacity(0.42)),
        Recipe(name: "7 hud light", blur: .hudWindow, glass: false),
        Recipe(name: "8 hud dark", blur: .hudWindow, blurLight: false, glass: false),
        Recipe(name: "9 hud light + clear", blur: .hudWindow),
        Recipe(name: "10 hud dark + clear", blur: .hudWindow, blurLight: false),
        Recipe(name: "11 clear white .25", veil: Color.white.opacity(0.25)),
        Recipe(name: "12 full dark + clear", blur: .fullScreenUI, blurLight: false),
        Recipe(name: "13 regular .6", regular: true, fade: 0.6),
        Recipe(name: "14 regular dark .6", regular: true, light: false, fade: 0.6),
        Recipe(name: "15 clear tint .35", tint: 0.35),
        Recipe(name: "16 clear tint .6", tint: 0.6),
        Recipe(name: "17 regular tint .35", regular: true, tint: 0.35),
        Recipe(name: "18 regular dark tint .35", regular: true, light: false, tint: 0.35)
    ]

    var body: some View {
        VStack {
            Spacer()
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(320), spacing: 12), count: 3), spacing: 10) {
                ForEach(Array(recipes.enumerated()), id: \.offset) { index, r in
                    let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                    ZStack {
                        if let blur = r.blur { VisualEffectBlur(material: blur, cornerRadius: 24, light: r.blurLight) }
                        if r.glass {
                            GlassPane(kind: r.tint > 0 ? .tinted : .clear, tint: "#14808C", strength: r.tint, radius: 24, light: r.light,
                                      regular: r.regular || index == 1 || index == 2 || index == 3)
                                .opacity(r.fade)
                        }
                        shape.fill(r.veil)
                        shape.strokeBorder(GlassBar.rim, lineWidth: 1)
                        HStack {
                            Text(r.name).foregroundStyle(.white)
                            Text(r.name).foregroundStyle(.black)
                        }
                        .font(.system(size: 11, weight: .semibold))
                    }
                    .frame(height: 64)
                }
            }
            .padding(.bottom, 74)
        }
    }
}
#endif
