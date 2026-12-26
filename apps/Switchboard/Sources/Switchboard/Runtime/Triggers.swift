import AppKit
import Carbon.HIToolbox

/// Runs actions from non-click triggers: schedules, intervals, wake, app launch/quit,
/// leader-key sequences and double-tapped modifiers.
final class TriggerCenter {
    static let shared = TriggerCenter()

    struct Bound {
        var trigger: Trigger
        var nodeID: UUID
        var title: String
    }

    private var bound: [Bound] = []
    private var timer: Timer?
    private var lastMinuteKey = ""
    private var intervalLast: [UUID: Date] = [:]
    private var observers: [NSObjectProtocol] = []

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        observers.append(nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // Give the network and displays a moment.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.fire(.wake, bundleID: nil) }
        })
        observers.append(nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.fire(.appLaunch, bundleID: app?.bundleIdentifier)
        })
        observers.append(nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.fire(.appQuit, bundleID: app?.bundleIdentifier)
        })
        WiFiWatcher.shared.onChange = { [weak self] change in
            switch change {
            case .joined(let name): self?.fire(.wifiJoined, named: name)
            case .left(let name): self?.fire(.wifiLeft, named: name)
            }
        }
        DisplayWatcher.shared.onChange = { [weak self] d, connected in
            self?.fire(connected ? .displayConnected : .displayDisconnected, named: d.name)
        }
        FileWatcher.shared.onChange = { [weak self] paths in self?.filesChanged(paths) }
        let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        lastMinuteKey = minuteKey(Date())
    }

    /// Rebuilds the trigger list from the configuration (cheap; called on every change).
    func sync(_ saved: Config) {
        let config = LicenseCenter.gate(saved)
        var list: [Bound] = []
        let keyboardBars = Set(ProfileManager.shared.barsForHotkeys(config).map { $0.id })
        let keyboardLive = !HotkeyCenter.shared.isSuspended
        for bar in config.bars {
            for node in bar.nodes.allNodes() where node.kind == .action && !node.steps.isEmpty {
                for t in node.triggers where t.enabled {
                    // v1.2: automations from another Mac wait until they are allowed here.
                    if !t.kind.isKeyboard && SyncEngine.shared.isHeld(node.id) { continue }
                    if t.kind.isKeyboard && (!keyboardLive || !keyboardBars.contains(bar.id)) { continue }
                    list.append(Bound(trigger: t, nodeID: node.id, title: node.title))
                }
            }
        }
        bound = list
        let now = Date()
        for b in list where b.trigger.kind == .interval && intervalLast[b.trigger.id] == nil {
            intervalLast[b.trigger.id] = now
        }

        let sequences = list.filter { $0.trigger.kind == .leader }
        LeaderKey.shared.configure(sequences: sequences, leader: config.settings.leaderKey, timeout: config.settings.leaderTimeout)

        var taps: [ModifierKey: [UUID]] = [:]
        for b in list where b.trigger.kind == .doubleTap {
            taps[b.trigger.modifier, default: []].append(b.nodeID)
        }
        ModifierTapMonitor.shared.update(taps)

        let kinds = Set(list.map { $0.trigger.kind })
        WiFiWatcher.shared.setActive(kinds.contains(.wifiJoined) || kinds.contains(.wifiLeft))
        DisplayWatcher.shared.setActive(kinds.contains(.displayConnected) || kinds.contains(.displayDisconnected))
        watched = list.filter { $0.trigger.kind == .fileChanged && !$0.trigger.value.isEmpty }.map { b in
            let path = FileWatcher.realPath(b.trigger.value)
            return (b, path, FileWatcher.isDirectory(path))
        }
        FileWatcher.shared.watch(watched.map { $0.path })
    }

    // MARK: v1.2 triggers

    private var watched: [(bound: Bound, path: String, isDirectory: Bool)] = []
    private var fileWork: [UUID: DispatchWorkItem] = [:]
    /// File triggers whose action is running or has just finished: its own writes must not start it again.
    private var fileQuiet: Set<UUID> = []

    private func fire(_ kind: TriggerKind, named name: String?) {
        for b in bound where b.trigger.kind == kind && TriggerLogic.nameMatches(wanted: b.trigger.value, actual: name) {
            run(b, value: name ?? "")
        }
    }

    private func filesChanged(_ paths: [String]) {
        for w in watched {
            let id = w.bound.trigger.id
            guard !fileQuiet.contains(id), let hit = paths.first(where: { TriggerLogic.pathMatches(watched: w.path, isDirectory: w.isDirectory, changed: $0) }) else { continue }
            // One run for a burst of changes, once they have stopped for a second.
            fileWork[id]?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self, self.bound.contains(where: { $0.trigger.id == id }) else { return }
                self.fileQuiet.insert(id)
                self.run(w.bound, value: hit) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.fileQuiet.remove(id) }
                }
            }
            fileWork[id] = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
        }
    }

    /// Hotkey entry for the leader key (registered only when some action uses it).
    func hotkeyEntries(_ config: Config) -> [HotkeyCenter.Entry] {
        guard let leader = config.settings.leaderKey, LeaderKey.shared.hasSequences else { return [] }
        return [HotkeyCenter.Entry(combo: leader, label: "Leader key", key: "leader") { LeaderKey.shared.begin() }]
    }

    private func minuteKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0) \(c.hour ?? 0):\(c.minute ?? 0)"
    }

    private func tick() {
        let now = Date()
        let key = minuteKey(now)
        if key != lastMinuteKey {
            lastMinuteKey = key
            let c = Calendar.current.dateComponents([.hour, .minute, .weekday], from: now)
            for b in bound where b.trigger.kind == .schedule {
                if b.trigger.hour == c.hour && b.trigger.minute == c.minute && b.trigger.weekdays.contains(c.weekday ?? -1) {
                    run(b)
                }
            }
        }
        for b in bound where b.trigger.kind == .interval {
            let interval = max(1, b.trigger.intervalMinutes) * 60
            let last = intervalLast[b.trigger.id] ?? now
            if now.timeIntervalSince(last) >= interval {
                intervalLast[b.trigger.id] = now
                run(b)
            }
        }
    }

    private func fire(_ kind: TriggerKind, bundleID: String?) {
        for b in bound where b.trigger.kind == kind {
            if kind == .appLaunch || kind == .appQuit {
                guard let bid = bundleID, !b.trigger.bundleID.isEmpty, bid == b.trigger.bundleID else { continue }
            }
            run(b)
        }
    }

    private func run(_ b: Bound, value: String = "", completion: (() -> Void)? = nil) {
        NSLog("LagoonBar: trigger %@ runs “%@”", b.trigger.kind.rawValue, b.title)
        guard let node = ConfigStore.shared.node(b.nodeID) else { completion?(); return }
        ActionRunner.shared.run(node: node, environment: ["SB_TRIGGER": b.trigger.kind.rawValue, "SB_TRIGGER_VALUE": value]) { _ in completion?() }
    }
}

