import AppKit
import CoreLocation
import CoreServices
import CoreWLAN
import Network

/// Location permission, which macOS requires before it tells an app the name of the Wi-Fi network.
/// Switchboard never asks for the location itself.
final class WiFiNameAccess: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WiFiNameAccess()
    private let manager = CLLocationManager()
    @Published private(set) var status: CLAuthorizationStatus = .notDetermined

    override private init() {
        super.init()
        manager.delegate = self
        status = manager.authorizationStatus
    }

    var granted: Bool { status == .authorizedAlways }

    func request() {
        NSApp.activate(ignoringOtherApps: true)
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        status = manager.authorizationStatus
        WiFiWatcher.shared.check()
    }
}

/// Notices joining and leaving Wi-Fi networks. The system's network path tells when to look, so no
/// special entitlement is needed; a slow timer catches switches between networks.
final class WiFiWatcher {
    static let shared = WiFiWatcher()

    private var monitor: NWPathMonitor?
    private var timer: Timer?
    private var known: WiFiState?
    private var pending: DispatchWorkItem?
    private let queue = DispatchQueue(label: "com.inertiaprojects.switchboard.wifi", qos: .utility)
    var onChange: ((WiFiChange) -> Void)?

    /// May block for a moment; call off the main thread.
    static func current() -> WiFiState {
        guard let i = CWWiFiClient.shared().interface(), i.powerOn() else { return WiFiState(connected: false, name: nil) }
        let name = i.ssid()
        // Without permission the name is nil even when connected; the channel is set only while associated.
        return WiFiState(connected: name != nil || (i.serviceActive() && i.wlanChannel() != nil), name: name)
    }

    func setActive(_ on: Bool) {
        if on, monitor == nil {
            known = nil
            let m = NWPathMonitor(requiredInterfaceType: .wifi)
            m.pathUpdateHandler = { [weak self] _ in self?.scheduleCheck() }
            m.start(queue: .main)
            monitor = m
            let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in self?.check() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            check()
        } else if !on, let m = monitor {
            m.cancel()
            monitor = nil
            timer?.invalidate()
            timer = nil
            pending?.cancel()
            known = nil
        }
    }

    /// Waits for the connection to settle, so a brief drop-out doesn't count as leaving and joining.
    private func scheduleCheck() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.check() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }

    func check() {
        guard monitor != nil else { return }
        queue.async {
            let now = WiFiWatcher.current()
            DispatchQueue.main.async {
                guard self.monitor != nil else { return }
                guard let before = self.known else { self.known = now; return }   // first look: nothing has changed yet
                self.known = TriggerLogic.settled(previous: before, now: now)
                for c in TriggerLogic.wifiChanges(from: before, to: now) { self.onChange?(c) }
            }
        }
    }
}

/// Notices displays being connected and disconnected.
final class DisplayWatcher {
    static let shared = DisplayWatcher()
    private var observer: NSObjectProtocol?
    private var known: [TriggerLogic.Display] = []
    private var pending: DispatchWorkItem?
    var onChange: ((_ display: TriggerLogic.Display, _ connected: Bool) -> Void)?

    static func current() -> [TriggerLogic.Display] {
        NSScreen.screens.map { TriggerLogic.Display(key: WindowLayouts.displayKey($0), name: $0.localizedName) }
    }

    func setActive(_ on: Bool) {
        if on, observer == nil {
            known = DisplayWatcher.current()
            observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self = self else { return }
                self.pending?.cancel()
                let w = DispatchWorkItem { self.check() }
                self.pending = w
                DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
            }
        } else if !on, let o = observer {
            NotificationCenter.default.removeObserver(o)
            observer = nil
            pending?.cancel()
        }
    }

    private func check() {
        let now = DisplayWatcher.current()
        // While the Mac sleeps it can report no screens at all; that isn't unplugging.
        if now.isEmpty { return }
        let c = TriggerLogic.displayChanges(from: known, to: now)
        known = now
        for d in c.disconnected { onChange?(d, false) }
        for d in c.connected { onChange?(d, true) }
    }
}

/// Watches files and folders with FSEvents.
final class FileWatcher {
    static let shared = FileWatcher()
    private var stream: FSEventStreamRef?
    private var roots: [String] = []
    /// Called on the main thread with the paths that changed (symlinks resolved).
    var onChange: (([String]) -> Void)?

    static func realPath(_ p: String) -> String {
        let expanded = ScriptRunner.expandPath(p)
        guard let r = realpath(expanded, nil) else { return expanded }
        defer { free(r) }
        return String(cString: r)
    }

    static func isDirectory(_ path: String) -> Bool { AppIndex.isDirectory(path) }

    func watch(_ paths: [String]) {
        // A single file is watched through its folder: saving often replaces the file.
        let wanted = Array(Set(paths.map { FileWatcher.isDirectory($0) ? $0 : ($0 as NSString).deletingLastPathComponent }.filter { !$0.isEmpty })).sorted()
        if wanted == roots { return }
        stop()
        roots = wanted
        if wanted.isEmpty { return }
        let callback: FSEventStreamCallback = { _, _, count, paths, _, _ in
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            if count > 0 { FileWatcher.shared.onChange?(list) }
        }
        let flags = UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot)
        guard let s = FSEventStreamCreate(nil, callback, nil, wanted as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1, flags) else { return }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
    }

    private func stop() {
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
        }
        stream = nil
        roots = []
    }
}
