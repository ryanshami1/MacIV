import Foundation
import Metal
import simd

struct CityLightU { var at = SIMD4<Float>(), color = SIMD4<Float>(), aim = SIMD4<Float>() }
/// Everything about the look of the city at one moment, besides what is in it.
struct CityLook { var light: Light24, sun: SIMD3<Float>, night: Float, time: Float, weather: Weather, camera: ViewCamera, lamps: LampGrid?, water: MTLBuffer?, shadows = true, reflections = true, nearWater = true, drift: Float = 0, beams: [CityLightU] = [], distant: DistantLights? = nil, traffic = true
    /// A cutscene's own lights, how far each ring of shadows goes, and whether the picture just jumped to another place.
    var spots: [LightU] = [], reach: [Float] = [24, 90, 340], jumped = false, lampPower: Float = 1 }

/// The lamps near the camera, sorted into squares so each spot only looks at the few that reach it.
final class LampGrid: @unchecked Sendable {
    static let cell: Float = 16, side = 48
    let lights: MTLBuffer, cells: MTLBuffer, glow: MTLBuffer, count: Int, corner: SIMD2<Float>
    init(_ all: [CityLightU], around eye: SIMD3<Float>) {
        func near(_ l: CityLightU) -> Float { simd_distance(SIMD3(l.at.x, l.at.y, l.at.z), eye) }
        let list = Array(all.sorted { near($0) < near($1) }.prefix(6000)), n = Self.side, half = Float(n) * Self.cell / 2; count = list.count
        corner = .init((eye.x / Self.cell).rounded(.down) * Self.cell - half, (eye.y / Self.cell).rounded(.down) * Self.cell - half)
        var slots = [[(Float, UInt16)]](repeating: [], count: n * n)
        for (i, l) in list.enumerated() {
            let r = l.at.w * 0.83, x0 = Int(((l.at.x - r - corner.x) / Self.cell).rounded(.down)), x1 = Int(((l.at.x + r - corner.x) / Self.cell).rounded(.down)), y0 = Int(((l.at.y - r - corner.y) / Self.cell).rounded(.down)), y1 = Int(((l.at.y + r - corner.y) / Self.cell).rounded(.down))
            guard x1 >= 0, y1 >= 0, x0 < n, y0 < n else { continue }
            for y in max(0, y0)...min(n - 1, y1) { for x in max(0, x0)...min(n - 1, x1) {
                let c = corner + (SIMD2(Float(x), Float(y)) + 0.5) * Self.cell, d = max(0, simd_distance(c, .init(l.at.x, l.at.y)) - Self.cell * 0.6), reach = 1 - d / l.at.w
                if reach > 0 { slots[y * n + x].append((reach * max(l.color.x, l.color.y, l.color.z), UInt16(i))) }
            } }
        }
        // What all lamps together give a neighbourhood: light that has bounced off streets and walls, spread softly.
        var sum = [SIMD3<Float>](repeating: .zero, count: n * n)
        for l in all where l.color.w < 100 { let x = Int(((l.at.x - corner.x) / Self.cell).rounded(.down)), y = Int(((l.at.y - corner.y) / Self.cell).rounded(.down)); if x >= 0, y >= 0, x < n, y < n { let k = min(l.at.w, 30) / 30; sum[y * n + x] += simd_min(SIMD3(l.color.x, l.color.y, l.color.z), .init(repeating: 24)) * k * k } }
        let w: [Float] = (-4...4).map { exp(-Float($0 * $0) / 7) }, all1 = w.reduce(0, +)
        for along in [1, n] { var o = sum; for y in 0..<n { for x in 0..<n { var v = SIMD3<Float>(); for d in -4...4 { let p = (along == 1 ? x : y) + d; if p >= 0, p < n { v += sum[y * n + x + d * along] * w[d + 4] } }; o[y * n + x] = v / all1 } }; sum = o }
        var flat = [UInt16](repeating: 0xFFFF, count: n * n * 16)
        for (k, s) in slots.enumerated() { for (j, q) in s.sorted(by: { $0.0 > $1.0 }).prefix(16).enumerated() { flat[k * 16 + j] = q.1 } }
        let d = Renderer.shared.device
        lights = d.makeBuffer(bytes: list.isEmpty ? [CityLightU()] : list, length: max(1, list.count) * 48)!; cells = d.makeBuffer(bytes: flat, length: flat.count * 2)!; let g = sum.map { SIMD4<Float>($0, 0) }; glow = d.makeBuffer(bytes: g, length: g.count * 16)!
    }
}

