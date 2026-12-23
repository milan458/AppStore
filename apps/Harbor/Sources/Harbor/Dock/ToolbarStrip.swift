import AppKit
import SwiftUI

// v1.8 toolbar: a strip beside the dock with the Mac's controls and commands for the app in front.

/// One command: a keyboard shortcut of the app in front.
struct AppCommand: Identifiable {
    let title: String
    let symbol: String
    let key: String
    let flags: CGEventFlags

    var id: String { title }

    init(_ title: String, _ symbol: String, _ key: String, _ flags: CGEventFlags = .maskCommand) {
        self.title = title
        self.symbol = symbol
        self.key = key
        self.flags = flags
    }

    private static let shift: CGEventFlags = [.maskCommand, .maskShift]
    private static let option: CGEventFlags = [.maskCommand, .maskAlternate]
    private static let control: CGEventFlags = [.maskCommand, .maskControl]

    static let undo = AppCommand("Undo", "arrow.uturn.backward", "z")
    static let redo = AppCommand("Redo", "arrow.uturn.forward", "z", shift)
    static let find = AppCommand("Find", "magnifyingglass", "f")
    static let save = AppCommand("Save", "square.and.arrow.down", "s")

    private static let general: [AppCommand] = [
        AppCommand("New", "plus", "n"), AppCommand("Open", "folder", "o"), save, undo, redo,
        AppCommand("Copy", "doc.on.doc", "c"), AppCommand("Paste", "doc.on.clipboard", "v"), find,
        AppCommand("Print", "printer", "p"), AppCommand("Close", "xmark", "w")
    ]

    private static let browser: [AppCommand] = [
        AppCommand("Back", "chevron.left", "["), AppCommand("Forward", "chevron.right", "]"),
        AppCommand("Reload", "arrow.clockwise", "r"), AppCommand("New Tab", "plus.square.on.square", "t"),
        AppCommand("Reopen Tab", "arrow.uturn.backward.square", "t", shift), AppCommand("Address", "link", "l"), find,
        AppCommand("Zoom In", "plus.magnifyingglass", "+"), AppCommand("Zoom Out", "minus.magnifyingglass", "-"),
        AppCommand("Bookmark", "bookmark", "d"), AppCommand("Close Tab", "xmark", "w")
    ]

    private static let mail: [AppCommand] = [
        AppCommand("New Mail", "square.and.pencil", "n"), AppCommand("Reply", "arrowshape.turn.up.left", "r"),
        AppCommand("Reply All", "arrowshape.turn.up.left.2", "r", shift), AppCommand("Forward", "arrowshape.turn.up.right", "f", shift),
        AppCommand("Get Mail", "arrow.down.circle", "n", shift), AppCommand("Unread", "envelope.badge", "u", shift),
        AppCommand("Archive", "archivebox", "a", control), AppCommand("Search", "magnifyingglass", "f", option)
    ]

    private static let code: [AppCommand] = [
        AppCommand("Go to File", "doc.text.magnifyingglass", "p"), AppCommand("Commands", "command", "p", shift), save, undo, redo, find,
        AppCommand("Find All", "text.magnifyingglass", "f", shift), AppCommand("Sidebar", "sidebar.left", "b"),
        AppCommand("Terminal", "terminal", "j"), AppCommand("Comment", "text.bubble", "/")
    ]

    private static let office: [AppCommand] = [
        AppCommand("Bold", "bold", "b"), AppCommand("Italic", "italic", "i"), AppCommand("Underline", "underline", "u"),
        undo, redo, find, save, AppCommand("Duplicate", "plus.square.on.square", "d"), AppCommand("Print", "printer", "p")
    ]

    private static let terminal: [AppCommand] = [
        AppCommand("New Window", "macwindow.badge.plus", "n"), AppCommand("New Tab", "plus.square.on.square", "t"),
        AppCommand("Clear", "eraser", "k"), find, AppCommand("Bigger", "textformat.size.larger", "+"),
        AppCommand("Smaller", "textformat.size.smaller", "-"), AppCommand("Close", "xmark", "w")
    ]

