#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only (never in the released app). With HARBOR_SNAPSHOT_DIR set, LagoonDock renders
/// its tiles, popovers, gallery and settings to PNGs in every theme and both system
/// appearances, then quits. CI publishes the images so the look can be checked without a Mac.
@MainActor
enum SnapshotRenderer {
    static var folder = URL(fileURLWithPath: "/tmp")
    /// These ask for permission or start hardware when opened.
    private static let skippedDetails: Set<WidgetKind> = [.calendar, .reminders, .bluetooth, .voiceMemo]

    static func startIfRequested() -> Bool {
        guard let path = ProcessInfo.processInfo.environment["HARBOR_SNAPSHOT_DIR"], !path.isEmpty else { return false }
        setvbuf(stdout, nil, _IOLBF, 0) // keep the log if the run is cut off
        folder = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Task { @MainActor in
            seed()
            await wait(3)
            // The run is split so the parts can go side by side; without a part it does everything.
            let part = ProcessInfo.processInfo.environment["HARBOR_SNAPSHOT_PART"] ?? ""
            func wants(_ name: String) -> Bool { part.isEmpty || part == name }
            if wants("looks") {
                await agentChecks()
                await madeChecks()
            }
            if wants("panels") {
                quickAddChecks()
                await hoverPanels()
                await run()
            }
            if wants("looks") || wants("live") {
                DockManager.shared.start()
                await dockChecks(looks: wants("looks"), live: wants("live"))
            }
            print("snapshot-part done \(part)")
            NSApp.terminate(nil)
        }
        return true
    }

