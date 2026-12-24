import AppKit
import ApplicationServices
import Combine

/// Creates one DockController per (enabled dock × assigned screen) and drives mouse tracking.
@MainActor
final class DockManager {
    static let shared = DockManager()

    private var controllers: [String: DockController] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    private var slowTimer: Timer?
    private var screenObserver: NSObjectProtocol?
    private var menuObservers: [NSObjectProtocol] = []
    /// True while any menu (a tile's context menu, the status menu) is tracking.
    /// Docks stay put and previews stay closed while it is open.
    private(set) var menuOpen = false

    func start() {
        PulledWidgets.shared.start()
        AgentPet.shared.start()
        HarborStore.shared.$state
            .map { $0.settings.hiddenFromCapture }
            .removeDuplicates()
            .sink { _ in
                DispatchQueue.main.async {
                    ScreenPrivacy.apply()
                }
            }
            .store(in: &cancellables)
        // An app that has stopped answering must not hold LagoonDock up for the default six seconds.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
        HarborStore.shared.$state
            .combineLatest(LicenseCenter.shared.$isUnlocked)
            .map { state, unlocked -> [DockConfig] in
                state.settings.docksHidden || !unlocked ? [] : state.docks
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] docks in
                self?.sync(docks: docks)
            }
            .store(in: &cancellables)

