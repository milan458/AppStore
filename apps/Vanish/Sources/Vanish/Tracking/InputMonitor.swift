import AppKit
import CoreGraphics

/// Watches for close / minimize / quit intents (⌘W, ⌘M, ⌘Q and title-bar button clicks)
/// so a fresh snapshot can be taken before the window disappears.
///
/// v1.1: the tap runs on its own thread. It is an active (`.defaultTap`) tap because that only
/// needs Accessibility, and an active tap blocks event delivery until its callback returns; on
/// the main run loop any main-thread stall (building thousands of effect layers, a slow AX call)
/// delayed every keystroke and click system-wide. On a dedicated thread the callback does a few
/// field reads and returns at once.
///
/// Optional "precise ⌘W capture" (off by default): the tap holds a ⌘W key-down (and any key
/// events that follow it) for at most `holdDeadline` while the main thread takes a fresh
/// snapshot, then re-posts them in order. A watchdog on the tap thread releases the events if
/// the capture runs over time (or the main thread hasn't picked the hold up within 60 ms), and
/// hold mode switches itself off for the session after a system tap timeout or three
/// overruns in a row.
@MainActor
final class InputMonitor {
    enum Intent {
        case close
        case minimize
        case quit
    }

    var onKeyIntent: ((Intent) -> Void)?
    var onMouseDown: ((CGPoint) -> Void)?
    /// Called on the main thread when ⌘W is being held. Call `releaseHold(serial)` when the
    /// fresh snapshot is ready (or straight away if there is nothing to capture).
    var onHoldBegan: ((Int) -> Void)?
    /// Called on the main thread when hold mode switched itself off (reason for the UI).
    var onHoldDisabled: ((String) -> Void)?

    private var thread: EventTapThread?
    let core = TapCore()

    var isRunning: Bool { thread != nil }

    @discardableResult
    func start() -> Bool {
        if thread != nil { return true }
        core.onKeyIntent = { [weak self] intent in
            mainAsync { self?.onKeyIntent?(intent) }
        }
        core.onMouseDown = { [weak self] point in
            mainAsync { self?.onMouseDown?(point) }
        }
        core.onHoldBegan = { [weak self] serial in
            mainAsync {
                guard let self = self else { return }
                self.core.acknowledge(serial)
                if let handler = self.onHoldBegan {
                    handler(serial)
                } else {
                    self.releaseHold(serial)
                }
            }
        }
        core.onHoldDisabled = { [weak self] reason in
            mainAsync { self?.onHoldDisabled?(reason) }
        }
        let tapThread = EventTapThread(core: core)
        tapThread.name = "com.inertiaprojects.vanish.eventtap"
        tapThread.qualityOfService = .userInteractive
        tapThread.start()
        guard tapThread.waitUntilReady() else {
            tapThread.cancel()
            return false
        }
        thread = tapThread
        return true
    }

    func stop() {
        guard let tapThread = thread else { return }
        thread = nil
        tapThread.shutdown()
    }

    /// Main → tap thread: the fresh snapshot for hold `serial` is ready.
    func releaseHold(_ serial: Int) {
        thread?.perform { [core] in
            core.release(serial: serial, timedOut: false)
        }
    }

    /// Main → tap: whether ⌘W may be held right now (feature on, front app tracked, not excluded).
    func setHoldAllowed(_ allowed: Bool) {
        core.setHoldAllowed(allowed)
    }

    var holdDisabledReason: String? { core.disabledReason }

    func resetHoldWatchdog() {
        core.resetWatchdog()
    }
}

/// Thread that owns the event tap and its run loop.
final class EventTapThread: Thread {
    let core: TapCore
    private let readySemaphore = DispatchSemaphore(value: 0)
    private var ok = false
    private var runLoop: CFRunLoop?
    private var keepRunning = true
    private let stateLock = NSLock()

    init(core: TapCore) {
        self.core = core
        super.init()
    }

    func waitUntilReady() -> Bool {
        _ = readySemaphore.wait(timeout: .now() + 2)
        return ok
    }

