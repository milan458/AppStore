import AppKit
import SwiftUI

struct AutomationSettingsView: View {
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        Form {
            Section {
                Text("Rules switch your macOS Dock preset and/or dock profile automatically. The macOS Dock restarts briefly when a preset applies, so LagoonDock never re-applies the preset that is already active and waits at least 5 seconds between switches.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if store.state.rules.isEmpty {
                Section {
                    HStack {
                        Image(systemName: "wand.and.stars").foregroundStyle(.secondary)
                        Text("No rules yet. Example: when Xcode launches, switch to your Coding preset.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            ForEach($store.state.rules) { $rule in
                Section {
                    RuleEditor(rule: $rule)
                } header: {
                    HStack {
                        Text(rule.trigger.title)
                        Spacer()
                        Button("Run Now") { AutomationEngine.shared.run(rule) }
                            .controlSize(.small)
                        Button {
                            let id = rule.id
                            store.state.rules.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            Section {
                HStack {
                    Button("Add Rule") {
                        var rule = AutomationRule()
                        rule.presetID = store.state.presets.dropFirst().first?.id ?? store.state.presets.first?.id
                        store.state.rules.append(rule)
                    }
                    Spacer()
                }
            }
            ProfileSettingsSections()
        }
        .formStyle(.grouped)
    }
}

struct RuleEditor: View {
    @Binding var rule: AutomationRule
    @ObservedObject private var store = HarborStore.shared

    private let weekdayNames = ["S", "M", "T", "W", "T", "F", "S"]

    var body: some View {
        Toggle("Enabled", isOn: $rule.enabled)
        Picker("Trigger", selection: $rule.trigger) {
            ForEach(RuleTrigger.allCases) { Text($0.title).tag($0) }
        }
        switch rule.trigger {
        case .appLaunched, .appActivated:
            LabeledContent("App") {
                HStack {
                    if !rule.appName.isEmpty {
                        Text(rule.appName)
                    } else {
                        Text("None chosen").foregroundStyle(.secondary)
                    }
                    Button("Choose…") { chooseApp() }.controlSize(.small)
                }
            }
        case .time:
            LabeledContent("Time") {
                HStack {
                    Stepper(String(format: "%02d", rule.hour), value: $rule.hour, in: 0...23)
                    Text(":")
                    Stepper(String(format: "%02d", rule.minute), value: $rule.minute, in: 0...59, step: 5)
                }
            }
            LabeledContent("Days") {
                HStack(spacing: 4) {
                    ForEach(1...7, id: \.self) { day in
                        let on = rule.weekdays.contains(day)
                        Button(weekdayNames[day - 1]) {
                            if on { rule.weekdays.removeAll { $0 == day } } else { rule.weekdays.append(day) }
                        }
                        .buttonStyle(.bordered)
                        .tint(on ? .accentColor : .gray)
                        .controlSize(.small)
                    }
                }
            }
        case .externalDisplayConnected, .externalDisplayDisconnected:
            EmptyView()
        }
        Picker("Apply macOS Dock preset", selection: $rule.presetID) {
            Text("Don't change").tag(UUID?.none)
            ForEach(store.state.presets) { p in Text(p.name).tag(UUID?.some(p.id)) }
        }
        Picker("Switch dock profile", selection: $rule.profileID) {
            Text("Don't change").tag(UUID?.none)
            ForEach(store.state.profiles) { p in Text(p.name).tag(UUID?.some(p.id)) }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url {
            rule.appBundleID = Bundle(url: url)?.bundleIdentifier ?? ""
            rule.appName = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
    }
}
