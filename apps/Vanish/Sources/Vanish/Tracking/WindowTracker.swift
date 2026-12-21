import AppKit
import ApplicationServices

/// Everything Vanish remembers about a live window, so it can still be drawn after it is gone.
@MainActor
final class WindowRecord {
    let element: AXUIElement
    let pid: pid_t
    var windowID: CGWindowID
    /// Frame in AX (top-left origin) global coordinates.
    var axFrame: CGRect
    var subrole: String
    var isMinimized = false
    var snapshot: CGImage?
    var snapshotDate: Date?
    var lastFocused = Date.distantPast
    var appName: String?

    init(element: AXUIElement, pid: pid_t, windowID: CGWindowID, axFrame: CGRect, subrole: String) {
        self.element = element
        self.pid = pid
        self.windowID = windowID
        self.axFrame = axFrame
        self.subrole = subrole
    }

    var isStandardWindow: Bool {
        return subrole == kAXStandardWindowSubrole
    }
}

@MainActor
protocol WindowTrackerDelegate: AnyObject {
    func trackerWindowDidClose(_ record: WindowRecord)
    func trackerWindowDidMinimize(_ record: WindowRecord)
    func trackerAppDidTerminate(pid: pid_t, bundleID: String?, records: [WindowRecord])
}

/// Observes every regular app through the Accessibility API and keeps a rolling
/// snapshot cache of recently focused windows.
@MainActor
final class WindowTracker {
    weak var delegate: WindowTrackerDelegate?
    let capturer = SnapshotCapturer()

    /// Returns true when snapshots should not be taken for this bundle id.
    var isExcluded: (String?) -> Bool = { _ in false }

    /// Seconds between periodic refreshes of the focused window's snapshot (nil = off).
    var refreshInterval: Double? = 2

    private var observers: [pid_t: AXObserver] = [:]
    private var appElements: [pid_t: AXUIElement] = [:]
    private var bundleIDs: [pid_t: String] = [:]
    private var appNames: [pid_t: String] = [:]
    private var records: [AXKey: WindowRecord] = [:]
    private var hiddenPIDs = Set<pid_t>()
    private var captureTokens: [CGWindowID: Int] = [:]
    private var tokenCounter = 0
    private var workspaceTokens: [NSObjectProtocol] = []
    private var timer: Timer?
    private let maxCachedSnapshots = 10
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    private(set) var isRunning = false

