import Foundation
import Metal
import simd

let shaderSource = """
#include <metal_stdlib>
using namespace metal;
struct VIn { packed_float3 pos; packed_float3 nrm; packed_float2 uv; uchar4 color; uchar4 weights; ushort4 bones; uint pad; };
struct Light { float4 posRange; float4 color; float4 dirCos; };
struct Frame { float4x4 viewProj; float4 eye; float4 ambientTop; float4 ambientBottom; float4 keyDir; float4 keyColor; float4 fog; int lightCount; float exposure; int2 pad; Light lights[24]; };
struct Draw { float4 tint; float4 spec; int mode; int skinned; int hasNormal; int hasSpec; int hasDiffuse; int boneCount; int worldLit; int pad; };
struct VOut { float4 pos [[position]]; float3 world; float3 nrm; float2 uv; float4 color; };

vertex VOut vmain(uint id [[vertex_id]], uint inst [[instance_id]], const device VIn* v [[buffer(0)]], constant Frame& f [[buffer(1)]],
                  const device float4x4* bones [[buffer(2)]], constant Draw& d [[buffer(3)]]) {
  VIn x = v[id]; float4x4 m;
  if (d.skinned) {
    float4 w = float4(x.weights) / 255.0; w /= max(dot(w, float4(1)), 1e-3);
    int4 b = min(int4(x.bones), int4(abs(d.boneCount) - 1));
    m = bones[b.x] * w.x + bones[b.y] * w.y + bones[b.z] * w.z + bones[b.w] * w.w;
  } else m = bones[inst];
  // Work relative to the camera: map positions are thousands of metres out, where floats are too coarse for skin and hair.
  m[3].xyz -= f.eye.xyz * m[3].w;
  VOut o; float4 p = m * float4(float3(x.pos), 1); o.world = p.xyz; o.pos = f.viewProj * p;
  o.nrm = (m * float4(float3(x.nrm), 0)).xyz; o.uv = float2(x.uv); o.color = float4(x.color.zyxw) / 255.0; return o;
}
static float3 bump(float3 N, float3 P, float2 uv, float3 t) {
  float3 a = dfdx(P), b = dfdy(P); float2 u = dfdx(uv), v = dfdy(uv);
  float3 bp = cross(b, N), ap = cross(N, a);
  float3 T = bp * u.x + ap * v.x, B = bp * u.y + ap * v.y;
  float s = 1.0 / sqrt(max(max(dot(T, T), dot(B, B)), 1e-20));
  return normalize(T * s * t.x + B * s * t.y + N * t.z);
}
fragment float4 fmain(VOut i [[stage_in]], bool front [[front_facing]], constant Frame& f [[buffer(1)]], constant Draw& d [[buffer(3)]],
                      texture2d<float> diff [[texture(0)]], texture2d<float> nm [[texture(1)]], texture2d<float> sm [[texture(2)]]) {
  constexpr sampler s(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
  float4 c = d.hasDiffuse ? diff.sample(s, i.uv) : float4(0.55, 0.55, 0.55, 1);
  if (d.mode == 1 && c.a < 0.35) discard_fragment();
  if (d.mode == 2 && d.worldLit) c.a *= i.color.a;
  if (d.mode == 2 && c.a < 0.01) discard_fragment();
  // Dirt overlays pack several stain masks into one picture; the material says which to use, the vertices give the colour.
  if (d.mode == 4) return float4(min3(i.color.r, i.color.g, i.color.b) > 0.95 ? float3(0) : pow(i.color.rgb, 1.2), saturate(dot(c, d.spec)) * i.color.a);
  c.rgb = pow(c.rgb, 2.2) * d.tint.rgb;
  if (d.mode == 3) { if (!front && !d.worldLit) discard_fragment(); return float4(pow(c.rgb * f.exposure, 1 / 2.2), c.a); }
  float3 N = dot(i.nrm, i.nrm) > 1e-4 ? normalize(i.nrm) : normalize(cross(dfdx(i.world), dfdy(i.world))), V = normalize(-i.world); if (!front) N = -N;
  if (d.hasNormal) { float3 t = nm.sample(s, i.uv).xyz * 2 - 1; N = bump(N, i.world, i.uv, float3(t.xy, max(t.z, 0.2))); }
  float gloss = d.hasSpec ? dot(sm.sample(s, i.uv).rgb, float3(0.333)) : 0.0;
  float occlusion = d.worldLit ? mix(0.55, 1.0, max(i.color.r, i.color.g)) : 1.0;
  float3 light = mix(f.ambientBottom.rgb, f.ambientTop.rgb, N.z * 0.5 + 0.5) * occlusion, spec = 0;
  float k = saturate(dot(N, f.keyDir.xyz) * 0.6 + 0.4); light += f.keyColor.rgb * k * k * occlusion;
  spec += f.keyColor.rgb * pow(saturate(dot(N, normalize(f.keyDir.xyz + V))), 32.0) * gloss * 0.5;
  for (int q = 0; q < f.lightCount; q++) {
    Light l = f.lights[q]; float3 L = (l.posRange.xyz - f.eye.xyz) - i.world; float dist = length(L); L /= max(dist, 1e-3);
    float a = saturate(1 - dist / l.posRange.w); a *= a;
    a *= smoothstep(l.dirCos.w, mix(l.dirCos.w, 1.0, 0.5), dot(-L, l.dirCos.xyz));
    light += l.color.rgb * a * saturate(dot(N, L) * 0.85 + 0.15);
    spec += l.color.rgb * a * pow(saturate(dot(N, normalize(L + V))), 32.0) * gloss * 0.5;
  }
  float3 o = (c.rgb * light + spec) * f.exposure;
  float fogAmount = saturate((length(i.world) - f.fog.w * 0.4) / f.fog.w); o = mix(o, f.fog.rgb, fogAmount * fogAmount);
  o = o * (2.51 * o + 0.03) / (o * (2.43 * o + 0.59) + 0.14);
  return float4(pow(saturate(o), 1 / 2.2), d.mode == 2 ? c.a : 1);
}
"""