    override func main() {
        let rl: CFRunLoop = CFRunLoopGetCurrent()
        runLoop = rl
        ok = core.install(on: rl)
        readySemaphore.signal()
        guard ok else { return }
        // A mach port keeps the run loop alive even if the tap source goes away.
        RunLoop.current.add(NSMachPort(), forMode: .default)
        while true {
            stateLock.lock()
            let running = keepRunning
            stateLock.unlock()
            if !running || isCancelled { break }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 1))
        }
        core.uninstall(from: rl)
    }

    /// Runs `block` on the tap thread (serialised with the tap callback).
    func perform(_ block: @escaping () -> Void) {
        guard let rl = runLoop else { return }
        CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue, block)
        CFRunLoopWakeUp(rl)
    }

    func shutdown() {
        perform { [core] in
            core.flushAll()
        }
        stateLock.lock()
        keepRunning = false
        stateLock.unlock()
        cancel()
        if let rl = runLoop {
            CFRunLoopWakeUp(rl)
        }
    }
}

/// State shared between the tap thread and the main thread. Everything except the
/// lock-protected policy fields is touched only on the tap thread.
final class TapCore: @unchecked Sendable {
    /// Marks events Vanish re-posts so the tap lets them straight through.
    static let repostMarker: Int64 = 0x56_41_4E_49_53_48 // "VANISH"
    /// Longest time a ⌘W is held before it is passed on regardless.
    let holdDeadline: Double = 0.08
    /// If the main thread has not even seen the hold by this point it is stalled.
    let ackDeadline: Double = 0.06

    var onKeyIntent: (@Sendable (InputMonitor.Intent) -> Void)?
    var onMouseDown: (@Sendable (CGPoint) -> Void)?
    var onHoldBegan: (@Sendable (Int) -> Void)?
    var onHoldDisabled: (@Sendable (String) -> Void)?

    private let lock = NSLock()
    private var holdAllowed = false
    private var watchdogTripped = false
    private var tripReason: String?
    private var acknowledged = Set<Int>()
    private var lastInput: CFAbsoluteTime = 0

    // Tap-thread-only state.
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var holding = false
    private var holdSerial = 0
    private var holdStart: CFAbsoluteTime = 0
    private var pending: [CGEvent] = []
    private var overruns = 0

