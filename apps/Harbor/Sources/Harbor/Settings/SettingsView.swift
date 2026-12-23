import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, docks, widgets, presets, automation, permissions, license, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .docks: return "Docks"
        case .widgets: return "Widgets"
        case .presets: return "macOS Dock Presets"
        case .automation: return "Automation"
        case .permissions: return "Permissions"
        case .license: return "Licence"
        case .about: return "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .docks: return "dock.rectangle"
        case .widgets: return "square.grid.2x2"
        case .presets: return "rectangle.stack"
        case .automation: return "wand.and.stars"
        case .permissions: return "hand.raised"
        case .license: return "key"
        case .about: return "info.circle"
        }
    }

    var tint: Color {
        switch self {
        case .general: return .gray
        case .docks: return .blue
        case .widgets: return .purple
        case .presets: return .orange
        case .automation: return .pink
        case .permissions: return .green
        case .license: return .teal
        case .about: return .secondary
        }
    }
}

@MainActor
final class SettingsModel: ObservableObject {
    @Published var section: SettingsSection = .general
    @Published var selectedDockID: UUID?
    @Published var selectedPresetID: UUID?
    /// v1.4: "github" puts the GitHub account section first in Widgets (right-click › Account…).
    @Published var widgetsFocus = ""
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<SettingsSection?>(
                get: { model.section },
                set: { if let v = $0 { model.section = v } }
            )) {
                ForEach(SettingsSection.allCases) { section in
                    Label {
                        Text(section.title)
                    } icon: {
                        Image(systemName: section.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(section.tint.gradient))
                    }
                    .tag(section)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            Group {
                switch model.section {
                case .general: GeneralSettingsView()
                case .docks: DocksSettingsView(model: model)
                case .widgets: WidgetsSettingsView(model: model)
                case .presets: PresetsSettingsView(model: model)
                case .automation: AutomationSettingsView()
                case .permissions: PermissionsSettingsView()
                case .license: LicenseSettingsView()
                case .about: AboutView()
                }
            }
            .navigationTitle(model.section.title)
        }
        .frame(minWidth: 820, minHeight: 560)
    }
}

struct PermissionsSettingsView: View {
    @ObservedObject private var permissions = PermissionCenter.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("LagoonDock is distributed outside the Mac App Store, so it can use these macOS permissions. Each one unlocks specific features; everything else works without them.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(PermissionKind.allCases) { kind in
                    PermissionRow(kind: kind)
                }
                Text("Accounts").font(.system(size: 13, weight: .semibold)).padding(.top, 6)
                GitHubPermissionRow()
                Text("After rebuilding or updating LagoonDock, macOS may ask again: unsigned test builds get a new identity each time. If a switch already looks on in System Settings but LagoonDock says it is missing, remove LagoonDock from the list with − and add it again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
        }
        .onAppear { permissions.startPolling() }
        .onDisappear { permissions.stopPolling() }
    }
}

struct AboutView: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.2, green: 0.45, blue: 0.95), Color(red: 0.1, green: 0.22, blue: 0.6)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 96, height: 96)
                Image(systemName: "dock.rectangle").font(.system(size: 46, weight: .semibold)).foregroundStyle(.white)
            }
            Text("LagoonDock").font(.system(size: 28, weight: .bold))
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                .foregroundStyle(.secondary)
            Text("Extra docks on every display, live widgets, and instant macOS Dock presets.")
                .multilineTextAlignment(.center)
            Text("© 2026 Inertia Projects")
                .font(.caption)
                .foregroundStyle(.secondary)
            Link("Weather data by Open-Meteo.com (CC BY 4.0)", destination: URL(string: "https://open-meteo.com/")!)
                .font(.caption)
            HStack {
                Button("Reveal Data Folder") {
                    NSWorkspace.shared.open(Persistence.directory)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(30)
    }
}