struct LightU { var posRange = SIMD4<Float>(), color = SIMD4<Float>(), dirCos = SIMD4<Float>() }
struct FrameU {
    var viewProj = matrix_identity_float4x4, eye = SIMD4<Float>(), ambientTop = SIMD4<Float>(0.5, 0.52, 0.56, 0), ambientBottom = SIMD4<Float>(0.22, 0.2, 0.19, 0)
    var keyDir = SIMD4<Float>(0.4, -0.5, 0.77, 0), keyColor = SIMD4<Float>(0.85, 0.8, 0.72, 0), fog = SIMD4<Float>(0.05, 0.06, 0.08, 1e6)
    var lightCount: Int32 = 0, exposure: Float = 1, pad = SIMD2<Int32>()
}
struct DrawU { var tint = SIMD4<Float>.one, spec = SIMD4<Float>(); var mode: Int32 = 0, skinned: Int32 = 0, hasNormal: Int32 = 0, hasSpec: Int32 = 0, hasDiffuse: Int32 = 0, boneCount: Int32 = 1, worldLit: Int32 = 0, pad: Int32 = 0 }

final class GPUMesh { let vb: MTLBuffer, ib: MTLBuffer, count: Int, skinned: Bool, bone: Int, vertexCount: Int
    var u = DrawU(), diffuse: MTLTexture?, normal: MTLTexture?, spec: MTLTexture?, blended = false, screen = false, shader = "", textureName = ""
    init(vb: MTLBuffer, ib: MTLBuffer, count: Int, skinned: Bool, bone: Int, vertexCount: Int) { self.vb = vb; self.ib = ib; self.count = count; self.skinned = skinned; self.bone = bone; self.vertexCount = vertexCount } }

final class GPUModel { var name = ""; var meshes: [GPUMesh] = []; var skeleton: Skeleton?; var radius: Float = 1, center = SIMD3<Float>(), size = SIMD3<Float>(2, 5, 1.5)
    /// Wheel mesh drawn at each of these bones.
    var wheel: [GPUMesh] = [], wheelBones: [Int] = []
    /// The front fork of a motorbike; empty for everything else.
    private(set) lazy var forks: [Int] = skeleton?.bones.indices.filter { skeleton!.bones[$0].name.lowercased().hasPrefix("forks_") } ?? []
    private(set) lazy var boat: Bool = skeleton?.bones.contains { $0.name.lowercased() == "rudder" } ?? false
    var lamps: [Lamp] = [], hours: UInt32 = 0xFFFFFF }

