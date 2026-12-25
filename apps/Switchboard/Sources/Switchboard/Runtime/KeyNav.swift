import AppKit

/// Receives the keys while keyboard navigation is active.
final class KeyCatcherView: NSView {
    var onKey: ((NSEvent) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { onKey?(event) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onKey?(event)
        return true
    }
}

final class KeyCatcherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Keyboard navigation of the bar: a hotkey shows number/letter badges under each item;
/// type a badge, or move with ←→ and press Return, to open it. Esc cancels.
final class KeyNavController: NSObject, NSWindowDelegate {
    static let shared = KeyNavController()

    private var targets: [(UUID, NSRect)] = []
    private var badges: [NSPanel] = []
    private var badgeLabels: [NSTextField] = []
    private var catcher: KeyCatcherPanel?
    private var selected = 0
    private var timeoutWork: DispatchWorkItem?
    private(set) var isActive = false

    static let badgeKeys: [String] = ["1", "2", "3", "4", "5", "6", "7", "8", "9"] +
        "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { String($0) }

    func start() {
        if isActive { stop(); return }
        let settings = ConfigStore.shared.config.settings
        if settings.displayMode == .collapsed {
            StatusBarController.shared.openControlMenu()
            return
        }
        var t = FloatingBarController.shared.targets()
        if t.isEmpty { t = NotchBarController.shared.openTargets() }
        if t.isEmpty { t = StatusBarController.shared.menuBarTargets() }
        t = Array(t.prefix(KeyNavController.badgeKeys.count))
        guard !t.isEmpty else {
            HUD.shared.show(symbol: "keyboard", text: "No items to navigate")
            return
        }
        targets = t
        selected = 0
        isActive = true
        showBadges()
        showCatcher()
        updateSelection()
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    func stop() {
        timeoutWork?.cancel()
        isActive = false
        for b in badges { b.orderOut(nil) }
        badges = []
        badgeLabels = []
        catcher?.orderOut(nil)
        NotchBarController.shared.setOpen(false)
    }

    private func showBadges() {
        for (i, target) in targets.enumerated() {
            let rect = target.1
            let size = NSSize(width: 22, height: 20)
            // Below the item; above it if the item sits at the bottom of the screen.
            var origin = NSPoint(x: rect.midX - size.width / 2, y: rect.minY - size.height - 3)
            if let screen = NSScreen.screens.first(where: { NSPointInRect(NSPoint(x: rect.midX, y: rect.midY), $0.frame) }),
               origin.y < screen.frame.minY {
                origin.y = rect.maxY + 3
            }
            let p = NSPanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.ignoresMouseEvents = true
            p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            let label = NSTextField(labelWithString: KeyNavController.badgeKeys[i])
            label.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
            label.alignment = .center
            label.wantsLayer = true
            label.layer?.cornerRadius = 5
            label.frame = NSRect(origin: .zero, size: size)
            label.drawsBackground = true
            p.contentView = label
            p.orderFrontRegardless()
            badges.append(p)
            badgeLabels.append(label)
        }
    }

    private func showCatcher() {
        if catcher == nil {
            let p = KeyCatcherPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 30), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            p.delegate = self
            let fx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 360, height: 30))
            fx.material = .hudWindow
            fx.blendingMode = .behindWindow
            fx.state = .active
            fx.wantsLayer = true
            fx.layer?.cornerRadius = 8
            let view = KeyCatcherView(frame: fx.bounds)
            view.autoresizingMask = [.width, .height]
            let hint = NSTextField(labelWithString: "Type 1–9 / A–Z  ·  ← →  ·  ↩ open  ·  ⎋ cancel")
            hint.font = NSFont.systemFont(ofSize: 11, weight: .medium)
            hint.textColor = .secondaryLabelColor
            hint.alignment = .center
            hint.frame = NSRect(x: 8, y: 7, width: 344, height: 16)
            fx.addSubview(view)
            fx.addSubview(hint)
            p.contentView = fx
            view.onKey = { [weak self] e in self?.handle(e) }
            catcher = p
        }
        guard let p = catcher else { return }
        let first = targets[0].1
        let screen = NSScreen.screens.first(where: { NSPointInRect(NSPoint(x: first.midX, y: first.midY), $0.frame) }) ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: vf.midX - 180, y: vf.maxY - 30 - 34))
        }
        p.makeKeyAndOrderFront(nil)
        if let view = (p.contentView?.subviews.first { $0 is KeyCatcherView }) {
            p.makeFirstResponder(view)
        }
    }

    private func updateSelection() {
        for (i, label) in badgeLabels.enumerated() {
            let on = i == selected
            label.backgroundColor = on ? NSColor.controlAccentColor : NSColor.windowBackgroundColor
            label.textColor = on ? .white : .labelColor
        }
    }

    private func handle(_ e: NSEvent) {
        switch Int(e.keyCode) {
        case 53: stop(); return                          // Esc
        case 123, 126: move(-1); return                  // ← ↑
        case 124, 125, 48: move(1); return               // → ↓ Tab
        case 36, 76, 49: open(selected); return          // Return, Enter, Space
        default: break
        }
        let ch = (e.charactersIgnoringModifiers ?? "").uppercased()
        if let i = KeyNavController.badgeKeys.firstIndex(of: ch), i < targets.count {
            open(i)
        } else {
            NSSound.beep()
        }
    }

    private func move(_ d: Int) {
        guard !targets.isEmpty else { return }
        selected = (selected + d + targets.count) % targets.count
        updateSelection()
    }

    private func open(_ i: Int) {
        guard i >= 0 && i < targets.count else { return }
        let id = targets[i].0
        stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            StatusBarController.shared.activateBar(id)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if isActive { stop() }
    }
}
