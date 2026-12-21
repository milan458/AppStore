import AppKit
import QuartzCore

/// Inputs for one effect run. All geometry is in the overlay canvas, which is
/// geometry-flipped (origin top-left, +y down) to match AX and CGImage coordinates.
struct EffectContext {
    let canvas: CALayer
    let image: CGImage
    let rect: CGRect
    let duration: Double
    let target: CGPoint
    let scale: CGFloat
    let bounds: CGRect
    let now: CFTimeInterval
}

enum RenderStyle {
    case effect(EffectKind)
    case gentleFade
}

/// Builds Core Animation layer trees for each effect. Returns how long the
/// overlay must stay alive (seconds) for the effect to finish.
enum EffectRenderer {
    static func run(_ style: RenderStyle, _ c: EffectContext) -> Double {
        switch style {
        case .gentleFade:
            return fade(c)
        case .effect(let kind):
            switch kind {
            case .dust: return dust(c)
            case .shrink: return shrink(c)
            case .genie: return genie(c)
            case .burn: return burn(c)
            case .shatter: return shatter(c)
            case .smoke: return smoke(c)
            case .blackHole: return blackHole(c)
            case .tvOff: return tvOff(c)
            case .melt: return meltCA(c)
            case .iceShatter: return iceShatter(c)
            case .confetti: return confetti(c)
            case .bubble: return bubble(c)
            case .paperPlane: return paperPlane(c)
            case .beamUp: return beamUp(c)
            case .petals: return petals(c)
            }
        }
    }

    // MARK: - Helpers

    static func rand(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        if a >= b { return a }
        return CGFloat.random(in: a...b)
    }

    static func randD(_ a: Double, _ b: Double) -> Double {
        if a >= b { return a }
        return Double.random(in: a...b)
    }

    static func smooth(_ x: CGFloat) -> CGFloat {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        return a + (b - a) * t
    }

