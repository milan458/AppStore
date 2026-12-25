import AVFoundation
import SwiftUI

/// v1.2: playback controls. Full size at the bottom of the reader, small in the sidebar while something is read aloud.
struct ListenBar: View {
    @ObservedObject var listener = Listener.shared
    @State private var dragging: Double?

    var body: some View {
        HStack(spacing: 12) {
            Button { listener.skip(-1) } label: { Image(systemName: "backward.fill") }
                .help("Previous paragraph")
            Button { listener.toggle() } label: {
                Image(systemName: listener.isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 24)
            }
            .help(listener.isPlaying ? "Pause" : "Play")
            Button { listener.skip(1) } label: { Image(systemName: "forward.fill") }
                .help("Next paragraph")
            Slider(value: Binding(get: { dragging ?? listener.progress }, set: { dragging = $0 }), in: 0...1) { editing in
                if !editing, let d = dragging {
                    listener.seek(d)
                    dragging = nil
                }
            }
            .controlSize(.small)
            Menu {
                Picker("Speed", selection: Binding(get: { listener.speed }, set: { listener.speed = $0 })) {
                    ForEach(Listener.speeds, id: \.self) { s in Text(ListenBar.label(s)).tag(s) }
                }
                .pickerStyle(.inline)
            } label: {
                Text(ListenBar.label(listener.speed)).monospacedDigit()
            }
            .fixedSize()
            .help("Speed")
            Menu {
                Picker("Voice", selection: Binding(get: { listener.voice?.identifier ?? "" }, set: { listener.setVoice($0) })) {
                    ForEach(listener.voices, id: \.identifier) { v in Text(ListenBar.name(v)).tag(v.identifier) }
                }
                .pickerStyle(.inline)
                Divider()
                Button("Get Better Voices…") {
                    if let u = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?SpokenContent") { NSWorkspace.shared.open(u) }
                }
            } label: {
                Image(systemName: "person.wave.2")
            }
            .fixedSize()
            .help("Voice")
            Button { listener.stop() } label: { Image(systemName: "xmark") }
                .help("Stop reading aloud")
        }
        .menuStyle(.borderlessButton)
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    static func label(_ s: Double) -> String { s.formatted(.number.precision(.fractionLength(0...2))) + "×" }

    static func name(_ v: AVSpeechSynthesisVoice) -> String {
        let region = Locale.current.localizedString(forIdentifier: v.language) ?? v.language
        switch v.quality {
        case .premium: return "\(v.name) – \(region) (Premium)"
        case .enhanced: return "\(v.name) – \(region) (Enhanced)"
        default: return "\(v.name) – \(region)"
        }
    }
}

struct MiniListenBar: View {
    @ObservedObject var listener = Listener.shared

    var body: some View {
        if let id = listener.bookmarkID {
            HStack(spacing: 6) {
                Button { listener.toggle() } label: { Image(systemName: listener.isPlaying ? "pause.fill" : "play.fill") }
                    .help(listener.isPlaying ? "Pause" : "Play")
                Button { AppState.shared.openReader(id) } label: { Text(listener.title).lineLimit(1).truncationMode(.tail) }
                    .help("Open in Reader")
                Spacer(minLength: 0)
                Button { listener.stop() } label: { Image(systemName: "xmark.circle.fill") }
                    .help("Stop reading aloud")
            }
            .buttonStyle(.plain)
            .font(.caption)
        }
    }
}
