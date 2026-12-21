import AppKit

/// Switches between menu bar, floating bar and collapsed display.
enum DisplayModes {
    static func set(_ mode: DisplayMode) {
        if ConfigStore.shared.config.settings.displayMode != mode {
            ConfigStore.shared.config.settings.displayMode = mode
        }
        let symbol: String
        switch mode {
        case .menuBar: symbol = "menubar.rectangle"
        case .floating: symbol = "rectangle.topthird.inset.filled"
        case .collapsed: symbol = "rectangle.compress.vertical"
        }
        HUD.shared.show(symbol: symbol, text: mode.label)
    }

    static func toggleFloating() {
        set(ConfigStore.shared.config.settings.displayMode == .floating ? .menuBar : .floating)
    }

    static func toggleCollapsed() {
        set(ConfigStore.shared.config.settings.displayMode == .collapsed ? .menuBar : .collapsed)
    }

    static func hotkeyEntries(_ config: Config) -> [HotkeyCenter.Entry] {
        var out: [HotkeyCenter.Entry] = []
        if let c = config.settings.displayModeHotkey {
            out.append(HotkeyCenter.Entry(combo: c, label: "Floating Bar / Menu Bar", key: "mode.floating") { DisplayModes.toggleFloating() })
        }
        if let c = config.settings.collapseHotkey {
            out.append(HotkeyCenter.Entry(combo: c, label: "Collapse All Items", key: "mode.collapse") { DisplayModes.toggleCollapsed() })
        }
        if let c = config.settings.focusBarHotkey {
            out.append(HotkeyCenter.Entry(combo: c, label: "Navigate Items with Keyboard", key: "mode.keynav") { KeyNavController.shared.start() })
        }
        return out
    }
}

final class FloatingBarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Lets the user drag the floating bar by its handle.
final class DragHandleView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.secondaryLabelColor.withAlphaComponent(0.6).setFill()
        let dot: CGFloat = 2.5
        let cols: [CGFloat] = [bounds.midX - 2.5, bounds.midX + 2.5]
        var y = bounds.midY - 6
        while y <= bounds.midY + 6 {
            for x in cols {
                NSBezierPath(ovalIn: NSRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)).fill()
            }
            y += 4
        }
    }
}

/// A draggable, always-on-top bar showing the visible items (an alternative to the menu bar,
/// useful on crowded or notched menu bars). Its position is remembered per display.
final class FloatingBarController: NSObject, NSWindowDelegate {
    static let shared = FloatingBarController()

    private var panel: FloatingBarPanel?
    private var stack: NSStackView?
    private var buttons: [UUID: NSButton] = [:]
    private var order: [UUID] = []
    private var size: FloatingSize = .medium
    private var showTitles = true
    private var placing = false
    private var saveWork: DispatchWorkItem?
    private var screenObserver: NSObjectProtocol?
    private static let lastScreenKey = "FloatingBarLastScreen"

    var isVisible: Bool { panel?.isVisible ?? false }

    /// nil hides the bar.
    func update(bars: [BarItem]?, settings: AppSettings) {
        guard let bars = bars else {
            panel?.orderOut(nil)
            return
        }
        let firstShow = panel == nil || !(panel?.isVisible ?? false)
        ensurePanel()
        let ids = bars.map { $0.id }
        if ids != order || size != settings.floatingSize || showTitles != settings.floatingShowTitles {
            size = settings.floatingSize
            showTitles = settings.floatingShowTitles
            rebuild(ids)
        } else {
            for id in ids { refreshAppearance(of: id) }
            resizeToFit()
        }
        if firstShow { place(settings: settings) }
        panel?.orderFrontRegardless()
    }

    private func ensurePanel() {
        if panel != nil { return }
        let p = FloatingBarPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 34),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.isMovable = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self

        let fx = NSVisualEffectView()
        fx.material = .menu
        fx.blendingMode = .behindWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 10
        fx.layer?.masksToBounds = true