        LiveLooks.shared.start()
        // v1.13: docks set to Automatic change with Light and Dark Mode.
        NSApp.publisher(for: \.effectiveAppearance)
            .map { _ in SystemLook.isDark }
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.screensChanged(clearIcons: false) }
            .store(in: &cancellables)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.screensChanged()
            }
        }

        let center = NotificationCenter.default
        menuObservers.append(center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard (note.object as? NSMenu)?.supermenu == nil else { return }
                self?.menuOpen = true
                WindowPreviewController.shared.hide()
            }
        })
        menuObservers.append(center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard (note.object as? NSMenu)?.supermenu == nil else { return }
                self?.menuOpen = false
            }
        })

        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        let slow = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.slowTick()
            }
        }
        RunLoop.main.add(slow, forMode: .common)
        slowTimer = slow
    }

    func screensChanged(clearIcons: Bool = true) {
        if clearIcons { IconCache.clear() }
        let docks = HarborStore.shared.settings.docksHidden || !LicenseCenter.shared.isUnlocked ? [] : HarborStore.shared.state.docks
        sync(docks: docks)
    }

    func screens(for dock: DockConfig) -> [NSScreen] {
        let all = NSScreen.screens
        switch dock.displayMode {
        case .main:
            if let first = all.first { return [first] }
            return []
        case .all:
            return all
        case .specific:
            return all.filter { dock.displayIDs.contains($0.harborID) }
        }
    }

    // MARK: Trying a look on

    /// A dock wearing a look the pointer is on in Settings. Never saved.
    private(set) var trial: DockConfig?
    private var pendingTrial: DispatchWorkItem?

    /// Shows `config`'s colours and shape on the real dock; nil puts its own back. A short wait
    /// keeps the dock steady while the pointer crosses several looks.
    func tryOn(_ config: DockConfig?, now: Bool = false) {
        pendingTrial?.cancel()
        pendingTrial = nil
        guard config != trial else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.trial = config
                SettingsTrial.shared.config = config
                self?.screensChanged(clearIcons: false)
            }
        }
        if now {
            work.perform()
        } else {
            pendingTrial = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (config == nil ? 0.16 : 0.07), execute: work)
        }
    }

    func sync(docks saved: [DockConfig]) {
        let dark = SystemLook.isDark
        let docks = saved.map { dock -> DockConfig in
            guard let trial = trial, trial.id == dock.id else { return dock.resolved(dark: dark) }
            var worn = dock
            worn.takeLook(from: trial)
            return worn.resolved(dark: dark)
        }
        var wanted: [String: (DockConfig, NSScreen)] = [:]
        for dock in docks where dock.enabled {
            for screen in screens(for: dock) {
                wanted[dock.id.uuidString + "|" + screen.harborID] = (dock, screen)
            }
        }
        let existingKeys = Array(controllers.keys)
        for key in existingKeys where wanted[key] == nil {
            controllers[key]?.close()
            controllers.removeValue(forKey: key)
        }
        for (key, pair) in wanted {
            if let controller = controllers[key] {
                controller.update(config: pair.0, screen: pair.1)
            } else {
                controllers[key] = DockController(config: pair.0, screen: pair.1)
            }
        }
        // v1.2: the macOS Dock auto-hides while any shown dock swaps with it.
        PulledWidgets.shared.sync()
        SystemDockSwap.shared.update(wanted: docks.contains { $0.enabled && $0.swapsWithSystemDock })
    }

    func controller(dockID: UUID, screenID: String) -> DockController? {
        controllers[dockID.uuidString + "|" + screenID]
    }

    var allControllers: [DockController] {
        Array(controllers.values)
    }

    /// Opens a widget's panel from a shortcut, on the display with the pointer if it has one there.
    func openWidget(_ kind: WidgetKind) -> Bool {
        let mouse = NSEvent.mouseLocation
        let here = NSScreen.screens.first { $0.frame.contains(mouse) }?.harborID
        let ordered = controllers.values.sorted { a, b in a.screenID == here && b.screenID != here }
        return ordered.contains { $0.openWidget(kind) }
    }

    #if DEBUG
    /// Stands in for the real pointer while snapshots are recorded.
    static var debugMouse: NSPoint?
    #endif

    private func tick() {
        #if DEBUG
        let mouse = DockManager.debugMouse ?? NSEvent.mouseLocation
        #else
        let mouse = NSEvent.mouseLocation
        #endif
        let now = Date()
        for controller in controllers.values {
            controller.tick(mouse: mouse, now: now)
        }
        DockFlyout.shared.tick(mouse: mouse, now: now)
        PulledWidgets.shared.tick(mouse: mouse)
        AgentPet.shared.tick(mouse: mouse)
    }

    private var lastSystemDockFrame: NSRect?
    private var lastDockSignature = ""
    private var dockPrefObserver: NSObjectProtocol?

    /// v1.3: re-place docks when the macOS Dock's auto-hide, size, position or magnification
    /// changes. The Dock posts `com.apple.dock.prefchanged`; the slow tick is the backstop.
    private func observeSystemDockPrefs() {
        guard dockPrefObserver == nil else { return }
        dockPrefObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.dock.prefchanged"), object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                // The Dock animates into place; look again once it has settled.
                for delay in [0.3, 1.2] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        MainActor.assumeIsolated { DockManager.shared.checkSystemDock(force: true) }
                    }
                }
            }
        }
    }

    func checkSystemDock(force: Bool) {
        if force { SystemDockPresence.invalidate() }
        let signature = SystemDockPresence.signature
        guard signature != lastDockSignature else { return }
        lastDockSignature = signature
        for controller in controllers.values { controller.refreshScreenGeometry() }
    }

    private func slowTick() {
        guard !controllers.isEmpty else { return }
        observeSystemDockPrefs()
        checkSystemDock(force: false)
        if controllers.values.contains(where: { $0.model.config.besideSystemDock || $0.model.config.swapsWithSystemDock }) {
            SystemDockGeometry.invalidate()
            let frame = SystemDockGeometry.frame
            if frame != lastSystemDockFrame {
                lastSystemDockFrame = frame
                for controller in controllers.values where controller.model.config.besideSystemDock {
                    controller.relayout()
                }
            }
        }
        let shown = controllers.values.map { $0.model.config }
        if shown.contains(where: { $0.items.contains { $0.kind == .trash } }) { TrashStore.shared.checkFull() }
        if shown.contains(where: { $0.showMinimized }) { MinimizedWindows.shared.refresh() }
        let fullscreen = FullScreenDetector.screenIDs()
        for controller in controllers.values {
            controller.setFullscreenHidden(fullscreen.contains(controller.screenID))
        }
        BigWindows.update(Array(controllers.values), fullscreen: fullscreen)
    }

    /// v1.2: real full-screen detection lives in `FullScreenDetector` (DockBehavior.swift).
    static func fullscreenScreenIDs() -> Set<String> {
        FullScreenDetector.screenIDs()
    }
}