    static func basic(_ keyPath: String, from: Any?, to: Any?, begin: CFTimeInterval, duration: CFTimeInterval,
                      timing: CAMediaTimingFunctionName = .easeIn) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: keyPath)
        a.fromValue = from
        a.toValue = to
        a.beginTime = begin
        a.duration = max(duration, 0.01)
        a.fillMode = .both
        a.isRemovedOnCompletion = false
        a.timingFunction = CAMediaTimingFunction(name: timing)
        return a
    }

    static func keyframes(_ keyPath: String, values: [Any], times: [NSNumber]? = nil,
                          begin: CFTimeInterval = 0, duration: CFTimeInterval,
                          timing: CAMediaTimingFunctionName? = nil) -> CAKeyframeAnimation {
        let a = CAKeyframeAnimation(keyPath: keyPath)
        a.values = values
        a.keyTimes = times
        a.beginTime = begin
        a.duration = max(duration, 0.01)
        a.fillMode = .both
        a.isRemovedOnCompletion = false
        if let timing = timing {
            a.timingFunction = CAMediaTimingFunction(name: timing)
        }
        return a
    }

    static func group(_ animations: [CAAnimation], begin: CFTimeInterval, duration: CFTimeInterval) -> CAAnimationGroup {
        let g = CAAnimationGroup()
        g.animations = animations
        g.beginTime = begin
        g.duration = max(duration, 0.01)
        g.fillMode = .both
        g.isRemovedOnCompletion = false
        return g
    }

    static func point(_ p: CGPoint) -> NSValue {
        return NSValue(point: p)
    }

    /// A layer showing the whole window snapshot at its on-screen rect.
    static func imageLayer(_ c: EffectContext) -> CALayer {
        let layer = CALayer()
        layer.frame = c.rect
        layer.contents = c.image
        layer.contentsGravity = .resize
        c.canvas.addSublayer(layer)
        return layer
    }

    /// Crops the part of the snapshot under `sub` (canvas coordinates).
    static func crop(_ c: EffectContext, _ sub: CGRect) -> CGImage? {
        let sx = CGFloat(c.image.width) / max(c.rect.width, 1)
        let sy = CGFloat(c.image.height) / max(c.rect.height, 1)
        let pixel = CGRect(x: (sub.minX - c.rect.minX) * sx,
                           y: (sub.minY - c.rect.minY) * sy,
                           width: sub.width * sx,
                           height: sub.height * sy).integral
        let bounded = pixel.intersection(CGRect(x: 0, y: 0, width: c.image.width, height: c.image.height))
        if bounded.isNull || bounded.width < 1 || bounded.height < 1 {
            return nil
        }
        return c.image.cropping(to: bounded)
    }

    static func emitterCell(image: CGImage, color: CGColor, birthRate: Float, lifetime: Float,
                            velocity: CGFloat, scale: CGFloat) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = image
        cell.color = color
        cell.birthRate = birthRate
        cell.lifetime = lifetime
        cell.velocity = velocity
        cell.scale = scale
        return cell
    }

    // MARK: - Gentle fade (Reduce Motion)

    static func fade(_ c: EffectContext) -> Double {
        let layer = imageLayer(c)
        let d = min(0.3, c.duration * 0.4)
        layer.add(basic("opacity", from: 1, to: 0, begin: c.now, duration: d, timing: .easeOut), forKey: "fade")
        return d + 0.05
    }

    // MARK: - Shrink & fade

    static func shrink(_ c: EffectContext) -> Double {
        let layer = imageLayer(c)
        let d = max(0.25, c.duration * 0.6)
        let scale = basic("transform.scale", from: 1, to: 0.82, begin: 0, duration: d, timing: .easeIn)
        let opacity = basic("opacity", from: 1, to: 0, begin: 0, duration: d, timing: .easeIn)
        let drop = basic("position", from: point(layer.position),
                         to: point(CGPoint(x: layer.position.x, y: layer.position.y + 14)),
                         begin: 0, duration: d, timing: .easeIn)
        layer.add(group([scale, opacity, drop], begin: c.now, duration: d), forKey: "shrink")
        return d + 0.05
    }

    // MARK: - Disintegrate (dust)

    static func dust(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = c.duration
        let area = max(r.width * r.height, 1)
        let tile = max(6, (area / 1800).squareRoot().rounded(.up))
        let cols = Int((r.width / tile).rounded(.up))
        let rows = Int((r.height / tile).rounded(.up))
        let sweep = d * 0.55
        let life = d * 0.6
        var longest = 0.0
        for row in 0..<rows {
            for col in 0..<cols {
                let cell = CGRect(x: r.minX + CGFloat(col) * tile, y: r.minY + CGFloat(row) * tile,
                                  width: tile, height: tile).intersection(r)
                if cell.isNull || cell.width < 1 || cell.height < 1 { continue }
                guard let piece = crop(c, cell) else { continue }
                let layer = CALayer()
                layer.frame = cell
                layer.contents = piece
                c.canvas.addSublayer(layer)

                let nx = Double((cell.midX - r.minX) / max(r.width, 1))
                let ny = Double((cell.midY - r.minY) / max(r.height, 1))
                let delay = nx * sweep * 0.85 + ny * sweep * 0.15 + randD(0, d * 0.18)
                let p0 = CGPoint(x: cell.midX, y: cell.midY)
                let dx = rand(40, 170)
                let dy = rand(-150, -25)
                let p1 = CGPoint(x: p0.x + dx * 0.35 + rand(-18, 18), y: p0.y + dy * 0.3 + rand(-10, 10))
                let p2 = CGPoint(x: p0.x + dx, y: p0.y + dy)
                let move = keyframes("position", values: [point(p0), point(p1), point(p2)], duration: life, timing: .easeOut)
                let fadeOut = keyframes("opacity", values: [1, 0.85, 0], times: [0, 0.35, 1], duration: life)
                let shrinkDown = keyframes("transform.scale", values: [1, 0.55, 0.15], times: [0, 0.4, 1], duration: life)
                let spin = basic("transform.rotation.z", from: 0, to: rand(-2, 2), begin: 0, duration: life, timing: .linear)
                layer.add(group([move, fadeOut, shrinkDown, spin], begin: c.now + delay, duration: life), forKey: "dust")
                longest = max(longest, delay + life)
            }
        }

        // Fine specks along the sweep front.
        let emitter = CAEmitterLayer()
        emitter.frame = c.bounds
        emitter.emitterShape = .line
        emitter.emitterSize = CGSize(width: 1, height: r.height)
        emitter.emitterPosition = CGPoint(x: r.minX, y: r.midY)
        emitter.beginTime = CACurrentMediaTime()
        let speck = emitterCell(image: ParticleImages.softDot,
                                color: CGColor(red: 0.55, green: 0.5, blue: 0.45, alpha: 0.7),
                                birthRate: Float(max(60, r.height * 1.2)), lifetime: Float(life),
                                velocity: 60, scale: 0.05)
        speck.velocityRange = 40
        speck.emissionLongitude = -.pi / 6
        speck.emissionRange = .pi / 3
        speck.scaleRange = 0.03
        speck.alphaSpeed = -1.2
        speck.yAcceleration = -30
        emitter.emitterCells = [speck]
        c.canvas.addSublayer(emitter)
        emitter.add(basic("emitterPosition", from: point(CGPoint(x: r.minX, y: r.midY)),
                          to: point(CGPoint(x: r.maxX, y: r.midY)),
                          begin: c.now, duration: sweep, timing: .linear), forKey: "sweep")
        mainAfter(sweep + d * 0.1) {
            emitter.birthRate = 0
        }
        return max(longest, sweep + Double(life)) + 0.05
    }

    // MARK: - Genie

    static func genie(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.4, c.duration * 1.05)
        let target = c.target
        let n = min(64, max(24, Int(r.height / 12)))
        let stripH = r.height / CGFloat(n)
        let k = 18
        let targetWidth = max(20, min(64, r.width * 0.06))

        // Boundary geometry for every keyframe: y, width, centerX for each of n+1 boundaries.
        var ys = [[CGFloat]](repeating: [CGFloat](repeating: 0, count: n + 1), count: k)
        var ws = ys
        var xs = ys
        for f in 0..<k {
            let u = CGFloat(f) / CGFloat(k - 1)
            let squeeze = smooth(u / 0.45)
            let slide = smooth((u - 0.3) / 0.7)
            for i in 0...n {
                let v = CGFloat(i) / CGFloat(n)
                let q = min(1, squeeze * v * 0.55 + slide)
                let y0 = r.minY + v * r.height
                ys[f][i] = y0 + (target.y - y0) * q
                let bend = smooth(q * 1.6)
                ws[f][i] = lerp(r.width, targetWidth, bend)
                xs[f][i] = lerp(r.midX, target.x, bend)
            }
        }

        var times: [NSNumber] = []
        for f in 0..<k {
            times.append(NSNumber(value: Double(f) / Double(k - 1)))
        }

        for i in 0..<n {
            let strip = CGRect(x: r.minX, y: r.minY + CGFloat(i) * stripH, width: r.width, height: stripH + 0.5)
            guard let piece = crop(c, strip) else { continue }
            let layer = CALayer()
            layer.frame = strip
            layer.contents = piece
            c.canvas.addSublayer(layer)
            var positions: [Any] = []
            var sxs: [Any] = []
            var sys: [Any] = []
            for f in 0..<k {
                let top = ys[f][i]
                let bottom = ys[f][i + 1]
                let height = max(0.3, bottom - top + 0.5)
                let width = (ws[f][i] + ws[f][i + 1]) / 2
                let cx = (xs[f][i] + xs[f][i + 1]) / 2
                positions.append(point(CGPoint(x: cx, y: (top + bottom) / 2)))
                sxs.append(NSNumber(value: Double(width / max(r.width, 1))))
                sys.append(NSNumber(value: Double(height / max(stripH, 0.5))))
            }
            let move = keyframes("position", values: positions, times: times, duration: d)
            let sx = keyframes("transform.scale.x", values: sxs, times: times, duration: d)
            let sy = keyframes("transform.scale.y", values: sys, times: times, duration: d)
            let fadeOut = keyframes("opacity", values: [1, 1, 0], times: [0, 0.86, 1], duration: d)
            let g = group([move, sx, sy, fadeOut], begin: c.now, duration: d)
            g.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(g, forKey: "genie")
        }
        return d + 0.05
    }

    // MARK: - Burn

    static func burn(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.6, c.duration * 1.4)
        let burnTime = d * 0.85
        let w = r.width
        let h = r.height
        let amp: CGFloat = 12
        let image = imageLayer(c)

        // Mask: visible area is everything above a jagged edge that climbs up the window.
        let maskHeight = h + amp * 2 + 40
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -10, y: 0))
        path.addLine(to: CGPoint(x: w + 10, y: 0))
        path.addLine(to: CGPoint(x: w + 10, y: maskHeight - amp))
        var x = w + 10
        while x > -10 {
            x -= rand(10, 26)
            path.addLine(to: CGPoint(x: max(x, -10), y: maskHeight - amp + rand(-amp, amp)))
        }
        path.closeSubpath()
        let mask = CAShapeLayer()
        mask.path = path
        mask.fillColor = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
        mask.bounds = CGRect(x: 0, y: 0, width: w, height: maskHeight)
        mask.anchorPoint = CGPoint(x: 0, y: 0)
        mask.contentsScale = c.scale
        let startY = h + 2 * amp - maskHeight
        let endY = -maskHeight
        mask.position = CGPoint(x: 0, y: startY)
        image.mask = mask
        mask.add(basic("position", from: point(CGPoint(x: 0, y: startY)), to: point(CGPoint(x: 0, y: endY)),
                       begin: c.now, duration: burnTime, timing: .easeInEaseOut), forKey: "burn")

        // Charred band inside the image, riding just above the edge.
        let char = CAGradientLayer()
        char.colors = [CGColor(red: 0.1, green: 0.05, blue: 0, alpha: 0),
                       CGColor(red: 0.12, green: 0.06, blue: 0.02, alpha: 0.85),
                       CGColor(red: 0.1, green: 0.05, blue: 0, alpha: 0)]
        char.startPoint = CGPoint(x: 0.5, y: 0)
        char.endPoint = CGPoint(x: 0.5, y: 1)
        char.bounds = CGRect(x: 0, y: 0, width: w + 20, height: 46)
        image.addSublayer(char)
        let charStart = CGPoint(x: w / 2, y: h + amp)
        let charEnd = CGPoint(x: w / 2, y: -amp - 46)
        char.position = charStart
        char.add(basic("position", from: point(charStart), to: point(charEnd), begin: c.now, duration: burnTime,
                       timing: .easeInEaseOut), forKey: "char")

        // Glowing band on the canvas at the edge.
        let glow = CAGradientLayer()
        glow.colors = [CGColor(red: 1, green: 0.4, blue: 0, alpha: 0),
                       CGColor(red: 1, green: 0.45, blue: 0.05, alpha: 0.85),
                       CGColor(red: 1, green: 0.85, blue: 0.35, alpha: 0.95),
                       CGColor(red: 1, green: 0.45, blue: 0.05, alpha: 0.85),
                       CGColor(red: 1, green: 0.4, blue: 0, alpha: 0)]
        glow.startPoint = CGPoint(x: 0.5, y: 0)
        glow.endPoint = CGPoint(x: 0.5, y: 1)
        glow.bounds = CGRect(x: 0, y: 0, width: w, height: 22)
        let glowStart = CGPoint(x: r.midX, y: r.maxY + amp)
        let glowEnd = CGPoint(x: r.midX, y: r.minY - amp)
        glow.position = glowStart
        c.canvas.addSublayer(glow)
        glow.add(group([basic("position", from: point(glowStart), to: point(glowEnd), begin: 0, duration: burnTime,
                              timing: .easeInEaseOut),
                        keyframes("opacity", values: [0, 1, 1, 0], times: [0, 0.08, 0.9, 1], duration: burnTime)],
                       begin: c.now, duration: burnTime), forKey: "glow")

        // Flames, sparks and smoke following the edge.
        let fire = CAEmitterLayer()
        fire.frame = c.bounds
        fire.emitterShape = .line
        fire.emitterSize = CGSize(width: w, height: 1)
        fire.emitterPosition = glowStart
        fire.renderMode = .additive
        fire.beginTime = CACurrentMediaTime()
        let flame = emitterCell(image: ParticleImages.softDot,
                                color: CGColor(red: 1, green: 0.5, blue: 0.12, alpha: 0.75),
                                birthRate: Float(max(80, w * 0.6)), lifetime: 0.55,
                                velocity: 60, scale: 0.42)
        flame.lifetimeRange = 0.25
        flame.velocityRange = 40
        flame.emissionLongitude = -.pi / 2
        flame.emissionRange = .pi / 7
        flame.scaleRange = 0.18
        flame.scaleSpeed = -0.5
        flame.alphaSpeed = -1.3
        flame.yAcceleration = -90
        flame.greenRange = 0.15
        let spark = emitterCell(image: ParticleImages.softDot,
                                color: CGColor(red: 1, green: 0.85, blue: 0.4, alpha: 1),
                                birthRate: Float(max(20, w * 0.08)), lifetime: 1.2,
                                velocity: 130, scale: 0.07)
        spark.lifetimeRange = 0.5
        spark.velocityRange = 70
        spark.emissionLongitude = -.pi / 2
        spark.emissionRange = .pi / 3
        spark.alphaSpeed = -0.8
        spark.yAcceleration = 60
        fire.emitterCells = [flame, spark]

        let smoke = CAEmitterLayer()
        smoke.frame = c.bounds
        smoke.emitterShape = .line
        smoke.emitterSize = CGSize(width: w, height: 1)
        smoke.emitterPosition = glowStart
        smoke.beginTime = CACurrentMediaTime()
        let puff = emitterCell(image: ParticleImages.cloud,
                               color: CGColor(red: 0.25, green: 0.24, blue: 0.23, alpha: 0.28),
                               birthRate: Float(max(8, w * 0.04)), lifetime: 1.6,
                               velocity: 45, scale: 0.45)
        puff.velocityRange = 20
        puff.emissionLongitude = -.pi / 2
        puff.emissionRange = .pi / 5
        puff.scaleSpeed = 0.5
        puff.alphaSpeed = -0.18
        puff.spinRange = 1
        smoke.emitterCells = [puff]

        c.canvas.addSublayer(smoke)
        c.canvas.addSublayer(fire)
        for emitter in [fire, smoke] {
            emitter.add(basic("emitterPosition", from: point(glowStart), to: point(glowEnd), begin: c.now,
                              duration: burnTime, timing: .easeInEaseOut), forKey: "follow")
        }
        mainAfter(burnTime) {
            fire.birthRate = 0
            smoke.birthRate = 0
        }
        return burnTime + 1.7
    }

    // MARK: - Shatter

    static func shatter(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.5, c.duration * 1.1)
        let cols = min(8, max(3, Int(r.width / 120)))
        let rows = min(8, max(3, Int(r.height / 120)))
        let cw = r.width / CGFloat(cols)
        let ch = r.height / CGFloat(rows)

        var grid: [[CGPoint]] = []
        for row in 0...rows {
            var line: [CGPoint] = []
            for col in 0...cols {
                var p = CGPoint(x: r.minX + CGFloat(col) * cw, y: r.minY + CGFloat(row) * ch)
                if row > 0 && row < rows { p.y += rand(-ch * 0.35, ch * 0.35) }
                if col > 0 && col < cols { p.x += rand(-cw * 0.35, cw * 0.35) }
                line.append(p)
            }
            grid.append(line)
        }

        var triangles: [[CGPoint]] = []
        for row in 0..<rows {
            for col in 0..<cols {
                let a = grid[row][col]
                let b = grid[row][col + 1]
                let cc = grid[row + 1][col + 1]
                let dd = grid[row + 1][col]
                if (row + col) % 2 == 0 {
                    triangles.append([a, b, cc])
                    triangles.append([a, cc, dd])
                } else {
                    triangles.append([a, b, dd])
                    triangles.append([b, cc, dd])
                }
            }
        }

        let impact = CGPoint(x: r.midX + rand(-r.width * 0.1, r.width * 0.1), y: r.minY + r.height * 0.4)
        let maxDist = max(hypot(r.width, r.height) / 2, 1)
        let gravity: CGFloat = 2400
        let life = d * 0.8
        let crackTime = d * 0.16
        var longest = 0.0
        let cracks = CGMutablePath()

        for tri in triangles {
            let minX = min(tri[0].x, tri[1].x, tri[2].x)
            let maxX = max(tri[0].x, tri[1].x, tri[2].x)
            let minY = min(tri[0].y, tri[1].y, tri[2].y)
            let maxY = max(tri[0].y, tri[1].y, tri[2].y)
            let box = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).integral.intersection(r)
            if box.isNull || box.width < 2 || box.height < 2 { continue }
            guard let piece = crop(c, box) else { continue }
            let layer = CALayer()
            layer.frame = box
            layer.contents = piece
            let shape = CGMutablePath()
            shape.move(to: CGPoint(x: tri[0].x - box.minX, y: tri[0].y - box.minY))
            shape.addLine(to: CGPoint(x: tri[1].x - box.minX, y: tri[1].y - box.minY))
            shape.addLine(to: CGPoint(x: tri[2].x - box.minX, y: tri[2].y - box.minY))
            shape.closeSubpath()
            let mask = CAShapeLayer()
            mask.frame = CGRect(origin: .zero, size: box.size)
            mask.path = shape
            mask.fillColor = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
            mask.contentsScale = c.scale
            layer.mask = mask
            c.canvas.addSublayer(layer)

            cracks.move(to: tri[0])
            cracks.addLine(to: tri[1])
            cracks.addLine(to: tri[2])
            cracks.closeSubpath()

            let centroid = CGPoint(x: (tri[0].x + tri[1].x + tri[2].x) / 3, y: (tri[0].y + tri[1].y + tri[2].y) / 3)
            let dx = centroid.x - impact.x
            let dy = centroid.y - impact.y
            let dist = max(hypot(dx, dy), 1)
            let ux = dx / dist
            let uy = dy / dist
            let delay = crackTime + Double(dist / maxDist) * d * 0.12 + randD(0, d * 0.05)
            let vx = ux * rand(60, 240)
            let vy = uy * rand(40, 160) - rand(120, 260)
            let start = CGPoint(x: box.midX, y: box.midY)
            var positions: [Any] = []
            let steps = 10
            for s in 0..<steps {
                let t = CGFloat(life) * CGFloat(s) / CGFloat(steps - 1)
                positions.append(point(CGPoint(x: start.x + vx * t, y: start.y + vy * t + 0.5 * gravity * t * t)))
            }
            let fall = keyframes("position", values: positions, duration: life)
            let spin = basic("transform.rotation.z", from: 0, to: rand(-3, 3), begin: 0, duration: life, timing: .linear)
            let shrinkDown = basic("transform.scale", from: 1, to: rand(0.6, 0.9), begin: 0, duration: life, timing: .linear)
            let fadeOut = keyframes("opacity", values: [1, 1, 0], times: [0, 0.55, 1], duration: life)
            layer.add(group([fall, spin, shrinkDown, fadeOut], begin: c.now + delay, duration: life), forKey: "shatter")
            longest = max(longest, delay + life)
        }

        let crackLayer = CAShapeLayer()
        crackLayer.frame = c.bounds
        crackLayer.path = cracks
        crackLayer.fillColor = nil
        crackLayer.strokeColor = CGColor(red: 1, green: 1, blue: 1, alpha: 0.9)
        crackLayer.lineWidth = 1.2
        crackLayer.contentsScale = c.scale
        crackLayer.opacity = 0
        c.canvas.addSublayer(crackLayer)
        crackLayer.add(keyframes("opacity", values: [0, 1, 1, 0], times: [0, 0.25, 0.75, 1],
                                 begin: c.now, duration: crackTime + d * 0.08), forKey: "crack")
        return longest + 0.05
    }

    // MARK: - Puff of smoke

    static func smoke(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.4, c.duration)
        let layer = imageLayer(c)
        let collapse = d * 0.28
        layer.add(group([basic("transform.scale", from: 1, to: 0.2, begin: 0, duration: collapse, timing: .easeIn),
                         basic("opacity", from: 1, to: 0, begin: 0, duration: collapse, timing: .easeIn)],
                        begin: c.now, duration: collapse), forKey: "collapse")

        let emitter = CAEmitterLayer()
        emitter.frame = c.bounds
        emitter.emitterShape = .rectangle
        emitter.emitterMode = .volume
        emitter.emitterPosition = CGPoint(x: r.midX, y: r.midY)
        emitter.emitterSize = CGSize(width: r.width * 0.45, height: r.height * 0.45)
        emitter.beginTime = CACurrentMediaTime()
        let base = max(0.6, min(r.width, r.height) / 3.2 / 128)
        let white = emitterCell(image: ParticleImages.cloud,
                                color: CGColor(red: 0.96, green: 0.96, blue: 0.98, alpha: 0.95),
                                birthRate: 260, lifetime: Float(d * 0.9),
                                velocity: max(80, min(r.width, r.height) * 0.35), scale: base)
        white.lifetimeRange = Float(d * 0.25)
        white.velocityRange = 70
        white.emissionRange = .pi * 2
        white.scaleRange = base * 0.4
        white.scaleSpeed = base * 1.1
        white.alphaSpeed = Float(-1.0 / (d * 0.9))
        white.spinRange = 2.5
        let gray = emitterCell(image: ParticleImages.cloud,
                               color: CGColor(red: 0.72, green: 0.72, blue: 0.76, alpha: 0.8),
                               birthRate: 120, lifetime: Float(d * 0.8),
                               velocity: max(60, min(r.width, r.height) * 0.25), scale: base * 0.8)
        gray.velocityRange = 50
        gray.emissionRange = .pi * 2
        gray.scaleSpeed = base
        gray.alphaSpeed = Float(-1.1 / (d * 0.8))
        gray.spinRange = 2
        emitter.emitterCells = [gray, white]
        c.canvas.addSublayer(emitter)
        mainAfter(0.13) {
            emitter.birthRate = 0
        }
        return collapse + d * 1.2
    }

    // MARK: - Black hole

    static func blackHole(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.5, c.duration * 1.15)
        let center = CGPoint(x: r.midX, y: r.midY)
        let area = max(r.width * r.height, 1)
        let tile = max(10, (area / 700).squareRoot().rounded(.up))
        let cols = Int((r.width / tile).rounded(.up))
        let rows = Int((r.height / tile).rounded(.up))
        let maxR = max(hypot(r.width, r.height) / 2, 1)
        let life = d * 0.62
        let steps = 12

        let holeSize = max(60, min(r.width, r.height) * 0.45)
        let hole = CALayer()
        hole.bounds = CGRect(x: 0, y: 0, width: holeSize, height: holeSize)
        hole.position = center
        hole.contents = ParticleImages.blackHole

        var longest = 0.0
        for row in 0..<rows {
            for col in 0..<cols {
                let cell = CGRect(x: r.minX + CGFloat(col) * tile, y: r.minY + CGFloat(row) * tile,
                                  width: tile, height: tile).intersection(r)
                if cell.isNull || cell.width < 1 || cell.height < 1 { continue }
                guard let piece = crop(c, cell) else { continue }
                let layer = CALayer()
                layer.frame = cell
                layer.contents = piece
                c.canvas.addSublayer(layer)
                let dx = cell.midX - center.x
                let dy = cell.midY - center.y
                let r0 = hypot(dx, dy)
                let theta0 = atan2(dy, dx)
                let delay = Double(r0 / maxR) * d * 0.3 + randD(0, d * 0.06)
                var positions: [Any] = []
                for s in 0..<steps {
                    let t = CGFloat(s) / CGFloat(steps - 1)
                    let radius = r0 * pow(1 - t, 1.6)
                    let theta = theta0 + t * t * 3.6
                    positions.append(point(CGPoint(x: center.x + radius * cos(theta), y: center.y + radius * sin(theta))))
                }
                let spiral = keyframes("position", values: positions, duration: life, timing: .easeIn)
                let squash = basic("transform.scale", from: 1, to: 0.08, begin: 0, duration: life, timing: .easeIn)
                let twist = basic("transform.rotation.z", from: 0, to: 3.6, begin: 0, duration: life, timing: .easeIn)
                let fadeOut = keyframes("opacity", values: [1, 1, 0], times: [0, 0.75, 1], duration: life)
                layer.add(group([spiral, squash, twist, fadeOut], begin: c.now + delay, duration: life), forKey: "hole")
                longest = max(longest, delay + life)
            }
        }
        c.canvas.addSublayer(hole)
        let total = longest + 0.15
        hole.add(group([keyframes("transform.scale", values: [0.01, 1, 1.1, 0.01], times: [0, 0.2, 0.8, 1], duration: total),
                        basic("transform.rotation.z", from: 0, to: -6, begin: 0, duration: total, timing: .linear),
                        keyframes("opacity", values: [0, 1, 1, 0], times: [0, 0.15, 0.85, 1], duration: total)],
                       begin: c.now, duration: total), forKey: "hole")
        return total + 0.05
    }

    // MARK: - Power off (CRT)

    static func tvOff(_ c: EffectContext) -> Double {
        let d = max(0.35, c.duration * 0.8)
        let layer = imageLayer(c)
        let flash = CALayer()
        flash.frame = layer.bounds
        flash.backgroundColor = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        flash.opacity = 0
        layer.addSublayer(flash)
        let times: [NSNumber] = [0, 0.42, 0.78, 1]
        let sy = keyframes("transform.scale.y", values: [1, 0.012, 0.012, 0.012], times: times, duration: d)
        sy.timingFunctions = [CAMediaTimingFunction(name: .easeIn), CAMediaTimingFunction(name: .linear),
                              CAMediaTimingFunction(name: .linear)]
        let sx = keyframes("transform.scale.x", values: [1, 1, 0.004, 0.004], times: times, duration: d)
        sx.timingFunctions = [CAMediaTimingFunction(name: .linear), CAMediaTimingFunction(name: .easeIn),
                              CAMediaTimingFunction(name: .linear)]
        let fadeOut = keyframes("opacity", values: [1, 1, 1, 0], times: times, duration: d)
        layer.add(group([sy, sx, fadeOut], begin: c.now, duration: d), forKey: "tv")
        flash.add(keyframes("opacity", values: [0, 0.85, 1, 1], times: times, begin: c.now, duration: d), forKey: "flash")
        return d + 0.05
    }
}
