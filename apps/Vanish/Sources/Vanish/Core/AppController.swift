import AppKit
import SwiftUI

/// Actions the SwiftUI screens can ask the app to perform.
struct AppActions {
    var preview: (EffectKind) -> Void
    var previewOpen: (OpenEffect) -> Void
    var showOnboarding: () -> Void
    var finishOnboarding: () -> Void
    var showSettings: () -> Void
}

@MainActor
final class AppController: WindowTrackerDelegate {
    static let shared = AppController()

    let store = SettingsStore.shared
    let permissions = PermissionsModel.shared
    let tracker = WindowTracker()
    let input = InputMonitor()
    let menuBar = MenuBarController()

    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var recentIntents: [pid_t: Date] = [:]
    private var quitIntents: [pid_t: Date] = [:]
    private var quitAnimations: [pid_t: Int] = [:]
    private var lastActiveEnd: [pid_t: Date] = [:]
    private var currentFrontPID: pid_t = 0
    private var activationToken: NSObjectProtocol?
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    lazy var actions = AppActions(
        preview: { [weak self] kind in self?.preview(kind) },
        previewOpen: { [weak self] effect in
            guard let self = self else { return }
            PreviewController.shared.playOpen(effect, settings: self.store.settings)
        },
        showOnboarding: { [weak self] in self?.showOnboarding() },
        finishOnboarding: { [weak self] in self?.finishOnboarding() },
        showSettings: { [weak self] in self?.showSettings() }
    )

    // MARK: - Lifecycle

