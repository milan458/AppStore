import AppKit
import UniformTypeIdentifiers

/// The "Save to Savelark" sheet in the macOS Share menu.
/// The extension is sandboxed (macOS requires it), so it can't touch the library itself: it hands the link to the
/// app through Savelark's own `savelark://add` address, which also starts Savelark when it isn't running.
@objc(ShareViewController)
final class ShareViewController: NSViewController, NSTextFieldDelegate {
    private var links: [URL] = []
    private let titleField = NSTextField()
    private let tagsField = NSTextField()
    private let laterBox = NSButton(checkboxWithTitle: "Read later", target: nil, action: nil)
    private let linkLabel = NSTextField(labelWithString: "Looking for a link…")
    private let saveButton = NSButton(title: "Save", target: nil, action: nil)

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 210))

        let heading = NSTextField(labelWithString: "Save to Savelark")
        heading.font = .boldSystemFont(ofSize: 14)
        linkLabel.textColor = .secondaryLabelColor
        linkLabel.font = .systemFont(ofSize: 11)
        linkLabel.lineBreakMode = .byTruncatingMiddle
        linkLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleField.placeholderString = "Title (fetched automatically)"
        tagsField.placeholderString = "Tags, separated by commas"

        saveButton.target = self
        saveButton.action = #selector(save)
        saveButton.keyEquivalent = "\r"
        saveButton.isEnabled = false
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelSharing))
        cancel.keyEquivalent = "\u{1b}"

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [laterBox, spacer, cancel, saveButton])
        buttons.orientation = .horizontal

        let stack = NSStackView(views: [heading, linkLabel, titleField, tagsField, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 400),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
            titleField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            tagsField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            linkLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let items = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        if let t = items.compactMap({ $0.attributedTitle?.string ?? $0.attributedContentText?.string }).first(where: { !$0.isEmpty }) {
            let line = t.split(whereSeparator: { $0.isNewline }).first.map(String.init) ?? ""
            if !line.lowercased().hasPrefix("http") { titleField.stringValue = line }
        }
        let providers = items.flatMap { $0.attachments ?? [] }.filter { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }
        let group = DispatchGroup()
        for p in providers {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                DispatchQueue.main.async {
                    if let u = url, let s = u.scheme?.lowercased(), s == "http" || s == "https", !self.links.contains(u) {
                        self.links.append(u)
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { self.linksLoaded() }
    }

    private func linksLoaded() {
        saveButton.isEnabled = !links.isEmpty
        if links.isEmpty {
            linkLabel.stringValue = "There is no web link to save here."
        } else if links.count == 1 {
            linkLabel.stringValue = links[0].absoluteString
        } else {
            linkLabel.stringValue = "\(links.count) links"
            titleField.isHidden = true
        }
    }

    @objc private func save() {
        for link in links {
            var c = URLComponents()
            c.scheme = "savelark"
            c.host = "add"
            var q = [URLQueryItem(name: "url", value: link.absoluteString), URLQueryItem(name: "silent", value: "1")]
            if links.count == 1, !titleField.stringValue.isEmpty { q.append(URLQueryItem(name: "title", value: titleField.stringValue)) }
            if !tagsField.stringValue.isEmpty { q.append(URLQueryItem(name: "tags", value: tagsField.stringValue)) }
            if laterBox.state == .on { q.append(URLQueryItem(name: "later", value: "1")) }
            c.queryItems = q
            guard let u = c.url else { continue }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            NSWorkspace.shared.open(u, configuration: config, completionHandler: nil)
        }
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }

    @objc private func cancelSharing() {
        extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
    }
}
