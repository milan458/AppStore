import AppKit
import SwiftUI
import CoreAudio
import AudioToolbox

struct AudioDevice: Identifiable, Equatable {
    let id: AudioDeviceID
    let name: String
}

/// CoreAudio helpers for the default output device, volume and mute.
enum AudioControl {
    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func defaultOutput() -> AudioDeviceID {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    static func setDefaultOutput(_ id: AudioDeviceID) {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        var value = id
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &value)
    }

    static func outputDevices() -> [AudioDevice] {
        var addr = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard hasOutput(id) else { return nil }
            return AudioDevice(id: id, name: name(id))
        }
    }

    static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var addr = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size)
        return status == noErr && size > 0
    }

    static func name(_ id: AudioDeviceID) -> String {
        var addr = address(kAudioObjectPropertyName)
        var name: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, ptr)
        }
        return status == noErr ? (name as String) : "Output \(id)"
    }

    static func volume(_ id: AudioDeviceID) -> Float? {
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectHasProperty(id, &addr), AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr {
            return value
        }
        var channel = address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, 1)
        if AudioObjectHasProperty(id, &channel), AudioObjectGetPropertyData(id, &channel, 0, nil, &size, &value) == noErr {
            return value
        }
        return nil
    }

    static func setVolume(_ id: AudioDeviceID, _ volume: Float) {
        var value = Float32(max(0, min(1, volume)))
        let size = UInt32(MemoryLayout<Float32>.size)
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        if AudioObjectHasProperty(id, &addr) {
            AudioObjectSetPropertyData(id, &addr, 0, nil, size, &value)
            return
        }
        for channel in [UInt32(1), UInt32(2)] {
            var ch = address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, channel)
            if AudioObjectHasProperty(id, &ch) {
                AudioObjectSetPropertyData(id, &ch, 0, nil, size, &value)
            }
        }
    }

    static func isMuted(_ id: AudioDeviceID) -> Bool {
        var addr = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(id, &addr), AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr else { return false }
        return value != 0
    }

    static func setMuted(_ id: AudioDeviceID, _ muted: Bool) {
        var addr = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var value = UInt32(muted ? 1 : 0)
        let size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectHasProperty(id, &addr) {
            AudioObjectSetPropertyData(id, &addr, 0, nil, size, &value)
        }
    }
}

@MainActor
final class AudioService: ObservableObject {
    static let shared = AudioService()

    @Published private(set) var devices: [AudioDevice] = []
    @Published private(set) var current: AudioDeviceID = 0
    @Published var volume: Float = 0.5
    @Published private(set) var muted = false
    @Published private(set) var hasVolume = true
    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        refresh()
        let t = Timer(timeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { AudioService.shared.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        let list = AudioControl.outputDevices()
        if list != devices { devices = list }
        current = AudioControl.defaultOutput()
        if let v = AudioControl.volume(current) {
            if abs(v - volume) > 0.005 { volume = v }
            hasVolume = true
        } else {
            hasVolume = false
        }
        muted = AudioControl.isMuted(current)
    }

    func select(_ id: AudioDeviceID) {
        AudioControl.setDefaultOutput(id)
        refresh()
    }

    func setVolume(_ v: Float) {
        volume = v
        AudioControl.setVolume(current, v)
        if muted && v > 0 {
            AudioControl.setMuted(current, false)
            muted = false
        }
    }

    func toggleMute() {
        AudioControl.setMuted(current, !muted)
        muted = AudioControl.isMuted(current)
    }

    var currentName: String {
        devices.first { $0.id == current }?.name ?? "Output"
    }

    var symbol: String {
        if muted || volume < 0.01 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

struct AudioTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var audio = AudioService.shared

    var body: some View {
        if wide {
            HStack(spacing: 6) {
                Image(systemName: audio.symbol).font(.system(size: tile * 0.26, weight: .semibold)).frame(width: tile * 0.5)
                VStack(alignment: .leading, spacing: 3) {
                    Text(audio.currentName).font(.system(size: tile * 0.14, weight: .semibold)).lineLimit(1)
                    MeterBar(value: Double(audio.muted ? 0 : audio.volume), tint: .white, height: tile * 0.08)
                }
            }
        } else {
            VStack(spacing: 1) {
                Image(systemName: audio.symbol).font(.system(size: tile * 0.28, weight: .semibold))
                Text("\(Int((audio.muted ? 0 : audio.volume) * 100))")
                    .font(.system(size: tile * 0.15, weight: .bold))
                    .monospacedDigit()
            }
        }
    }
}

struct AudioDetail: View {
    @ObservedObject private var audio = AudioService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(kind: .audio)
            HStack(spacing: 10) {
                Button { audio.toggleMute() } label: {
                    Image(systemName: audio.symbol).frame(width: 22)
                }
                .buttonStyle(.borderless)
                Slider(value: Binding(get: { Double(audio.volume) }, set: { audio.setVolume(Float($0)) }), in: 0...1)
                    .disabled(!audio.hasVolume)
                Text("\(Int(audio.volume * 100))%").monospacedDigit().frame(width: 40, alignment: .trailing)
            }
            if !audio.hasVolume {
                Text("This device doesn't let macOS change its volume.").font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            Text("Output").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(audio.devices) { device in
                        Button {
                            audio.select(device.id)
                        } label: {
                            HStack {
                                Image(systemName: icon(for: device.name)).frame(width: 20)
                                Text(device.name).lineLimit(1)
                                Spacer()
                                if device.id == audio.current {
                                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(device.id == audio.current ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(16)
        .onAppear { audio.refresh() }
    }

    private func icon(for name: String) -> String {
        let n = name.lowercased()
        if n.contains("airpods") { return "airpodspro" }
        if n.contains("headphone") || n.contains("buds") { return "headphones" }
        if n.contains("display") || n.contains("hdmi") || n.contains("tv") { return "tv" }
        if n.contains("airplay") { return "airplayaudio" }
        return "hifispeaker"
    }
}