/// The lights of streets too far away to be built: the game keeps a list of points along its busy roads for them.
final class DistantLights: @unchecked Sendable {
    let buffer: MTLBuffer, count: Int
    init?(_ u: URL) {
        guard let d = try? Data(contentsOf: u), d.count > 776 else { return nil }; let b = Blob(d), n = b.int(0), g = b.int(4); guard n > 1, n < 100_000, g > 0, g < 20_000, d.count >= 776 + 6 * n + 12 * g else { return nil }
        func at(_ i: Int) -> SIMD3<Float> { let o = 776 + 6 * i; return .init(Float(b.i16(o)), Float(b.i16(o + 2)), Float(b.i16(o + 4))) }
        var out: [SIMD4<Float>] = []; for k in 0..<g { let o = 776 + 6 * n + 12 * k, from = b.short(o + 8), len = b.short(o + 10); guard len > 1, from + len <= n else { continue }
            for i in from..<from + len - 1 { let p = at(i), q = at(i + 1), l = simd_distance(p, q); if l > 1, l < 400 { out.append(.init(p, l)); out.append(.init(q, Float((i &* 7919) % 1000) / 1000)) } } }
        guard !out.isEmpty, let m = Renderer.shared.device.makeBuffer(bytes: out, length: out.count * 16) else { return nil }; buffer = m; count = out.count / 2
    }
}

private struct CityU {
    var viewProj = matrix_identity_float4x4, shadow = (matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4), eye = SIMD4<Float>(), sunDir = SIMD4<Float>(), sun = SIMD4<Float>(), amb0 = SIMD4<Float>(), amb1 = SIMD4<Float>(), corona = SIMD4<Float>()
    var sky = SIMD4<Float>(), west = SIMD4<Float>(), east = SIMD4<Float>(), edge = SIMD4<Float>(), cloud = SIMD4<Float>(), water = SIMD4<Float>(), fog = SIMD4<Float>(), skyA = SIMD4<Float>(), skyB = SIMD4<Float>(), grid = SIMD4<Float>(), split = SIMD4<Float>(), depth = SIMD4<Float>()
    var right = SIMD4<Float>(), up = SIMD4<Float>(), fwd = SIMD4<Float>()
}
/// Keeps motion smooth by drawing fewer dots when the graphics chip falls behind, and more again when it has time.
final class Pace: @unchecked Sendable {
    private let lock = NSLock(); private var slow = 0.0, step = 0, rest = 0; private static let steps: [Float] = [1, 0.85, 0.72, 0.6, 0.5]
    var scale: Float { lock.lock(); defer { lock.unlock() }; return Self.steps[step] }
    func watch(_ cb: MTLCommandBuffer) { cb.addCompletedHandler { [self] c in add(c.gpuEndTime - c.gpuStartTime) } }
    func add(_ t: Double) { lock.lock(); defer { lock.unlock() }; slow = slow == 0 ? t : slow * 0.9 + t * 0.1; rest += 1; if rest < 25 { return }
        if slow > 0.0145, step < Self.steps.count - 1 { step += 1; rest = 0; slow = 0 } else if slow < 0.0075, step > 0, rest > 90 { step -= 1; rest = 0; slow = 0 } }
}
/// The lights of moving cars, sorted into squares again every frame.
private struct Beams { static let side = 24, cell: Float = 12, deep = 6; let lights: MTLBuffer, cells: MTLBuffer, count: Int
    init(_ all: [CityLightU], around eye: SIMD3<Float>, _ d: MTLDevice) {
        let n = Self.side, half = Float(n) * Self.cell / 2, c = SIMD2((eye.x / Self.cell).rounded(.down) * Self.cell - half, (eye.y / Self.cell).rounded(.down) * Self.cell - half), list = Array(all.prefix(600)); var ids = [UInt16](repeating: 0xFFFF, count: n * n * Self.deep + 4)
        for (i, l) in list.enumerated() where l.at.w > 1 { // a beam only reaches ahead of the car
            let m = SIMD2(l.at.x, l.at.y) + SIMD2(l.aim.x, l.aim.y) * l.at.w * 0.5 - c, r = l.at.w * 0.6, x0 = max(0, Int((m.x - r) / Self.cell)), x1 = min(n - 1, Int((m.x + r) / Self.cell)), y0 = max(0, Int((m.y - r) / Self.cell)), y1 = min(n - 1, Int((m.y + r) / Self.cell)); guard m.x + r > 0, m.y + r > 0, x0 <= x1, y0 <= y1 else { continue }
            for y in y0...y1 { for x in x0...x1 { let o = (y * n + x) * Self.deep; if let k = (0..<Self.deep).first(where: { ids[o + $0] == 0xFFFF }) { ids[o + k] = UInt16(i) } } } }
        count = list.count; lights = d.makeBuffer(bytes: list.isEmpty ? [CityLightU()] : list, length: max(1, list.count) * 48)!; cells = d.makeBuffer(bytes: ids, length: ids.count * 2)! }
}
private struct PostU { var a = SIMD4<Float>(), near = SIMD4<Float>(), far = SIMD4<Float>(), correct = SIMD4<Float>(), depth = SIMD4<Float>() }

