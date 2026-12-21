import AVFoundation

/// Synthesised effect sounds (generated at runtime, no audio assets).
@MainActor
final class SoundEngine {
    static let shared = SoundEngine()

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private let format: AVAudioFormat?
    private var configured = false

    init() {
        format = AVAudioFormat(standardFormatWithSampleRate: Synth.sampleRate, channels: 1)
    }

    private func configure() -> Bool {
        guard let format = format else { return false }
        if !configured {
            for _ in 0..<4 {
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                players.append(player)
            }
            configured = true
        }
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                return false
            }
        }
        return true
    }

    func play(_ kind: EffectKind, duration: Double, volume: Double) {
        guard volume > 0.001, configure(), let format = format, !players.isEmpty else { return }
        let samples = Synth.samples(for: kind, duration: duration)
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for i in 0..<samples.count {
            channel[i] = samples[i]
        }
        let player = players[nextPlayer % players.count]
        nextPlayer += 1
        player.stop()
        player.volume = Float(min(max(volume, 0), 1))
        player.scheduleBuffer(buffer, completionHandler: nil)
        player.play()
    }
}

/// Tiny DSP toolkit: filtered noise, decaying sines and envelopes.
enum Synth {
    static let sampleRate: Double = 44100

    struct Noise {
        var state: UInt32 = 0x9E3779B9
        mutating func next() -> Float {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            return Float(state) / Float(UInt32.max) * 2 - 1
        }
    }

    static func count(_ seconds: Double) -> Int {
        return max(1, Int(seconds * sampleRate))
    }

    static func coefficient(_ cutoff: Double) -> Float {
        return Float(1 - exp(-2 * Double.pi * cutoff / sampleRate))
    }

    static func normalize(_ input: [Float], peak: Float = 0.8) -> [Float] {
        var maxValue: Float = 0
        for v in input {
            maxValue = max(maxValue, abs(v))
        }
        guard maxValue > 0 else { return input }
        let gain = peak / maxValue
        return input.map { $0 * gain }
    }

    static func samples(for kind: EffectKind, duration: Double) -> [Float] {
        switch kind {
        case .dust: return whoosh(seconds: duration * 1.1, low: 500, high: 5000, grain: true)
        case .shrink: return whoosh(seconds: max(0.25, duration * 0.6), low: 300, high: 2200, grain: false)
        case .genie: return whoosh(seconds: duration * 1.05, low: 250, high: 4200, grain: false)
        case .burn: return burn(seconds: max(0.6, duration * 1.4) + 0.6)
        case .shatter: return glass(seconds: max(0.5, duration * 1.1) + 0.3)
        case .smoke: return poof()
        case .blackHole: return blackHole(seconds: max(0.5, duration * 1.15))
        case .tvOff: return tvOff(seconds: max(0.35, duration * 0.8))
        case .melt: return melt(seconds: max(0.7, duration * 1.6))
        case .iceShatter: return ice(seconds: max(0.8, duration * 1.4) + 0.3)
        case .confetti: return confetti(seconds: max(1.2, duration * 1.6))
        case .bubble: return bubble(seconds: max(0.6, duration * 1.0))
        case .paperPlane: return paperPlane(seconds: max(0.8, duration * 1.5))
        case .beamUp: return beam(seconds: max(0.7, duration * 1.15))
        case .petals: return petals(seconds: max(0.9, duration * 1.5))
        }
    }

