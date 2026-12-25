import AppKit

/// A panel that may sit over the menu bar.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Black, with rounded lower corners, so that it reads as part of the camera housing. Reports the pointer.
final class NotchTrayView: NSView {
    var onHover: ((Bool) -> Void)?
    var onClick: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.cornerRadius = 12
        layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        appearance = NSAppearance(named: .darkAqua)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
        setAccessibilityLabel("Switchboard items around the notch")
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
    override func mouseDown(with event: NSEvent) { onClick?() }
}

/// Notch mode: at rest nothing but a thin edge under the camera housing. Pointing at the notch (or the
/// keyboard-navigation shortcut) opens a tray with the items left, right and below it.
/// Without a notched display in use, the floating bar takes over.
final class NotchBarController: NSObject {
    static let shared = NotchBarController()

    private var panel: NotchPanel?
    private var view: NotchTrayView?
    private var buttons: [UUID: NSButton] = [:]
    private var order: [UUID] = []
    private var notch: LayoutRect?
    private var screenFrame = LayoutRect(x: 0, y: 0, width: 0, height: 0)
    private(set) var isOpen = false
    private var menuOpen = false
    private var pending: DispatchWorkItem?
    static let rowHeight = 30.0
    /// Edge below the notch at rest: visible, and easy to hit with the pointer.
    private static let lip = 4.0

    var isActive: Bool { panel?.isVisible ?? false }

    private static func rect(_ r: NSRect) -> LayoutRect { LayoutRect(x: Double(r.minX), y: Double(r.minY), width: Double(r.width), height: Double(r.height)) }
    private static func nsRect(_ r: LayoutRect) -> NSRect { NSRect(x: r.x, y: r.y, width: r.width, height: r.height) }

    static func notch(of s: NSScreen) -> LayoutRect? {
        NotchLogic.notch(screen: rect(s.frame), safeTop: Double(s.safeAreaInsets.top), left: s.auxiliaryTopLeftArea.map(rect), right: s.auxiliaryTopRightArea.map(rect))
    }

    /// The display with a notch, if one is in use (not when the lid is closed).
    static var notchedScreen: NSScreen? { NSScreen.screens.first { notch(of: $0) != nil } }

    /// nil hides it.
    func update(bars: [BarItem]?) {
        guard let bars = bars, let screen = NotchBarController.notchedScreen, let n = NotchBarController.notch(of: screen) else {
            pending?.cancel()
            panel?.orderOut(nil)
            isOpen = false
            return
        }
        notch = n
        screenFrame = NotchBarController.rect(screen.frame)
        ensurePanel()
        let ids = bars.map { $0.id }
        if ids != order {
            order = ids
            for b in buttons.values { b.removeFromSuperview() }
            buttons = [:]
            for id in ids { addButton(id) }
        }
        for id in ids { style(id) }
        layout()
        panel?.orderFrontRegardless()
    }

    private func ensurePanel() {
        if panel != nil { return }
        let p = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.isMovable = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let v = NotchTrayView(frame: p.contentRect(forFrameRect: p.frame))
        v.onHover = { [weak self] inside in self?.hover(inside) }
        v.onClick = { [weak self] in self?.setOpen(true) }
        p.contentView = v
        panel = p
        view = v
    }

    private func addButton(_ id: UUID) {
        let b = NSButton(title: "", target: self, action: #selector(clicked(_:)))
        b.isBordered = false
        b.setButtonType(.momentaryChange)
        b.identifier = NSUserInterfaceItemIdentifier(id.uuidString)
        b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        b.imageScaling = .scaleProportionallyDown
        b.lineBreakMode = .byTruncatingTail
        b.contentTintColor = .white
        view?.addSubview(b)
        buttons[id] = b
    }

    private func style(_ id: UUID) {
        guard let b = buttons[id], let bar = ConfigStore.shared.bar(id) else { return }
        let look = StatusBarController.appearance(bar, iconSize: 16)
        b.image = look.image
        b.imagePosition = look.title.isEmpty ? .imageOnly : (look.image == nil ? .noImage : .imageLeading)
        b.attributedTitle = NSAttributedString(string: look.title.isEmpty ? "" : " " + look.title,
                                               attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: look.color ?? NSColor.white])
        b.toolTip = bar.name
        b.setAccessibilityLabel(bar.name)
    }

    func refreshAppearance(of id: UUID) {
        guard isActive, buttons[id] != nil else { return }
        style(id)
        if isOpen { layout() }
    }

    private func layout() {
        guard let p = panel, let n = notch else { return }
        for b in buttons.values { b.isHidden = !isOpen }
        guard isOpen else {
            p.setFrame(NotchBarController.nsRect(LayoutRect(x: n.x, y: n.y - NotchBarController.lip, width: n.width, height: n.height + NotchBarController.lip)), display: true)
            return
        }
        let widths = order.map { id in min(180, max(30, Double(buttons[id]?.intrinsicContentSize.width ?? 0) + 12)) }
        let tray = NotchLogic.tray(notch: n, screen: screenFrame, widths: widths, rowHeight: NotchBarController.rowHeight)
        p.setFrame(NotchBarController.nsRect(tray.panel), display: true)
        for (i, id) in order.enumerated() { buttons[id]?.frame = NotchBarController.nsRect(tray.items[i]) }
    }

    // MARK: Opening and closing

    private func hover(_ inside: Bool) {
        pending?.cancel()
        // A pointer just passing by doesn't open it; a short slip outside doesn't close it.
        let w = DispatchWorkItem { [weak self] in self?.setOpen(inside) }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.12 : 0.4), execute: w)
    }

    func setOpen(_ open: Bool) {
        if !open && (menuOpen || KeyNavController.shared.isActive) { return }
        pending?.cancel()
        guard isActive, open != isOpen else { return }
        isOpen = open
        layout()
    }

    /// For the keyboard: opens the tray and returns the items' places on screen.
    func openTargets() -> [(UUID, NSRect)] {
        guard isActive else { return [] }
        setOpen(true)
        return order.compactMap { id in
            guard let b = buttons[id], let w = b.window else { return nil }
            return (id, w.convertToScreen(b.convert(b.bounds, to: nil)))
        }
    }

    // MARK: Clicks

    @objc private func clicked(_ sender: NSButton) {
        guard let id = sender.identifier.flatMap({ UUID(uuidString: $0.rawValue) }), let bar = ConfigStore.shared.bar(id) else { return }
        let e = NSApp.currentEvent
        let wantsMenu = e?.type == .rightMouseUp || (e?.modifierFlags.intersection([.option, .control]).isEmpty == false)
        if bar.mode == .button && !wantsMenu {
            setOpen(false)
            StatusBarController.runClick(bar)
        } else {
            showMenu(id, sender)
        }
    }

    private func showMenu(_ id: UUID, _ b: NSButton) {
        menuOpen = true
        StatusBarController.shared.makeMenu(for: id).popUp(positioning: nil, at: NSPoint(x: 0, y: b.isFlipped ? b.bounds.height + 4 : -4), in: b)
        menuOpen = false
        // The pointer left the tray while the menu was open, and nobody reported it.
        if let p = panel, !NSMouseInRect(NSEvent.mouseLocation, p.frame, false) { hover(false) }
    }

    func popUpMenu(for id: UUID) -> Bool {
        guard isActive, let b = buttons[id] else { return false }
        setOpen(true)
        showMenu(id, b)
        return true
    }
}
