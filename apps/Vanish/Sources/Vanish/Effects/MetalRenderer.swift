import AppKit
import Metal
import MetalKit
import QuartzCore

/// Effects drawn per pixel on the GPU.
enum MetalEffect {
    /// Every N×N pixel block is a particle that drifts away on a left→right sweep.
    case dust
    /// Columns of pixels drip down with noise, stretching as they go.
    case melt
    /// `dust` played backwards: particles fly in and assemble the window (open animation).
    case materialise
}

/// Owns the Metal device, command queue and pipelines. Shaders are compiled at runtime from
/// a source string (SwiftPM executable targets don't compile .metal files). If anything fails
/// the effect falls back to the Core Animation implementation.
@MainActor
final class MetalRenderer {
    static let shared = MetalRenderer()

    enum State {
        case idle
        case compiling
        case ready
        case failed(String)
    }

    private(set) var state: State = .idle
    let device: MTLDevice?
    private(set) var queue: MTLCommandQueue?
    private(set) var particlePipeline: MTLRenderPipelineState?
    private(set) var meltPipeline: MTLRenderPipelineState?
    /// Upper bound on particles per effect.
    let maxParticles = 100_000
    var onStateChange: (() -> Void)?

    init() {
        device = MTLCreateSystemDefaultDevice()
    }

    var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    var statusText: String {
        switch state {
        case .idle: return "Not started yet"
        case .compiling: return "Compiling shaders…"
        case .ready: return "Ready on \(device?.name ?? "GPU")"
        case .failed(let message): return "Unavailable, using Core Animation: \(message)"
        }
    }

    /// Compiles the shaders in the background. Safe to call more than once.
    func prepare() {
        switch state {
        case .idle: break
        default: return
        }
        guard let device = device else {
            fail("No Metal device")
            return
        }
        guard let queue = device.makeCommandQueue() else {
            fail("Could not create a command queue")
            return
        }
        self.queue = queue
        state = .compiling
        device.makeLibrary(source: MetalShaders.source, options: nil) { library, error in
            let message = error.map { String(describing: $0) }
            let box = LibraryBox(library: library)
            mainAsync {
                MetalRenderer.shared.finish(box.library, error: message)
            }
        }
    }

    private func finish(_ library: MTLLibrary?, error: String?) {
        guard let device = device, let library = library else {
            fail(error ?? "Shader compile failed")
            return
        }
        do {
            particlePipeline = try makePipeline(device, library, vertex: "vanishParticleVertex", fragment: "vanishParticleFragment")
            meltPipeline = try makePipeline(device, library, vertex: "vanishMeltVertex", fragment: "vanishMeltFragment")
            state = .ready
            onStateChange?()
        } catch {
            fail(String(describing: error))
        }
    }

    private func makePipeline(_ device: MTLDevice, _ library: MTLLibrary,
                              vertex: String, fragment: String) throws -> MTLRenderPipelineState {
        guard let v = library.makeFunction(name: vertex), let f = library.makeFunction(name: fragment) else {
            throw NSError(domain: "Vanish", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing shader function \(vertex)/\(fragment)"])
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = v
        desc.fragmentFunction = f
        let attachment = desc.colorAttachments[0]
        attachment?.pixelFormat = .bgra8Unorm
        attachment?.isBlendingEnabled = true
        attachment?.rgbBlendOperation = .add
        attachment?.alphaBlendOperation = .add
        attachment?.sourceRGBBlendFactor = .one
        attachment?.sourceAlphaBlendFactor = .one
        attachment?.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        return try device.makeRenderPipelineState(descriptor: desc)
    }

    /// Called when a frame failed at runtime: every later effect uses Core Animation.
    func fail(_ message: String) {
        state = .failed(message)
        NSLog("Vanish: Metal renderer disabled: %@", message)
        onStateChange?()
    }

    /// Uploads a snapshot as a premultiplied RGBA8 sRGB texture (top row first).
    func makeTexture(_ image: CGImage) -> MTLTexture? {
        guard let device = device else { return nil }
        let w = image.width
        let h = image.height
        guard w > 0, h > 0, w <= 8192, h <= 8192,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let bytesPerRow = w * 4
        var data = [UInt8](repeating: 0, count: bytesPerRow * h)
        let drawn: Bool = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: bytesPerRow, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: desc) else { return nil }
        data.withUnsafeBytes { buffer in
            if let base = buffer.baseAddress {
                texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0,
                                withBytes: base, bytesPerRow: bytesPerRow)
            }
        }
        return texture
    }

