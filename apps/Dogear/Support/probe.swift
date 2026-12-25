import Foundation

// CI only, see verify-bundle.sh.
let library = Bridge.defaultFolder.deletingLastPathComponent().appendingPathComponent("library.json")
guard NSHomeDirectory() != Bridge.realHome.path else { print("probe: not sandboxed"); exit(1) }
guard (try? Data(contentsOf: library)) == nil else { print("probe: the sandbox lets the extension read the library"); exit(1) }
let box = BridgeMailbox()
let status = box.send(["v": 1, "action": "status", "url": "https://helper.example/one"], timeout: 10) {}
let save = box.send(["v": 1, "action": "save", "url": "https://sandbox.example/", "title": "From the sandbox"], timeout: 10) {}
print("probe: sandboxed, library not readable; status ok: \(status["ok"] ?? "-"), knows the page: \(status["bookmark"] != nil); save new: \(save["isNew"] ?? "-")")
exit(status["ok"] as? Bool == true && status["bookmark"] != nil && save["isNew"] as? Bool == true ? 0 : 1)