    static func wait(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    // MARK: What to draw

    private static func run() async {
        for dark in [false, true] {
            NSApp.appearance = NSAppearance(named: dark ? NSAppearance.Name.darkAqua : NSAppearance.Name.aqua)
            let mode = dark ? "sysdark" : "syslight"
            for theme in HarborThemeID.allCases {
                HarborStore.shared.state.widgets.theme = theme
                await shoot("tiles-\(theme.rawValue)-\(mode)", TileSheet(theme: theme, dark: dark, wide: false), look: nil)
                if !dark {
                    await shoot("wide-\(theme.rawValue)-\(mode)", TileSheet(theme: theme, dark: dark, wide: true), look: nil)
                }
                await shoot("gallery-\(theme.rawValue)-\(mode)", WidgetGalleryView(gallery: WidgetGallery.shared), look: nil)
            }
            await shoot("menu-icons-\(mode)", MenuIconSheet(), look: nil)
            // The system appearance opposes the theme here, which is where a mismatch would show.
            let kinds = WidgetKind.allCases.filter { !skippedDetails.contains($0) }
            for theme in HarborThemeID.allCases where theme.isLight == dark {
                HarborStore.shared.state.widgets.theme = theme
                for start in stride(from: 0, to: kinds.count, by: 8) {
                    let page = Array(kinds[start..<min(kinds.count, start + 8)])
                    await shoot("popovers-\(theme.rawValue)-\(mode)-\(start / 8)", PopoverSheet(kinds: page, theme: theme),
                                look: HarborTheme.appearance(theme))
                }
            }
        }
    }

    // MARK: Quick Add, read back

    private static func quickAddChecks() {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        func at(_ days: Int, _ h: Int, _ m: Int = 0) -> Date {
            let day = calendar.date(byAdding: .day, value: days, to: today) ?? today
            return calendar.date(bySettingHour: h, minute: m, second: 0, of: day) ?? day
        }
        // Days until the next Friday, not counting today.
        let friday = (6 - calendar.component(.weekday, from: now) + 6) % 7 + 1
        // line, kind, title, date, has a time, minutes
        let cases: [(String, QuickAddDraft.Kind, String, Date?, Bool, Int)] = [
            ("Add a meeting tomorrow at 8 am", .event, "Meeting", at(1, 8), true, 60),
            ("Lunch with Sam tomorrow 1-2pm", .event, "Lunch with Sam", at(1, 13), true, 60),
            ("Standup tomorrow from 9:30 to 9:45", .event, "Standup", at(1, 9, 30), true, 15),
            ("Workshop tomorrow 11-1pm", .event, "Workshop", at(1, 11), true, 120),
            ("Dentist tomorrow at 3 for 45 minutes", .event, "Dentist", at(1, 15), true, 45),
            ("Review tomorrow at 14:30 for 2 hours", .event, "Review", at(1, 14, 30), true, 120),
            ("Dinner on Friday with Ana at 7pm", .event, "Dinner with Ana", at(friday, 19), true, 60),
            ("Friday lunch with Bo at noon", .event, "Lunch with Bo", at(friday, 12), true, 60),
            ("Remind me to pay rent tomorrow", .reminder, "Pay rent", at(1, 0), false, 60),
            ("remind me to call the bank tomorrow at 10 am", .reminder, "Call the bank", at(1, 10), true, 60),
            ("Buy milk", .reminder, "Buy milk", nil, false, 60),
            ("Book flights to Lisbon", .reminder, "Book flights to Lisbon", nil, false, 60),
            ("Buy 2 to 3 lemons", .reminder, "Buy 2 to 3 lemons", nil, false, 60)
        ]
        var failures = 0
        for c in cases {
            let d = QuickAddParser.parse(c.0, now: now)
            let ok = d?.kind == c.1 && d?.title == c.2 && d?.date == c.3 && d?.hasTime == c.4 && d?.minutes == c.5
            if !ok { failures += 1 }
            var got = "nil"
            if let d = d {
                let when = d.date?.description ?? "none"
                got = [d.kind.rawValue, d.title, when, String(d.hasTime), String(d.minutes)].joined(separator: " | ")
            }
            print("quickadd-check " + (ok ? "ok   " : "FAIL ") + c.0 + " -> " + got)
        }
        let soon = QuickAddParser.parse("Remind me to stretch in 20 minutes", now: now)
        let soonOK = soon?.title == "Stretch" && soon?.date == now.addingTimeInterval(1200) && soon?.kind == .reminder
        if !soonOK { failures += 1 }
        print("quickadd-check \(soonOK ? "ok  " : "FAIL") in 20 minutes; failures: \(failures)")
    }

    // MARK: Hover panels, live

    /// Drives a real dock with a scripted pointer, checks what opens and closes, and films it.
    private static func hoverPanels() async {
        let store = HarborStore.shared
        store.state.settings.onboardingDone = true
        for window in NSApp.windows where window.styleMask.contains(.titled) { window.orderOut(nil) }
        DockManager.shared.start()
        guard let screen = NSScreen.screens.first else { return }
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print("hover-check \(ok ? "ok  " : "FAIL") \(name)")
            if !ok { failures += 1 }
        }
        let flyout = DockFlyout.shared
        let backdrop = makeBackdrop(screen)
        let film = Process()
        film.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        film.arguments = ["-x", "-V", "24", folder.appendingPathComponent("hover.mov").path]

        for (edge, theme) in [(DockEdge.bottom, HarborThemeID.darkGlass), (.left, .clearGlass), (.top, .frostedBlue)] {
            store.state.widgets.theme = theme
            var dock = DockConfig()
            dock.name = "Test"
            dock.edge = edge
            dock.alignment = .center
            dock.tileSize = 56
            let kinds: [WidgetKind] = [.clock, .weather, .nowPlaying, .systemStats, .quickAdd, .moonPhase]
            dock.items = kinds.map { DockItem.widget($0) }
            store.state.docks = [dock]
            DockManager.debugMouse = NSPoint(x: screen.frame.midX, y: screen.frame.midY)
            await wait(1.5)
            guard let controller = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID) else {
                check("\(edge.rawValue): dock exists", false)
                continue
            }
            func center(_ i: Int) -> NSPoint {
                let r = controller.screenRect(forItem: dock.items[i].id.uuidString) ?? .zero
                return NSPoint(x: r.midX, y: r.midY)
            }
            func shows(_ i: Int) -> Bool { flyout.isShowing(dock.items[i].id.uuidString, for: controller) }
            let away = NSPoint(x: screen.frame.midX + (edge == .left ? 500 : 0),
                               y: edge == .top ? screen.frame.minY + 20 : screen.frame.maxY - 60)
            let name = edge.rawValue
            // The full animation in the film, the calm one on the left edge.
            HarborMotion.debugReduced = edge == .left
            if edge == .bottom { try? film.run(); await wait(2) }

            check("\(name): closed at rest", !flyout.isOpen)
            // Timed, not sampled: a busy test Mac can stretch a short wait past the delay.
            let pointed = Date()
            DockManager.debugMouse = center(1)
            while !flyout.isOpen && Date().timeIntervalSince(pointed) < 4 { await wait(0.01) }
            check("\(name): waits for the delay", Date().timeIntervalSince(pointed) >= store.settings.widgetHoverDelay)
            await wait(1)
            check("\(name): opens the hovered widget", shows(1))
            check("\(name): is one surface with the dock", flyout.debugJoined)
            check("\(name): inside the display", screen.frame.contains(flyout.debugTarget))
            let rects = dock.items.compactMap { controller.screenRect(forItem: $0.id.uuidString) }
            check("\(name): covers no tile", !rects.contains { $0.intersects(flyout.debugTarget) })
            await shootScreen("hover-\(name)-weather")
            DockManager.debugMouse = center(2)
            await wait(0.8)
            check("\(name): switches to the next widget", shows(2))
            await shootScreen("hover-\(name)-music")
            // Tile, gap, panel: it must stay open all the way.
            let from = center(2)
            let to = NSPoint(x: flyout.debugTarget.midX, y: flyout.debugTarget.midY)
            for step in 1...12 {
                let t = CGFloat(step) / 12
                DockManager.debugMouse = NSPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
                await wait(0.05)
            }
            await wait(0.8)
            check("\(name): stays open under the pointer", shows(2))
            DockManager.debugMouse = away
            await wait(0.8)
            check("\(name): closes when the pointer leaves", !flyout.isOpen)
            DockManager.debugMouse = center(3)
            await wait(1)
            PopoverController.shared.close()
            await wait(1)
            check("\(name): stays closed until the pointer returns", !flyout.isOpen)
            DockManager.debugMouse = away
            await wait(0.4)
            if let display = controller.model.items.first(where: { $0.id == dock.items[4].id.uuidString }) {
                DockActions.primaryClick(display, controller: controller)
                await wait(1)
                check("\(name): a click keeps it open", shows(4) && flyout.pinned)
                await shootScreen("hover-\(name)-quickadd")
                DockActions.primaryClick(display, controller: controller)
                await wait(0.4)
                check("\(name): a second click closes it", !flyout.isOpen)
            }
        }
        _ = await finish(film, within: 40)
        HarborMotion.debugReduced = false
        let filmed = await filmLiquid(screen)
        if !filmed { _ = await filmLiquid(screen) }
        backdrop.orderOut(nil)
        store.state.settings.widgetHoverPanels = false
        store.state.docks = []
        DockManager.debugMouse = nil
        HarborMotion.debugReduced = nil
        print("hover-check failures: \(failures)")
    }

    /// A colourful wallpaper, so the outline of dark panels can be seen.
    static func makeBackdrop(_ screen: NSScreen) -> NSWindow {
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 1)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LinearGradient(
            colors: [Color(hex: "#F9A8D4"), Color(hex: "#C084FC"), Color(hex: "#60A5FA")],
            startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        return window
    }

    /// The liquid panels on a bottom dock: once at normal speed, once at a quarter of it.
    private static func filmLiquid(_ screen: NSScreen) async -> Bool {
        let store = HarborStore.shared
        store.state.widgets.theme = .darkGlass
        var dock = DockConfig()
        dock.name = "Film"
        dock.edge = .bottom
        dock.alignment = .center
        dock.tileSize = 56
        let kinds: [WidgetKind] = [.clock, .weather, .nowPlaying, .systemStats, .quickAdd, .moonPhase]
        dock.items = kinds.map { DockItem.widget($0) }
        store.state.docks = [dock]
        let away = NSPoint(x: screen.frame.midX, y: screen.frame.maxY - 60)
        DockManager.debugMouse = away
        await wait(1.5)
        guard let controller = DockManager.shared.controller(dockID: dock.id, screenID: screen.harborID) else { return true }
        let film = Process()
        film.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        film.arguments = ["-x", "-V", "30", folder.appendingPathComponent("liquid.mov").path]
        try? film.run()
        await wait(2)
        for speed in [1.0, 0.25] {
            HarborMotion.speed = speed
            let hold = speed == 1 ? 1.3 : 3.0
            for i in [1, 2, 4] {
                let r = controller.screenRect(forItem: dock.items[i].id.uuidString) ?? .zero
                DockManager.debugMouse = NSPoint(x: r.midX, y: r.midY)
                await wait(hold)
            }
            DockManager.debugMouse = away
            await wait(speed == 1 ? 1.6 : 4)
        }
        let finished = await finish(film, within: 20)
        HarborMotion.speed = 1
        return finished
    }

    /// Waits for a recording without blocking the app, and stops a recorder that hangs.
    static func finish(_ film: Process, within seconds: Double) async -> Bool {
        let start = Date()
        while film.isRunning && Date().timeIntervalSince(start) < seconds { await wait(0.1) }
        guard film.isRunning else { return true }
        print("film: the recorder hung and was stopped")
        kill(film.processIdentifier, SIGKILL)
        return false
    }

    static func shootScreen(_ name: String) async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", folder.appendingPathComponent(name + ".png").path]
        try? process.run()
        while process.isRunning { await wait(0.03) }
    }

    // MARK: Capture

    static func shoot<V: View>(_ name: String, _ view: V, look: NSAppearance?) async {
        let host = NSHostingView(rootView: view.fixedSize())
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = look
        window.hasShadow = false
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: 0, y: 0))
        window.orderFrontRegardless()
        await wait(0.7)
        let file = folder.appendingPathComponent(name + ".png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l\(window.windowNumber)", file.path]
        try? process.run()
        process.waitUntilExit()
        var how = "screen"
        if !FileManager.default.fileExists(atPath: file.path), let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: file)
            how = "cache"
        }
        print("snapshot \(name) \(Int(size.width))x\(Int(size.height)) \(how)")
        window.orderOut(nil)
    }

    // MARK: Sample data (goes to HARBOR_DATA_DIR)

    private static func seed() {
        let photos = folder.appendingPathComponent("photos")
        try? FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        let image = NSImage(size: NSSize(width: 600, height: 400), flipped: false) { rect in
            NSGradient(starting: .systemOrange, ending: .systemPurple)?.draw(in: rect, angle: 60)
            return true
        }
        if let data = image.tiffRepresentation { try? data.write(to: photos.appendingPathComponent("a.tiff")) }
        Persistence.save([photos.path], to: PhotoFrameStore.fileName)
        Persistence.save(["/Applications"], to: FolderPeekModel.fileName)
        Persistence.save([ClipEntry(text: "https://example.com/launch-plan"), ClipEntry(text: "Meeting at 14:30 in room 4")],
                         to: ClipboardStore.fileName)

        _ = SystemStats.shared
        PhotoFrameStore.shared.next()
        ShelfStore.shared.add([URL(fileURLWithPath: "/System/Applications/Calculator.app")])
        TodoStore.shared.add("Send invoice")
        TodoStore.shared.add("Book flights to Lisbon")
        HabitStore.shared.add("Stretch")
        CountdownStore.shared.add(title: "Launch day", date: Date().addingTimeInterval(86400 * 12))
        TimeTrackerStore.shared.add("Website")
        if let p = TimeTrackerStore.shared.state.projects.first { TimeTrackerStore.shared.toggle(p.id) }
        SnippetStore.shared.add(title: "Reply", text: "Thanks, I'll look today.")
        SnippetStore.shared.add(title: "Address", text: "1 Example Street")
        GoalStore.shared.add("Read books", target: 12)
        if let g = GoalStore.shared.goals.first { GoalStore.shared.bump(g.id, by: 5) }
        JournalStore.shared.set("Shipped the new icons.", for: DayKey.string())
        FlashcardStore.shared.add(front: "Capital of Portugal?", back: "Lisbon")
        ExpenseStore.shared.add(12.5, note: "Lunch")
        MoodStore.shared.log(4)
        FastingStore.shared.toggle()
        IntervalModel.shared.toggle()
        CaffeineStore.shared.add("Coffee", 95)
        QuickLinkStore.shared.add("example.com")
        QuickLinkStore.shared.add("apple.com")
        StocksStore.shared.add(symbol: "AAPL")
        CountdownTimerModel.shared.toggle()
        WaterStore.shared.add(4)
        NowPlayingService.shared.loadSample()
        WeatherService.shared.loadSample()
    }
}

