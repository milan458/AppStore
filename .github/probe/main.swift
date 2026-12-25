import AppKit
import ApplicationServices
func s(_ e: AXUIElement, _ a: String) -> String { var v: CFTypeRef?; guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success, let v = v else { return "-" }; return "\(v)".prefix(160).description }
func dump(_ e: AXUIElement, _ d: Int) {
    var acts: CFArray?; AXUIElementCopyActionNames(e, &acts)
    print(String(repeating: "  ", count: d), s(e,"AXRole"), s(e,"AXSubrole"), "id=", s(e,"AXIdentifier"), "stack=", s(e,"AXStackingIdentifier"), "desc=", s(e,"AXDescription"), "title=", s(e,"AXTitle"), "value=", s(e,"AXValue"), (acts as? [String]) ?? [])
    var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, "AXChildren" as CFString, &v)
    if d < 12 { for c in (v as? [AXUIElement]) ?? [] { dump(c, d + 1) } }
}
print("trusted", AXIsProcessTrusted(), ProcessInfo.processInfo.operatingSystemVersionString)
let nc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first
print("nc", nc?.processIdentifier ?? -1)
let pid = nc!.processIdentifier
let app = AXUIElementCreateApplication(pid)
var obs: AXObserver?
AXObserverCreate(pid, { _, e, n, _ in print("EVENT", n, Date().timeIntervalSince1970, s(e,"AXRole"), s(e,"AXSubrole"), s(e,"AXDescription")) }, &obs)
for n in ["AXWindowCreated", "AXCreated", "AXLayoutChanged", "AXUIElementDestroyed"] { print(n, AXObserverAddNotification(obs!, app, n as CFString, nil).rawValue) }
CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs!), .defaultMode)
for (t, b) in [("Fix the login test", "Claude finished the task"), ("Second chat", "Needs your permission")] {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", "display notification \"\(b)\" with title \"\(t)\" subtitle \"claude.ai\""]
    print("POST", Date().timeIntervalSince1970); try! p.run(); p.waitUntilExit()
    RunLoop.main.run(until: Date().addingTimeInterval(2.5))
    dump(app, 0)
    let c = Process(); c.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); c.arguments = ["-x", "probe.png"]; try! c.run(); c.waitUntilExit()
}
RunLoop.main.run(until: Date().addingTimeInterval(6)); print("AFTER"); dump(app, 0)
