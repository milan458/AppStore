import AppKit
import SwiftUI
import AVFoundation

struct VoiceMemo: Identifiable, Equatable {
    let id: String
    let url: URL
    let created: Date
    var duration: TimeInterval

    var name: String { url.deletingPathExtension().lastPathComponent }
}

/// Records voice memos to ~/Music/Harbor Memos and plays them back.
@MainActor
final class VoiceMemoStore: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = VoiceMemoStore()

    @Published private(set) var memos: [VoiceMemo] = []
    @Published private(set) var isRecording = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var level: Double = 0
    @Published private(set) var playingID: String?
    @Published private(set) var playProgress: Double = 0
    @Published var errorText: String?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var durationCache: [String: TimeInterval] = [:]

    var folder: URL {
        let music = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Music")
        let dir = music.appendingPathComponent("Harbor Memos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    var micStatus: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    // MARK: Listing

    func reload() {
        let dir = folder
        let cache = durationCache
        DispatchQueue.global(qos: .utility).async {
            let keys: [URLResourceKey] = [.creationDateKey]
            let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
            var list: [VoiceMemo] = []
            for url in urls where ["m4a", "caf", "wav", "aac", "mp3"].contains(url.pathExtension.lowercased()) {
                let created = (try? url.resourceValues(forKeys: Set(keys)))?.creationDate ?? .distantPast
                var duration = cache[url.path] ?? 0
                if duration == 0, let p = try? AVAudioPlayer(contentsOf: url) {
                    duration = p.duration
                }
                list.append(VoiceMemo(id: url.path, url: url, created: created, duration: duration))
            }
            list.sort { $0.created > $1.created }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let store = VoiceMemoStore.shared
                    for memo in list { store.durationCache[memo.id] = memo.duration }
                    if store.memos != list { store.memos = list }
                }
            }
        }
    }

    // MARK: Recording

    func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        errorText = nil
        switch micStatus {
        case .authorized:
            beginRecording()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        PermissionCenter.shared.refresh()
                        if granted {
                            VoiceMemoStore.shared.beginRecording()
                        } else {
                            VoiceMemoStore.shared.errorText = "Microphone access was not allowed."
                        }
                    }
                }
            }
        default:
            errorText = "Allow Harbor to use the microphone in System Settings › Privacy & Security › Microphone."
        }
    }

    private func beginRecording() {
        stopPlayback()
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let url = folder.appendingPathComponent("Memo \(f.string(from: Date())).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        do {
            let r = try AVAudioRecorder(url: url, settings: settings)
            r.isMeteringEnabled = true
            guard r.record() else {
                errorText = "Recording couldn't start. Check the microphone in Sound settings."
                return
            }
            recorder = r
            isRecording = true
            elapsed = 0
            startTimer()
        } catch {
            errorText = "Recording couldn't start: \(error.localizedDescription)"
        }
    }

    func stopRecording() {
        recorder?.stop()
        recorder = nil
        isRecording = false
        level = 0
        stopTimerIfIdle()
        reload()
    }

    // MARK: Playback

    func togglePlay(_ memo: VoiceMemo) {
        if playingID == memo.id {
            stopPlayback()
            return
        }
        if isRecording { stopRecording() }
        stopPlayback()
        do {
            let p = try AVAudioPlayer(contentsOf: memo.url)
            p.delegate = self
            p.prepareToPlay()
            p.play()
            player = p
            playingID = memo.id
            playProgress = 0
            startTimer()
        } catch {
            errorText = "Couldn't play this memo."
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        playingID = nil
        playProgress = 0
        stopTimerIfIdle()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                VoiceMemoStore.shared.stopPlayback()
            }
        }
    }

    // MARK: Editing

    func rename(_ memo: VoiceMemo) {
        guard let name = Prompt.text(title: "Rename Memo", message: "", placeholder: "Memo name", initial: memo.name) else { return }
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let target = memo.url.deletingLastPathComponent().appendingPathComponent(safe).appendingPathExtension(memo.url.pathExtension)
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        if playingID == memo.id { stopPlayback() }
        try? FileManager.default.moveItem(at: memo.url, to: target)
        reload()
    }

    func trash(_ memo: VoiceMemo) {
        if playingID == memo.id { stopPlayback() }
        try? FileManager.default.trashItem(at: memo.url, resultingItemURL: nil)
        memos.removeAll { $0.id == memo.id }
        reload()
    }

    // MARK: Timer

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated {
                VoiceMemoStore.shared.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimerIfIdle() {
        if !isRecording && player == nil {
            timer?.invalidate()
            timer = nil
        }
    }

    private func tick() {
        if let r = recorder, isRecording {
            elapsed = r.currentTime
            r.updateMeters()
            let power = Double(r.averagePower(forChannel: 0))
            // -50 dB (quiet) ... 0 dB (loud) → 0 ... 1
            level = max(0, min(1, (power + 50) / 50))
        }
        if let p = player, p.duration > 0 {
            playProgress = p.currentTime / p.duration
        }
    }
}

