import AppKit
import QuartzCore

/// v1.1 Core Animation effects. Same conventions as `EffectRenderer`: the canvas is
/// geometry-flipped (origin top-left, +y down) and every function returns how long the
/// overlay must stay alive.
extension EffectRenderer {

    // MARK: - Shared helpers

    /// Crops the part of `image` (which covers `full`) under `sub`.
    static func cropImage(_ image: CGImage, covering full: CGRect, _ sub: CGRect) -> CGImage? {
        let sx = CGFloat(image.width) / max(full.width, 1)
        let sy = CGFloat(image.height) / max(full.height, 1)
        let pixel = CGRect(x: (sub.minX - full.minX) * sx,
                           y: (sub.minY - full.minY) * sy,
                           width: sub.width * sx,
                           height: sub.height * sy).integral
        let bounded = pixel.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if bounded.isNull || bounded.width < 1 || bounded.height < 1 {
            return nil
        }
        return image.cropping(to: bounded)
    }

    static func rectValue(_ r: CGRect) -> NSValue {
        return NSValue(rect: r)
    }

    static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        return CGColor(red: r, green: g, blue: b, alpha: a)
    }

    /// Turns an emitter (created with birthRate 0) on for `length` seconds after `delay`,
    /// without implicit animations (birthRate is animatable).
    static func burst(_ emitter: CAEmitterLayer, after delay: Double, length: Double) {
        mainAfter(delay) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            emitter.beginTime = CACurrentMediaTime()
            emitter.birthRate = 1
            CATransaction.commit()
            stopEmitting(emitter, after: length)
        }
    }

    static func stopEmitting(_ emitter: CAEmitterLayer, after delay: Double) {
        mainAfter(delay) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            emitter.birthRate = 0
            CATransaction.commit()
        }
    }

    // MARK: - Melt (Core Animation fallback; the GPU version is in MetalRenderer)

    static func meltCA(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.7, c.duration * 1.6)
        let n = min(90, max(24, Int(r.width / 10)))
        let stripW = r.width / CGFloat(n)
        let phase = rand(0, 100)
        var longest = 0.0
        for i in 0..<n {
            let strip = CGRect(x: r.minX + CGFloat(i) * stripW, y: r.minY, width: stripW + 0.6, height: r.height)
            guard let piece = crop(c, strip) else { continue }
            let layer = CALayer()
            layer.contents = piece
            layer.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer.bounds = CGRect(origin: .zero, size: strip.size)
            layer.position = CGPoint(x: strip.midX, y: strip.minY)
            c.canvas.addSublayer(layer)

            let x = CGFloat(i)
            let wave = 0.5 + 0.3 * sin(x * 0.37 + phase) + 0.2 * sin(x * 1.13 + phase * 2)
            let noise = min(max(wave * 0.75 + rand(0, 0.25), 0), 1)
            let start = Double(noise) * d * 0.18
            let life = d - start
            let drop = r.height * (0.6 + 1.1 * noise)
            let stretch = 1.4 + 0.8 * noise
            let p0 = layer.position
            let move = basic("position", from: point(p0), to: point(CGPoint(x: p0.x, y: p0.y + drop)),
                             begin: 0, duration: life, timing: .easeIn)
            let stretchY = basic("transform.scale.y", from: 1, to: stretch, begin: 0, duration: life, timing: .easeIn)
            let fadeOut = keyframes("opacity", values: [1, 1, 0], times: [0, 0.72, 1], duration: life)
            layer.add(group([move, stretchY, fadeOut], begin: c.now + start, duration: life), forKey: "melt")
            longest = max(longest, start + life)
        }
        return longest + 0.05
    }

    // MARK: - Ice shatter

    static func iceShatter(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.8, c.duration * 1.4)
        let freeze = d * 0.38
        let cols = min(9, max(3, Int(r.width / 110)))
        let rows = min(9, max(3, Int(r.height / 110)))
        let cw = r.width / CGFloat(cols)
        let ch = r.height / CGFloat(rows)

        var grid: [[CGPoint]] = []
        for row in 0...rows {
            var line: [CGPoint] = []
            for col in 0...cols {
                var p = CGPoint(x: r.minX + CGFloat(col) * cw, y: r.minY + CGFloat(row) * ch)
                if row > 0 && row < rows { p.y += rand(-ch * 0.38, ch * 0.38) }
                if col > 0 && col < cols { p.x += rand(-cw * 0.38, cw * 0.38) }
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

        let frost = ParticleImages.frost(size: r.size)
        let impact = CGPoint(x: r.midX + rand(-r.width * 0.15, r.width * 0.15), y: r.minY + r.height * 0.45)
        let maxDist = max(hypot(r.width, r.height) / 2, 1)
        let gravity: CGFloat = 2200
        let life = d * 0.7
        let crack = d * 0.1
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

            // Frost: an icy tint plus this shard's part of the frost texture, fading in.
            let ice = CALayer()
            ice.frame = CGRect(origin: .zero, size: box.size)
            ice.backgroundColor = color(0.72, 0.86, 1.0, 0.35)
            ice.contents = cropImage(frost, covering: r, box)
            ice.opacity = 0
            layer.addSublayer(ice)
            ice.add(basic("opacity", from: 0, to: 1, begin: c.now, duration: freeze, timing: .easeOut), forKey: "frost")

            let shape = CGMutablePath()
            shape.move(to: CGPoint(x: tri[0].x - box.minX, y: tri[0].y - box.minY))
            shape.addLine(to: CGPoint(x: tri[1].x - box.minX, y: tri[1].y - box.minY))
            shape.addLine(to: CGPoint(x: tri[2].x - box.minX, y: tri[2].y - box.minY))
            shape.closeSubpath()
            let mask = CAShapeLayer()
            mask.frame = CGRect(origin: .zero, size: box.size)
            mask.path = shape
            mask.fillColor = color(0, 0, 0)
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
            let delay = freeze + crack + Double(dist / maxDist) * d * 0.1 + randD(0, d * 0.04)
            let vx = dx / dist * rand(80, 300)
            let vy = dy / dist * rand(40, 180) - rand(80, 220)
            let start = CGPoint(x: box.midX, y: box.midY)
            var positions: [Any] = []
            let steps = 10
            for s in 0..<steps {
                let t = CGFloat(life) * CGFloat(s) / CGFloat(steps - 1)
                positions.append(point(CGPoint(x: start.x + vx * t, y: start.y + vy * t + 0.5 * gravity * t * t)))
            }
            let fall = keyframes("position", values: positions, duration: life)
            let spin = basic("transform.rotation.z", from: 0, to: rand(-4, 4), begin: 0, duration: life, timing: .linear)
            let shrinkDown = basic("transform.scale", from: 1, to: rand(0.5, 0.85), begin: 0, duration: life, timing: .linear)
            let fadeOut = keyframes("opacity", values: [1, 1, 0], times: [0, 0.6, 1], duration: life)
            layer.add(group([fall, spin, shrinkDown, fadeOut], begin: c.now + delay, duration: life), forKey: "ice")
            longest = max(longest, delay + life)
        }

        let crackLayer = CAShapeLayer()
        crackLayer.frame = c.bounds
        crackLayer.path = cracks
        crackLayer.fillColor = nil
        crackLayer.strokeColor = color(0.85, 0.96, 1, 0.95)
        crackLayer.lineWidth = 1.4
        crackLayer.contentsScale = c.scale
        crackLayer.opacity = 0
        c.canvas.addSublayer(crackLayer)
        crackLayer.add(keyframes("opacity", values: [0, 1, 1, 0], times: [0, 0.3, 0.7, 1],
                                 begin: c.now + freeze - crack * 0.5, duration: crack * 2.2), forKey: "crack")

        // Ice glitter at the moment it breaks.
        let glitter = CAEmitterLayer()
        glitter.frame = c.bounds
        glitter.emitterShape = .rectangle
        glitter.emitterMode = .volume
        glitter.emitterPosition = CGPoint(x: r.midX, y: r.midY)
        glitter.emitterSize = r.size
        glitter.renderMode = .additive
        glitter.birthRate = 0
        let bit = emitterCell(image: ParticleImages.sparkle, color: color(0.8, 0.93, 1, 0.9),
                              birthRate: Float(min(900, max(250, r.width * r.height / 900))), lifetime: 0.9,
                              velocity: 120, scale: 0.12)
        bit.velocityRange = 90
        bit.emissionRange = .pi * 2
        bit.scaleRange = 0.08
        bit.alphaSpeed = -1.1
        bit.yAcceleration = 500
        bit.spinRange = 6
        glitter.emitterCells = [bit]
        c.canvas.addSublayer(glitter)
        burst(glitter, after: freeze + crack, length: 0.08)
        return max(longest, freeze + crack + 1.0) + 0.05
    }

    // MARK: - Confetti

    static func confetti(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.6, c.duration)
        let layer = imageLayer(c)
        let pop = d * 0.28
        layer.add(group([keyframes("transform.scale", values: [1, 1.05, 0.3], times: [0, 0.35, 1], duration: pop),
                         keyframes("opacity", values: [1, 1, 0], times: [0, 0.4, 1], duration: pop)],
                        begin: c.now, duration: pop), forKey: "pop")

        let colors = ColorSampler.festiveColors(from: c.image, count: 6)
        let emitter = CAEmitterLayer()
        emitter.frame = c.bounds
        emitter.emitterShape = .rectangle
        emitter.emitterMode = .volume
        emitter.emitterPosition = CGPoint(x: r.midX, y: r.midY)
        emitter.emitterSize = CGSize(width: r.width * 0.55, height: r.height * 0.45)
        emitter.beginTime = CACurrentMediaTime()
        let lifetime = Float(max(1.4, d * 1.8))
        let speed = max(260, min(r.width, r.height) * 0.9)
        let area = r.width * r.height
        let perColor = Float(min(1400, max(500, area / 260))) / Float(max(colors.count, 1))
        var cells: [CAEmitterCell] = []
        for (index, tint) in colors.enumerated() {
            let sprite = index % 3 == 2 ? ParticleImages.softDot : ParticleImages.confettiPiece
            let cell = emitterCell(image: sprite, color: tint, birthRate: perColor * 14, lifetime: lifetime,
                                   velocity: speed, scale: sprite === ParticleImages.softDot ? 0.12 : 0.55)
            cell.lifetimeRange = lifetime * 0.25
            cell.velocityRange = speed * 0.55
            cell.emissionLongitude = -.pi / 2
            cell.emissionRange = .pi * 0.9
            cell.yAcceleration = 650
            cell.xAcceleration = CGFloat(rand(-30, 30))
            cell.spin = 3
            cell.spinRange = 10
            cell.scaleRange = 0.25
            cell.alphaSpeed = -0.35
            cells.append(cell)
        }
        emitter.emitterCells = cells
        c.canvas.addSublayer(emitter)
        stopEmitting(emitter, after: 0.07)
        return Double(lifetime) * 1.25 + 0.1
    }

    // MARK: - Bubble pop

    static func bubble(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.6, c.duration)
        let squash = d * 0.45
        let wobble = d * 0.32
        let popAt = squash + wobble
        let diameter = min(max(min(r.width, r.height) * 0.5, 80), 340)
        let circle = CGRect(x: 0, y: 0, width: diameter, height: diameter)

        let layer = imageLayer(c)
        layer.masksToBounds = true
        layer.cornerRadius = 10
        let full = CGRect(origin: .zero, size: r.size)
        let shape = group([basic("bounds", from: rectValue(full), to: rectValue(circle), begin: 0, duration: squash,
                                 timing: .easeInEaseOut),
                           basic("cornerRadius", from: 10, to: diameter / 2, begin: 0, duration: squash,
                                 timing: .easeInEaseOut)],
                          begin: c.now, duration: squash)
        layer.add(shape, forKey: "squash")
        layer.bounds = circle
        layer.cornerRadius = diameter / 2

        let sheen = CALayer()
        sheen.bounds = circle
        sheen.position = CGPoint(x: r.midX, y: r.midY)
        sheen.contents = ParticleImages.bubbleSheen
        sheen.opacity = 0
        c.canvas.addSublayer(sheen)
        sheen.add(basic("opacity", from: 0, to: 1, begin: c.now + squash * 0.55, duration: squash * 0.45,
                        timing: .easeOut), forKey: "sheen")

        // Wobble, then pop (grow a little and vanish).
        let wobbleTimes: [NSNumber] = [0, 0.25, 0.5, 0.75, 1]
        let wx = keyframes("transform.scale.x", values: [1, 1.08, 0.95, 1.04, 1], times: wobbleTimes, duration: wobble)
        let wy = keyframes("transform.scale.y", values: [1, 0.93, 1.06, 0.97, 1], times: wobbleTimes, duration: wobble)
        for target in [layer, sheen] {
            target.add(group([wx, wy], begin: c.now + squash, duration: wobble), forKey: "wobble")
            let popGroup = group([basic("transform.scale", from: 1, to: 1.22, begin: 0, duration: 0.09, timing: .easeOut),
                                  basic("opacity", from: 1, to: 0, begin: 0, duration: 0.09, timing: .easeOut)],
                                 begin: c.now + popAt, duration: 0.09)
            // Forwards only: a backwards fill would pin scale/opacity during the squash.
            popGroup.fillMode = .forwards
            target.add(popGroup, forKey: "pop")
        }

        let ring = CAShapeLayer()
        ring.frame = c.bounds
        ring.path = CGPath(ellipseIn: CGRect(x: r.midX - diameter / 2, y: r.midY - diameter / 2,
                                             width: diameter, height: diameter), transform: nil)
        ring.fillColor = nil
        ring.strokeColor = color(1, 1, 1, 0.9)
        ring.lineWidth = 3
        ring.contentsScale = c.scale
        ring.opacity = 0
        c.canvas.addSublayer(ring)
        let ringLife = 0.35
        // Scale the ring around the bubble centre (the layer covers the whole canvas).
        ring.anchorPoint = CGPoint(x: r.midX / max(c.bounds.width, 1), y: r.midY / max(c.bounds.height, 1))
        ring.position = CGPoint(x: r.midX, y: r.midY)
        let ringGroup = group([basic("transform.scale", from: 1, to: 1.7, begin: 0, duration: ringLife, timing: .easeOut),
                               keyframes("opacity", values: [0.9, 0.5, 0], times: [0, 0.4, 1], duration: ringLife),
                               basic("lineWidth", from: 3, to: 0.5, begin: 0, duration: ringLife, timing: .easeOut)],
                              begin: c.now + popAt, duration: ringLife)
        ringGroup.fillMode = .forwards
        ring.add(ringGroup, forKey: "ring")

        let drops = CAEmitterLayer()
        drops.frame = c.bounds
        drops.emitterShape = .circle
        drops.emitterMode = .outline
        drops.emitterPosition = CGPoint(x: r.midX, y: r.midY)
        drops.emitterSize = CGSize(width: diameter / 2, height: diameter / 2)  // circle: width = radius
        drops.birthRate = 0
        let drop = emitterCell(image: ParticleImages.softDot, color: color(0.85, 0.95, 1, 0.9),
                               birthRate: 1800, lifetime: 0.7, velocity: 220, scale: 0.09)
        drop.velocityRange = 120
        drop.emissionRange = .pi * 2
        drop.scaleRange = 0.05
        drop.alphaSpeed = -1.3
        drop.yAcceleration = 700
        drops.emitterCells = [drop]
        c.canvas.addSublayer(drops)
        burst(drops, after: popAt, length: 0.05)
        return popAt + 0.85
    }

    // MARK: - Paper plane

    static func paperPlane(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.8, c.duration * 1.5)
        let fold = d * 0.32
        let morph = d * 0.1
        let fly = d - fold - morph
        let center = CGPoint(x: r.midX, y: r.midY)

        // 1. Fold: the two halves swing towards each other (3D) while the sheet shrinks.
        let paper = CALayer()
        paper.frame = r
        var perspective = CATransform3DIdentity
        perspective.m34 = -1.0 / 900.0
        paper.sublayerTransform = perspective
        c.canvas.addSublayer(paper)
        let halfW = r.width / 2
        let leftRect = CGRect(x: r.minX, y: r.minY, width: halfW, height: r.height)
        let rightRect = CGRect(x: r.midX, y: r.minY, width: r.width - halfW, height: r.height)
        let halves: [(CGRect, CGFloat, CGFloat)] = [(leftRect, 1, 1.15), (rightRect, 0, -1.15)]
        for (rect, anchorX, angle) in halves {
            guard let piece = crop(c, rect) else { continue }
            let half = CALayer()
            half.contents = piece
            half.anchorPoint = CGPoint(x: anchorX, y: 0.5)
            half.bounds = CGRect(origin: .zero, size: rect.size)
            half.position = CGPoint(x: halfW, y: r.height / 2)
            half.isDoubleSided = true
            paper.addSublayer(half)
            half.add(basic("transform.rotation.y", from: 0, to: angle, begin: c.now, duration: fold,
                           timing: .easeInEaseOut), forKey: "fold")
        }
        paper.add(group([basic("transform.scale", from: 1, to: 0.25, begin: 0, duration: fold, timing: .easeInEaseOut),
                         basic("transform.rotation.z", from: 0, to: -0.35, begin: 0, duration: fold, timing: .easeInEaseOut),
                         keyframes("opacity", values: [1, 1, 0], times: [0, 0.75, 1], duration: fold + morph)],
                        begin: c.now, duration: fold + morph), forKey: "sheet")

        // 2. The plane: the snapshot inside a dart-shaped mask, with a crease and a light tint.
        let planeW = min(max(r.width * 0.2, 70), 150)
        let planeH = planeW * 0.62
        let plane = CALayer()
        plane.bounds = CGRect(x: 0, y: 0, width: planeW, height: planeH)
        plane.position = center
        plane.contents = c.image
        plane.contentsGravity = .resizeAspectFill
        let outline = CGMutablePath()
        outline.move(to: CGPoint(x: planeW, y: planeH * 0.5))
        outline.addLine(to: CGPoint(x: 0, y: 0))
        outline.addLine(to: CGPoint(x: planeW * 0.26, y: planeH * 0.5))
        outline.addLine(to: CGPoint(x: 0, y: planeH))
        outline.closeSubpath()
        let planeMask = CAShapeLayer()
        planeMask.frame = plane.bounds
        planeMask.path = outline
        planeMask.fillColor = color(0, 0, 0)
        planeMask.contentsScale = c.scale
        plane.mask = planeMask
        let tint = CAShapeLayer()
        tint.frame = plane.bounds
        tint.path = outline
        tint.fillColor = color(1, 1, 1, 0.35)
        tint.strokeColor = color(0.55, 0.6, 0.7, 0.9)
        tint.lineWidth = 1
        tint.contentsScale = c.scale
        plane.addSublayer(tint)
        let crease = CAShapeLayer()
        crease.frame = plane.bounds
        let creasePath = CGMutablePath()
        creasePath.move(to: CGPoint(x: planeW, y: planeH * 0.5))
        creasePath.addLine(to: CGPoint(x: planeW * 0.26, y: planeH * 0.5))
        crease.path = creasePath
        crease.strokeColor = color(0.45, 0.5, 0.6, 0.9)
        crease.lineWidth = 1.2
        crease.contentsScale = c.scale
        plane.addSublayer(crease)
        plane.opacity = 0
        c.canvas.addSublayer(plane)

        // 3. Flight: a little climb, then a swoop into the target (Dock icon).
        let target = c.target
        let path = CGMutablePath()
        path.move(to: center)
        let lift = min(220, max(90, r.height * 0.35))
        path.addCurve(to: target,
                      control1: CGPoint(x: center.x + (target.x - center.x) * 0.15 + 120, y: center.y - lift),
                      control2: CGPoint(x: target.x + (center.x - target.x) * 0.2, y: target.y - lift * 1.4))
        let flight = CAKeyframeAnimation(keyPath: "position")
        flight.path = path
        flight.rotationMode = .rotateAuto
        flight.calculationMode = .paced
        flight.duration = fly
        flight.timingFunction = CAMediaTimingFunction(name: .easeIn)
        let appear = keyframes("opacity", values: [0, 1, 1, 0], times: [0, 0.12, 0.85, 1], duration: fold * 0.3 + morph + fly)
        appear.beginTime = c.now + fold * 0.7
        plane.add(appear, forKey: "visible")
        plane.add(group([flight,
                         basic("transform.scale", from: 1, to: 0.35, begin: 0, duration: fly, timing: .easeIn)],
                        begin: c.now + fold + morph, duration: fly), forKey: "fly")

        // A faint trail following the same path.
        let trail = CAEmitterLayer()
        trail.frame = c.bounds
        trail.emitterShape = .point
        trail.emitterPosition = center
        trail.birthRate = 0
        let puff = emitterCell(image: ParticleImages.softDot, color: color(1, 1, 1, 0.55),
                               birthRate: 90, lifetime: 0.5, velocity: 10, scale: 0.12)
        puff.alphaSpeed = -1.6
        puff.scaleSpeed = -0.15
        puff.emissionRange = .pi * 2
        trail.emitterCells = [puff]
        c.canvas.addSublayer(trail)
        let follow = CAKeyframeAnimation(keyPath: "emitterPosition")
        follow.path = path
        follow.calculationMode = .paced
        follow.duration = fly
        follow.beginTime = c.now + fold + morph
        follow.timingFunction = CAMediaTimingFunction(name: .easeIn)
        follow.fillMode = .both
        follow.isRemovedOnCompletion = false
        trail.add(follow, forKey: "follow")
        burst(trail, after: fold + morph, length: fly * 0.9)
        return fold + morph + fly + 0.55
    }

    // MARK: - Beam up

    static func beamUp(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.7, c.duration * 1.15)
        let energise = d * 0.35
        let squeeze = d * 0.25
        let rise = d - energise - squeeze

        let beam = CAGradientLayer()
        beam.colors = [color(0.3, 0.9, 1, 0), color(0.3, 0.9, 1, 0.35), color(0.9, 1, 1, 0.85),
                       color(0.3, 0.9, 1, 0.35), color(0.3, 0.9, 1, 0)]
        beam.startPoint = CGPoint(x: 0, y: 0.5)
        beam.endPoint = CGPoint(x: 1, y: 0.5)
        let beamW = r.width * 0.9
        beam.bounds = CGRect(x: 0, y: 0, width: beamW, height: r.maxY)
        beam.position = CGPoint(x: r.midX, y: r.maxY / 2)
        beam.opacity = 0
        c.canvas.addSublayer(beam)

        let layer = imageLayer(c)
        let glow = CALayer()
        glow.frame = layer.bounds
        glow.backgroundColor = color(0.85, 1, 1, 1)
        glow.opacity = 0
        layer.addSublayer(glow)
        glow.add(basic("opacity", from: 0, to: 0.85, begin: c.now, duration: energise + squeeze * 0.5,
                       timing: .easeIn), forKey: "glow")

        let flicker = keyframes("opacity", values: [1, 0.85, 1, 0.8, 1], times: [0, 0.3, 0.5, 0.75, 1], duration: energise)
        let squeezeX = basic("transform.scale.x", from: 1, to: 0.035, begin: energise, duration: squeeze, timing: .easeIn)
        let p0 = layer.position
        let up = basic("position", from: point(p0), to: point(CGPoint(x: p0.x, y: -r.height)),
                       begin: energise + squeeze, duration: rise, timing: .easeIn)
        let stretch = basic("transform.scale.y", from: 1, to: 1.5, begin: energise + squeeze, duration: rise, timing: .easeIn)
        let vanish = basic("opacity", from: 1, to: 0, begin: energise + squeeze + rise * 0.55, duration: rise * 0.45,
                           timing: .easeIn)
        vanish.fillMode = .forwards
        layer.add(group([flicker, squeezeX, up, stretch, vanish], begin: c.now, duration: d), forKey: "beam")

        beam.add(group([keyframes("opacity", values: [0, 0.9, 0.9, 0], times: [0, 0.3, 0.75, 1], duration: d),
                        keyframes("transform.scale.x", values: [1, 1, 0.08, 0.02], times: [0, 0.35, 0.6, 1], duration: d)],
                       begin: c.now, duration: d), forKey: "beam")

        let sparkles = CAEmitterLayer()
        sparkles.frame = c.bounds
        sparkles.emitterShape = .rectangle
        sparkles.emitterMode = .volume
        sparkles.emitterPosition = CGPoint(x: r.midX, y: r.midY)
        sparkles.emitterSize = r.size
        sparkles.renderMode = .additive
        sparkles.beginTime = CACurrentMediaTime()
        let sparkle = emitterCell(image: ParticleImages.sparkle, color: color(0.6, 0.95, 1, 0.95),
                                  birthRate: Float(min(500, max(120, r.width * r.height / 1500))),
                                  lifetime: 0.6, velocity: 20, scale: 0.14)
        sparkle.velocityRange = 20
        sparkle.emissionLongitude = -.pi / 2
        sparkle.emissionRange = .pi / 6
        sparkle.yAcceleration = -160
        sparkle.scaleRange = 0.08
        sparkle.alphaRange = 0.4
        sparkle.alphaSpeed = -1.4
        sparkles.emitterCells = [sparkle]
        c.canvas.addSublayer(sparkles)
        sparkles.add(basic("emitterSize", from: NSValue(size: r.size), to: NSValue(size: CGSize(width: 6, height: r.height)),
                           begin: c.now + energise, duration: squeeze, timing: .easeIn), forKey: "narrow")
        stopEmitting(sparkles, after: energise + squeeze)
        return d + 0.65
    }

    // MARK: - Petal scatter

    static func petals(_ c: EffectContext) -> Double {
        let r = c.rect
        let d = max(0.9, c.duration * 1.5)
        let area = max(r.width * r.height, 1)
        let tile = max(14, (area / 380).squareRoot().rounded(.up))
        let cols = Int((r.width / tile).rounded(.up))
        let rows = Int((r.height / tile).rounded(.up))
        let sweep = d * 0.5
        let life = d * 0.65
        let palette: [CGColor] = [color(1, 0.72, 0.8), color(0.98, 0.58, 0.7), color(1, 0.86, 0.9),
                                  color(0.62, 0.82, 0.45), color(1, 0.7, 0.4)]
        let steps = 9
        var longest = 0.0
        for row in 0..<rows {
            for col in 0..<cols {
                let cell = CGRect(x: r.minX + CGFloat(col) * tile, y: r.minY + CGFloat(row) * tile,
                                  width: tile, height: tile).intersection(r)
                if cell.isNull || cell.width < 2 || cell.height < 2 { continue }
                guard let piece = crop(c, cell) else { continue }
                let layer = CALayer()
                layer.frame = cell
                layer.contents = piece
                layer.masksToBounds = true
                layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMaxYCorner]
                let tintLayer = CALayer()
                tintLayer.frame = layer.bounds
                tintLayer.backgroundColor = palette.randomElement() ?? palette[0]
                tintLayer.opacity = 0
                layer.addSublayer(tintLayer)
                c.canvas.addSublayer(layer)

                let nx = Double((cell.midX - r.minX) / max(r.width, 1))
                let ny = Double((cell.midY - r.minY) / max(r.height, 1))
                let delay = nx * sweep * 0.8 + (1 - ny) * sweep * 0.2 + randD(0, d * 0.12)
                let start = CGPoint(x: cell.midX, y: cell.midY)
                let wind = rand(160, 380)
                let fall = rand(60, 220)
                let sway = rand(10, 28)
                let freq = rand(2.5, 4.5)
                let phase = rand(0, 6.28)
                var positions: [Any] = []
                for s in 0..<steps {
                    let t = CGFloat(s) / CGFloat(steps - 1)
                    let x = start.x + wind * t + sway * sin(t * freq * 2 + phase)
                    let y = start.y - 40 * sin(t * .pi) * (1 - t) + fall * t * t
                    positions.append(point(CGPoint(x: x, y: y)))
                }
                let move = keyframes("position", values: positions, duration: life)
                move.calculationMode = .cubic
                let corner = basic("cornerRadius", from: 0, to: tile * 0.5, begin: 0, duration: life * 0.25, timing: .easeOut)
                let spin = basic("transform.rotation.z", from: 0, to: rand(-5, 5), begin: 0, duration: life, timing: .linear)
                let flutter = keyframes("transform.scale.y", values: [1, 0.35, 0.9, 0.3, 0.8], duration: life)
                let shrink = basic("transform.scale.x", from: 1, to: 0.7, begin: 0, duration: life, timing: .linear)
                let fadeOut = keyframes("opacity", values: [1, 1, 0], times: [0, 0.65, 1], duration: life)
                layer.add(group([move, corner, spin, flutter, shrink, fadeOut], begin: c.now + delay, duration: life),
                          forKey: "petal")
                layer.cornerRadius = tile * 0.5
                tintLayer.add(basic("opacity", from: 0, to: 0.6, begin: c.now + delay, duration: life * 0.4,
                                    timing: .easeOut), forKey: "tint")
                longest = max(longest, delay + life)
            }
        }

        // A few real petals blowing through from the left edge.
        let gust = CAEmitterLayer()
        gust.frame = c.bounds
        gust.emitterShape = .line
        gust.emitterSize = CGSize(width: 1, height: r.height)
        gust.emitterPosition = CGPoint(x: r.minX, y: r.midY)
        gust.beginTime = CACurrentMediaTime()
        var cells: [CAEmitterCell] = []
        for tint in palette.prefix(3) {
            let petal = emitterCell(image: ParticleImages.petal, color: tint,
                                    birthRate: Float(max(10, r.height / 30)), lifetime: Float(life * 1.2),
                                    velocity: 260, scale: 0.28)
            petal.velocityRange = 120
            petal.emissionLongitude = 0
            petal.emissionRange = .pi / 5
            petal.yAcceleration = 90
            petal.spin = 2
            petal.spinRange = 5
            petal.scaleRange = 0.12
            petal.alphaSpeed = -0.5
            cells.append(petal)
        }
        gust.emitterCells = cells
        c.canvas.addSublayer(gust)
        stopEmitting(gust, after: sweep)
        return max(longest, sweep + life * 1.2) + 0.05
    }
}
