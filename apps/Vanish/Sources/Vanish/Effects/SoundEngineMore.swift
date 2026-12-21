import Foundation

/// v1.1 synthesised sounds (generated at play time, no audio assets).
extension Synth {
    /// Gloopy low drip: falling tone, filtered noise and a few bubbly blips.
    static func melt(seconds: Double) -> [Float] {
        let n = count(seconds)
        var out = [Float](repeating: 0, count: n)
        var noise = Noise()
        var lp: Float = 0
        let a = coefficient(260)
        var phase = 0.0
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let freq = 140 * pow(50.0 / 140.0, t)
            phase += 2 * Double.pi * freq / sampleRate
            let env = Float(min(1, t * 5) * min(1, (1 - t) * 3))
            lp += a * (noise.next() - lp)
            out[i] = (Float(sin(phase)) * 0.4 + lp * 2.2) * env
        }
        for _ in 0..<7 {
            let start = Int(Double(n) * Double.random(in: 0.1...0.8))
            let f0 = Double.random(in: 180...420)
            let length = min(n - start, count(0.07))
            if length <= 0 { continue }
            var p = 0.0
            for j in 0..<length {
                let u = Double(j) / Double(length)
                p += 2 * Double.pi * f0 * (1 + u * 0.8) / sampleRate
                out[start + j] += Float(sin(p) * sin(Double.pi * u)) * 0.25
            }
        }
        return normalize(out, peak: 0.6)
    }

    /// Freezing crackle, then glass breaking.
    static func ice(seconds: Double) -> [Float] {
        let freezePart = seconds * 0.3
        let n = count(freezePart)
        var crackle = [Float](repeating: 0, count: n)
        var noise = Noise()
        var lp: Float = 0
        let a = coefficient(3000)
        var tick: Float = 0
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let x = noise.next()
            lp += a * (x - lp)
            if noise.next() > 0.996 {
                tick = noise.next()
            }
            tick *= 0.85
            crackle[i] = ((x - lp) * 0.15 + tick * 0.6) * Float(t)
        }
        return normalize(crackle + glass(seconds: max(0.3, seconds - freezePart)), peak: 0.6)
    }

    /// Party popper: a pop, then rustling paper.
    static func confetti(seconds: Double) -> [Float] {
        let n = count(seconds)
        var out = [Float](repeating: 0, count: n)
        var noise = Noise()
        var lp: Float = 0
        var lp2: Float = 0
        let a = coefficient(1800)
        let b = coefficient(4500)
        for i in 0..<n {
            let s = Double(i) / sampleRate
            let x = noise.next()
            lp += a * (x - lp)
            lp2 += b * (x - lp2)
            let pop = Float(exp(-s / 0.03)) * lp * 2.5
            let thump = Float(sin(2 * Double.pi * 120 * s) * exp(-s / 0.05)) * 0.6
            let rustleEnv = Float(min(1, s / 0.1) * exp(-s / (seconds * 0.35)))
            let grain: Float = noise.next() > 0.97 ? (lp2 - lp) * 1.5 : (lp2 - lp) * 0.2
            out[i] = pop + thump + grain * rustleEnv
        }
        return normalize(out, peak: 0.65)
    }

    /// Soft wobble then a bright pop.
    static func bubble(seconds: Double) -> [Float] {
        let n = count(seconds)
        var out = [Float](repeating: 0, count: n)
        let popAt = Int(Double(n) * 0.75 / 1.0)
        var phase = 0.0
        for i in 0..<min(popAt, n) {
            let t = Double(i) / Double(max(popAt, 1))
            let freq = 300 + 40 * sin(t * 18)
            phase += 2 * Double.pi * freq / sampleRate
            out[i] = Float(sin(phase) * 0.08 * sin(Double.pi * t))
        }
        var noise = Noise()
        let popLength = min(n - popAt, count(0.06))
        if popLength > 0 {
            var p = 0.0
            for j in 0..<popLength {
                let s = Double(j) / sampleRate
                let freq = 700 + 2400 * (s / 0.06)
                p += 2 * Double.pi * freq / sampleRate
                out[popAt + j] += Float(sin(p) * exp(-s / 0.015)) * 0.8 + noise.next() * Float(exp(-s / 0.004)) * 0.6
            }
        }
        return normalize(out, peak: 0.6)
    }

    /// Paper crinkle while folding, then a rising whoosh.
    static func paperPlane(seconds: Double) -> [Float] {
        let foldPart = seconds * 0.35
        let n = count(foldPart)
        var fold = [Float](repeating: 0, count: n)
        var noise = Noise()
        var lp: Float = 0
        let a = coefficient(2500)
        var burst: Float = 0
        for i in 0..<n {
            let x = noise.next()
            lp += a * (x - lp)
            if noise.next() > 0.998 {
                burst = 1
            }
            burst *= 0.9993
            fold[i] = (x - lp) * burst * 0.5
        }
        return normalize(fold + whoosh(seconds: max(0.3, seconds - foldPart), low: 400, high: 3600, grain: false), peak: 0.6)
    }

    /// Shimmering, rising chord.
    static func beam(seconds: Double) -> [Float] {
        let n = count(seconds)
        var out = [Float](repeating: 0, count: n)
        let partials: [Double] = [520, 780, 1040, 1560]
        var phases = [Double](repeating: 0, count: partials.count)
        var noise = Noise()
        var lp: Float = 0
        let a = coefficient(6000)
        for i in 0..<n {
            let t = Double(i) / Double(n)
            let rise = pow(2.0, t * 0.8)
            let env = min(1, t * 4) * min(1, (1 - t) * 2.5)
            let tremolo = 0.6 + 0.4 * sin(2 * Double.pi * 14 * Double(i) / sampleRate)
            var v = 0.0
            for k in 0..<partials.count {
                phases[k] += 2 * Double.pi * partials[k] * rise / sampleRate
                v += sin(phases[k]) / Double(k + 1)
            }
            let x = noise.next()
            lp += a * (x - lp)
            out[i] = Float(v * env * tremolo) * 0.5 + (x - lp) * Float(env) * 0.08
        }
        return normalize(out, peak: 0.5)
    }

    /// Gust of wind with leaf rustle.
    static func petals(seconds: Double) -> [Float] {
        let n = count(seconds)
        var out = whoosh(seconds: seconds, low: 200, high: 1400, grain: false)
        var noise = Noise()
        var lp: Float = 0
        let a = coefficient(3500)
        var rustle: Float = 0
        for i in 0..<min(n, out.count) {
            let t = Double(i) / Double(n)
            let x = noise.next()
            lp += a * (x - lp)
            if noise.next() > 0.993 {
                rustle = 0.7
            }
            rustle *= 0.996
            out[i] += (x - lp) * rustle * Float(sin(Double.pi * t)) * 0.5
        }
        return normalize(out, peak: 0.55)
    }
}
