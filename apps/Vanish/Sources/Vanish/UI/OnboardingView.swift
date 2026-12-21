import SwiftUI

struct OnboardingView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var permissions: PermissionsModel
    let actions: AppActions
    @State private var step = 0

    private let stepCount = 4

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch step {
                case 0: welcome
                case 1: accessibility
                case 2: screenRecording
                default: finish
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 44)
            .padding(.top, 40)
            .transition(.opacity)
            .id(step)

            HStack {
                HStack(spacing: 6) {
                    ForEach(0..<stepCount, id: \.self) { index in
                        Capsule()
                            .fill(index == step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: index == step ? 18 : 7, height: 7)
                    }
                }
                Spacer()
                if step > 0 {
                    Button("Back") { withAnimation { step -= 1 } }
                        .controlSize(.large)
                }
                primaryButton
            }
            .padding(20)
        }
        .frame(width: 600, height: 560)
        .background(
            LinearGradient(colors: [Color.accentColor.opacity(0.12), Color.clear],
                           startPoint: .top, endPoint: .center)
        )
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch step {
        case 0:
            Button("Get Started") { withAnimation { step = 1 } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case 1:
            Button(permissions.accessibility ? "Continue" : "Skip for Now") { withAnimation { step = 2 } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case 2:
            Button(permissions.screenRecording ? "Continue" : "Skip for Now") { withAnimation { step = 3 } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        default:
            Button("Done") { actions.finishOnboarding() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            SymbolBadge(symbol: "sparkles", size: 84)
            Text("Make closing windows fun")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Vanish plays a little effect whenever a window closes, minimises or its app quits: dust, flames, shattering glass and more.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                ForEach([EffectKind.dust, .burn, .shatter, .smoke], id: \.self) { kind in
                    Button {
                        actions.preview(kind)
                    } label: {
                        VStack(spacing: 6) {
                            SymbolBadge(symbol: kind.symbol, colors: EffectPalette.colors(kind), size: 40)
                            Text(kind.title).font(.caption.weight(.medium))
                        }
                        .frame(width: 104, height: 86)
                        .glassCard(cornerRadius: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Click one to preview. No permissions needed for previews.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var accessibility: some View {
        VStack(spacing: 18) {
            SymbolBadge(symbol: "accessibility",
                        colors: permissions.accessibility ? [Color.green, Color.mint] : [Color.blue, Color.purple],
                        size: 72)
            Text("Allow Accessibility")
                .font(.system(size: 26, weight: .bold, design: .rounded))
            StatusPill(ok: permissions.accessibility, okText: "Granted", badText: "Not granted yet")
            Text("Vanish uses Accessibility to notice when a window is about to close and where it is on screen. It never reads what you type.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !permissions.accessibility {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Click Open System Settings below.", systemImage: "1.circle")
                    Label("Turn on the switch next to Vanish.", systemImage: "2.circle")
                    Label("Come back here, this page updates by itself.", systemImage: "3.circle")
                }
                .font(.callout)
                .padding(14)
                .glassCard()
                Button("Open System Settings") {
                    permissions.requestAccessibility()
                    PermissionsModel.openAccessibilityPane()
                }
                .controlSize(.large)
            }
        }
    }

    private var screenRecording: some View {
        VStack(spacing: 18) {
            SymbolBadge(symbol: "rectangle.dashed.badge.record",
                        colors: permissions.screenRecording ? [Color.green, Color.mint] : [Color.orange, Color.pink],
                        size: 72)
            Text("Allow Screen Recording")
                .font(.system(size: 26, weight: .bold, design: .rounded))
            StatusPill(ok: permissions.screenRecording, okText: "Granted", badText: "Optional, recommended")
            Text("So the effect shows the real window, Vanish keeps a picture of the focused window in memory. Nothing is recorded to disk or sent anywhere. Skip this and windows vanish as a plain silhouette instead.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !permissions.screenRecording {
                HStack(spacing: 10) {
                    Button("Grant Access") { permissions.requestScreenRecording() }
                        .controlSize(.large)
                    Button("Open System Settings") { PermissionsModel.openScreenRecordingPane() }
                        .controlSize(.large)
                }
                Button("Already allowed it? Relaunch Vanish") { PermissionsModel.relaunch() }
                    .buttonStyle(.link)
            }
        }
    }

    private var finish: some View {
        VStack(spacing: 18) {
            SymbolBadge(symbol: "checkmark", colors: [Color.green, Color.teal], size: 72)
            Text("You’re all set")
                .font(.system(size: 28, weight: .bold, design: .rounded))
            Text("Pick the effect for closing windows. You can change it any time from the ✨ menu bar icon.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // v1.1: 16 choices no longer fit, so the grid scrolls.
            ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                ForEach(EffectChoice.allCases) { choice in
                    let selected = store.settings.closeEffect == choice
                    Button {
                        store.settings.closeEffect = choice
                        actions.preview(choice.resolve(pool: store.settings.randomPool))
                    } label: {
                        VStack(spacing: 6) {
                            SymbolBadge(symbol: choice.symbol, colors: EffectPalette.colors(choice.kind), size: 32)
                            Text(choice.title).font(.caption.weight(.medium)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .glassCard(cornerRadius: 12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            }
            .frame(maxHeight: 250)
        }
    }
}