struct VoiceMemoTile: View {
    let wide: Bool
    let tile: CGFloat
    @ObservedObject private var store = VoiceMemoStore.shared

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                if store.isRecording {
                    Circle().fill(Color.red).frame(width: tile * 0.5, height: tile * 0.5)
                        .scaleEffect(1 + store.level * 0.35)
                    Image(systemName: "mic.fill").font(.system(size: tile * 0.22, weight: .bold))
                } else {
                    Image(systemName: "mic.fill").font(.system(size: tile * 0.34, weight: .semibold))
                }
            }
            .frame(width: tile * 0.8, height: tile * 0.8)
            if wide {
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.isRecording ? "Recording" : "Voice Memo").font(.system(size: tile * 0.15, weight: .semibold))
                    Text(store.isRecording ? Format.duration(Int(store.elapsed)) : "\(store.memos.count) memos")
                        .font(.system(size: tile * 0.13)).monospacedDigit().opacity(0.85)
                }
                Spacer(minLength: 0)
            }
        }
        .onAppear { store.reload() }
    }
}

struct VoiceMemoDetail: View {
    @ObservedObject private var store = VoiceMemoStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(kind: .voiceMemo) {
                Button("Open Folder") {
                    NSWorkspace.shared.open(store.folder)
                    PopoverController.shared.close()
                }
                .controlSize(.small)
            }
            VStack(spacing: 8) {
                Button {
                    store.toggleRecording()
                } label: {
                    ZStack {
                        Circle().fill(Color.red.opacity(0.15)).frame(width: 72, height: 72)
                            .scaleEffect(store.isRecording ? 1 + store.level * 0.25 : 1)
                        if store.isRecording {
                            RoundedRectangle(cornerRadius: 6).fill(Color.red).frame(width: 26, height: 26)
                        } else {
                            Circle().fill(Color.red).frame(width: 46, height: 46)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help(store.isRecording ? "Stop recording" : "Start recording")
                Text(store.isRecording ? Format.duration(Int(store.elapsed)) : "Click to record")
                    .font(.system(size: store.isRecording ? 20 : 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(store.isRecording ? Color.primary : Color.secondary)
                if let error = store.errorText {
                    Text(error).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
                    if store.micStatus == .denied || store.micStatus == .restricted {
                        Button("Open Microphone Settings") { PermissionCenter.shared.open(.microphone) }
                            .controlSize(.small)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            Divider()
            if store.memos.isEmpty {
                Text("No memos yet. They're saved to Music › Harbor Memos.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(store.memos) { memo in
                            VoiceMemoRow(memo: memo)
                        }
                    }
                }
            }
        }
        .padding(14)
        .onAppear { store.reload() }
    }
}

struct VoiceMemoRow: View {
    let memo: VoiceMemo
    @ObservedObject private var store = VoiceMemoStore.shared

    var body: some View {
        let playing = store.playingID == memo.id
        HStack(spacing: 8) {
            Button {
                store.togglePlay(memo)
            } label: {
                Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(memo.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                if playing {
                    MeterBar(value: store.playProgress, height: 4)
                } else {
                    Text(memo.created.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(Format.duration(Int(memo.duration.rounded())))
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(playing ? 0.08 : 0.04)))
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(contentsOf: memo.url) ?? NSItemProvider() }
        .contextMenu {
            Button(playing ? "Stop" : "Play") { store.togglePlay(memo) }
            Button("Rename…") { store.rename(memo) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([memo.url]) }
            Button("Add to Shelf") { ShelfStore.shared.add([memo.url]) }
            Divider()
            Button("Move to Trash") { store.trash(memo) }
        }
    }
}