struct SceneItem { let model: GPUModel; let world: simd_float4x4; let pose: [simd_float4x4]?; var hidden: Set<Int> = []; var isWorld = false, chosen = false }
struct StaticBatch { let model: GPUModel; let buffer: MTLBuffer; let count: Int
    /// Centre and radius of each copy, to skip what the camera can't see.
    let bounds: [SIMD4<Float>]
    /// Part of a room.
    var indoors = false
    init(model: GPUModel, buffer: MTLBuffer, count: Int) {
        self.model = model; self.buffer = buffer; self.count = count; let m = buffer.contents().assumingMemoryBound(to: simd_float4x4.self)
        bounds = (0..<count).map { let p = m[$0] * SIMD4<Float>(model.center, 1); return .init(p.x, p.y, p.z, model.radius) }
    }
}
extension StaticBatch {
    /// How far above a point something solid of this is, if anything is.
    func above(_ p: SIMD3<Float>) -> Float? {
        var best: Float?; let m = buffer.contents().assumingMemoryBound(to: simd_float4x4.self)
        for (i, b) in bounds.enumerated() where simd_length(SIMD2(b.x - p.x, b.y - p.y)) < b.w && b.z + b.w > p.z {
            for g in model.meshes where !g.blended && g.u.mode == 0 { let v = g.vb.contents().assumingMemoryBound(to: Vertex.self), x = g.ib.contents().assumingMemoryBound(to: UInt16.self), t = m[i]
                func at(_ k: Int) -> SIMD3<Float> { let q = v[Int(x[k])], w = t * SIMD4<Float>(q.px, q.py, q.pz, 1); return .init(w.x, w.y, w.z) - p }
                for k in stride(from: 0, to: g.count - 2, by: 3) { let a = at(k), b = at(k + 1), c = at(k + 2), d = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y); if abs(d) < 1e-7 { continue }
                    let u = (-a.x * (c.y - a.y) + (c.x - a.x) * a.y) / d, w = (-(b.x - a.x) * a.y + a.x * (b.y - a.y)) / d; guard u >= 0, w >= 0, u + w <= 1 else { continue }; let z = a.z + u * (b.z - a.z) + w * (c.z - a.z); if z > 0.05, z < best ?? .infinity { best = z } } } }
        return best
    }
}
/// The four sides of the camera's view.
struct Sides { private let planes: [SIMD4<Float>], eye: SIMD3<Float>
    init(_ f: FrameU) { let t = f.viewProj.transpose, c = t.columns; eye = .init(f.eye.x, f.eye.y, f.eye.z)
        planes = [c.3 + c.0, c.3 - c.0, c.3 + c.1, c.3 - c.1].map { $0 / simd_length(SIMD3($0.x, $0.y, $0.z)) } }
    func sees(_ b: SIMD4<Float>) -> Bool { let p = SIMD4<Float>(SIMD3(b.x, b.y, b.z) - eye, 1); return planes.allSatisfy { simd_dot($0, p) > -b.w } }
}

struct ViewCamera { var eye = SIMD3<Float>(0, -3, 1.5), rotation = noRotation, fov: Float = 45
    /// Looks along +Y with +Z up, as the game does. Takes positions relative to the eye; depth runs from 1 (near) to 0 (far), which keeps it precise.
    func viewProj(aspect: Float, near: Float = 0.05, far: Float = 3000) -> simd_float4x4 {
        let f = rotation.act([0, 1, 0]), r = rotation.act([1, 0, 0]), u = rotation.act([0, 0, 1])
        let view = simd_float4x4(rows: [.init(r, 0), .init(u, 0), .init(-f, 0), .init(0, 0, 0, 1)])
        let y = 1 / tan(fov * .pi / 360), z = near / (far - near)
        return simd_float4x4(.init(y / aspect, 0, 0, 0), .init(0, y, 0, 0), .init(0, 0, z, -1), .init(0, 0, z * far, 0)) * view
    }
}