    func start() {
        guard !isRunning, AXIsProcessTrusted() else { return }
        isRunning = true
        for app in NSWorkspace.shared.runningApplications {
            observe(app)
        }
        let center = NSWorkspace.shared.notificationCenter
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app = app else { return }
                mainAfter(1.0) { [weak self] in
                    self?.observe(app)
                }
            }
        })
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app = app else { return }
                self?.appTerminated(app)
            }
        })
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self = self, let app = app else { return }
                if self.observers[app.processIdentifier] == nil {
                    self.observe(app)
                }
                self.focusChanged(pid: app.processIdentifier)
            }
        })
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didHideApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app = app else { return }
                self?.hiddenPIDs.insert(app.processIdentifier)
            }
        })
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didUnhideApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app = app else { return }
                self?.hiddenPIDs.remove(app.processIdentifier)
            }
        })
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshFocusedSnapshot()
            }
        }
        if let front = NSWorkspace.shared.frontmostApplication {
            focusChanged(pid: front.processIdentifier)
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        timer?.invalidate()
        timer = nil
        for token in workspaceTokens {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        workspaceTokens.removeAll()
        for (_, observer) in observers {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observers.removeAll()
        appElements.removeAll()
        records.removeAll()
    }

    // MARK: - Queries

    func bundleID(for pid: pid_t) -> String? {
        if let id = bundleIDs[pid] { return id }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    func isHidden(pid: pid_t) -> Bool {
        return hiddenPIDs.contains(pid)
    }

    func focusedRecord(pid: pid_t) -> WindowRecord? {
        guard let appElement = appElements[pid], let observer = observers[pid] else { return nil }
        guard let window = AX.element(appElement, kAXFocusedWindowAttribute) else { return nil }
        return register(window, pid: pid, observer: observer)
    }

    /// Finds (or starts tracking) the record for an AX window element.
    func record(forWindow window: AXUIElement) -> WindowRecord? {
        if let existing = records[AXKey(element: window)] {
            return existing
        }
        let pid = AX.pid(window)
        guard let observer = observers[pid] else { return nil }
        return register(window, pid: pid, observer: observer)
    }

    /// Records whose title-bar strip contains the point (AX coordinates).
    func records(nearTitleBarAt point: CGPoint) -> [WindowRecord] {
        return records.values.filter { record in
            let frame = record.axFrame
            return !record.isMinimized
                && frame.contains(point)
                && point.y - frame.minY < 60
        }
    }

    // MARK: - Observation

    private func observe(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid != ownPID, pid > 0, app.activationPolicy == .regular, observers[pid] == nil else { return }
        var created: AXObserver?
        guard AXObserverCreate(pid, axObserverCallback, &created) == .success, let observer = created else { return }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.4)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(observer, appElement, kAXWindowCreatedNotification as CFString, refcon)
        AXObserverAddNotification(observer, appElement, kAXFocusedWindowChangedNotification as CFString, refcon)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
        appElements[pid] = appElement
        if let id = app.bundleIdentifier {
            bundleIDs[pid] = id
        }
        if let name = app.localizedName {
            appNames[pid] = name
        }
        if app.isHidden {
            hiddenPIDs.insert(pid)
        }
        for window in AX.elements(appElement, kAXWindowsAttribute) {
            register(window, pid: pid, observer: observer)
        }
    }

    @discardableResult
    private func register(_ window: AXUIElement, pid: pid_t, observer: AXObserver) -> WindowRecord? {
        let key = AXKey(element: window)
        if let existing = records[key] {
            return existing
        }
        guard AX.string(window, kAXRoleAttribute) == kAXWindowRole else { return nil }
        let record = WindowRecord(element: window,
                                  pid: pid,
                                  windowID: AX.windowID(window),
                                  axFrame: AX.frame(window) ?? .zero,
                                  subrole: AX.string(window, kAXSubroleAttribute) ?? "")
        record.isMinimized = AX.bool(window, kAXMinimizedAttribute) ?? false
        record.appName = appNames[pid]
        records[key] = record
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let names = [kAXUIElementDestroyedNotification,
                     kAXWindowMiniaturizedNotification,
                     kAXWindowDeminiaturizedNotification,
                     kAXMovedNotification,
                     kAXResizedNotification,
                     kAXTitleChangedNotification]
        for name in names {
            AXObserverAddNotification(observer, window, name as CFString, refcon)
        }
        return record
    }

    func handle(notification: String, element: AXUIElement) {
        switch notification {
        case kAXWindowCreatedNotification:
            let pid = AX.pid(element)
            if let observer = observers[pid], let record = register(element, pid: pid, observer: observer) {
                scheduleCapture(record, after: 0.6)
            }
        case kAXFocusedWindowChangedNotification:
            focusChanged(pid: AX.pid(element))
        case kAXUIElementDestroyedNotification:
            windowDestroyed(element)
        case kAXWindowMiniaturizedNotification:
            if let record = records[AXKey(element: element)] {
                record.isMinimized = true
                delegate?.trackerWindowDidMinimize(record)
            }
        case kAXWindowDeminiaturizedNotification:
            if let record = records[AXKey(element: element)] {
                record.isMinimized = false
                scheduleCapture(record, after: 0.8)
            }
        case kAXMovedNotification, kAXResizedNotification:
            if let record = records[AXKey(element: element)] {
                if let frame = AX.frame(element) {
                    record.axFrame = frame
                }
                if isFocused(record) {
                    scheduleCapture(record, after: 0.5)
                }
            }
        case kAXTitleChangedNotification:
            if let record = records[AXKey(element: element)], isFocused(record) {
                scheduleCapture(record, after: 0.4)
            }
        default:
            break
        }
    }

    private func isFocused(_ record: WindowRecord) -> Bool {
        return Date().timeIntervalSince(record.lastFocused) < 0.05
            || NSWorkspace.shared.frontmostApplication?.processIdentifier == record.pid
    }

    private func focusChanged(pid: pid_t) {
        guard let record = focusedRecord(pid: pid) else { return }
        record.lastFocused = Date()
        scheduleCapture(record, after: 0.3)
    }

    private func windowDestroyed(_ element: AXUIElement) {
        guard let record = records.removeValue(forKey: AXKey(element: element)) else { return }
        captureTokens.removeValue(forKey: record.windowID)
        if record.isMinimized || hiddenPIDs.contains(record.pid) {
            return
        }
        delegate?.trackerWindowDidClose(record)
    }

    private func appTerminated(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        let wasHidden = hiddenPIDs.contains(pid)
        var remaining: [WindowRecord] = []
        for (key, record) in records where record.pid == pid {
            records.removeValue(forKey: key)
            if !record.isMinimized && !wasHidden {
                remaining.append(record)
            }
        }
        if let observer = observers.removeValue(forKey: pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        appElements.removeValue(forKey: pid)
        appNames.removeValue(forKey: pid)
        hiddenPIDs.remove(pid)
        let bundleID = bundleIDs.removeValue(forKey: pid) ?? app.bundleIdentifier
        delegate?.trackerAppDidTerminate(pid: pid, bundleID: bundleID, records: remaining)
    }

    // MARK: - Snapshot cache

    func scheduleCapture(_ record: WindowRecord, after delay: Double) {
        tokenCounter += 1
        let token = tokenCounter
        let windowID = record.windowID
        captureTokens[windowID] = token
        mainAfter(delay) { [weak self, weak record] in
            guard let self = self, let record = record else { return }
            guard self.captureTokens[windowID] == token else { return }
            self.captureNow(record)
        }
    }

    func captureNow(_ record: WindowRecord) {
        guard record.windowID != 0, !record.isMinimized else { return }
        guard !isExcluded(bundleID(for: record.pid)) else { return }
        guard CGPreflightScreenCaptureAccess() else { return }
        if let frame = AX.frame(record.element) {
            record.axFrame = frame
        }
        let cocoa = ScreenGeometry.cocoaRect(fromAX: record.axFrame)
        let scale = ScreenGeometry.screen(for: cocoa)?.backingScaleFactor ?? 2
        capturer.capture(windowID: record.windowID, pointSize: record.axFrame.size, scale: scale) { [weak self, weak record] image in
            guard let self = self, let record = record, let image = image else { return }
            record.snapshot = image
            record.snapshotDate = Date()
            self.trimCache()
        }
    }

    private func refreshFocusedSnapshot() {
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ownPID else { return }
        guard let interval = refreshInterval else { return }
        guard let record = focusedRecord(pid: front.processIdentifier) else { return }
        record.lastFocused = Date()
        if let date = record.snapshotDate, Date().timeIntervalSince(date) < interval - 0.2 {
            return
        }
        captureNow(record)
    }

    private func trimCache() {
        let cached = records.values.filter { $0.snapshot != nil }
        guard cached.count > maxCachedSnapshots else { return }
        let sorted = cached.sorted { a, b in
            let da = max(a.lastFocused, a.snapshotDate ?? .distantPast)
            let db = max(b.lastFocused, b.snapshotDate ?? .distantPast)
            return da > db
        }
        for record in sorted.dropFirst(maxCachedSnapshots) {
            record.snapshot = nil
            record.snapshotDate = nil
        }
    }
}

private let axObserverCallback: AXObserverCallback = { _, element, notification, refcon in
    guard let refcon = refcon else { return }
    let tracker = Unmanaged<WindowTracker>.fromOpaque(refcon).takeUnretainedValue()
    let name = notification as String
    MainActor.assumeIsolated {
        tracker.handle(notification: name, element: element)
    }
}