    static func whoosh(seconds: Double, low: Double, high: Double, grain: Bool) -> [Float] {
        let n = count(seconds)
        var out = [Float](repeating: 0, count: n)
        var noise = Noise()
        var lp: Float = 0
        var lp2: Float = 0
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let env = Float(pow(sin(Double.pi * t), 2))
            let cutoff = low + (high - low) * sin(Double.pi * t)
            let a = coefficient(cutoff)
            let x = noise.next()
            lp += a * (x - lp)
            lp2 += a * (lp - lp2)
            var v = lp2 * env
            if grain && noise.next() > 0.995 {
                v += noise.next() * 0.25 * env
            }
            out[i] = v
        }
        return normalize(out, peak: 0.6)
    }

    static func burn(seconds: Double) -> [Float] {
        let n = count(seconds)
        var out = [Float](repeating: 0, count: n)
        var noise = Noise()
        var lp: Float = 0
        let a = coefficient(500)
        var crackle: Float = 0
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let env = Float(min(1, t * 8) * min(1, (1 - t) * 3))
            let x = noise.next()
            lp += a * (x - lp)
            if noise.next() > 0.9975 {
                crackle = noise.next() * 0.9
            }
            crackle *= 0.93
            let hp = x - lp
            out[i] = (lp * 0.9 + crackle * hp * 1.4) * env
        }
        return normalize(out, peak: 0.65)
    }

    static func glass(seconds: Double) -> [Float] {
        let n = count(seconds)
        var out = [Float](repeating: 0, count: n)
        var noise = Noise()
        var lp: Float = 0
        let a = coefficient(2000)
        let transient = count(0.03)
        for i in 0..<min(transient, n) {
            let x = noise.next()
            lp += a * (x - lp)
            let env = Float(1 - Double(i) / Double(transient))
            out[i] += (x - lp) * env
        }
        for _ in 0..<14 {
            let start = Int(Double(n) * Double.random(in: 0.02...0.6))
            let freq = Double.random(in: 2400...6200)
            let decay = Double.random(in: 0.05...0.18)
            let amp = Float.random(in: 0.12...0.3)
            let length = min(n - start, count(decay * 4))
            if length <= 0 { continue }
            for j in 0..<length {
                let t = Double(j) / sampleRate
                let v = sin(2 * Double.pi * freq * t) + 0.5 * sin(2 * Double.pi * freq * 1.51 * t)
                out[start + j] += Float(v * exp(-t / decay)) * amp
            }
        }
        return normalize(out, peak: 0.6)
    }

    static func poof() -> [Float] {
        let n = count(0.45)
        var out = [Float](repeating: 0, count: n)
        var noise = Noise()
        var lp: Float = 0
        let a = coefficient(900)
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let env = Float(min(1, t / 0.005) * exp(-t / 0.11))
            let x = noise.next()
            lp += a * (x - lp)
            let thump = Float(sin(2 * Double.pi * 85 * t) * exp(-t / 0.07))
            out[i] = lp * env * 1.6 + thump * 0.7
        }
        return normalize(out, peak: 0.7)
    }

    static func blackHole(seconds: Double) -> [Float] {
        let n = count(seconds)
        var out = [Float](repeating: 0, count: n)
        var noise = Noise()
        var lp: Float = 0
        let a = coefficient(300)
        var phase = 0.0
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let freq = 220 * pow(40.0 / 220.0, t)
            phase += 2 * Double.pi * freq / sampleRate
            let env = Float(min(1, t * 6) * min(1, (1 - t) * 4))
            lp += a * (noise.next() - lp)
            out[i] = (Float(sin(phase)) * 0.7 + lp * 1.5) * env
        }
        return normalize(out, peak: 0.6)
    }

    static func tvOff(seconds: Double) -> [Float] {
        let n = count(seconds)
        var out = [Float](repeating: 0, count: n)
        var noise = Noise()
        var phase = 0.0
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let secondsIn = Double(i) / sampleRate
            let freq = 1400 * pow(160.0 / 1400.0, t)
            phase += 2 * Double.pi * freq / sampleRate
            let blip = Float(sin(phase)) * Float(exp(-t * 3)) * 0.35
            let staticBurst = secondsIn < 0.06 ? noise.next() * Float(1 - secondsIn / 0.06) * 0.6 : 0
            out[i] = blip + staticBurst
        }
        return normalize(out, peak: 0.55)
    }
}