    static func commands(for bundleID: String) -> [AppCommand] {
        switch bundleID {
        case "com.apple.finder":
            return [
                AppCommand("New Window", "macwindow.badge.plus", "n"), AppCommand("New Folder", "folder.badge.plus", "n", shift),
                AppCommand("Back", "chevron.left", "["), AppCommand("Enclosing", "arrow.up", "up"),
                AppCommand("Quick Look", "eye", "y"), AppCommand("Get Info", "info.circle", "i"),
                AppCommand("Duplicate", "plus.square.on.square", "d"), AppCommand("Copy Path", "link", "c", option),
                AppCommand("Hidden Files", "eye.slash", ".", shift), AppCommand("Go To", "arrow.right.circle", "g", shift)
            ]
        case "com.apple.Safari", "com.google.Chrome", "company.thebrowser.Browser", "com.microsoft.edgemac", "com.brave.Browser",
             "org.mozilla.firefox", "com.vivaldi.Vivaldi", "com.operasoftware.Opera":
            return browser
        case "com.apple.mail":
            return mail
        case "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92":
            return code
        case "com.apple.dt.Xcode":
            return [
                AppCommand("Run", "play.fill", "r"), AppCommand("Stop", "stop.fill", "."), AppCommand("Build", "hammer", "b"),
                AppCommand("Test", "checkmark.diamond", "u"), AppCommand("Open Quickly", "doc.text.magnifyingglass", "o", shift),
                AppCommand("Clean", "trash", "k", shift), AppCommand("Sidebar", "sidebar.left", "0"), undo, redo, find
            ]
        case "com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty":
            return terminal
        case "com.apple.iWork.Pages", "com.apple.iWork.Numbers", "com.apple.iWork.Keynote",
             "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint", "com.apple.TextEdit":
            return office
        case "com.apple.Notes":
            return [
                AppCommand("New Note", "square.and.pencil", "n"), AppCommand("Checklist", "checklist", "l", shift),
                AppCommand("Title", "textformat.size.larger", "t", shift), AppCommand("Heading", "textformat", "h", shift),
                AppCommand("Bold", "bold", "b"), AppCommand("Italic", "italic", "i"), undo, redo,
                AppCommand("Search", "magnifyingglass", "f", option)
            ]
        case "com.figma.Desktop":
            return [
                AppCommand("Frame", "crop", "f", []), AppCommand("Rectangle", "rectangle", "r", []), AppCommand("Text", "textformat", "t", []),
                AppCommand("Pen", "pencil.tip", "p", []), AppCommand("Move", "cursorarrow", "v", []), AppCommand("Comment", "text.bubble", "c", []),
                AppCommand("Group", "square.on.square.dashed", "g"), AppCommand("Component", "diamond", "k", option),
                AppCommand("Auto Layout", "rectangle.split.3x1", "a", .maskShift), undo, redo
            ]
        case "com.tinyspeck.slackmacgap", "com.hnc.Discord":
            return [
                AppCommand("Jump To", "magnifyingglass", "k"), AppCommand("Back", "chevron.left", "["), AppCommand("Forward", "chevron.right", "]"),
                find, AppCommand("Mute", "mic.slash", "m", shift), AppCommand("Settings", "gearshape", ",")
            ]
        case "com.apple.Music", "com.spotify.client":
            return [
                AppCommand("Play", "playpause", " ", []), AppCommand("Next", "forward", "right"), AppCommand("Previous", "backward", "left"),
                AppCommand("Louder", "speaker.plus", "up"), AppCommand("Quieter", "speaker.minus", "down")
            ]
        case "com.apple.Preview":
            return [
                AppCommand("Rotate", "rotate.right", "r"), AppCommand("Zoom In", "plus.magnifyingglass", "+"),
                AppCommand("Zoom Out", "minus.magnifyingglass", "-"), AppCommand("Fit", "arrow.up.left.and.arrow.down.right", "9"),
                AppCommand("Markup", "pencil.tip.crop.circle", "a", shift), find, save, AppCommand("Print", "printer", "p")
            ]
        case "com.apple.iCal":
            return [
                AppCommand("New Event", "plus", "n"), AppCommand("Today", "calendar", "t"), AppCommand("Day", "1.square", "1"),
                AppCommand("Week", "7.square", "2"), AppCommand("Month", "square.grid.3x3", "3"),
                AppCommand("Earlier", "chevron.left", "left"), AppCommand("Later", "chevron.right", "right"), find
            ]
        default:
            return general
        }
    }
}

// MARK: - The window

final class ToolbarPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 60), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        sharingType = ScreenPrivacy.sharing
    }

    // It must never take the keyboard: its commands go to the app that has it.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The strip of one dock. It is there while the setting is on and the dock is showing.
@MainActor
final class ToolbarStrip {
    private var panel: ToolbarPanel?
    private var shown = false
    private var generation = 0
    private weak var owner: DockController?
    private var timer: Timer?
    private var vertical: Bool?
    /// Between the dock and the strip; more where magnified icons need the room.
    private var gap: CGFloat = 8

    /// How long the buttons are together. The strip is that long where the display has the room.
    private var length: CGFloat = 720

    static let thickness: CGFloat = 66
    static let margin: CGFloat = 16