    /// How long a Metal effect runs (seconds) for a user duration, matching the shaders.
    static func totalDuration(_ effect: MetalEffect, duration: Double) -> Double {
        switch effect {
        case .dust, .materialise:
            let d = max(0.3, duration)
            return d * 0.55 + d * 0.15 + d * 0.6
        case .melt:
            return max(0.7, duration * 1.6)
        }
    }

    /// The part of the overlay (top-left coordinates, like `rect`) the effect can draw into,
    /// so the MTKView's drawable is no bigger than needed.
    static func region(_ effect: MetalEffect, rect: CGRect, bounds: CGRect) -> CGRect {
        let area: CGRect
        switch effect {
        case .dust, .materialise:
            area = rect.insetBy(dx: -230, dy: -230)
        case .melt:
            area = CGRect(x: rect.minX - 10, y: rect.minY, width: rect.width + 20, height: max(bounds.maxY - rect.minY, 1))
        }
        let clipped = area.intersection(bounds).integral
        return clipped.isNull || clipped.width < 1 || clipped.height < 1 ? bounds : clipped
    }

    /// Builds the MTKView for `effect` over `rect` (top-left coordinates in a container view of
    /// size `bounds`), sized to the effect's region. Nil when Metal is not ready.
    static func makeView(_ effect: MetalEffect, image: CGImage, rect: CGRect, bounds: CGRect,
                         duration: Double, scale: CGFloat) -> MetalEffectView? {
        let area = region(effect, rect: rect, bounds: bounds)
        // AppKit views are bottom-left based; the shaders work in the region's top-left space.
        let frame = CGRect(x: area.minX, y: bounds.height - area.maxY, width: area.width, height: area.height)
        let localRect = rect.offsetBy(dx: -area.minX, dy: -area.minY)
        return MetalEffectView(frame: frame, effect: effect, image: image, rect: localRect,
                               duration: duration, scale: scale)
    }

    /// The `dur` uniform the shaders get.
    static func shaderDuration(_ effect: MetalEffect, duration: Double) -> Double {
        switch effect {
        case .dust, .materialise: return max(0.3, duration)
        case .melt: return max(0.7, duration * 1.6)
        }
    }
}

/// Carries an MTLLibrary across the completion handler's thread hop.
private final class LibraryBox: @unchecked Sendable {
    let library: MTLLibrary?
    init(library: MTLLibrary?) { self.library = library }
}

/// MTKView that draws one effect and then pauses. Coordinates passed to the shaders are in
/// view points with a top-left origin (like the CA overlay canvas).
@MainActor
final class MetalEffectView: MTKView {
    private let effect: MetalEffect
    private let texture: MTLTexture
    private let rect: CGRect
    private let effectDuration: Double
    private let total: Double
    private let seed: Float
    private var cols = 1
    private var rows = 1
    private var startTime: CFTimeInterval = 0
    private var drewFirstFrame = false
    private var finished = false
    /// Called once the first frame has reached the screen (remove the still cover then).
    var onFirstFrame: (() -> Void)?

