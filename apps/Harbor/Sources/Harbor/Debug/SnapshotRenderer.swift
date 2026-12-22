#if DEBUG
import AppKit
import SwiftUI

/// Debug builds only (never in the released app). With HARBOR_SNAPSHOT_DIR set, Harbor renders
/// its tiles, popovers, gallery and settings to PNGs in every theme and both system
/// appearances, then quits. CI publishes the images so the look can be checked without a Mac.
@MainActor
enum SnapshotRenderer {
    private static var folder = URL(fileURLWithPath: "/tmp")
    /// These ask for permission or start hardware when opened.
    private static let skippedDetails: Set<WidgetKind> = [.calendar, .reminders, .bluetooth, .voiceMemo, .nowPlaying]

    static func startIfRequested() -> Bool {
        guard let path = ProcessInfo.processInfo.environment["HARBOR_SNAPSHOT_DIR"], !path.isEmpty else { return false }
        folder = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Task { @MainActor in
            seed()
            await wait(3)
            await run()
            NSApp.terminate(nil)
        }
        return true
    }

    private static func wait(_ seconds: Double) async {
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
            for section in [SettingsSection.widgets, SettingsSection.docks] {
                let model = SettingsModel()
                model.section = section
                await shoot("settings-\(section.rawValue)-\(mode)", SettingsView(model: model).frame(width: 920, height: 640), look: nil)
            }
            await shoot("menu-icons-\(mode)", MenuIconSheet(), look: nil)
            // The system appearance opposes the theme here, which is where a mismatch would show.
            let theme: HarborThemeID = dark ? .clearGlass : .darkGlass
            HarborStore.shared.state.widgets.theme = theme
            let kinds = WidgetKind.allCases.filter { !skippedDetails.contains($0) }
            for start in stride(from: 0, to: kinds.count, by: 8) {
                let page = Array(kinds[start..<min(kinds.count, start + 8)])
                await shoot("popovers-\(theme.rawValue)-\(mode)-\(start / 8)", PopoverSheet(kinds: page, theme: theme),
                            look: HarborTheme.appearance(theme))
            }
        }
    }

    // MARK: Capture

    private static func shoot<V: View>(_ name: String, _ view: V, look: NSAppearance?) async {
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
        .environment(\.colorScheme, HarborTheme.colorScheme(theme))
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
            ForEach(0..<9, id: \.self) { row in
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
