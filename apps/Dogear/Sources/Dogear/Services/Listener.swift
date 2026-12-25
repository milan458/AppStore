import AVFoundation
import NaturalLanguage
import SwiftUI

/// v1.2: reads saved articles aloud with the voices installed in macOS. Works offline; nothing is sent anywhere.
@MainActor
final class Listener: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Listener()

    @Published private(set) var bookmarkID: UUID?
    @Published private(set) var title = ""
    @Published private(set) var isPlaying = false
    @Published private(set) var progress = 0.0
    @Published private(set) var language = "en"

    static let speeds: [Double] = [0.75, 1, 1.25, 1.5, 1.75, 2]

    private let synthesizer = AVSpeechSynthesizer()
    private var script = SpeechScript(title: "", text: "")
    private var piece = 0
    /// Where the word being spoken starts in the current piece (UTF-16), so pausing and changing speed resume there.
    private var position = 0
    private var utterance: AVSpeechUtterance?
    private var utteranceStart = 0

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var speed: Double {
        get {
            let v = UserDefaults.standard.double(forKey: Prefs.listenSpeed)
            return v > 0 ? v : 1
        }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: Prefs.listenSpeed)
            restartIfPlaying()
        }
    }

    /// The synthesizer's own scale isn't linear: 0.5 is normal, and most of the useful range lies just above it.
    static func rate(for speed: Double) -> Float {
        let table: [(Double, Double)] = [(0.5, 0.2), (0.75, 0.33), (1, 0.5), (1.25, 0.542), (1.5, 0.583), (1.75, 0.63), (2, 0.68)]
        let s = min(max(speed, 0.5), 2)
        for i in 1..<table.count where s <= table[i].0 {
            let (a, b) = (table[i - 1], table[i])
            return Float(a.1 + (b.1 - a.1) * (s - a.0) / (b.0 - a.0))
        }
        return 0.5
    }

    // MARK: Voices

    var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(language) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
    }

    var voice: AVSpeechSynthesisVoice? {
        if let id = UserDefaults.standard.string(forKey: Prefs.listenVoicePrefix + language), let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        // The user's own region first (en-GB on a British Mac), then the best voice for the language.
        let own = AVSpeechSynthesisVoice(language: nil)
        if let o = own, o.language.hasPrefix(language) { return o }
        return voices.first
    }

    func setVoice(_ id: String) {
        objectWillChange.send()
        UserDefaults.standard.set(id, forKey: Prefs.listenVoicePrefix + language)
        restartIfPlaying()
    }

    // MARK: Controls

    /// Starts reading a bookmark, getting its text first when there is no saved copy yet.
    func listen(to b: Bookmark) {
        if bookmarkID == b.id { if !isPlaying { play() }; return }
        PageArchive.shared.loadArticle(b.id) { a in
            MainActor.assumeIsolated {
                guard let a = a, !a.text.isEmpty else {
                    Toast.show("No text to read aloud", symbol: "speaker.slash.fill")
                    return
                }
                self.start(b.id, title: a.title.isEmpty ? b.displayTitle : a.title, text: a.text)
            }
        }
    }

    func start(_ id: UUID, title: String, text: String) {
        halt()
        script = SpeechScript(title: title, text: text)
        guard !script.pieces.isEmpty else { return }
        let r = NLLanguageRecognizer()
        r.processString(String(text.prefix(2000)))
        language = r.dominantLanguage?.rawValue.split(separator: "-").first.map(String.init) ?? "en"
        bookmarkID = id
        self.title = title
        piece = 0
        position = 0
        play()
    }

    func toggle() { if isPlaying { pause() } else { play() } }

    /// Pausing stops the synthesizer and remembers the word; its own pause/continue can't change speed or voice.
    func pause() {
        halt()
        isPlaying = false
    }

    func play() {
        guard bookmarkID != nil, piece < script.pieces.count else { return }
        isPlaying = true
        speak()
    }

    func stop() {
        halt()
        isPlaying = false
        bookmarkID = nil
        progress = 0
    }

    func skip(_ delta: Int) { jump(to: piece + delta) }
    func seek(_ p: Double) { jump(to: script.piece(at: p)) }

    private func jump(to n: Int) {
        halt()
        piece = min(max(n, 0), max(script.pieces.count - 1, 0))
        position = 0
        progress = script.progress(piece: piece)
        if isPlaying { speak() }
    }

    private func restartIfPlaying() {
        guard isPlaying else { return }
        halt()
        speak()
    }

    private func halt() {
        utterance = nil // so the callbacks of the stopped utterance are ignored
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    private func speak() {
        let text = script.pieces[piece] as NSString
        utteranceStart = min(position, text.length)
        let u = AVSpeechUtterance(string: text.substring(from: utteranceStart))
        u.voice = voice
        u.rate = Listener.rate(for: speed)
        u.postUtteranceDelay = 0.15
        utterance = u
        progress = script.progress(piece: piece, character: utteranceStart)
        synthesizer.speak(u)
    }

    private func finished(_ u: ObjectIdentifier) {
        guard let current = utterance, ObjectIdentifier(current) == u else { return }
        position = 0
        piece += 1
        if piece < script.pieces.count { speak() } else { stop() }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard let current = self.utterance, ObjectIdentifier(current) == id else { return }
            self.position = self.utteranceStart + range.location
            self.progress = self.script.progress(piece: self.piece, character: self.position)
        }
    }
}