    init?(frame: CGRect, effect: MetalEffect, image: CGImage, rect: CGRect, duration: Double, scale: CGFloat) {
        let renderer = MetalRenderer.shared
        guard renderer.isReady, let device = renderer.device,
              let texture = renderer.makeTexture(image) else { return nil }
        self.effect = effect
        self.texture = texture
        self.rect = rect
        self.effectDuration = MetalRenderer.shaderDuration(effect, duration: duration)
        self.total = MetalRenderer.totalDuration(effect, duration: duration)
        self.seed = Float.random(in: 0...1000)
        super.init(frame: frame, device: device)

        // One particle per N×N pixel block, capped at maxParticles.
        let pixelW = max(1, Double(rect.width * scale))
        let pixelH = max(1, Double(rect.height * scale))
        var block = max(2.0, ((pixelW * pixelH) / Double(renderer.maxParticles)).squareRoot().rounded(.up))
        while Int((pixelW / block).rounded(.up)) * Int((pixelH / block).rounded(.up)) > renderer.maxParticles {
            block += 1
        }
        cols = max(1, Int((pixelW / block).rounded(.up)))
        rows = max(1, Int((pixelH / block).rounded(.up)))

        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        framebufferOnly = true
        enableSetNeedsDisplay = false
        autoResizeDrawable = true
        preferredFramesPerSecond = 60
        layer?.isOpaque = false
        if let metalLayer = layer as? CAMetalLayer {
            metalLayer.isOpaque = false
            metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        }
        isPaused = true
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var particleCount: Int { cols * rows }

    func begin(at time: CFTimeInterval) {
        startTime = time
        isPaused = false
    }

    func stop() {
        finished = true
        isPaused = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !finished else { return }
        let renderer = MetalRenderer.shared
        guard let queue = renderer.queue else { return }
        let pipeline: MTLRenderPipelineState?
        switch effect {
        case .dust, .materialise: pipeline = renderer.particlePipeline
        case .melt: pipeline = renderer.meltPipeline
        }
        guard let state = pipeline,
              let pass = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

        let elapsed = max(0, CACurrentMediaTime() - startTime)
        let size = bounds.size
        var uniforms: [Float] = [
            Float(size.width), Float(size.height),
            Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height),
            Float(cols), Float(rows),
            Float(elapsed), Float(effectDuration), seed,
            effect == .materialise ? 1 : 0
        ]
        encoder.setRenderPipelineState(state)
        uniforms.withUnsafeMutableBytes { bytes in
            if let base = bytes.baseAddress {
                encoder.setVertexBytes(base, length: bytes.count, index: 0)
                encoder.setFragmentBytes(base, length: bytes.count, index: 0)
            }
        }
        encoder.setFragmentTexture(texture, index: 0)
        switch effect {
        case .dust, .materialise:
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: particleCount)
        case .melt:
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        }
        encoder.endEncoding()
        buffer.present(drawable)
        if !drewFirstFrame {
            drewFirstFrame = true
            buffer.addCompletedHandler { completed in
                let failed = completed.status == .error
                let message = completed.error.map { String(describing: $0) } ?? "GPU error"
                mainAsync {
                    if failed {
                        MetalRenderer.shared.fail(message)
                    }
                    self.onFirstFrame?()
                    self.onFirstFrame = nil
                }
            }
        }
        buffer.commit()
        if elapsed > total + 0.05 {
            stop()
        }
    }
}