    init(owner: DockController) { self.owner = owner }

    /// The pointer on the strip keeps an auto-hiding dock out.
    func contains(_ mouse: NSPoint) -> Bool {
        guard shown, let panel = panel else { return false }
        return panel.frame.insetBy(dx: ToolbarStrip.margin - gap, dy: ToolbarStrip.margin - gap).contains(mouse)
    }

    /// Called after every layout and whenever the dock shows or hides.
    func sync(band: NSRect, side: AnchorSide, overflow: CGFloat, screen: NSRect, visible: NSRect, wanted: Bool) {
        guard wanted, let dock = owner?.panel else {
            hide()
            return
        }
        let panel = self.panel ?? make(vertical: side.isVertical)
        self.panel = panel
        if panel.level != dock.level { panel.level = dock.level }
        if panel.collectionBehavior != dock.collectionBehavior { panel.collectionBehavior = dock.collectionBehavior }
        if vertical != side.isVertical {
            vertical = side.isVertical
            (panel.contentView as? FirstMouseHostingView<ToolbarView>)?.rootView = view(vertical: side.isVertical)
        }
        gap = max(8, overflow + 6)
        let frame = ToolbarStrip.place(band: band, side: side, length: length, gap: gap, screen: screen, visible: visible)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        guard !shown else { return }
        shown = true
        generation += 1
        SystemControls.shared.refresh(devices: true)
        startTimer()
        panel.alphaValue = 0
        // Under the dock, whose name labels reach over the strip.
        panel.order(.below, relativeTo: dock.windowNumber)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = HarborMotion.reduced ? 0.1 : 0.2
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        guard shown, let panel = panel else { return }
        shown = false
        generation += 1
        let current = generation
        timer?.invalidate()
        timer = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self = self, self.generation == current else { return }
                self.panel?.orderOut(nil)
            }
        })
    }

    func close() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
        shown = false
    }

    #if DEBUG
    var debugFrame: NSRect? { shown ? panel?.frame.insetBy(dx: ToolbarStrip.margin, dy: ToolbarStrip.margin) : nil }
    #endif

    private func view(vertical: Bool) -> ToolbarView {
        ToolbarView(vertical: vertical, dockID: owner?.dockID) { [weak self] length in
            guard let self = self, abs(length - self.length) > 0.5 else { return }
            self.length = length
            // Not while SwiftUI is laying out.
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.owner?.syncStrip() }
            }
        }
    }

    private func make(vertical: Bool) -> ToolbarPanel {
        let p = ToolbarPanel()
        let host = FirstMouseHostingView(rootView: view(vertical: vertical))
        host.sizingOptions = []
        p.contentView = host
        return p
    }

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                RunningAppsMonitor.shared.checkFront()
                // Not while a slider is being dragged.
                if NSEvent.pressedMouseButtons == 0 { SystemControls.shared.refresh(devices: false) }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Beside the dock, centred on it and as long as its buttons. Includes the shadow's margin.
    static func place(band: NSRect, side: AnchorSide, length: CGFloat, gap: CGFloat, screen: NSRect, visible: NSRect) -> NSRect {
        let area = NSRect(x: screen.minX + 8, y: screen.minY + 8, width: screen.width - 16, height: visible.maxY - screen.minY - 16)
        var r: NSRect
        if side.isVertical {
            let h = min(area.height, max(thickness, length))
            r = NSRect(x: side == .left ? band.maxX + gap : band.minX - gap - thickness, y: band.midY - h / 2, width: thickness, height: h)
            r.origin.y = min(max(r.minY, area.minY), area.maxY - h)
        } else {
            let w = min(area.width, max(thickness, length))
            r = NSRect(x: band.midX - w / 2, y: side == .bottom ? band.maxY + gap : band.minY - gap - thickness, width: w, height: thickness)
            r.origin.x = min(max(r.minX, area.minX), area.maxX - w)
        }
        return NSRect(x: r.minX.rounded(), y: r.minY.rounded(), width: r.width, height: r.height).insetBy(dx: -margin, dy: -margin)
    }
}

// MARK: - What's in it

struct ToolbarView: View {
    let vertical: Bool
    let dockID: UUID?
    let onLength: (CGFloat) -> Void
    @State private var length: CGFloat = 0
    @ObservedObject private var controls = SystemControls.shared
    @ObservedObject private var running = RunningAppsMonitor.shared
    @ObservedObject private var store = HarborStore.shared

    private var front: NSRunningApplication? { running.workingApp }

