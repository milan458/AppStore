import Foundation
#if canImport(AppKit)
import AppKit
#endif

// The native messaging helper (Contents/Helpers/DogearBridge). A Chromium browser starts it for each message of the Savelark
// extension; it passes the message to Savelark's mailbox and the answer back. It keeps nothing and never uses the network.
// Messages are JSON after a 32-bit length in native byte order.

func readExactly(_ n: Int) -> Data? {
    var d = Data()
    while d.count < n {
        let part = FileHandle.standardInput.readData(ofLength: n - d.count)
        if part.isEmpty { return nil }
        d.append(part)
    }
    return d
}

func answer(_ m: [String: Any]) {
    guard let d = try? JSONSerialization.data(withJSONObject: m) else { return }
    var length = UInt32(d.count)
    FileHandle.standardOutput.write(Data(bytes: &length, count: 4) + d)
}

func launchDogear() {
    #if canImport(AppKit)
    guard let wake = URL(string: "savelark://wake") else { return }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    // Contents/Helpers/DogearBridge → the app this helper belongs to.
    let app = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let done = DispatchSemaphore(value: 0)
    if app.pathExtension == "app" {
        NSWorkspace.shared.open([wake], withApplicationAt: app, configuration: config) { _, _ in done.signal() }
    } else {
        NSWorkspace.shared.open(wake, configuration: config) { _, _ in done.signal() }
    }
    _ = done.wait(timeout: .now() + 5)
    #endif
}

// The browser names the calling extension in the first argument, and has checked it against `allowed_origins`. Check again:
// the helper shouldn't depend on a file that something else could have edited.
let origin = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ""
let allowed = Bridge.allowedOrigins.contains(origin)

while let head = readExactly(4) {
    let length = head.enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }
    guard allowed else {
        answer(Bridge.failure("forbidden", "This extension isn’t allowed to use Savelark."))
        exit(1)
    }
    guard length > 0, length <= UInt32(Bridge.maxMessage) else {
        answer(Bridge.failure("invalid", "The message is too large for Savelark."))
        exit(1)
    }
    guard let body = readExactly(Int(length)) else { exit(1) }
    guard let message = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else {
        answer(Bridge.failure("invalid", "Savelark didn’t understand the message."))
        continue
    }
    answer(BridgeMailbox().send(message, timeout: 15, launch: launchDogear))
}