/// Draws the city the way GTA IV lights it: one sun or moon with shadows, two ambient lights, lamps, then exposure, glow and colour.
final class CityRenderer: @unchecked Sendable {
    static let shared = CityRenderer()
    private static let hdr = MTLPixelFormat.rgba16Float, shadowSize = 2048, near: Float = 0.12, far: Float = 7000
    private let r = Renderer.shared, solid: MTLRenderPipelineState, blend: MTLRenderPipelineState, sky: MTLRenderPipelineState, water: MTLRenderPipelineState, corona: MTLRenderPipelineState, effects: MTLRenderPipelineState, shadow: MTLRenderPipelineState, shadowCut: MTLRenderPipelineState, distant: MTLRenderPipelineState, plain: MTLRenderPipelineState, plainBlend: MTLRenderPipelineState, plainSky: MTLRenderPipelineState
    private let copy: MTLRenderPipelineState, adapt: MTLRenderPipelineState, blur: MTLRenderPipelineState, final: MTLRenderPipelineState
    private let write: MTLDepthStencilState, read: MTLDepthStencilState, none: MTLDepthStencilState, cast: MTLDepthStencilState, shadowMap: MTLTexture, noise: MTLTexture, level: MTLTexture
    private var size = (0, 0), color: MTLTexture!, depth: MTLTexture!, flat: MTLTexture!, flatDepth: MTLTexture!, small: MTLTexture!, glowA: MTLTexture!, glowB: MTLTexture!, mirror: MTLTexture!, mirrorDepth: MTLTexture!, fresh = true
    let pace = Pace()
    /// Counts of the last frame, for the speed test.
    private(set) var draws = 0

