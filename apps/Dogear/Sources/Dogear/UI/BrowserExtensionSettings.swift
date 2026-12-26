import AppKit
import SafariServices
import SwiftUI

/// v1.3 Settings › Capture: connects the browser extensions.
struct BrowserExtensionSettings: View {
    @State private var browsers: [ConnectableBrowser] = []
    @State private var connected: Set<String> = []
    @State private var problem: String?
    @State private var safari = "Checking…"
    static let safariID = "com.inertiaprojects.dogear.safari"

    var body: some View {
        Section {
            if !LicenseCenter.isTestBuild {
                // The extension isn't in the Chrome Web Store yet; testers load it by hand.
                LabeledContent("Chrome, Edge, Brave, Arc, Vivaldi") { Text("Coming soon").foregroundStyle(.secondary) }
                Text("Until then, the shortcut above saves the current page from these browsers.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if browsers.isEmpty {
                Text("No Chrome, Edge, Brave, Arc or Vivaldi found on this Mac.").foregroundStyle(.secondary)
            }
            ForEach(LicenseCenter.isTestBuild ? browsers : []) { b in
                Toggle("Connect \(b.name)", isOn: Binding(get: { connected.contains(b.id) }, set: { set(b, $0) }))
            }
            if let p = problem { Text(p).font(.caption).foregroundStyle(.orange) }
            if LicenseCenter.isTestBuild && !browsers.isEmpty {
                LabeledContent("Extension for these browsers") { Button("Save Extension Folder…") { exportExtension() } }
                Text("Until the extension is in the Chrome Web Store: save the folder, open the browser’s Extensions page (chrome://extensions), turn on Developer mode, choose Load unpacked and pick the folder. Then connect the browser above.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            LabeledContent("Safari") {
                HStack {
                    Text(safari).foregroundStyle(.secondary)
                    Button("Open Safari Settings…") {
                        SFSafariApplication.showPreferencesForExtension(withIdentifier: Self.safariID) { e in
                            if let e = e { DispatchQueue.main.async { problem = "Safari doesn’t list the extension yet: \(e.localizedDescription)" } }
                        }
                    }
                }
            }
        } header: {
            Text("Browser extension")
        } footer: {
            Text(LicenseCenter.isTestBuild ? "Connecting a browser puts one small file in its support folder, so that only Savelark’s own extension can reach Savelark. Turning it off removes the file. The extension talks to Savelark on this Mac and to nothing else." : "The extension talks to Savelark on this Mac and to nothing else.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear(perform: refresh)
    }

    private func refresh() {
        browsers = BrowserConnection.installed()
        connected = BrowserConnection.connected
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: Self.safariID) { state, _ in
            let text = state.map { $0.isEnabled ? "On" : "Off" } ?? "Not listed in Safari"
            DispatchQueue.main.async { safari = text }
        }
    }

    private func set(_ b: ConnectableBrowser, _ on: Bool) {
        problem = nil
        do {
            if on { try BrowserConnection.connect(b) } else { try BrowserConnection.disconnect(b) }
        } catch let e as BrowserConnection.Problem { problem = e.message } catch { problem = error.localizedDescription }
        connected = BrowserConnection.connected
    }

    private func exportExtension() {
        guard let source = Bundle.main.url(forResource: "BrowserExtension", withExtension: nil) else {
            problem = "This copy of Savelark doesn’t contain the extension."
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Savelark Browser Extension"
        panel.message = "Keep this folder: the browser loads the extension from it."
        guard panel.runModal() == .OK, let target = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.trashItem(at: target, resultingItemURL: nil) }
            try FileManager.default.copyItem(at: source, to: target)
            NSWorkspace.shared.activateFileViewerSelecting([target])
        } catch { problem = error.localizedDescription }
    }
}