    func install(on runLoop: CFRunLoop) -> Bool {
        var mask = CGEventMask(0)
        for type in [CGEventType.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .scrollWheel] {
            mask |= CGEventMask(1) << CGEventMask(type.rawValue)
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                          place: .headInsertEventTap,
                                          options: .defaultTap,
                                          eventsOfInterest: mask,
                                          callback: tapCoreCallback,
                                          userInfo: refcon) else {
            return false
        }
        port = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        source = src
        CFRunLoopAddSource(runLoop, src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func uninstall(from runLoop: CFRunLoop) {
        flushAll()
        if let tap = port {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let src = source {
            CFRunLoopRemoveSource(runLoop, src, .commonModes)
        }
        port = nil
        source = nil
    }

    // MARK: Policy (any thread)

    func setHoldAllowed(_ allowed: Bool) {
        lock.lock()
        holdAllowed = allowed
        lock.unlock()
    }

    var disabledReason: String? {
        lock.lock()
        defer { lock.unlock() }
        return tripReason
    }

    func resetWatchdog() {
        lock.lock()
        watchdogTripped = false
        tripReason = nil
        lock.unlock()
    }

    /// Seconds since the tap last saw a key, click or scroll (any thread).
    func secondsSinceInput() -> Double {
        lock.lock()
        let last = lastInput
        lock.unlock()
        return last == 0 ? Double.greatestFiniteMagnitude : CFAbsoluteTimeGetCurrent() - last
    }

    func acknowledge(_ serial: Int) {
        lock.lock()
        acknowledged.insert(serial)
        if acknowledged.count > 16 {
            acknowledged = Set(acknowledged.sorted().suffix(4))
        }
        lock.unlock()
    }

    private func isAcknowledged(_ serial: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return acknowledged.contains(serial)
    }

    private func canHold() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return holdAllowed && !watchdogTripped
    }

    private func trip(_ reason: String) {
        lock.lock()
        let already = watchdogTripped
        watchdogTripped = true
        tripReason = reason
        lock.unlock()
        if !already {
            onHoldDisabled?(reason)
        }
    }

    // MARK: Tap thread

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            flushAll()
            if type == .tapDisabledByTimeout {
                trip("macOS reported that the event tap timed out.")
            }
            if let tap = port {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == TapCore.repostMarker {
            return Unmanaged.passUnretained(event)
        }
        lock.lock()
        lastInput = CFAbsoluteTimeGetCurrent()
        lock.unlock()
        if type == .scrollWheel {
            return Unmanaged.passUnretained(event)
        }

        var intent: InputMonitor.Intent?
        if type == .keyDown {
            intent = TapCore.intent(for: event)
            if let found = intent {
                onKeyIntent?(found)
            }
        }

        if holding {
            // Belt and braces: the watchdog timer should already have fired.
            if CFAbsoluteTimeGetCurrent() - holdStart > holdDeadline * 3 {
                release(serial: holdSerial, timedOut: true)
            } else if type == .keyDown || type == .keyUp || type == .flagsChanged {
                if let copy = event.copy() {
                    pending.append(copy)
                    return nil
                }
                return Unmanaged.passUnretained(event)
            }
        }

        if intent == .close && !holding && canHold(), let copy = event.copy() {
            beginHold(with: copy)
            return nil
        }
        if type == .leftMouseDown {
            onMouseDown?(event.location)
        }
        return Unmanaged.passUnretained(event)
    }

    static func intent(for event: CGEvent) -> InputMonitor.Intent? {
        let flags = event.flags
        guard flags.contains(.maskCommand),
              !flags.contains(.maskControl),
              !flags.contains(.maskAlternate) else { return nil }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return nil }
        switch event.getIntegerValueField(.keyboardEventKeycode) {
        case 13: return .close      // W
        case 46: return .minimize   // M
        case 12: return .quit       // Q
        default: return nil
        }
    }

    private func beginHold(with event: CGEvent) {
        holdSerial += 1
        let serial = holdSerial
        holding = true
        holdStart = CFAbsoluteTimeGetCurrent()
        pending = [event]
        let ackTimer = Timer(timeInterval: ackDeadline, repeats: false) { [weak self] _ in
            guard let self = self, self.holding, self.holdSerial == serial else { return }
            if !self.isAcknowledged(serial) {
                // Main thread is busy: holding longer would not help. Counts as an overrun.
                self.release(serial: serial, timedOut: true)
            }
        }
        let watchdog = Timer(timeInterval: holdDeadline, repeats: false) { [weak self] _ in
            self?.release(serial: serial, timedOut: true)
        }
        RunLoop.current.add(ackTimer, forMode: .common)
        RunLoop.current.add(watchdog, forMode: .common)
        onHoldBegan?(serial)
    }

    /// Re-posts every held event in order. Tap thread only.
    func release(serial: Int, timedOut: Bool) {
        guard holding, serial == holdSerial else { return }
        holding = false
        if timedOut {
            overruns += 1
            if overruns >= 3 {
                trip("Snapshots took longer than \(Int(holdDeadline * 1000)) ms three times in a row, so ⌘W is no longer held.")
            }
        } else {
            overruns = 0
        }
        repostPending()
    }

    func flushAll() {
        holding = false
        repostPending()
    }

    private func repostPending() {
        let events = pending
        pending.removeAll()
        for event in events {
            event.setIntegerValueField(.eventSourceUserData, value: TapCore.repostMarker)
            event.post(tap: .cgSessionEventTap)
        }
    }
}

private let tapCoreCallback: CGEventTapCallBack = { _, type, event, refcon in
    guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
    let core = Unmanaged<TapCore>.fromOpaque(refcon).takeUnretainedValue()
    return core.handle(type: type, event: event)
}
