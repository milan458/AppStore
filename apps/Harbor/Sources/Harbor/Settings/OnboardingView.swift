import SwiftUI

struct OnboardingView: View {
    let onFinish: () -> Void
    @ObservedObject private var permissions = PermissionCenter.shared
    @ObservedObject private var store = HarborStore.shared
    @State private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient(colors: [Color(red: 0.2, green: 0.45, blue: 0.95), Color(red: 0.1, green: 0.22, blue: 0.6)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 72, height: 72)
                    Image(systemName: "dock.rectangle")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text("Welcome to LagoonDock").font(.system(size: 26, weight: .bold))
                Text("Extra docks, live widgets and instant macOS Dock presets.\nEach feature asks only for what it needs, and you can skip any of these.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 34)
            .padding(.bottom, 18)

            ScrollView {
                VStack(spacing: 10) {
                    ForEach(PermissionKind.allCases) { kind in
                        PermissionRow(kind: kind)
                    }
                    HStack {
                        Image(systemName: "power")
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Open at login").font(.system(size: 13, weight: .semibold))
                            Text("Start LagoonDock automatically when you log in.").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $launchAtLogin)
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .onChange(of: launchAtLogin) { _, value in
                                LoginItem.set(value)
                            }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
                }
                .padding(.horizontal, 28)
            }

            Divider()
            HStack {
                Text("Downloads access is requested the first time the Downloads widget opens.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Start Using LagoonDock") { onFinish() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(18)
        }
        .frame(width: 640, height: 640)
        .onAppear { permissions.refresh() }
    }
}

struct PermissionRow: View {
    let kind: PermissionKind
    @ObservedObject private var permissions = PermissionCenter.shared

    var body: some View {
        let state = permissions.state(kind)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: kind.symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(kind.title).font(.system(size: 13, weight: .semibold))
                    StatusPill(state: state)
                }
                Text(kind.reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if state == .granted {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(HarborTheme.accentOK).font(.title3)
            } else {
                VStack(alignment: .trailing, spacing: 4) {
                    Button("Allow…") { permissions.request(kind) }
                        .controlSize(.small)
                    Button("Open Settings") { permissions.open(kind) }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
    }
}

struct StatusPill: View {
    let state: PermissionState

    var body: some View {
        Text(state.label)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundStyle(color)
    }

    private var color: Color {
        switch state {
        case .granted: return .green
        case .denied: return .red
        case .notDetermined: return .orange
        case .unknown: return .secondary
        }
    }
}
