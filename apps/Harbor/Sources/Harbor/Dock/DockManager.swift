import AppKit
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
        HarborStore.shared.$state
            .map { state -> [DockConfig] in
                state.settings.docksHidden ? [] : state.docks
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] docks in
                self?.sync(docks: docks)
            }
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

    func screensChanged() {
        IconCache.clear()
        let docks = HarborStore.shared.settings.docksHidden ? [] : HarborStore.shared.state.docks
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

    func sync(docks: [DockConfig]) {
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
    }

    func controller(dockID: UUID, screenID: String) -> DockController? {
        controllers[dockID.uuidString + "|" + screenID]
    }

    var allControllers: [DockController] {
        Array(controllers.values)
    }

    private func tick() {
        let mouse = NSEvent.mouseLocation
        let now = Date()
        for controller in controllers.values {
            controller.tick(mouse: mouse, now: now)
        }
    }

    private var lastSystemDockFrame: NSRect?

    private func slowTick() {
        guard !controllers.isEmpty else { return }
        if controllers.values.contains(where: { $0.model.config.besideSystemDock }) {
            SystemDockGeometry.invalidate()
            let frame = SystemDockGeometry.frame
            if frame != lastSystemDockFrame {
                lastSystemDockFrame = frame
                for controller in controllers.values where controller.model.config.besideSystemDock {
                    controller.relayout()
                }
            }
        }
        let fullscreen = DockManager.fullscreenScreenIDs()
        for controller in controllers.values {
            controller.setFullscreenHidden(fullscreen.contains(controller.screenID))
        }
    }

    /// Screens whose frontmost app has a window covering the whole screen.
    static func fullscreenScreenIDs() -> Set<String> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        guard let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return [] }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        var result = Set<String>()
        for info in list {
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            guard layer == 0 else { continue }
            let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            guard pid == frontPID else { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            for screen in NSScreen.screens {
                let f = screen.frame
                let cg = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
                if abs(rect.minX - cg.minX) < 1 && abs(rect.minY - cg.minY) < 1
                    && abs(rect.width - cg.width) < 1 && abs(rect.height - cg.height) < 1 {
                    result.insert(screen.harborID)
                }
            }
        }
        return result
    }
}