    private init() {
        let dev = r.device, lib: MTLLibrary
        do { lib = try dev.makeLibrary(source: shaderSource + effectShaderSource + cityShaderSource, options: nil) } catch { fatalError("city shaders: \(error)") }
        func pipe(_ v: String, _ f: String?, color: MTLPixelFormat? = CityRenderer.hdr, samples: Int = Renderer.samples, depth: Bool = true, mix: Int = 0) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: v); d.fragmentFunction = f.flatMap { lib.makeFunction(name: $0) }; d.rasterSampleCount = samples; if depth { d.depthAttachmentPixelFormat = .depth32Float }
            if let color { let c = d.colorAttachments[0]!; c.pixelFormat = color; if mix > 0 { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = mix == 1 ? .sourceAlpha : .one; c.destinationRGBBlendFactor = mix == 1 || mix == 3 ? .oneMinusSourceAlpha : .one; c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one } }
            return try! dev.makeRenderPipelineState(descriptor: d)
        }
        plain = pipe("vmain", "cityFragment", samples: 1); plainBlend = pipe("vmain", "cityFragment", samples: 1, mix: 1); plainSky = pipe("fullVertex", "skyFragment", samples: 1); solid = pipe("vmain", "cityFragment"); blend = pipe("vmain", "cityFragment", mix: 1); sky = pipe("fullVertex", "skyFragment"); water = pipe("waterVertex", "waterFragment", mix: 1); corona = pipe("coronaVertex", "coronaFragment", mix: 2)
        distant = pipe("distantVertex", "coronaFragment", mix: 2); effects = pipe("fxVertex", "fxFragment", mix: 3)
        shadow = pipe("shadowVertex", nil, color: nil, samples: 1); shadowCut = pipe("shadowVertex", "shadowCut", color: nil, samples: 1)
        copy = pipe("fullVertex", "copyFragment", samples: 1, depth: false); blur = pipe("fullVertex", "blurFragment", samples: 1, depth: false); adapt = pipe("fullVertex", "adaptFragment", samples: 1, depth: false, mix: 1); final = pipe("fullVertex", "finalFragment", color: Renderer.colorFormat, samples: 1, depth: false)
        func state(_ f: MTLCompareFunction, _ w: Bool) -> MTLDepthStencilState { let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = f; d.isDepthWriteEnabled = w; return dev.makeDepthStencilState(descriptor: d)! }
        write = state(.greaterEqual, true); read = state(.greaterEqual, false); none = state(.always, false); cast = state(.lessEqual, true)
        let s = MTLTextureDescriptor(); s.textureType = .type2DArray; s.arrayLength = 3; s.pixelFormat = .depth32Float; s.width = Self.shadowSize; s.height = Self.shadowSize; s.usage = [.renderTarget, .shaderRead]; s.storageMode = .private; shadowMap = dev.makeTexture(descriptor: s)!
        let l = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.hdr, width: 1, height: 1, mipmapped: false); l.usage = [.renderTarget, .shaderRead]; l.storageMode = .private; level = dev.makeTexture(descriptor: l)!
        noise = Self.makeNoise(dev, r.queue)
    }

    /// Soft repeating noise: clouds in the first two channels, ripples (as slopes) in the others.
    private static func makeNoise(_ dev: MTLDevice, _ q: MTLCommandQueue) -> MTLTexture {
        let n = 512; var seed: UInt64 = 0x9E37_79B9; func rnd() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float(seed >> 40) / Float(1 << 24) }
        func field(_ first: Int, _ octaves: Int, _ fall: Float) -> [Float] {
            var out = [Float](repeating: 0, count: n * n), amp: Float = 1, sum: Float = 0, c = first
            for _ in 0..<octaves {
                let g = (0..<c * c).map { _ in rnd() }
                for y in 0..<n { let fy = Float(y) / Float(n) * Float(c), y0 = Int(fy), ty = fy - Float(y0), sy = ty * ty * (3 - 2 * ty)
                    for x in 0..<n { let fx = Float(x) / Float(n) * Float(c), x0 = Int(fx), tx = fx - Float(x0), sx = tx * tx * (3 - 2 * tx), x1 = (x0 + 1) % c, y1 = (y0 + 1) % c
                        let a = g[y0 * c + x0], b = g[y0 * c + x1], d = g[y1 * c + x0], e = g[y1 * c + x1]; out[y * n + x] += amp * (a + (b - a) * sx + (d + (e - d) * sx - a - (b - a) * sx) * sy) } }
                sum += amp; amp *= fall; c *= 2 }
            let lo = out.min()!, hi = out.max()!; return out.map { ($0 - lo) / (hi - lo) }
        }
        let a = field(5, 7, 0.55), b = field(13, 5, 0.6), h = field(8, 6, 0.62); var px = [UInt8](repeating: 0, count: n * n * 4)
        for y in 0..<n { for x in 0..<n { let i = y * n + x, sx = h[y * n + (x + 1) % n] - h[y * n + (x + n - 1) % n], sy = h[(y + 1) % n * n + x] - h[(y + n - 1) % n * n + x]
            for (k, v) in [a[i], b[i], 0.5 + sx * 9, 0.5 + sy * 9].enumerated() { px[i * 4 + k] = UInt8(max(0, min(255, v * 255))) } } }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: true); d.usage = .shaderRead; d.storageMode = .shared; let t = dev.makeTexture(descriptor: d)!
        t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: px, bytesPerRow: n * 4)
        if let cb = q.makeCommandBuffer(), let e = cb.makeBlitCommandEncoder() { e.generateMipmaps(for: t); e.endEncoding(); cb.commit(); cb.waitUntilCompleted() }
        return t
    }

    private func resize(_ w: Int, _ h: Int) {
        if size == (w, h) { return }; size = (w, h); fresh = true
        func make(_ f: MTLPixelFormat, _ w: Int, _ h: Int, ms: Bool = false, mips: Bool = false) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(1, w), height: max(1, h), mipmapped: mips); d.usage = ms ? .renderTarget : [.renderTarget, .shaderRead]; d.storageMode = ms ? .memoryless : .private; if ms { d.textureType = .type2DMultisample; d.sampleCount = Renderer.samples }; return r.device.makeTexture(descriptor: d)! }
        color = make(Self.hdr, w, h, ms: true); depth = make(.depth32Float, w, h, ms: true); flat = make(Self.hdr, w, h); flatDepth = make(.depth32Float, w, h); small = make(Self.hdr, w / 4, h / 4, mips: true); glowA = make(Self.hdr, w / 8, h / 8); glowB = make(Self.hdr, w / 8, h / 8); mirror = make(Self.hdr, w / 3, h / 3); mirrorDepth = make(.depth32Float, w / 3, h / 3)
    }

    /// `settled` takes the exposure straight to where it would end up, for still pictures.
    /// Where something is once its bones have moved. In cutscenes the bones alone can carry a prop far from its starting point, so that says nothing about whether it is in view.
    static func around(_ rigid: [simd_float4x4], _ g: GPUModel) -> SIMD4<Float>? {
        var lo = SIMD3<Float>(repeating: .infinity), hi = -lo; for m in rigid { let c = m.columns.3, p = SIMD3(c.x, c.y, c.z); if p.x.isFinite, p.y.isFinite, p.z.isFinite { lo = simd_min(lo, p); hi = simd_max(hi, p) } }
        guard lo.x <= hi.x else { return nil }; return .init((lo + hi) / 2, simd_distance(lo, hi) / 2 + simd_length(g.center) + max(g.radius, g.wheel.isEmpty ? 0 : 4))
    }
    func draw(_ cb: MTLCommandBuffer, _ f: SceneFrame, to out: MTLTexture, dt: Float, settled: Bool = false) {
        guard let look = f.city else { return }; let scale = settled ? 1 : pace.scale; resize(Int(Float(out.width) * scale), Int(Float(out.height) * scale)); draws = 0; if !settled { pace.watch(cb) }
        let cam = look.camera, l = look.light, aspect = Float(out.width) / Float(out.height), eye = cam.eye, end = look.weather.sight
        var u = CityU(); u.viewProj = cam.viewProj(aspect: aspect, near: Self.near, far: Self.far); u.eye = .init(eye, 1); u.sunDir = .init(look.sun, 0); u.sun = .init(l.sun, 0); u.amb0 = .init(l.ambient0, 0); u.amb1 = .init(l.ambient1, 0); u.corona = .init(l.corona, 0)
        u.sky = .init(l.sky, 0); u.west = .init(l.west, 0); u.east = .init(l.east, 0); u.edge = .init(l.edge, 0); u.cloud = .init(l.cloud, 0); u.water = l.water; u.fog = .init(min(l.fogStart, end * 0.2), end, look.night, look.drift)
        u.skyA = .init(l.skyPower, l.skyExposure, l.azimuthHeight, l.azimuthStrength); u.skyB = .init(l.sunSize, l.sunPower, look.night * max(0, 1 - look.weather.cover * 1.1), look.weather.cover)
        let grid = look.lamps; u.grid = .init(grid?.corner.x ?? 1e9, grid?.corner.y ?? 1e9, LampGrid.cell, Float(LampGrid.side)); u.split = .init(look.reach[0], look.reach[1], look.shadows ? look.reach[2] : 0, 1 / Float(Self.shadowSize))
        let t = tan(cam.fov * .pi / 360), q = cam.rotation; u.right = .init(q.act([1, 0, 0]), t * aspect); u.up = .init(q.act([0, 0, 1]), t); u.fwd = .init(q.act([0, 1, 0]), look.drift.truncatingRemainder(dividingBy: Signals.round))

        let hour = Int(look.time / 60) % 24, batches = f.batches.filter { $0.model.hours >> UInt32(max(0, hour)) & 1 == 1 }
        struct Ready { let item: SceneItem, skin: MTLBuffer?, rigid: [simd_float4x4], at: SIMD4<Float> }
        let items: [Ready] = f.items.map { it in
            let w = it.world * SIMD4<Float>(it.model.center, 1), at = SIMD4<Float>(w.x, w.y, w.z, max(it.model.radius, it.model.wheel.isEmpty ? 0 : 4))
            guard let sk = it.model.skeleton, !it.isWorld else { return .init(item: it, skin: nil, rigid: [it.world], at: at) }
            let rigid = (it.pose ?? sk.bind).map { it.world * $0 }, skin = zip(rigid, sk.inverseBind).enumerated().map { i, x in it.hidden.contains(i) ? simd_float4x4() : x.0 * x.1 }
            return .init(item: it, skin: r.device.makeBuffer(bytes: skin, length: 64 * skin.count), rigid: rigid, at: it.pose == nil ? at : Self.around(rigid, it.model) ?? at)
        }
        var bound: ObjectIdentifier?, picked = false
        func mesh(_ e: MTLRenderCommandEncoder, _ g: GPUMesh, _ u0: DrawU, _ n: Int, pictures: Bool) {
            var d = u0; if picked { d.tint.w = 2 }; e.setVertexBytes(&d, length: MemoryLayout<DrawU>.stride, index: 3); e.setVertexBuffer(g.vb, offset: 0, index: 0)
            if pictures { if g.screen { Telly.shared.seen() }; e.setFragmentBytes(&d, length: MemoryLayout<DrawU>.stride, index: 3); if let t = g.diffuse, bound != ObjectIdentifier(t) { e.setFragmentTexture(t, index: 0); bound = ObjectIdentifier(t) }; if let t = g.normal { e.setFragmentTexture(t, index: 1) }; if let t = g.spec { e.setFragmentTexture(t, index: 2) } }
            e.drawIndexedPrimitives(type: .triangle, indexCount: g.count, indexType: .uint16, indexBuffer: g.ib, indexBufferOffset: 0, instanceCount: n); draws += 1
        }
        func each(_ p: Ready, _ e: MTLRenderCommandEncoder, _ want: (GPUMesh) -> Bool, _ go: (GPUMesh, DrawU) -> Void) {
            picked = p.item.chosen; defer { picked = false }
            for g in p.item.model.meshes where want(g) { var d = g.u; if p.item.model.boat { d.boneCount = -1 }
                if g.skinned, p.skin != nil { d.skinned = 1; d.boneCount = Int32(p.item.model.boat ? -p.rigid.count : p.rigid.count); e.setVertexBuffer(p.skin, offset: 0, index: 2) } else { if p.item.hidden.contains(g.bone) { continue }; var m = p.rigid[min(p.skin == nil ? 0 : g.bone, p.rigid.count - 1)]; e.setVertexBytes(&m, length: 64, index: 2) }
                go(g, d) }
            for g in p.item.model.wheel where want(g) { for b in p.item.model.wheelBones where !p.item.hidden.contains(b) && b < p.rigid.count { var m = p.rigid[b]; if m.columns.3.x.isNaN { continue }; e.setVertexBytes(&m, length: 64, index: 2); go(g, g.u) } }
        }

        // Shadows, in three rings of growing size.
        var eye4 = SIMD4<Float>(eye, 1)
        if look.shadows {
            let z = look.sun, x = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), z)), y = simd_cross(z, x)
            for k in 0..<3 {
                let from = k == 0 ? 0 : look.reach[k - 1] * 0.9, to = look.reach[k], corner = sqrt(1 + t * t + t * t * aspect * aspect), mid = min(to, (from + to) / 2 * corner * corner), radius = max(to * corner == 0 ? 1 : simd_length(SIMD2(to - mid, to * sqrt(corner * corner - 1))), mid - from)
                let c = eye + q.act([0, 1, 0]) * mid, texel = 2 * radius / Float(Self.shadowSize), sx = (simd_dot(c, x) / texel).rounded() * texel - simd_dot(eye, x), sy = (simd_dot(c, y) / texel).rounded() * texel - simd_dot(eye, y), sz = simd_dot(c - eye, z), deep = radius + 260
                let m = simd_float4x4(rows: [.init(x / radius, -sx / radius), .init(y / radius, -sy / radius), .init(-z / (deep + radius), (sz + deep) / (deep + radius)), .init(0, 0, 0, 1)])
                if k == 0 { u.shadow.0 = m } else if k == 1 { u.shadow.1 = m } else { u.shadow.2 = m }
                let p = MTLRenderPassDescriptor(); p.depthAttachment.texture = shadowMap; p.depthAttachment.slice = k; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = .store
                guard let e = cb.makeRenderCommandEncoder(descriptor: p) else { return }
                e.setDepthStencilState(cast); e.setDepthBias(2, slopeScale: 2.2, clamp: 0.02); e.setCullMode(.none); var vp = m; e.setVertexBytes(&vp, length: 64, index: 1); e.setVertexBytes(&eye4, length: 16, index: 4); bound = nil
                func inside(_ b: SIMD4<Float>) -> Bool { let d = SIMD3(b.x, b.y, b.z) - eye; return abs(simd_dot(d, x) - sx) < radius + b.w && abs(simd_dot(d, y) - sy) < radius + b.w && simd_dot(d, z) - sz > -radius - b.w && b.w > [0.05, 0.35, 1.6][k] }
                func casts(_ g: GPUMesh) -> Bool { !g.blended && (g.u.mode < 2 || g.u.mode == 3) }
                // Solid things first and cut-outs second, so the pipeline changes once.
                for cut in [false, true] { e.setRenderPipelineState(cut ? shadowCut : shadow)
                    for b in batches where b.bounds.contains(where: inside) { e.setVertexBuffer(b.buffer, offset: 0, index: 2); for g in b.model.meshes where casts(g) && (g.u.mode == 1) == cut { var d = g.u; d.skinned = 0; mesh(e, g, d, b.count, pictures: cut) } }
                    for p in items where inside(p.at) { each(p, e, { casts($0) && ($0.u.mode == 1) == cut }) { mesh(e, $0, $1, 1, pictures: cut) } } }
                e.endEncoding()
            }
        }

        let empty = grid ?? LampGrid([], around: .init(repeating: 1e6)); u.sunDir.w = 1 / Float(size.0); u.corona.w = 1 / Float(size.1)
        let beams = Beams(look.night > 0.02 ? look.beams : [], around: eye, r.device); var fu = FrameU(); fu.eye = u.eye
        let spots = Array(look.spots.prefix(24)), own = r.device.makeBuffer(length: 16 + 24 * MemoryLayout<LightU>.stride, options: .storageModeShared)!; own.contents().storeBytes(of: Int32(spots.count), as: Int32.self); own.contents().storeBytes(of: look.lampPower, toByteOffset: 4, as: Float.self); spots.withUnsafeBytes { if $0.count > 0 { (own.contents() + 16).copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
        func begin(_ p: MTLRenderPassDescriptor) -> MTLRenderCommandEncoder? {
            guard let e = cb.makeRenderCommandEncoder(descriptor: p) else { return nil }
            fu.viewProj = u.viewProj; e.setVertexBytes(&fu, length: 208, index: 1)
            e.setVertexBytes(&u, length: MemoryLayout<CityU>.stride, index: 4); e.setFragmentBytes(&u, length: MemoryLayout<CityU>.stride, index: 4); e.setFragmentTexture(noise, index: 3); e.setFragmentTexture(shadowMap, index: 4)
            e.setFragmentBuffer(empty.lights, offset: 0, index: 5); e.setFragmentBuffer(empty.cells, offset: 0, index: 6); e.setFragmentBuffer(empty.glow, offset: 0, index: 7); e.setFragmentBuffer(beams.lights, offset: 0, index: 8); e.setFragmentBuffer(beams.cells, offset: 0, index: 9); e.setFragmentBuffer(own, offset: 0, index: 10); e.setVertexBuffer(empty.lights, offset: 0, index: 5)
            e.setFrontFacing(.counterClockwise); e.setCullMode(.none); bound = nil; return e
        }
        func scene(_ e: MTLRenderCommandEncoder, _ pass: Int, _ list: [StaticBatch], _ things: [Ready], back: MTLCullMode) {
            e.setDepthStencilState(pass == 0 ? write : read); e.setDepthBias(pass == 0 ? 0 : 64, slopeScale: pass == 0 ? 0 : 1, clamp: 0)
            for b in list { e.setVertexBuffer(b.buffer, offset: 0, index: 2); for g in b.model.meshes where g.blended == (pass == 1) { e.setCullMode(g.u.mode == 1 ? .none : back); var d = g.u; d.skinned = 0; mesh(e, g, d, b.count, pictures: true) } }
            e.setCullMode(.none); for p in things { each(p, e, { $0.blended == (pass == 1) }) { mesh(e, $0, $1, 1, pictures: true) } }
        }

        // What the sea and rivers mirror: the city upside down, small and without fine detail.
        let real = u.viewProj, wet = look.water != nil && look.reflections && eye.z > 0 && look.nearWater
        if wet {
            var flip = matrix_identity_float4x4; flip.columns.2.z = -1; flip.columns.3.z = -2 * eye.z; u.viewProj = real * flip; u.depth = .init(0, 0, 0, 1)
            let p = MTLRenderPassDescriptor(), c = p.colorAttachments[0]!; c.texture = mirror; c.loadAction = .dontCare; c.storeAction = .store; p.depthAttachment.texture = mirrorDepth; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 0; p.depthAttachment.storeAction = .dontCare
            guard let e = begin(p) else { return }
            let up = Sides(.init(viewProj: real)), list = batches.filter { b in b.model.radius > 5 && b.bounds.contains { q in q.z + q.w > 0 && q.w > simd_distance(SIMD3(q.x, q.y, q.z), eye) * 0.012 && up.sees(.init(q.x - eye.x, q.y - eye.y, -q.z - eye.z, q.w)) } }
            e.setRenderPipelineState(plain); scene(e, 0, list, [], back: .front); e.setRenderPipelineState(plainSky); e.setCullMode(.none); e.setDepthStencilState(read); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.setRenderPipelineState(plainBlend); scene(e, 1, list, [], back: .front); e.endEncoding(); u.viewProj = real
        }
        u.depth = .init(0, 0, wet ? 1 : 0, 0)

        // The scene itself.
        let p = MTLRenderPassDescriptor(), c0 = p.colorAttachments[0]!; c0.texture = color; c0.resolveTexture = flat; c0.loadAction = .dontCare; c0.storeAction = .multisampleResolve
        p.depthAttachment.texture = depth; p.depthAttachment.resolveTexture = flatDepth; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 0; p.depthAttachment.storeAction = .multisampleResolve
        guard let e = begin(p) else { return }; e.setFragmentTexture(mirror, index: 5)
        let sides = Sides(fu); func worth(_ b: SIMD4<Float>) -> Bool { b.w > simd_distance(SIMD3(b.x, b.y, b.z), eye) * 0.0022 && sides.sees(b) }
        let seen = batches.filter { $0.bounds.contains(where: worth) }, here = items.filter { sides.sees($0.at) }
        e.setRenderPipelineState(solid); scene(e, 0, seen, here, back: .back)
        e.setRenderPipelineState(sky); e.setDepthStencilState(read); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let w = look.water { e.setRenderPipelineState(water); e.setDepthStencilState(write); e.setVertexBuffer(w, offset: 0, index: 0); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: w.length / 16) }
        e.setRenderPipelineState(blend); scene(e, 1, seen, here, back: .back)
        if let grid, grid.count > 0 { e.setDepthBias(0, slopeScale: 0, clamp: 0); e.setRenderPipelineState(corona); e.setDepthStencilState(read); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: grid.count) }
        if look.night > 0.02 { e.setDepthBias(0, slopeScale: 0, clamp: 0); e.setDepthStencilState(read); if beams.count > 0 { e.setRenderPipelineState(corona); e.setVertexBuffer(beams.lights, offset: 0, index: 5); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: beams.count) }
            if let d = look.distant { var k = SIMD4<Float>(look.traffic ? 1 : 0, 0, 0, 0); e.setRenderPipelineState(distant); e.setVertexBuffer(d.buffer, offset: 0, index: 0); e.setVertexBytes(&k, length: 16, index: 1); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: d.count * 6) } }
        // The far lights use the camera's slot for themselves, so put it back.
        if let fx = f.fx { e.setRenderPipelineState(effects); e.setDepthStencilState(read); e.setVertexBytes(&fu, length: 208, index: 1); let base = (l.sun * max(0, look.sun.z) * 0.35 + (l.ambient0 + l.ambient1) * 0.5) * 0.45, grey = simd_dot(base, [0.2125, 0.7154, 0.0721]), n = look.night
            // Lamps and windows light smoke at night, so it is warmer and brighter than the sky alone would make it.
            fx.draw(e, lit: simd_mix(base, SIMD3(1.12, 1, 0.84) * grey * 2, .init(repeating: 0.65 * n)), glow: 0.45 + 3.6 * n, hdr: true) }
        e.endEncoding()

        // Exposure, glow and colour.
        func pass(_ to: MTLTexture, _ s: MTLRenderPipelineState, load: MTLLoadAction = .dontCare, _ body: (MTLRenderCommandEncoder) -> Void) { let p = MTLRenderPassDescriptor(), c = p.colorAttachments[0]!; c.texture = to; c.loadAction = load; c.storeAction = .store; if let e = cb.makeRenderCommandEncoder(descriptor: p) { e.setRenderPipelineState(s); body(e); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding() } }
        pass(small, copy) { $0.setFragmentTexture(flat, index: 0) }
        if let b = cb.makeBlitCommandEncoder() { b.generateMipmaps(for: small); b.endEncoding() }
        // The game's scripts tune colour strength and gamma a little further (visualSettings.dat).
        let plain = Self.near / (Self.far - Self.near)
        var post = PostU(a: .init(l.exposure, l.threshold, l.grey, l.bloom), near: .init(min(1.25, l.near.x * 1.29), l.near.y, l.near.z * 1.15, 0), far: .init(min(1.25, l.far.x * 1.29), l.far.y, l.far.z * 1.15, 0), correct: .init(l.correct, look.night), depth: .init(l.depth.x, l.depth.y, plain * Self.far, plain))
        var range = SIMD4<Float>(l.lumMin, l.lumMax, fresh || settled || look.jumped ? 1 : 1 - exp(-dt * 2.2), 0)
        pass(level, adapt, load: fresh ? .clear : .load) { $0.setFragmentTexture(small, index: 0); $0.setFragmentBytes(&post, length: MemoryLayout<PostU>.stride, index: 0); $0.setFragmentBytes(&range, length: 16, index: 1) }; fresh = false
        var step = SIMD4<Float>(1 / Float(glowA.width), 0, 1, 0); pass(glowA, blur) { $0.setFragmentTexture(small, index: 0); $0.setFragmentBytes(&step, length: 16, index: 0) }
        step = .init(0, 1 / Float(glowA.height), 0, 0); pass(glowB, blur) { $0.setFragmentTexture(glowA, index: 0); $0.setFragmentBytes(&step, length: 16, index: 0) }
        let blurred = f.focus.map { $0.blur > 0 } ?? false; if blurred { Lens.shared.fit(out.width, out.height) }
        pass(blurred ? Lens.shared.color : out, final) { $0.setFragmentTexture(flat, index: 0); $0.setFragmentTexture(glowB, index: 1); $0.setFragmentTexture(level, index: 2); $0.setFragmentTexture(flatDepth, index: 3); $0.setFragmentBytes(&post, length: MemoryLayout<PostU>.stride, index: 0) }
        if blurred, let focus = f.focus { Lens.shared.apply(cb, flatDepth, near: Self.near, far: Self.far, focus, to: out) } else { Lens.shared.measure(cb, flatDepth, near: Self.near, far: Self.far) }
    }
}
