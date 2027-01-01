import CoreGraphics
import Metal
import simd

/// What the camera is focused on, in metres, and how strongly everything else blurs (0 to 1).
struct Focus { var at: Float = 4, blur: Float = 0 }

/// Blurs a finished picture by distance, as a real lens does. The picture and its depth are drawn into textures here first.
final class Lens: @unchecked Sendable {
    static let shared = Lens()
    private let pipe: MTLRenderPipelineState, dev = Renderer.shared.device
    private var size = (0, 0); private(set) var color: MTLTexture!, depth: MTLTexture!, many: MTLTexture!, manyDepth: MTLTexture!
    private struct U { var a = SIMD4<Float>(), b = SIMD4<Float>() }
    /// Where to measure the distance in the next picture, from 0 to 1 across and down, and what to do with it.
    var probe: (x: Float, y: Float, tell: @Sendable (Float) -> Void)?
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Full { float4 pos [[position]]; float2 uv; };
    struct U { float4 a; float4 b; };   // focus, blur, near * far / (far - near), near / (far - near); height, width
    vertex Full lensVertex(uint id [[vertex_id]]) { float2 p = float2((id << 1) & 2, id & 2); Full o; o.pos = float4(p * 2 - 1, 0, 1); o.uv = float2(p.x, 1 - p.y); return o; }
    static float metres(depth2d<float> d, float2 uv, constant U& u) { constexpr sampler s(filter::nearest, address::clamp_to_edge); return u.a.z / (d.sample(s, uv, level(0)) + u.a.w); }
    static float circle(float m, constant U& u) { return min(abs(1 / u.a.x - 1 / m) * u.a.x * u.a.y * 0.045, 0.028) * u.b.x; }
    fragment float4 lensFragment(Full i [[stage_in]], texture2d<float> t [[texture(0)]], depth2d<float> d [[texture(1)]], constant U& u [[buffer(0)]]) {
      constexpr sampler s(filter::linear, address::clamp_to_edge); float here = metres(d, i.uv, u), own = circle(here, u), most = 0.028 * u.b.x; float2 px = 1 / u.b.yx; float3 sum = pow(t.sample(s, i.uv).rgb, 2.2); float all = 1;
      float turn = fract(sin(dot(floor(i.pos.xy), float2(12.9898, 78.233))) * 43758.5453) * 6.2832;
      for (int k = 0; k < 96; k++) { float r = sqrt((float(k) + 0.5) / 96.0) * most, a = float(k) * 2.39996 + turn; float2 uv = i.uv + float2(cos(a), sin(a)) * r * px; float m = metres(d, uv, u), c = circle(m, u);
        if (m > here) c = min(c, own * 2);   // what is sharp doesn't get the blurred background smeared over it
        float w = smoothstep(r - most * 0.06 - 0.5, r + most * 0.06 + 0.5, c); sum += pow(t.sample(s, uv).rgb, 2.2) * w; all += w; }
      return float4(pow(sum / all, 1 / 2.2), 1);
    }
    """
    private init() {
        let l = try! dev.makeLibrary(source: Self.source, options: nil), d = MTLRenderPipelineDescriptor(); d.vertexFunction = l.makeFunction(name: "lensVertex"); d.fragmentFunction = l.makeFunction(name: "lensFragment"); d.colorAttachments[0].pixelFormat = Renderer.colorFormat
        pipe = try! dev.makeRenderPipelineState(descriptor: d)
    }
    func fit(_ w: Int, _ h: Int) {
        if size == (w, h) { return }; size = (w, h)
        func make(_ f: MTLPixelFormat, _ ms: Bool) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false); d.usage = ms ? .renderTarget : [.renderTarget, .shaderRead]; d.storageMode = ms ? .memoryless : .private; if ms { d.textureType = .type2DMultisample; d.sampleCount = Renderer.samples }; return dev.makeTexture(descriptor: d)! }
        color = make(Renderer.colorFormat, false); depth = make(.depth32Float, false); many = make(Renderer.colorFormat, true); manyDepth = make(.depth32Float, true)
    }
    func apply(_ cb: MTLCommandBuffer, _ depth: MTLTexture, near: Float, far: Float, _ f: Focus, to out: MTLTexture) {
        var u = U(a: .init(max(0.1, f.at), f.blur, near * far / (far - near), near / (far - near)), b: .init(Float(out.height), Float(out.width), 0, 0)); let p = MTLRenderPassDescriptor(), c = p.colorAttachments[0]!; c.texture = out; c.loadAction = .dontCare; c.storeAction = .store
        if let e = cb.makeRenderCommandEncoder(descriptor: p) { e.setRenderPipelineState(pipe); e.setFragmentTexture(color, index: 0); e.setFragmentTexture(depth, index: 1); e.setFragmentBytes(&u, length: MemoryLayout<U>.stride, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding() }
        measure(cb, depth, near: near, far: far)
    }
    /// Reads how far away the asked-for spot is, once the picture is done.
    func measure(_ cb: MTLCommandBuffer, _ depth: MTLTexture, near: Float, far: Float) {
        guard let q = probe, let b = dev.makeBuffer(length: 16, options: .storageModeShared), let e = cb.makeBlitCommandEncoder() else { return }; probe = nil
        let x = min(depth.width - 1, max(0, Int(q.x * Float(depth.width)))), y = min(depth.height - 1, max(0, Int(q.y * Float(depth.height))))
        e.copy(from: depth, sourceSlice: 0, sourceLevel: 0, sourceOrigin: .init(x: x, y: y, z: 0), sourceSize: .init(width: 1, height: 1, depth: 1), to: b, destinationOffset: 0, destinationBytesPerRow: 256, destinationBytesPerImage: 256); e.endEncoding()
        cb.addCompletedHandler { _ in q.tell(near * far / (far - near) / (b.contents().load(as: Float.self) + near / (far - near))) }
    }
}

extension SceneFrame {
    /// Draws the frame, however it is lit, into a texture.
    func draw(_ cb: MTLCommandBuffer, to out: MTLTexture, dt: Float, settled: Bool = false, clear: (Double, Double, Double) = Stage.clear) {
        if city != nil { CityRenderer.shared.draw(cb, self, to: out, dt: dt, settled: settled); return }
        let l = Lens.shared, blurred = focus.map { $0.blur > 0 } ?? false; l.fit(out.width, out.height)
        let p = MTLRenderPassDescriptor(), c = p.colorAttachments[0]!; c.texture = l.many; c.resolveTexture = blurred ? l.color : out; c.loadAction = .clear; c.storeAction = .multisampleResolve; c.clearColor = .init(red: clear.0, green: clear.1, blue: clear.2, alpha: 1)
        p.depthAttachment.texture = l.manyDepth; p.depthAttachment.resolveTexture = l.depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 0; p.depthAttachment.storeAction = .multisampleResolve
        guard let e = cb.makeRenderCommandEncoder(descriptor: p) else { return }; Renderer.shared.draw(e, frame: frame, lights: lights, items: items, batches: batches, fx: fx); e.endEncoding()
        if blurred, let focus { l.apply(cb, l.depth, near: 0.05, far: 3000, focus, to: out) } else { l.measure(cb, l.depth, near: 0.05, far: 3000) }
    }
    /// The frame as a picture of any size.
    func picture(_ w: Int, _ h: Int) -> CGImage? {
        let t = Renderer.target(w, h, shared: true); guard let cb = Renderer.shared.queue.makeCommandBuffer() else { return nil }; draw(cb, to: t, dt: 1, settled: true); cb.commit(); cb.waitUntilCompleted(); if cb.error != nil { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4); t.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
}
