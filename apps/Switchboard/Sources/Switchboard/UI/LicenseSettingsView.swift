import SwiftUI

struct LicenseSettingsView: View {
    @ObservedObject var license = LicenseCenter.shared
    @State private var confirming = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch license.state {
                case .licensed(let key): active(key)
                case .unlicensed: locked
                case .testBuild: EmptyView()
                }
                if LicenseCenter.isTestBuild { testing }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }

    private func active(_ key: String) -> some View {
        card {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 26)).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("LagoonBar is active on this Mac").font(.headline)
                    Text("Licence key \(key)").foregroundStyle(.secondary)
                }
                Spacer()
                if license.isWorking { ProgressView().controlSize(.small) }
                Button("Deactivate This Mac…") { confirming = true }
                    .disabled(license.isWorking)
            }
            note
        }
        .confirmationDialog("Deactivate LagoonBar on this Mac?", isPresented: $confirming) {
            Button("Deactivate", role: .destructive) { Task { await license.deactivate() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your menus, shortcuts and automations stop until you enter a key again, and your licence can be used on another Mac. Your setup stays.")
        }
    }

    @ViewBuilder private var locked: some View {
        card {
            Text("Enter your licence key").font(.headline)
            Text("It's in your receipt email. Your menus appear as soon as it's active.")
                .foregroundStyle(.secondary)
            HStack {
                TextField("Licence key", text: $license.draftKey)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(activate)
                if license.isWorking { ProgressView().controlSize(.small) }
                Button("Activate", action: activate)
                    .buttonStyle(.borderedProminent)
                    .disabled(license.isWorking || license.draftKey.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            note
            Text("Activating sends your key and this Mac's name to Dodo Payments, which handles LagoonBar's licences.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        card {
            HStack {
                Text("Buy LagoonBar").font(.headline)
                if LicensePlan.launchOffer {
                    Text("LAUNCH OFFER").font(.caption2.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(Color.orange))
                }
            }
            Text("Pay once. Not for you? Reply to your receipt within 7 days for a full refund.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                ForEach(LicensePlan.all) { plan in
                    VStack(spacing: 6) {
                        Text("\(plan.macs) Macs").font(.system(size: 13, weight: .semibold))
                        Text(plan.price).font(.system(size: 22, weight: .bold)).monospacedDigit()
                        if LicensePlan.launchOffer {
                            Text(plan.regular).strikethrough().font(.callout).foregroundStyle(.secondary)
                                .accessibilityLabel("Regular price \(plan.regular)")
                        }
                        if let url = plan.checkout {
                            Button("Buy") { NSWorkspace.shared.open(url) }
                                .accessibilityLabel("Buy for \(plan.macs) Macs, \(plan.price)")
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
                }
            }
            Text("Taxes may be added. The checkout page always shows the current price.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var note: some View {
        if let text = license.message {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var testing: some View {
        card {
            Text("Test build").font(.headline)
            Text("This build works without a licence. Turn this on to try buying and activating; it uses Dodo's test mode, so no real money moves.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Ask for a licence", isOn: Binding(get: { license.testBuildNeedsLicence }, set: { license.testBuildNeedsLicence = $0 }))
        }
    }

    private func activate() {
        Task { await license.activate(license.draftKey) }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
    }
}