        let handle = DragHandleView()
        handle.translatesAutoresizingMaskIntoConstraints = false
        let st = NSStackView()
        st.orientation = .horizontal
        st.spacing = 2
        st.alignment = .centerY
        st.translatesAutoresizingMaskIntoConstraints = false
        fx.addSubview(handle)
        fx.addSubview(st)
        NSLayoutConstraint.activate([
            handle.leadingAnchor.constraint(equalTo: fx.leadingAnchor, constant: 2),
            handle.topAnchor.constraint(equalTo: fx.topAnchor),
            handle.bottomAnchor.constraint(equalTo: fx.bottomAnchor),
            handle.widthAnchor.constraint(equalToConstant: 14),
            st.leadingAnchor.constraint(equalTo: handle.trailingAnchor, constant: 2),
            st.centerYAnchor.constraint(equalTo: fx.centerYAnchor)
        ])
        p.contentView = fx
        panel = p
        stack = st

        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            self.place(settings: ConfigStore.shared.config.settings)
        }
    }

    private func rebuild(_ ids: [UUID]) {
        guard let st = stack else { return }
        for v in st.arrangedSubviews { st.removeArrangedSubview(v); v.removeFromSuperview() }
        buttons = [:]
        order = ids
        for id in ids {
            let b = NSButton(title: "", target: self, action: #selector(clicked(_:)))
            b.isBordered = false
            b.bezelStyle = .inline
            b.setButtonType(.momentaryChange)
            b.identifier = NSUserInterfaceItemIdentifier(id.uuidString)
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
            b.imageScaling = .scaleProportionallyDown
            b.font = NSFont.systemFont(ofSize: size.fontSize, weight: .medium)
            b.heightAnchor.constraint(equalToConstant: size.height - 6).isActive = true
            st.addArrangedSubview(b)
            buttons[id] = b
            refreshAppearance(of: id)
        }
        if ids.isEmpty {
            let label = NSTextField(labelWithString: "No items")
            label.textColor = .secondaryLabelColor
            st.addArrangedSubview(label)
        }
        resizeToFit()
    }

    func refreshAppearance(of id: UUID) {
        guard let b = buttons[id], let bar = ConfigStore.shared.bar(id) else { return }
        let look = StatusBarController.appearance(bar, iconSize: size.iconSize)
        var title = look.title
        if title.isEmpty && showTitles && !bar.live.enabled { title = bar.name }
        b.image = look.image
        b.imagePosition = title.isEmpty ? .imageOnly : (look.image == nil ? .noImage : .imageLeading)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size.fontSize, weight: .medium),
            .foregroundColor: look.color ?? NSColor.labelColor
        ]
        b.attributedTitle = NSAttributedString(string: title.isEmpty ? "" : " " + title + " ", attributes: attrs)
        b.toolTip = bar.name
        b.contentTintColor = .labelColor
        resizeToFit()
    }

    private func resizeToFit() {
        guard let p = panel, let st = stack else { return }
        st.layoutSubtreeIfNeeded()
        let width = max(60, st.fittingSize.width + 14 + 2 + 8)
        let frame = p.frame
        if abs(frame.width - width) > 0.5 || abs(frame.height - size.height) > 0.5 {
            placing = true
            // Keep the top-left corner fixed while the content changes.
            p.setFrame(NSRect(x: frame.minX, y: frame.maxY - size.height, width: width, height: size.height), display: true)
            placing = false
        }
    }

    // MARK: Position per display

    static func key(for screen: NSScreen) -> String {
        "\(screen.localizedName)-\(Int(screen.frame.width))x\(Int(screen.frame.height))"
    }

    private func place(settings: AppSettings) {
        guard let p = panel else { return }
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let lastKey = UserDefaults.standard.string(forKey: FloatingBarController.lastScreenKey)
        let screen = screens.first(where: { FloatingBarController.key(for: $0) == lastKey }) ?? screens[0]
        let vf = screen.visibleFrame
        var origin: NSPoint
        if let saved = settings.floatingPositions[FloatingBarController.key(for: screen)] {
            origin = NSPoint(x: saved.x, y: saved.y)
        } else {
            origin = NSPoint(x: vf.midX - p.frame.width / 2, y: vf.maxY - p.frame.height - 8)
        }
        // Keep it on screen.
        origin.x = min(max(origin.x, vf.minX), vf.maxX - p.frame.width)
        origin.y = min(max(origin.y, vf.minY), vf.maxY - p.frame.height)
        placing = true
        p.setFrameOrigin(origin)
        placing = false
    }

    func windowDidMove(_ notification: Notification) {
        if placing { return }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.savePosition() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func savePosition() {
        guard let p = panel else { return }
        let center = NSPoint(x: p.frame.midX, y: p.frame.midY)
        guard let screen = NSScreen.screens.first(where: { NSPointInRect(center, $0.frame) }) ?? p.screen else { return }
        let key = FloatingBarController.key(for: screen)
        UserDefaults.standard.set(key, forKey: FloatingBarController.lastScreenKey)
        ConfigStore.shared.config.settings.floatingPositions[key] = FloatPoint(x: Double(p.frame.minX), y: Double(p.frame.minY))
    }

    // MARK: Clicks and menus

    @objc private func clicked(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let id = UUID(uuidString: raw), let bar = ConfigStore.shared.bar(id) else { return }
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || (event?.modifierFlags.contains(.option) ?? false) || (event?.modifierFlags.contains(.control) ?? false)
        if bar.mode == .button && !wantsMenu {
            if bar.isAppItem {
                var step = Step(type: .appAction)
                step.appPath = bar.appPath
                step.appAction = .open
                ActionRunner.shared.run(steps: [step], title: bar.name)
            } else if let first = bar.firstAction {
                ActionRunner.shared.run(node: first)
            } else {
                EditorWindowController.shared.show(selecting: id)
            }
            return
        }
        showMenu(for: id, from: sender)
    }

    private func showMenu(for id: UUID, from button: NSButton) {
        let menu = StatusBarController.shared.makeMenu(for: id)
        let y: CGFloat = button.isFlipped ? button.bounds.height + 4 : -4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: button)
    }

    /// Opens a bar's menu from the floating bar (hotkeys, keyboard navigation). False if not shown here.
    func popUpMenu(for id: UUID) -> Bool {
        guard isVisible, let b = buttons[id] else { return false }
        showMenu(for: id, from: b)
        return true
    }

    /// Screen rectangles of the floating buttons, left to right.
    func targets() -> [(UUID, NSRect)] {
        guard isVisible else { return [] }
        var out: [(UUID, NSRect)] = []
        for id in order {
            guard let b = buttons[id], let w = b.window else { continue }
            out.append((id, w.convertToScreen(b.convert(b.bounds, to: nil))))
        }
        return out
    }
}