// MARK: - Leader key

/// Leader-key sequences: press the leader hotkey, then a plain key within the timeout.
/// The follow-up keys are temporary system hotkeys, so no permission is needed and the key
/// press doesn't reach the frontmost app.
final class LeaderKey {
    static let shared = LeaderKey()

    private var sequences: [TriggerCenter.Bound] = []
    private var timeout: Double = 2
    private var tempIDs: [UInt32] = []
    private var endWork: DispatchWorkItem?

    var hasSequences: Bool { !sequences.isEmpty }
    var isActive: Bool { !tempIDs.isEmpty }

    func configure(sequences: [TriggerCenter.Bound], leader: KeyCombo?, timeout: Double) {
        self.sequences = leader == nil ? [] : sequences
        self.timeout = max(0.5, min(timeout, 10))
    }

    func begin() {
        if isActive { end(); return }
        guard !sequences.isEmpty else { return }
        var list: [(KeyCombo, () -> Void)] = []
        var seen: Set<Int> = []
        var lines: [String] = []
        for b in sequences where !seen.contains(b.trigger.leaderKeyCode) {
            seen.insert(b.trigger.leaderKeyCode)
            let nodeID = b.nodeID
            list.append((KeyCombo(keyCode: b.trigger.leaderKeyCode, modifiers: 0), { [weak self] in
                self?.end()
                ActionRunner.shared.run(nodeID: nodeID)
            }))
            lines.append("\(KeyNames.name(for: b.trigger.leaderKeyCode))   \(b.title)")
        }
        list.append((KeyCombo(keyCode: 53, modifiers: 0), { [weak self] in self?.end() }))   // Esc
        tempIDs = HotkeyCenter.shared.registerTemporary(list)
        HUD.shared.show(symbol: "keyboard", text: lines.prefix(12).joined(separator: "\n"), duration: timeout)
        let work = DispatchWorkItem { [weak self] in self?.end() }
        endWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
    }

