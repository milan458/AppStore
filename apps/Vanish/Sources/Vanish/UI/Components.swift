import SwiftUI

/// Card surface: Liquid Glass on macOS 26, material on macOS 14–15.
struct GlassCard: ViewModifier {
    var cornerRadius: CGFloat = 14

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        }
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 14) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius))
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Gradient badge with an SF Symbol, used for effects and permission rows.
struct SymbolBadge: View {
    let symbol: String
    var colors: [Color] = [Color(red: 0.45, green: 0.38, blue: 0.98), Color(red: 0.95, green: 0.42, blue: 0.6)]
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

enum EffectPalette {
    static func colors(_ kind: EffectKind?) -> [Color] {
        guard let kind = kind else {
            return [Color(red: 0.35, green: 0.35, blue: 0.42), Color(red: 0.6, green: 0.6, blue: 0.7)]
        }
        switch kind {
        case .dust: return [Color(red: 0.62, green: 0.48, blue: 0.36), Color(red: 0.9, green: 0.72, blue: 0.5)]
        case .shrink: return [Color(red: 0.25, green: 0.55, blue: 0.95), Color(red: 0.45, green: 0.8, blue: 1.0)]
        case .genie: return [Color(red: 0.45, green: 0.3, blue: 0.95), Color(red: 0.3, green: 0.65, blue: 1.0)]
        case .burn: return [Color(red: 0.95, green: 0.3, blue: 0.1), Color(red: 1.0, green: 0.72, blue: 0.2)]
        case .shatter: return [Color(red: 0.2, green: 0.7, blue: 0.85), Color(red: 0.6, green: 0.92, blue: 0.95)]
        case .smoke: return [Color(red: 0.5, green: 0.55, blue: 0.62), Color(red: 0.78, green: 0.8, blue: 0.86)]
        case .blackHole: return [Color(red: 0.12, green: 0.08, blue: 0.3), Color(red: 0.55, green: 0.3, blue: 0.95)]
        case .tvOff: return [Color(red: 0.15, green: 0.6, blue: 0.4), Color(red: 0.5, green: 0.9, blue: 0.55)]
        case .melt: return [Color(red: 0.85, green: 0.35, blue: 0.2), Color(red: 0.98, green: 0.6, blue: 0.3)]
        case .iceShatter: return [Color(red: 0.35, green: 0.6, blue: 0.95), Color(red: 0.75, green: 0.93, blue: 1.0)]
        case .confetti: return [Color(red: 0.95, green: 0.35, blue: 0.6), Color(red: 1.0, green: 0.8, blue: 0.25)]
        case .bubble: return [Color(red: 0.4, green: 0.75, blue: 0.98), Color(red: 0.85, green: 0.6, blue: 0.98)]
        case .paperPlane: return [Color(red: 0.3, green: 0.45, blue: 0.75), Color(red: 0.6, green: 0.78, blue: 0.95)]
        case .beamUp: return [Color(red: 0.1, green: 0.55, blue: 0.75), Color(red: 0.45, green: 0.95, blue: 0.95)]
        case .petals: return [Color(red: 0.95, green: 0.5, blue: 0.65), Color(red: 0.55, green: 0.8, blue: 0.4)]
        }
    }
}

struct StatusPill: View {
    let ok: Bool
    let okText: String
    let badText: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            Text(ok ? okText : badText)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(ok ? Color.green : Color.orange)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background((ok ? Color.green : Color.orange).opacity(0.14), in: Capsule())
    }
}