    func start() {
        tracker.delegate = self
        tracker.secondsSinceTapInput = { [core = input.core] in core.secondsSinceInput() }
        tracker.refreshInterval = store.settings.snapshotRefresh.interval
        tracker.isExcluded = { [weak self] bundleID in
            guard let self = self, let id = bundleID else { return false }
            return self.store.settings.excludedBundleIDs.contains(id)
        }
        input.onKeyIntent = { [weak self] intent in self?.handleKeyIntent(intent) }
        input.onMouseDown = { [weak self] point in self?.handleMouseDown(point) }
        input.onHoldBegan = { [weak self] serial in self?.handleHold(serial) }
        input.onHoldDisabled = { [weak self] reason in
            NSLog("Vanish: precise ⌘W capture switched off: %@", reason)
            self?.store.objectWillChange.send()
        }

        menuBar.controller = self
        menuBar.install()
        menuBar.setVisible(store.settings.showMenuBarIcon)
        store.onChange = { [weak self] in self?.settingsChanged() }

        currentFrontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        activationToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self = self, let app = app else { return }
                if self.currentFrontPID != 0 {
                    self.lastActiveEnd[self.currentFrontPID] = Date()
                }
                self.currentFrontPID = app.processIdentifier
                self.updateHoldPolicy()
            }
        }

        MetalRenderer.shared.onStateChange = { [weak self] in self?.store.objectWillChange.send() }
        mainAfter(0.5) {
            MetalRenderer.shared.prepare()
        }

        permissions.onChange = { [weak self] in self?.startServicesIfPossible() }
        permissions.startPolling()
        startServicesIfPossible()

        if !store.settings.hasCompletedOnboarding || !permissions.accessibility {
            showOnboarding()
        } else if !store.settings.showMenuBarIcon {
            showSettings()
        }
    }

    func stop() {
        input.stop()
        tracker.stop()
    }

    private func startServicesIfPossible() {
        if permissions.accessibility {
            tracker.start()
            input.start()
        } else {
            // v1.1: Accessibility was revoked while running. Tear the event tap and AX observers
            // down instead of leaving a dead (or, worse, still-active) tap around.
            input.stop()
            tracker.stop()
        }
        updateHoldPolicy()
        menuBar.refreshIcon()
    }

    /// Tells the event tap whether it may hold ⌘W right now (precise capture).
    func updateHoldPolicy() {
        let s = store.settings
        var allowed = s.enabled && s.closeEnabled && s.preciseCloseCapture
            && permissions.accessibility && permissions.screenRecording && tracker.isRunning
        if allowed {
            let pid = currentFrontPID
            if pid == ownPID || pid <= 0 {
                allowed = false
            } else if let id = tracker.bundleID(for: pid), s.excludedBundleIDs.contains(id) {
                allowed = false
            }
        }
        input.setHoldAllowed(allowed)
    }

    var preciseCaptureDisabledReason: String? {
        return input.holdDisabledReason
    }

    func resetPreciseCapture() {
        input.resetHoldWatchdog()
        updateHoldPolicy()
        store.objectWillChange.send()
    }

    /// ⌘W is being held by the event tap: take a fresh snapshot, then let it through.
    private func handleHold(_ serial: Int) {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ownPID,
              let record = tracker.focusedRecord(pid: front.processIdentifier) else {
            input.releaseHold(serial)
            return
        }
        recentIntents[front.processIdentifier] = Date()
        tracker.captureNow(record) { [weak self] _ in
            self?.input.releaseHold(serial)
        }
    }

    private func settingsChanged() {
        tracker.purgeExcludedSnapshots()
        updateHoldPolicy()
        tracker.refreshInterval = store.settings.snapshotRefresh.interval
        menuBar.setVisible(store.settings.showMenuBarIcon)
        menuBar.refreshIcon()
    }

    // MARK: - Windows

    func showSettings() {
        if settingsWindow == nil {
            let root = SettingsRootView(store: store, permissions: permissions, actions: actions)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 600),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered,
                                  defer: false)
            window.title = "Vanish"
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: root)
            window.minSize = NSSize(width: 760, height: 520)
            window.center()
            window.setFrameAutosaveName("VanishSettings")
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func showOnboarding() {
        if onboardingWindow == nil {
            let root = OnboardingView(store: store, permissions: permissions, actions: actions)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 560),
                                  styleMask: [.titled, .closable, .fullSizeContentView],
                                  backing: .buffered,
                                  defer: false)
            window.title = "Welcome to Vanish"
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: root)
            window.center()
            onboardingWindow = window
        }
        NSApp.activate()
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    func finishOnboarding() {
        store.settings.hasCompletedOnboarding = true
        onboardingWindow?.orderOut(nil)
        onboardingWindow = nil
    }

    func preview(_ kind: EffectKind) {
        PreviewController.shared.play(kind, settings: store.settings)
    }

    func previewCurrent() {
        let kind = store.settings.closeEffect.resolve(pool: store.settings.randomPool)
        preview(kind)
    }

    // MARK: - Intents (fresh snapshots just before a window goes away)

    private func handleKeyIntent(_ intent: InputMonitor.Intent) {
        guard let front = NSWorkspace.shared.frontmostApplication else { return }
        let pid = front.processIdentifier
        guard pid != ownPID else { return }
        switch intent {
        case .quit:
            quitIntents[pid] = Date()
        case .close, .minimize:
            recentIntents[pid] = Date()
            if let record = tracker.focusedRecord(pid: pid) {
                tracker.captureNow(record)
            }
        }
    }

    private func handleMouseDown(_ point: CGPoint) {
        guard tracker.isRunning else { return }
        let candidates = tracker.records(nearTitleBarAt: point)
        guard !candidates.isEmpty else { return }
        guard let element = AX.element(at: point) else { return }
        let subrole = AX.string(element, kAXSubroleAttribute) ?? ""
        guard subrole == kAXCloseButtonSubrole || subrole == kAXMinimizeButtonSubrole else { return }
        guard let window = AX.element(element, kAXWindowAttribute),
              let record = tracker.record(forWindow: window) else { return }
        recentIntents[record.pid] = Date()
        tracker.captureNow(record)
    }

    private func hasRecentIntent(_ pid: pid_t, within seconds: Double) -> Bool {
        guard let date = recentIntents[pid] else { return false }
        return Date().timeIntervalSince(date) < seconds
    }

    private func isQuitting(_ pid: pid_t) -> Bool {
        if let app = NSRunningApplication(processIdentifier: pid), app.isTerminated {
            return true
        }
        guard let date = quitIntents[pid] else { return false }
        return Date().timeIntervalSince(date) < 3
    }

    // MARK: - WindowTrackerDelegate

    func trackerWindowDidClose(_ record: WindowRecord) {
        if isQuitting(record.pid) {
            let done = quitAnimations[record.pid] ?? 0
            guard done < 3 else { return }
            if animate(record, trigger: .quit, bundleID: tracker.bundleID(for: record.pid)) {
                quitAnimations[record.pid] = done + 1
            }
            return
        }
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == record.pid
        guard frontmost || wasRecentlyActive(record.pid, within: 1.0) || hasRecentIntent(record.pid, within: 2.5) else { return }
        animate(record, trigger: .close, bundleID: tracker.bundleID(for: record.pid))
    }

    func trackerWindowDidAppear(_ record: WindowRecord) {
        let s = store.settings
        guard s.enabled, s.openEnabled, record.pid != ownPID else { return }
        if let id = tracker.bundleID(for: record.pid), s.excludedBundleIDs.contains(id) { return }
        guard !tracker.isHidden(pid: record.pid) else { return }
        // Only for the app being used, or one that has just launched.
        let app = NSRunningApplication(processIdentifier: record.pid)
        let launchedRecently = app?.launchDate.map { Date().timeIntervalSince($0) < 10 } ?? false
        guard currentFrontPID == record.pid || launchedRecently else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && s.reduceMotion != .ignore { return }
        guard OverlayController.shared.activeCount < 6 else { return }
        AppearController.shared.windowAppeared(record, effect: s.openEffect, duration: s.duration,
                                               preferMetal: s.useMetal, capturer: tracker.capturer,
                                               allowDialogs: s.animateDialogs)
    }

    func trackerWindowDidMinimize(_ record: WindowRecord) {
        animate(record, trigger: .minimize, bundleID: tracker.bundleID(for: record.pid))
    }

    /// True if the app is frontmost or stopped being frontmost in the last few seconds.
    private func wasRecentlyActive(_ pid: pid_t, within seconds: Double) -> Bool {
        if currentFrontPID == pid { return true }
        guard let date = lastActiveEnd[pid] else { return false }
        return Date().timeIntervalSince(date) < seconds
    }

    func trackerAppDidTerminate(pid: pid_t, bundleID: String?, records: [WindowRecord]) {
        let intent = isQuitting(pid)
        defer {
            quitAnimations.removeValue(forKey: pid)
            quitIntents.removeValue(forKey: pid)
            recentIntents.removeValue(forKey: pid)
            lastActiveEnd.removeValue(forKey: pid)
        }
        let done = quitAnimations[pid] ?? 0
        let budget = 3 - done
        guard budget > 0 else { return }
        // Ignore apps quitting on their own in the background (updaters, helpers):
        // require a ⌘Q, recent activity, or a recently refreshed snapshot.
        let recentlySeen = records.contains { record in
            guard let date = record.snapshotDate else { return false }
            return Date().timeIntervalSince(date) < 30
        }
        guard intent || wasRecentlyActive(pid, within: 4) || recentlySeen else { return }
        let sorted = records.sorted { $0.lastFocused > $1.lastFocused }
        var candidates = Array(sorted.filter { $0.snapshot != nil }.prefix(budget))
        if candidates.isEmpty && !permissions.screenRecording, let first = sorted.first {
            candidates = [first]
        }
        for record in candidates {
            animate(record, trigger: .quit, bundleID: bundleID)
        }
    }

    // MARK: - Playing effects

    @discardableResult
    private func animate(_ record: WindowRecord, trigger: Trigger, bundleID: String?) -> Bool {
        let s = store.settings
        guard s.enabled, s.isEnabled(trigger) else { return false }
        if let id = bundleID, s.excludedBundleIDs.contains(id) { return false }
        guard record.pid != ownPID else { return false }
        guard s.animateDialogs || record.isStandardWindow else { return false }
        guard record.axFrame.width >= 120, record.axFrame.height >= 80 else { return false }
        guard OverlayController.shared.activeCount < 6 else { return false }

        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduce && s.reduceMotion == .disable { return false }
        let kind = s.choice(for: trigger, bundleID: bundleID).resolve(pool: s.randomPool)
        let gentle = reduce && s.reduceMotion == .gentle

        let frame = ScreenGeometry.cocoaRect(fromAX: record.axFrame)
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let image = record.snapshot ?? ParticleImages.placeholderWindow(size: frame.size, dark: dark)
        var target: CGPoint? = nil
        if kind.needsDockTarget && !gentle {
            target = DockLocator.target(forPID: record.pid, appName: record.appName, minimize: trigger == .minimize)
                ?? DockLocator.fallback(for: frame)
        }
        OverlayController.shared.play(gentle ? .gentleFade : .effect(kind),
                                      image: image, frame: frame, target: target, duration: s.duration,
                                      preferMetal: s.useMetal)
        if s.soundEnabled && !gentle {
            SoundEngine.shared.play(kind, duration: s.duration, volume: s.volume)
        }
        return true
    }
}
