import AppKit
import CoreGraphics

/// Watches for close / minimize / quit intents (⌘W, ⌘M, ⌘Q and title-bar button clicks)
/// so a fresh snapshot can be taken before the window disappears.
/// The tap never modifies or swallows events.
@MainActor
final class InputMonitor {
    enum Intent {
        case close
        case minimize
        case quit
    }

    var onKeyIntent: ((Intent) -> Void)?
    var onMouseDown: ((CGPoint) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let keyMask = CGEventMask(1) << CGEventMask(CGEventType.keyDown.rawValue)
        let mouseMask = CGEventMask(1) << CGEventMask(CGEventType.leftMouseDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                           place: .headInsertEventTap,
                                           options: .defaultTap,
                                           eventsOfInterest: keyMask | mouseMask,
                                           callback: inputTapCallback,
                                           userInfo: refcon) else {
            return false
        }
        tap = port
        let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        source = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    func stop() {
        if let port = tap {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        if let runLoopSource = source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        source = nil
    }

    func handle(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = tap {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return
        }
        if type == .keyDown {
            let flags = event.flags
            guard flags.contains(.maskCommand),
                  !flags.contains(.maskControl),
                  !flags.contains(.maskAlternate) else { return }
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            var intent: Intent?
            switch code {
            case 13: intent = .close      // W
            case 46: intent = .minimize   // M
            case 12: intent = .quit       // Q
            default: intent = nil
            }
            if let intent = intent {
                mainAsync { [weak self] in
                    self?.onKeyIntent?(intent)
                }
            }
        } else if type == .leftMouseDown {
            let location = event.location
            mainAsync { [weak self] in
                self?.onMouseDown?(location)
            }
        }
    }
}

private let inputTapCallback: CGEventTapCallBack = { _, type, event, refcon in
    if let refcon = refcon {
        let monitor = Unmanaged<InputMonitor>.fromOpaque(refcon).takeUnretainedValue()
        MainActor.assumeIsolated {
            monitor.handle(type: type, event: event)
        }
    }
    return Unmanaged.passUnretained(event)
}