final class Renderer: @unchecked Sendable {
    nonisolated(unsafe) static var drawAll = false   // checks only: also draw what's off camera
    static let shared = Renderer()
    let device = MTLCreateSystemDefaultDevice()!, queue: MTLCommandQueue
    private let opaque: MTLRenderPipelineState, blend: MTLRenderPipelineState, effects: MTLRenderPipelineState, depthOn: MTLDepthStencilState, depthRead: MTLDepthStencilState
    static let colorFormat = MTLPixelFormat.bgra8Unorm, samples = 4

    private init() {
        queue = device.makeCommandQueue()!
        let lib = try! device.makeLibrary(source: shaderSource + effectShaderSource, options: nil)
        let device = self.device
        func pipe(_ b: Bool) -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: "vmain"); d.fragmentFunction = lib.makeFunction(name: "fmain")
            d.rasterSampleCount = Self.samples; d.depthAttachmentPixelFormat = .depth32Float
            let c = d.colorAttachments[0]!; c.pixelFormat = Self.colorFormat
            if b { c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .sourceAlpha; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .one }
            return try! device.makeRenderPipelineState(descriptor: d)
        }
        opaque = pipe(false); blend = pipe(true)
        do { let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: "fxVertex"); d.fragmentFunction = lib.makeFunction(name: "fxFragment"); d.rasterSampleCount = Self.samples; d.depthAttachmentPixelFormat = .depth32Float
            let c = d.colorAttachments[0]!; c.pixelFormat = Self.colorFormat; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha; effects = try! device.makeRenderPipelineState(descriptor: d) }
        func depth(_ w: Bool) -> MTLDepthStencilState { let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = .greaterEqual; d.isDepthWriteEnabled = w; return device.makeDepthStencilState(descriptor: d)! }
        depthOn = depth(true); depthRead = depth(false)
    }

    func texture(_ t: TextureData) -> MTLTexture? {
        let f: MTLPixelFormat
        switch t.format { case 0x31545844: f = .bc1_rgba; case 0x33545844: f = .bc2_rgba; case 0x35545844: f = .bc3_rgba; case 50: f = .r8Unorm; case 21, 22: f = .bgra8Unorm; default: return nil }
        let block = Models.blockBytes(t.format); if block > 0, !device.supportsBCTextureCompression { return unpacked(t) }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: t.width, height: t.height, mipmapped: false)
        // Metal needs whole blocks at each level; stop before levels smaller than one.
        var levels = 0, off = 0; for l in 0..<t.levels where levels == l { let w = t.width >> l, h = t.height >> l; if (block > 0 && min(w, h) < 4 && l > 0) || max(w, h) < 1 { break }; levels += 1 }
        d.mipmapLevelCount = max(1, levels); d.usage = .shaderRead; d.storageMode = .shared
        if f == .r8Unorm { d.swizzle = .init(red: .red, green: .red, blue: .red, alpha: .one) }
        guard let x = device.makeTexture(descriptor: d) else { return nil }
        t.data.withUnsafeBytes { p in
            for l in 0..<max(1, levels) {
                let w = max(1, t.width >> l), h = max(1, t.height >> l), size = Models.levelSize(t.format, w, h); guard off + size <= p.count else { break }
                x.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: l, withBytes: p.baseAddress! + off, bytesPerRow: block > 0 ? (w + 3) / 4 * block : size / h); off += size
            }
        }
        return x
    }

    /// For iPhones and iPads that can't show the game's packed pictures: unpacked, and without the largest sizes, which would take too much memory.
    private func unpacked(_ t: TextureData) -> MTLTexture? {
        var first = 0; while first + 1 < t.levels, max(t.width, t.height) >> first > 256 { first += 1 }; var last = first; while last + 1 < t.levels, min(t.width, t.height) >> (last + 1) >= 4 { last += 1 }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: max(1, t.width >> first), height: max(1, t.height >> first), mipmapped: false); d.mipmapLevelCount = last - first + 1; d.usage = .shaderRead; d.storageMode = .shared
        guard let x = device.makeTexture(descriptor: d) else { return nil }; for l in first...last { guard let p = t.pixels(level: l) else { break }; x.replace(region: MTLRegionMake2D(0, 0, p.width, p.height), mipmapLevel: l - first, withBytes: p.bytes, bytesPerRow: p.width * 4) }; if t.format != 0x31545844 { x.label = "soft" }; return x
    }

    func mesh(_ m: Mesh, lookup: (String) -> MTLTexture?, paint: [SIMD3<Float>] = [], world: Bool = false) -> GPUMesh? {
        guard let vb = device.makeBuffer(bytes: m.vertices, length: m.vertices.count * MemoryLayout<Vertex>.stride),
              let ib = device.makeBuffer(bytes: m.indices, length: m.indices.count * 2) else { return nil }
        let g = GPUMesh(vb: vb, ib: ib, count: m.indices.count, skinned: m.skinned, bone: m.bone, vertexCount: m.vertices.count), s = m.material.shader
        g.shader = s; g.textureName = m.material.textures[Material.diffuse] ?? ""
        g.diffuse = m.material.textures[Material.diffuse].flatMap(lookup); g.normal = m.material.textures[Material.bump].flatMap(lookup); g.spec = m.material.textures[Material.spec].flatMap(lookup)
        g.screen = g.diffuse != nil && g.diffuse === Telly.shared.picture; g.u.hasDiffuse = g.diffuse == nil ? 0 : 1; g.u.hasNormal = g.normal == nil ? 0 : 1; g.u.hasSpec = g.spec == nil ? 0 : 1; g.u.worldLit = world ? 1 : 0
        if s.contains("glass") || s.contains("alpha") || s.contains("decal") || s.contains("lightsemissive") { g.u.mode = 2; g.blended = true }
        else if s.contains("hair") || s.contains("cutout") || s.contains("fence") || s.contains("tree") { g.u.mode = 1 }
        if !s.contains("vehicle"), !s.contains("ped"), !s.contains("hair") {
            let soft = g.diffuse?.label == "soft" || g.diffuse?.pixelFormat == .bc3_rgba || g.diffuse?.pixelFormat == .bc2_rgba
            var k = m.material.bucket; if s.contains("tree") || k > 3 { k = 3 }; if s.contains("emissive"), soft { k = 1 }
            g.u.mode = k == 0 ? 0 : k == 3 ? 1 : 2; g.blended = k == 1 || k == 2
            if s.contains("emissive") { g.u.mode = 3; if k == 3 { g.blended = true } }
        }
        if s.contains("emissive") { g.u.spec.x = m.material.values[joaat("emissiveMultiplier")]?.x ?? 1; if s.contains("night") { g.u.pad = 1 } }
        else if s.contains("vehicle_paint") || s.contains("chrome") { g.u.pad = 2 } else if s.contains("glass"), !g.textureName.lowercased().contains("blades") { g.u.pad = 3 } // a turning rotor is a blurred picture on what the game calls glass
        if s.contains("decal_dirt") { g.u.mode = 4; g.blended = true; let k = m.material.values[joaat("dirtDecalMask")] ?? .init(0.33, 0.33, 0.33, 0); g.u.spec = k }
        if s.contains("vehicle_paint"), let c = paint.first {
            let second = s.contains("paint2") || s.contains("paint3"); let k = second && paint.count > 1 ? paint[1] : c
            g.u.tint = .init(pow(k.x, 2.2), pow(k.y, 2.2), pow(k.z, 2.2), 1)
        }
        return g
    }

    func draw(_ enc: MTLRenderCommandEncoder, frame: FrameU, lights: [LightU], items: [SceneItem], batches: [StaticBatch], fx: FxCloud? = nil) {
        var f = frame; let ls = Array(lights.prefix(24)); f.lightCount = Int32(ls.count)
        let head = 208, size = head + 24 * MemoryLayout<LightU>.stride
        let fb = device.makeBuffer(length: size, options: .storageModeShared)!
        withUnsafeBytes(of: &f) { fb.contents().copyMemory(from: $0.baseAddress!, byteCount: min(head, $0.count)) }
        ls.withUnsafeBytes { if $0.count > 0 { (fb.contents() + head).copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
        enc.setVertexBuffer(fb, offset: 0, index: 1); enc.setFragmentBuffer(fb, offset: 0, index: 1)
        enc.setCullMode(.none); enc.setFrontFacing(.counterClockwise)

        struct Prepared { let item: SceneItem; let skin: MTLBuffer?; let rigid: [simd_float4x4] }
        let prepared: [Prepared] = items.map { it in
            guard let sk = it.model.skeleton, !it.isWorld else { return .init(item: it, skin: device.makeBuffer(bytes: [it.world], length: 64), rigid: [it.world]) }
            let rigid = (it.pose ?? sk.bind).map { it.world * $0 }
            let skin = zip(rigid, sk.inverseBind).enumerated().map { i, x in it.hidden.contains(i) ? simd_float4x4() : x.0 * x.1 }
            return .init(item: it, skin: device.makeBuffer(bytes: skin, length: 64 * skin.count), rigid: rigid)
        }
        func submit(_ g: GPUMesh, _ instances: Int) {
            if g.screen { Telly.shared.seen() }; enc.setVertexBuffer(g.vb, offset: 0, index: 0)
            enc.setFragmentTexture(g.diffuse, index: 0); enc.setFragmentTexture(g.normal, index: 1); enc.setFragmentTexture(g.spec, index: 2)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: g.count, indexType: .uint16, indexBuffer: g.ib, indexBufferOffset: 0, instanceCount: instances)
        }
        let sides = Sides(frame), seen = Self.drawAll ? batches : batches.filter { $0.bounds.contains(where: sides.sees) }
        for pass in 0..<2 {
            enc.setRenderPipelineState(pass == 0 ? opaque : blend); enc.setDepthStencilState(pass == 0 ? depthOn : depthRead)
            enc.setDepthBias(pass == 0 ? 0 : 64, slopeScale: pass == 0 ? 0 : 1, clamp: 0)
            for b in seen { for g in b.model.meshes where g.blended == (pass == 1) {
                // The game never shows the map from behind; far-away stand-ins and signs rely on that. Leaves and fences are two-sided.
                enc.setCullMode(g.u.mode == 1 ? .none : .back)
                var u = g.u; u.skinned = 0; enc.setVertexBytes(&u, length: MemoryLayout<DrawU>.stride, index: 3); enc.setFragmentBytes(&u, length: MemoryLayout<DrawU>.stride, index: 3)
                enc.setVertexBuffer(b.buffer, offset: 0, index: 2); submit(g, b.count)
            } }
            enc.setCullMode(.none)
            for p in prepared {
                for g in p.item.model.meshes where g.blended == (pass == 1) {
                    var u = g.u
                    if g.skinned { u.skinned = 1; u.boneCount = Int32(p.rigid.count); enc.setVertexBuffer(p.skin, offset: 0, index: 2) }
                    else { if p.item.hidden.contains(g.bone) { continue }; var m = p.rigid[min(g.bone, p.rigid.count - 1)]; enc.setVertexBytes(&m, length: 64, index: 2) }
                    enc.setVertexBytes(&u, length: MemoryLayout<DrawU>.stride, index: 3); enc.setFragmentBytes(&u, length: MemoryLayout<DrawU>.stride, index: 3); submit(g, 1)
                }
                for g in p.item.model.wheel where g.blended == (pass == 1) { for b in p.item.model.wheelBones where !p.item.hidden.contains(b) {
                    var u = g.u; u.skinned = 0; var m = p.rigid[b]
                    if m.columns.3.x.isNaN { continue }
                    enc.setVertexBytes(&m, length: 64, index: 2); enc.setVertexBytes(&u, length: MemoryLayout<DrawU>.stride, index: 3); enc.setFragmentBytes(&u, length: MemoryLayout<DrawU>.stride, index: 3); submit(g, 1)
                } }
            }
        }
        if let fx { let a = frame.ambientTop, k = frame.keyColor; enc.setRenderPipelineState(effects); enc.setDepthStencilState(depthRead); fx.draw(enc, lit: simd_min(SIMD3(a.x, a.y, a.z) + SIMD3(k.x, k.y, k.z) * 0.4, .one) * 0.55, glow: 1, hdr: false) }
    }
}
extension Renderer {
    static func target(_ w: Int, _ h: Int, shared: Bool) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.colorFormat, width: w, height: h, mipmapped: false); d.usage = .renderTarget; d.storageMode = shared ? .shared : .private; return Renderer.shared.device.makeTexture(descriptor: d)! }
}
