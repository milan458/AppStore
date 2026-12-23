import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// v1.1: per-item custom icons. `DockItem.customIcon` is "" (default), "sf:<symbol>", or an image path
/// inside Application Support/com.inertiaprojects.lagoondock/icons/ (picked images are copied there).
@MainActor
enum CustomIcons {
    private static var cache: [String: NSImage] = [:]

    static var folder: URL {
        let dir = Persistence.directory.appendingPathComponent("icons", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func symbolName(_ value: String) -> String? {
        value.hasPrefix("sf:") ? String(value.dropFirst(3)) : nil
    }

    static func image(atPath path: String) -> NSImage? {
        if let cached = cache[path] { return cached }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        cache[path] = image
        return image
    }

    /// Opens a picker and copies the chosen image into LagoonDock's icons folder. Returns the stored value.
    static func chooseImage() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .icns]
        panel.allowsMultipleSelection = false
        panel.prompt = "Use as Icon"
        panel.message = "Choose a PNG, JPEG, ICNS or other image."
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url, NSImage(contentsOf: url) != nil else { return nil }
        let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension
        let target = folder.appendingPathComponent("\(UUID().uuidString).\(ext)")
        do {
            try FileManager.default.copyItem(at: url, to: target)
            return target.path
        } catch {
            return url.path
        }
    }

    /// Asks for an SF Symbol name and checks that it exists. Returns "sf:<name>".
    static func askSymbol(initial: String) -> String? {
        let current = symbolName(initial) ?? ""
        guard let name = Prompt.text(title: "Use an SF Symbol",
                                     message: "Type a symbol name from Apple's SF Symbols, for example “star.fill”, “terminal” or “paintbrush”.",
                                     placeholder: "star.fill", initial: current) else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard NSImage(systemSymbolName: trimmed, accessibilityDescription: nil) != nil else {
            _ = Prompt.confirm(title: "No symbol called “\(trimmed)”", message: "Check the name in the SF Symbols app and try again.", confirm: "OK")
            return nil
        }
        return "sf:" + trimmed
    }

    /// Removes a copied image when the item no longer uses it.
    static func discard(_ value: String) {
        guard !value.isEmpty, symbolName(value) == nil, value.hasPrefix(folder.path) else { return }
        cache[value] = nil
        try? FileManager.default.removeItem(atPath: value)
    }

    static func canCustomize(_ kind: DockItemKind) -> Bool {
        [.app, .folder, .file, .link, .group].contains(kind)
    }

    /// Changes an item's icon wherever it lives (any dock, top level).
    static func setIcon(_ value: String, tint: String? = nil, forItem id: UUID, inDock dockID: UUID) {
        HarborStore.shared.updateDock(dockID) { dock in
            guard let i = dock.items.firstIndex(where: { $0.id == id }) else { return }
            let old = dock.items[i].customIcon
            dock.items[i].customIcon = value
            if let tint = tint { dock.items[i].iconTint = tint }
            if old != value { CustomIcons.discard(old) }
        }
    }
}

/// Draws an item's custom icon: an image, or an SF Symbol on a tinted squircle.
struct CustomIconView: View {
    let value: String
    let tint: String

    var body: some View {
        if let symbol = CustomIcons.symbolName(value) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: tint).opacity(0.95), Color(hex: tint).opacity(0.7)],
                                         startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.2), lineWidth: 0.8)
                GeometryReader { geo in
                    Image(systemName: symbol)
                        .font(.system(size: geo.size.width * 0.48, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .padding(3)
        } else if let image = CustomIcons.image(atPath: value) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "questionmark.square.dashed")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(.secondary)
                .padding(6)
        }
    }
}

/// Menu entries for changing an item's icon (dock context menu and settings row).
struct IconMenuItems: View {
    let item: DockItem
    let apply: (_ value: String, _ tint: String?) -> Void

    var body: some View {
        Button("Choose Image…") {
            if let value = CustomIcons.chooseImage() { apply(value, nil) }
        }
        Button("Use SF Symbol…") {
            if let value = CustomIcons.askSymbol(initial: item.customIcon) { apply(value, nil) }
        }
        if CustomIcons.symbolName(item.customIcon) != nil {
            Menu("Symbol Colour") {
                ForEach(0..<IconMenuItems.tints.count, id: \.self) { i in
                    Button(IconMenuItems.tints[i].0) { apply(item.customIcon, IconMenuItems.tints[i].1) }
                }
            }
        }
        if !item.customIcon.isEmpty {
            Divider()
            Button("Restore Default Icon") { apply("", nil) }
        }
    }

    static let tints: [(String, String)] = [
        ("Blue", "#0A84FF"), ("Purple", "#8E5CF7"), ("Pink", "#FF375F"), ("Red", "#FF453A"),
        ("Orange", "#FF9F0A"), ("Yellow", "#E5B400"), ("Green", "#30D158"), ("Teal", "#40C8E0"),
        ("Graphite", "#636366"), ("Black", "#1C1C1E")
    ]
}