    func end() {
        endWork?.cancel()
        HotkeyCenter.shared.unregisterTemporary(tempIDs)
        tempIDs = []
        HUD.shared.hide()
    }
}

// MARK: - Double-tap modifier

/// Called by the event tap on the main run loop. Must return quickly and never alter events.
private func switchboardTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    ModifierTapMonitor.shared.handle(type: type, event: event)
    return Unmanaged.passUnretained(event)
}

/// Detects a modifier pressed and released twice in quick succession with a listen-only
/// CGEventTap. Fail-safe: it never blocks or changes events, only runs while some action
/// uses a double-tap, needs Accessibility, and turns itself off if macOS keeps disabling it.
final class ModifierTapMonitor {
    static let shared = ModifierTapMonitor()

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var wanted: [ModifierKey: [UUID]] = [:]
    private var downModifier: ModifierKey?
    private var downTime: TimeInterval = 0
    private var lastTap: [ModifierKey: TimeInterval] = [:]
    private var timeoutTimes: [TimeInterval] = []
    private var retryTimer: Timer?
    private(set) var disabledForSession = false
    private(set) var status: String = "Not needed (no double-tap triggers)"

    var isRunning: Bool { tap != nil }

    func update(_ taps: [ModifierKey: [UUID]]) {
        wanted = taps
        if taps.isEmpty {
            stop()
            status = "Not needed (no double-tap triggers)"
            return
        }
        if disabledForSession {
            status = "Turned off after repeated timeouts — relaunch LagoonBar to retry"
            return
        }
        if tap == nil { startTap() }
    }

    private func startTap() {
        guard Permissions.accessibilityGranted else {
            status = "Waiting for Accessibility permission"
            scheduleRetry()
            return
        }
        let mask = (CGEventMask(1) << CGEventMask(CGEventType.flagsChanged.rawValue)) | (CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue))
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                        eventsOfInterest: mask, callback: switchboardTapCallback, userInfo: nil) else {
            status = "macOS refused the keyboard monitor — allow LagoonBar under Input Monitoring"
            scheduleRetry()
            return
        }
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        tap = t
        source = src
        retryTimer?.invalidate()
        retryTimer = nil
        status = "Running (listen-only)"
    }

    private func scheduleRetry() {
        if retryTimer != nil { return }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.wanted.isEmpty || self.tap != nil || self.disabledForSession {
                self.retryTimer?.invalidate()
                self.retryTimer = nil
                return
            }
            if Permissions.accessibilityGranted {
                self.retryTimer?.invalidate()
                self.retryTimer = nil
                self.startTap()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        retryTimer = t
    }

    func stop() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        if let t = tap { CFMachPortInvalidate(t) }
        tap = nil
        source = nil
        downModifier = nil
        lastTap = [:]
    }

    func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let now = ProcessInfo.processInfo.systemUptime
            timeoutTimes = timeoutTimes.filter { now - $0 < 60 } + [now]
            if timeoutTimes.count > 3 {
                disabledForSession = true
                stop()
                status = "Turned off after repeated timeouts — relaunch LagoonBar to retry"
                DispatchQueue.main.async {
                    Notifier.shared.show(title: "LagoonBar", body: "Double-tap triggers were turned off because macOS kept pausing the keyboard monitor. Relaunch LagoonBar to try again.")
                }
            } else if let t = tap {
                CGEvent.tapEnable(tap: t, enable: true)
            }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if type == .keyDown {
            downModifier = nil
            lastTap = [:]
            return
        }
        guard type == .flagsChanged else { return }
        let relevant: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let flags = event.flags.intersection(relevant)
        let pressed = ModifierKey.allCases.filter { flags.contains($0.cgFlag) }
        if pressed.count == 1 {
            if downModifier == nil {
                downModifier = pressed[0]
                downTime = now
            } else if downModifier != pressed[0] {
                downModifier = nil
                lastTap = [:]
            }
        } else if pressed.isEmpty {
            if let m = downModifier, now - downTime < 0.35 {
                if let last = lastTap[m], now - last < 0.45 {
                    lastTap[m] = nil
                    fire(m)
                } else {
                    lastTap = [m: now]
                }
            }
            downModifier = nil
        } else {
            // Two or more modifiers held: a chord, not a tap.
            downModifier = nil
            lastTap = [:]
        }
    }

    private func fire(_ m: ModifierKey) {
        guard let ids = wanted[m], !ids.isEmpty else { return }
        DispatchQueue.main.async {
            for id in ids { ActionRunner.shared.run(nodeID: id) }
        }
    }
}