/// Every widget, small and medium (or wide), on a dock-coloured backdrop.
private struct TileSheet: View {
    let theme: HarborThemeID
    let dark: Bool
    let wide: Bool

    var body: some View {
        let kinds = WidgetKind.allCases
        let columns = wide ? 5 : 6
        let rows = (kinds.count + columns - 1) / columns
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 16) {
                    ForEach(Array((row * columns)..<min(kinds.count, (row + 1) * columns)), id: \.self) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                if wide {
                                    tile(kinds[i], .wide, slot: i)
                                } else {
                                    tile(kinds[i], .small, slot: i)
                                    tile(kinds[i], .medium, slot: i + 1)
                                }
                            }
                            Text(kinds[i].rawValue).font(.system(size: 9)).foregroundStyle(theme.isLight ? Color.black : Color.white)
                        }
                        .frame(width: wide ? 274 : 204, alignment: .leading)
                    }
                }
            }
        }
        .padding(16)
        .background(HarborTheme.dockTint(theme))
        .background(LinearGradient(colors: dark ? [Color(white: 0.10), Color(red: 0.15, green: 0.16, blue: 0.32)]
                                                : [Color(red: 0.75, green: 0.86, blue: 0.98), Color(red: 0.98, green: 0.90, blue: 0.80)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func tile(_ kind: WidgetKind, _ size: WidgetSize, slot: Int) -> some View {
        let span = kind.span(for: size)
        return WidgetTile(kind: kind, size: size, tile: 64, slot: slot, themeOverride: theme)
            .frame(width: 64 * CGFloat(span) + 6 * CGFloat(span - 1), height: 64)
    }
}

private struct PopoverSheet: View {
    let kinds: [WidgetKind]
    let theme: HarborThemeID

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row(Array(kinds.prefix(4)))
            row(Array(kinds.dropFirst(4)))
        }
        .padding(14)
        .background(Color.gray)
    }

    private func row(_ list: [WidgetKind]) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(list) { kind in
                PopoverController.themed(WidgetDetailView(kind: kind), size: kind.popoverSize, theme: theme)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}

private struct MenuIconSheet: View {
    var body: some View {
        let kinds = WidgetKind.allCases
        VStack(alignment: .leading, spacing: 6) {
            ForEach(0..<((kinds.count + 9) / 10), id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(Array((row * 10)..<min(kinds.count, (row + 1) * 10)), id: \.self) { i in
                        Label { Text(kinds[i].title).lineLimit(1) } icon: { Image(nsImage: HarborIcons.menuImage(kinds[i])) }
                            .font(.system(size: 11))
                            .frame(width: 130, alignment: .leading)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
#endif
