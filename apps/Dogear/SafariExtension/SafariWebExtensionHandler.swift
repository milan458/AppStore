import AppKit
import SafariServices

/// Safari's side of the extension. Safari only delivers messages from the extension inside this bundle. The handler runs
/// in a sandbox; its entitlements open exactly one folder outside it, Savelark's mailbox (see BridgeMailbox.swift).
@objc(SafariWebExtensionHandler)
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let message = (context.inputItems.first as? NSExtensionItem)?.userInfo?[SFExtensionMessageKey] as? [String: Any]
        DispatchQueue.global(qos: .userInitiated).async {
            let reply = message.map { BridgeMailbox().send($0, timeout: 15, launch: SafariWebExtensionHandler.launch) }
                ?? Bridge.failure("invalid", "Savelark didn’t understand the message.")
            let item = NSExtensionItem()
            item.userInfo = [SFExtensionMessageKey: reply]
            context.completeRequest(returningItems: [item], completionHandler: nil)
        }
    }

    private static func launch() {
        guard let u = URL(string: "savelark://wake") else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.open(u, configuration: config, completionHandler: nil)
    }
}