    /// The app has to be in front for its shortcut to reach the right window.
    private func run(_ command: AppCommand, in app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != pid else {
            if !KeySender.send(command.key, command.flags, to: pid) { controls.needAccess() }
            return
        }
        app.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            MainActor.assumeIsolated {
                // Still not there: better to do nothing than to press keys in another app.
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                if !KeySender.send(command.key, command.flags, to: pid) { SystemControls.shared.needAccess() }
            }
        }
    }

    private var shown: [SystemControl] {
        controls.available.filter { !store.state.settings.toolbarHidden.contains($0.rawValue) }
    }

    var body: some View {
        let theme = store.state.widgets.theme
        let skin = store.state.docks.first { $0.id == dockID }?.resolved(dark: SystemLook.isDark).panelSkin(theme) ?? PanelSkin(theme: theme)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
        ScrollView(vertical ? .vertical : .horizontal, showsIndicators: false) {
            stack {
                ForEach(shown) { control in
                    if control.isSlider {
                        if vertical { SliderButton(control: control) } else { LevelSlider(control: control) }
                    } else if control == .media {
                        mediaKeys
                    } else {
                        ToolButton(title: control.label, symbol: control.symbol, on: controls.on[control] ?? false, help: control.title) {
                            controls.press(control)
                        }
                    }
                }
                customize
                if let app = front {
                    Capsule().fill(Color.primary.opacity(0.16)).frame(width: vertical ? 34 : 1, height: vertical ? 1 : 34).padding(4)
                    Image(nsImage: IconCache.icon(for: app)).resizable().interpolation(.high).frame(width: 30, height: 30)
                        .help("Commands for \(app.localizedName ?? "this app")")
                    if !WindowAX.isTrusted {
                        allowButton
                    } else {
                        ForEach(AppCommand.commands(for: app.bundleIdentifier ?? "")) { command in
                            ToolButton(title: command.title, symbol: command.symbol, help: command.title) {
                                run(command, in: app)
                            }
                        }
                    }
                }
            }
            .padding(vertical ? .vertical : .horizontal, 12)
            .frame(minWidth: vertical ? ToolbarStrip.thickness : nil, minHeight: vertical ? nil : ToolbarStrip.thickness)
            .fixedSize(horizontal: !vertical, vertical: vertical)
            .background {
                GeometryReader { geo in
                    let now = vertical ? geo.size.height : geo.size.width
                    Color.clear
                        .onAppear { measured(now) }
                        .onChange(of: now) { _, new in measured(new) }
                }
            }
        }
        .mask { GeometryReader { geo in fade(over: vertical ? geo.size.height : geo.size.width) } }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(skin.background))
        .overlay {
            if !controls.notice.isEmpty { noticeView(shape, skin) }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(skin.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.28), radius: 8, y: 2)
        .padding(ToolbarStrip.margin)
        .environment(\.colorScheme, skin.colorScheme)
        .environment(\.panelTheme, skin.theme)
    }

    private func measured(_ now: CGFloat) {
        length = now
        onLength(now)
    }

    /// Where the display is too short for every button, the far end fades: there is more to scroll to.
    private func fade(over space: CGFloat) -> LinearGradient {
        let cut = length > space + 1
        return LinearGradient(stops: [
            Gradient.Stop(color: .black, location: 0),
            Gradient.Stop(color: .black, location: cut ? max(0.5, 1 - 34 / max(1, space)) : 1),
            Gradient.Stop(color: cut ? .clear : .black, location: 1)
        ], startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing)
    }

    private var mediaKeys: some View {
        let stack = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return stack {
            ForEach([MediaKey.previous, .playPause, .next], id: \.self) { key in
                ToolButton(title: "", symbol: key.symbol, help: key.help) { controls.media(key) }
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    /// Which controls are shown.
    private var customize: some View {
        Menu {
            ForEach(controls.available) { control in
                Toggle(control.title, isOn: Binding(
                    get: { !store.state.settings.toolbarHidden.contains(control.rawValue) },
                    set: { on in
                        if on {
                            store.state.settings.toolbarHidden.removeAll { $0 == control.rawValue }
                        } else {
                            store.state.settings.toolbarHidden.append(control.rawValue)
                        }
                    }
                ))
            }
            Divider()
            Button("Close Toolbar") { store.state.settings.toolbarOpen = false }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 26, height: 44).contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Choose what the toolbar shows")
    }

    private var allowButton: some View {
        Button {
            PermissionCenter.shared.request(.accessibility)
        } label: {
            Text(vertical ? "Allow…" : "Allow Accessibility to use this app's commands").font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Capsule().fill(Color.primary.opacity(0.1)))
        }
        .buttonStyle(TilePressStyle())
    }

    private func noticeView(_ shape: RoundedRectangle, _ skin: PanelSkin) -> some View {
        ZStack {
            shape.fill(skin.background)
            let stack = vertical ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            stack {
                if !vertical { Text(controls.notice).font(.system(size: 12)) }
                Button("Allow…") {
                    controls.notice = ""
                    PermissionCenter.shared.request(.accessibility)
                }
                Button("Not Now") { controls.notice = "" }
            }
            .controlSize(.small)
        }
    }
}

private struct ToolButton: View {
    let title: String
    let symbol: String
    var on = false
    let help: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.panelTheme) private var panelTheme

    var body: some View {
        let theme = panelTheme ?? HarborStore.shared.state.widgets.theme
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(height: 20)
                if !title.isEmpty { Text(title).font(.system(size: 9, weight: .medium)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(on ? HarborTheme.chipText(theme) : Color.primary)
            .padding(.horizontal, 7)
            .frame(minWidth: 40, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(on ? HarborTheme.chipFill(theme) : Color.primary.opacity(hover ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Drag anywhere on it; a click on its symbol mutes.
private struct LevelSlider: View {
    let control: SystemControl
    @ObservedObject private var controls = SystemControls.shared

    private var silent: Bool { control == .volume && controls.muted }

    var body: some View {
        let value = silent ? 0 : (controls.levels[control] ?? 0)
        HStack(spacing: 6) {
            Button { if control == .volume { controls.press(.volume) } } label: {
                Image(systemName: silent ? "speaker.slash.fill" : control.symbol).font(.system(size: 13, weight: .medium)).frame(width: 20, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TilePressStyle())
            .allowsHitTesting(control == .volume)
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.14)).frame(height: 6)
                    Capsule().fill(Color.primary.opacity(0.85)).frame(width: max(6, width * CGFloat(value)), height: 6)
                    Circle().fill(Color.white).frame(width: 14, height: 14)
                        .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                        .offset(x: (width - 14) * CGFloat(value))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    controls.setLevel(control, Double(min(1, max(0, (g.location.x - 7) / max(1, width - 14)))))
                })
            }
            .frame(width: 84, height: 30)
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
        .disabled(controls.levels[control] == nil)
        .opacity(controls.levels[control] == nil ? 0.45 : 1)
        .help(control.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(control.title)
        .accessibilityValue("\(Int(value * 100)) percent")
        .accessibilityAdjustableAction { direction in
            controls.setLevel(control, min(1, max(0, value + (direction == .increment ? 0.1 : -0.1))))
        }
    }
}

/// In a strip beside a side dock there is no room for a slider: plus and minus instead.
private struct SliderButton: View {
    let control: SystemControl
    @ObservedObject private var controls = SystemControls.shared

    var body: some View {
        let value = controls.levels[control] ?? 0
        VStack(spacing: 2) {
            step("plus", value + 0.0625)
            Image(systemName: control == .volume && controls.muted ? "speaker.slash.fill" : control.symbol).font(.system(size: 13, weight: .medium))
            Text("\(Int((value * 100).rounded()))").font(.system(size: 9, weight: .medium)).monospacedDigit()
            step("minus", value - 0.0625)
        }
        .padding(.vertical, 4)
        .frame(width: 40)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
        .help(control.title)
    }

    private func step(_ symbol: String, _ value: Double) -> some View {
        Button { controls.setLevel(control, min(1, max(0, value))) } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).frame(width: 40, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(TilePressStyle())
        .accessibilityLabel("\(control.title) \(symbol == "plus" ? "up" : "down")")
    }
}

/// The dock tile that opens and closes the strip.
struct ToolbarTile: View {
    let tile: CGFloat
    let side: AnchorSide
    @ObservedObject private var store = HarborStore.shared

    private var symbol: String {
        let open = store.state.settings.toolbarOpen
        switch side {
        case .bottom: return open ? "chevron.down" : "chevron.up"
        case .top: return open ? "chevron.up" : "chevron.down"
        case .left: return open ? "chevron.left" : "chevron.right"
        case .right: return open ? "chevron.right" : "chevron.left"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: tile * 0.24, style: .continuous)
        ZStack {
            shape.fill(Color.primary.opacity(store.state.settings.toolbarOpen ? 0.22 : 0.12))
            shape.strokeBorder(Color.primary.opacity(0.16))
            VStack(spacing: tile * 0.06) {
                Image(systemName: symbol).font(.system(size: tile * 0.2, weight: .bold))
                Image(systemName: "slider.horizontal.3").font(.system(size: tile * 0.26, weight: .medium))
            }
            .foregroundStyle(Color.primary.opacity(0.85))
        }
        .padding(2)
    }
}