/// Metal Shading Language source compiled at runtime.
/// Uniform layout (float array, buffer 0):
///  0 viewW, 1 viewH, 2 rectX, 3 rectY, 4 rectW, 5 rectH, 6 cols, 7 rows,
///  8 time, 9 duration, 10 seed, 11 reverse (materialise)
enum MetalShaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct VanishVOut {
        float4 position [[position]];
        float2 uv;
        float alpha;
        float2 pt;
    };

    static float vanishHash(uint n) {
        n = (n << 13U) ^ n;
        n = n * (n * n * 15731U + 789221U) + 1376312589U;
        return float(n & 0x7fffffffU) / 2147483647.0;
    }

    static float vanishNoise(float x, uint salt) {
        float i = floor(x);
        float f = x - i;
        uint k = uint(int(i) + 100000) * 7919U + salt;
        float a = vanishHash(k);
        float b = vanishHash(k + 7919U);
        float u = f * f * (3.0 - 2.0 * f);
        return mix(a, b, u);
    }

    static float4 vanishClip(float2 p, float viewW, float viewH) {
        return float4(p.x / viewW * 2.0 - 1.0, 1.0 - p.y / viewH * 2.0, 0.0, 1.0);
    }

    vertex VanishVOut vanishParticleVertex(uint vid [[vertex_id]],
                                           uint iid [[instance_id]],
                                           constant float *U [[buffer(0)]]) {
        float viewW = U[0];
        float viewH = U[1];
        float rx = U[2];
        float ry = U[3];
        float rw = U[4];
        float rh = U[5];
        float cols = U[6];
        float rows = U[7];
        float t = U[8];
        float dur = U[9];
        uint seed = uint(U[10] * 1000.0);
        bool reverse = U[11] > 0.5;

        uint icols = uint(cols);
        float col = float(iid % icols);
        float row = float(iid / icols);
        float cw = rw / cols;
        float ch = rh / rows;

        float cx = (vid == 1 || vid == 3 || vid == 4) ? 1.0 : 0.0;
        float cy = (vid == 2 || vid == 4 || vid == 5) ? 1.0 : 0.0;

        float h1 = vanishHash(iid * 3U + seed);
        float h2 = vanishHash(iid * 3U + 1U + seed * 7U);
        float h3 = vanishHash(iid * 3U + 2U + seed * 13U);

        float nx = (col + 0.5) / cols;
        float ny = (row + 0.5) / rows;
        float sweep = dur * 0.55;
        float life = dur * 0.6;
        float total = sweep + dur * 0.15 + life;
        float delay = (nx * 0.85 + ny * 0.15) * sweep + h1 * dur * 0.15;
        float tt = reverse ? (total - t) : t;
        float p = clamp((tt - delay) / life, 0.0, 1.0);
        float e = 1.0 - (1.0 - p) * (1.0 - p);

        float2 drift = float2(40.0 + 170.0 * h2, -(25.0 + 150.0 * h3));
        if (reverse) {
            drift = float2((h2 - 0.5) * 360.0, (h3 - 0.5) * 300.0);
        }
        float wob = sin(p * 9.0 + h1 * 6.2831) * 14.0 * p;
        float2 offset = drift * e + float2(wob * 0.3, wob);

        float scale = mix(1.0, 0.15, p);
        float angle = (h1 - 0.5) * 4.0 * p;
        float2 local = (float2(cx, cy) - 0.5) * float2(cw, ch) * scale;
        float ca = cos(angle);
        float sa = sin(angle);
        float2 rotated = float2(local.x * ca - local.y * sa, local.x * sa + local.y * ca);
        float2 center = float2(rx + (col + 0.5) * cw, ry + (row + 0.5) * ch);
        float2 pos = center + offset + rotated;

        VanishVOut out;
        out.position = vanishClip(pos, viewW, viewH);
        out.uv = float2((col + cx) / cols, (row + cy) / rows);
        out.alpha = p < 0.35 ? mix(1.0, 0.85, p / 0.35) : mix(0.85, 0.0, (p - 0.35) / 0.65);
        out.pt = pos;
        return out;
    }

    fragment float4 vanishParticleFragment(VanishVOut in [[stage_in]],
                                           texture2d<float> tex [[texture(0)]]) {
        constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
        float4 c = tex.sample(smp, in.uv);
        return c * in.alpha;
    }

    vertex VanishVOut vanishMeltVertex(uint vid [[vertex_id]],
                                       constant float *U [[buffer(0)]]) {
        float viewW = U[0];
        float viewH = U[1];
        float rx = U[2];
        float ry = U[3];
        float rw = U[4];
        float cx = (vid == 1 || vid == 3 || vid == 4) ? 1.0 : 0.0;
        float cy = (vid == 2 || vid == 4 || vid == 5) ? 1.0 : 0.0;
        float bottom = max(viewH, ry + 1.0);
        float2 pos = float2(rx - 6.0 + cx * (rw + 12.0), ry + cy * (bottom - ry));
        VanishVOut out;
        out.position = vanishClip(pos, viewW, viewH);
        out.uv = float2(cx, cy);
        out.alpha = 1.0;
        out.pt = pos;
        return out;
    }

    fragment float4 vanishMeltFragment(VanishVOut in [[stage_in]],
                                       texture2d<float> tex [[texture(0)]],
                                       constant float *U [[buffer(0)]]) {
        constexpr sampler smp(coord::normalized, address::clamp_to_edge, filter::linear);
        float rx = U[2];
        float ry = U[3];
        float rw = U[4];
        float rh = U[5];
        float t = U[8];
        float dur = U[9];
        uint seed = uint(U[10] * 1000.0);

        float prog = clamp(t / dur, 0.0, 1.0);
        float u = (in.pt.x - rx) / rw;
        float n = vanishNoise(u * 14.0, seed) * 0.65 + vanishNoise(u * 47.0, seed + 31U) * 0.35;
        float start = n * 0.18;
        float local = clamp((prog - start) / (1.0 - start), 0.0, 1.0);
        float drip = local * local * rh * (0.6 + 1.1 * n);
        float stretch = 1.0 + local * (0.4 + 0.8 * n);

        float v = (in.pt.y - ry - drip) / (rh * stretch);
        float wobble = sin(v * 12.0 + t * 5.0 + n * 6.0) * 0.004 * local;
        float uu = u + wobble;
        if (v < 0.0 || v > 1.0 || uu < 0.0 || uu > 1.0) {
            return float4(0.0);
        }
        float4 c = tex.sample(smp, float2(uu, v));
        float shade = 1.0 - 0.25 * local * smoothstep(0.6, 1.0, v);
        float fade = 1.0 - smoothstep(0.72, 1.0, prog);
        return float4(c.rgb * shade, c.a) * fade;
    }
    """
}
