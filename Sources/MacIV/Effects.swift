import Foundation
import Metal
import simd

/// A value that changes over time, as the game's effects keep it: points with a slope from each to the next.
struct FxTrack { private var keys: [(Float, SIMD4<Float>, SIMD4<Float>)] = []
    init(_ r: Resource, _ o: Int) { guard let p = r.ptr(o + 0x18) else { return }; let n = r.v.short(o + 0x1C); guard n < 4096, p + 0x30 * n <= r.v.count else { return }
        func four(_ q: Int) -> SIMD4<Float> { let v = SIMD4(r.v.f32(q), r.v.f32(q + 4), r.v.f32(q + 8), r.v.f32(q + 12)); return .init(v.x.isFinite ? v.x : 0, v.y.isFinite ? v.y : 0, v.z.isFinite ? v.z : 0, v.w.isFinite ? v.w : 0) }
        keys = (0..<n).map { (r.v.f32(p + 0x30 * $0), four(p + 0x30 * $0 + 16), four(p + 0x30 * $0 + 32)) } }
    init(_ v: SIMD4<Float>) { keys = [(0, v, .zero)] }
    var isEmpty: Bool { keys.isEmpty }
    var top: SIMD4<Float> { keys.reduce(.zero) { simd_max($0, simd_abs($1.1)) } }
    func at(_ t: Float) -> SIMD4<Float> { guard var k = keys.first else { return .zero }; for q in keys { if q.0 > t { break }; k = q }; return k.1 + k.2 * max(0, t - k.0) }
}

/// Where particles start, or which way they go: a box, a ball or a pipe.
struct FxShape { let kind: Int, place: FxTrack, turn: FxTrack, outer: FxTrack, inner: FxTrack
    init(_ r: Resource, _ o: Int) { kind = r.v.int(o + 8); place = .init(r, o + 0x10); turn = .init(r, o + 0x38); outer = .init(r, o + 0x60); inner = .init(r, o + 0x88) }
    func pick(_ t: Float) -> SIMD3<Float> {
        func u() -> Float { .random(in: 0...1) }; let s = outer.at(t), i = inner.at(t); var p = SIMD3<Float>()
        switch kind {
        case 1: let z = u() * 2 - 1, a = u() * 2 * .pi, c = sqrt(max(0, 1 - z * z)), far = s.x, near = min(s.y, far), d = pow(near * near * near + (far * far * far - near * near * near) * u(), 1 / 3); p = SIMD3(c * cos(a), c * sin(a), z) * d
        case 2: let a = u() * 2 * .pi, k = max(sqrt(u()), s.x > 0 ? min(1, i.x / s.x) : 0); p = .init(cos(a) * k * s.x, (u() - 0.5) * s.y, sin(a) * k * (s.z == 0 ? s.x : s.z))
        case 0: p = .init((u() - 0.5) * s.x, (u() - 0.5) * s.y, (u() - 0.5) * s.z)
        default: break }
        let w = turn.isEmpty ? .zero : turn.at(t) * .pi / 180
        if w != .zero { p = (simd_quatf(angle: w.z, axis: [0, 0, 1]) * simd_quatf(angle: w.y, axis: [0, 1, 0]) * simd_quatf(angle: w.x, axis: [1, 0, 0])).act(p) }
        let c = place.at(t); return p + SIMD3(c.x, c.y, c.z)
    }
}
final class FxEmitter { let name: String, length: Float, from: FxShape, aim: FxShape, rate, along, life, speed, size, pull, slow, inherit: FxTrack
    init?(_ r: Resource, _ o: Int) { guard let a = r.ptr(o + 0x14), let b = r.ptr(o + 0x1C) else { return nil }; name = r.str(o + 0x1E0); length = max(0.001, r.v.f32(o + 8)); from = .init(r, a); aim = .init(r, b)
        // Some only start once the game's code sets how many there are: a few of them, then.
        let some = FxTrack(r, o + 0x24), k = some.top; along = .init(r, o + 0x4C); rate = k.x > 0 || k.y > 0 ? some : FxTrack(SIMD4<Float>(4, 6, 0, 0)); life = .init(r, o + 0x9C); speed = .init(r, o + 0xC4); size = .init(r, o + 0xEC); pull = .init(r, o + 0x114); slow = .init(r, o + 0x13C); inherit = .init(r, o + 0x18C) }
}
/// What one particle looks like through its life.
final class FxParticle { let name: String, picture: String, own: TextureData?, tint0, tint1, pull0, pull1, slow0, slow1, add, alpha, size, turn, spin, pace: FxTrack, bright: Float, glows: Bool, addsAll: Bool, along: Bool, moves: Bool, frames: (Int, Int, Int), columns: Int, rows: Int
    init?(_ r: Resource, _ o: Int) {
        guard r.str(o + 0x67C).hasPrefix("gta_rmptfx") else { return nil }; name = r.str(o + 0x124); let way = r.str(o + 0x680), flags = r.v.u32(o + 0x11C), mix = r.v.u32(o + 0x104)
        func t(_ q: Int) -> FxTrack { .init(r, o + q) }
        tint0 = t(0x198); tint1 = t(0x1CC); pull0 = t(0x200); pull1 = t(0x234); slow0 = t(0x268); slow1 = t(0x29C); add = t(0x2D0); alpha = t(0x338); size = t(0x4A4); turn = t(0x50C); spin = t(0x574); pace = t(0x610)
        glows = way.contains("unlit"); addsAll = mix == 7; along = flags & 0x800 != 0; moves = flags & 0x1000 != 0; columns = max(1, min(16, r.v.int(o + 0x17C))); rows = max(1, min(16, r.v.int(o + 0x180))); frames = (r.v.int(o + 0x170), r.v.int(o + 0x174), r.v.int(o + 0x178))
        var p = "", b: Float = 1, t: TextureData?; if let a = r.ptr(o + 0x68C) { for i in 0..<r.v.short(o + 0x690) { guard let v = r.ptr(a + 4 * i) else { continue }; switch r.str(v + 8) { case "DiffuseTex2": p = r.str(v + 0x24); t = r.ptr(v + 0x20).flatMap { Models.texture(r, $0) }; case "HDRIntensityMultiplier": let k = FxTrack(r, v + 0x28); if !k.isEmpty { b = k.at(0).x }; default: break } } }
        picture = p.lowercased(); own = t; bright = b > 0 ? min(b, 40) : 1
    }
}
struct FxEvent { let start: Float, length, rush, zoom: SIMD2<Float>, emitter: FxEmitter, particle: FxParticle }
/// One whole effect: several kinds of particles that start together or one after another.
final class FxEffect: Identifiable, @unchecked Sendable { let name: String, tint0: FxTrack, tint1: FxTrack, zoom: FxTrack, loops: Bool, events: [FxEvent]; var id: String { name }
    init(name: String, tint0: FxTrack, tint1: FxTrack, zoom: FxTrack, loops: Bool, events: [FxEvent]) { self.name = name; self.tint0 = tint0; self.tint1 = tint1; self.zoom = zoom; self.loops = loops; self.events = events }
    /// When the last particle has started and faded.
    var length: Float { events.map { $0.start + $0.emitter.length * max($0.length.x, $0.length.y) + min(20, $0.emitter.life.top.y) }.max() ?? 1 }
}

/// A file of effects with the pictures they use.
final class FxBook: @unchecked Sendable {
    let effects: [String: FxEffect], pictures: [String: TextureData]; private var made: [String: MTLTexture] = [:]; private let lock = NSLock()
    init?(_ d: Data) {
        guard let r = Resource(d), r.type == 36 else { return nil }
        func all(_ o: Int) -> [Int] { guard let q = r.ptr(o) else { return [] }; return r.list(q + 0x18 - 0).isEmpty ? (0..<r.v.short(q + 0x14)).compactMap { i in r.ptr(q + 0x18).flatMap { r.ptr($0 + 4 * i) } } : (0..<r.v.short(q + 0x14)).compactMap { i in r.ptr(q + 0x18).flatMap { r.ptr($0 + 4 * i) } } }
        var em: [Int: FxEmitter] = [:], pt: [Int: FxParticle] = [:]; for o in all(0x14) { em[o] = FxEmitter(r, o) }; for o in all(0xC) { pt[o] = FxParticle(r, o) }
        let emName = Dictionary(em.values.map { ($0.name, $0) }) { a, _ in a }, ptName = Dictionary(pt.values.map { ($0.name, $0) }) { a, _ in a }; var out: [String: FxEffect] = [:]
        for o in all(0x18) { let name = r.str(o + 0xF8); guard !name.isEmpty, let a = r.ptr(o + 0x130) else { continue }
            let events: [FxEvent] = (0..<r.v.short(o + 0x134)).compactMap { i in guard let e = r.ptr(a + 4 * i), let m = r.ptr(e + 0x48).flatMap({ em[$0] }) ?? emName[r.str(e + 0x40)], let p = r.ptr(e + 0x4C).flatMap({ pt[$0] }) ?? ptName[r.str(e + 0x44)] else { return nil }
                func two(_ q: Int) -> SIMD2<Float> { let v = SIMD2(r.v.f32(e + q), r.v.f32(e + q + 4)); return v.x.isFinite && v.y.isFinite ? v : .one }; let s = r.v.f32(e + 8); return FxEvent(start: s.isFinite ? max(0, min(60, s)) : 0, length: two(0x20), rush: two(0x28), zoom: two(0x30), emitter: m, particle: p) }
            if !events.isEmpty { out[name.lowercased()] = FxEffect(name: name, tint0: .init(r, o + 8), tint1: .init(r, o + 0x30), zoom: .init(r, o + 0x58), loops: r.v.u32(o + 0x12C) == 0xFFFFFFFF, events: events) } }
        effects = out; pictures = Dictionary(pt.values.compactMap { p in p.own.map { (p.picture, $0) } }) { a, _ in a }
    }
    func picture(_ n: String) -> MTLTexture? { lock.lock(); defer { lock.unlock() }; if let t = made[n] { return t }; guard let t = pictures[n].flatMap({ Renderer.shared.texture($0) }) else { return nil }; made[n] = t; return t }
}
/// Every effect of the three games.
final class FxLibrary: @unchecked Sendable {
    private let books: [Episode: FxBook]
    init(_ root: URL) { var b: [Episode: FxBook] = [:]; for (e, n) in [(Episode.iv, "gta_core"), (.tlad, "gta_ep1"), (.tbogt, "gta_ep2")] { if let d = try? Data(contentsOf: root.appendingPathComponent(e.rawValue + "pc/data/effects/\(n).wpfl")) { b[e] = FxBook(d) } }; books = b }
    func find(_ n: String, _ e: Episode = .iv) -> (FxEffect, FxBook)? { let k = n.lowercased(); for q in [e, .iv, .tlad, .tbogt] { if let b = books[q], let f = b.effects[k] { return (f, b) } }; return nil }
    /// Pictures an episode's effects borrow from the main game.
    func picture(_ n: String, _ b: FxBook) -> MTLTexture? { b.picture(n) ?? books[.iv]?.picture(n) ?? books[.tlad]?.picture(n) ?? books[.tbogt]?.picture(n) }
    var names: [(Episode, String)] { Episode.allCases.flatMap { e in (books[e]?.effects.values.map { (e, $0.name) } ?? []).sorted { $0.1.lowercased() < $1.1.lowercased() } } }
}

struct FxDot { var at = SIMD4<Float>(), size = SIMD4<Float>(), way = SIMD4<Float>(), color = SIMD4<Float>(), cell = SIMD4<Float>() }
/// All particles in the picture, far ones first, in runs that share a picture.
struct FxCloud { let buffer: MTLBuffer, runs: [(MTLTexture, Int, Int)]
    init?(_ l: [FxRun], from eye: SIMD3<Float>, rain: [FxDot] = []) {
        var all: [(Float, MTLTexture, FxDot)] = []; for f in l { f.show(eye, &all) }; if all.isEmpty, rain.isEmpty { return nil }; if all.count > 20000 { all.sort { $0.0 < $1.0 }; all.removeLast(all.count - 20000) }; all.sort { $0.0 > $1.0 }
        guard let b = Renderer.shared.device.makeBuffer(bytes: all.map(\.2) + rain, length: (all.count + rain.count) * MemoryLayout<FxDot>.stride) else { return nil }; buffer = b; var r: [(MTLTexture, Int, Int)] = []
        for (i, d) in all.enumerated() { if let q = r.last, q.0 === d.1 { r[r.count - 1].2 += 1 } else { r.append((d.1, i, 1)) } }; if !rain.isEmpty { r.append((Rain.streak, all.count, rain.count)) }; runs = r
    }
    /// `lit` is the light on smoke and water, `glow` how strongly fire shines.
    func draw(_ e: MTLRenderCommandEncoder, lit: SIMD3<Float>, glow: Float, hdr: Bool) {
        var u = SIMD4<Float>(lit, glow), k = SIMD4<Float>(hdr ? 1 : 0, 10 * max(1, glow * 1.6), 0, 0); e.setCullMode(.none); e.setDepthBias(0, slopeScale: 0, clamp: 0); e.setVertexBuffer(buffer, offset: 0, index: 0); e.setVertexBytes(&u, length: 16, index: 2); e.setFragmentBytes(&k, length: 16, index: 2)
        for r in runs { e.setFragmentTexture(r.0, index: 0); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: r.2, baseInstance: r.1) }
    }
}

/// An effect while it plays.
final class FxRun {
    private struct Bit { var at, go: SIMD3<Float>, age: Float = 0, life: Float, r: SIMD4<Float>, q: SIMD4<Float>, grow: Float, pull: Float, slow: Float, angle: Float, frame: Float, tint: SIMD4<Float>, big: SIMD4<Float> }
    private final class Part { let e: FxEvent; var clock: Float = 0, owed: Float = 0.999, bits: [Bit] = [], length: Float, rush: Float, zoom: Float, done = false
        init(_ e: FxEvent, _ whole: Float) { self.e = e; length = max(0.001, e.emitter.length * Float.random(between: e.length)); rush = max(0.05, Float.random(between: e.rush)); zoom = Float.random(between: e.zoom) * whole } }
    let effect: FxEffect; private let book: FxBook, library: FxLibrary; private var parts: [Part] = [], time: Float = 0; private let again: Bool
    /// Where it is; it may move while it plays.
    var world: simd_float4x4, on = true
    private var last: SIMD3<Float>?
    init(_ f: (FxEffect, FxBook), _ l: FxLibrary, at w: simd_float4x4, again: Bool = false) { effect = f.0; book = f.1; library = l; world = w; self.again = again; start() }
    private func start() { let z = effect.zoom.at(0), whole = effect.zoom.isEmpty ? 1 : max(0.01, Float.random(between: .init(z.x, z.y)) / 100); parts = effect.events.map { Part($0, whole) }; time = 0; last = nil }
    var finished: Bool { parts.allSatisfy { $0.done && $0.bits.isEmpty } }
    var count: Int { parts.reduce(0) { $0 + $1.bits.count } }
    /// The space most of it fills while it plays, for the camera.
    func reach(_ time: Float) -> (SIMD3<Float>, SIMD3<Float>) {
        var l: [SIMD4<Float>] = [], t: Float = 0
        while t < time { for _ in 0..<3 { tick(1 / 30) }; t += 0.1; for p in parts { let k = p.e.particle; for b in p.bits.prefix(120) { let u = b.age / b.life, a = k.alpha.at(u); if max(a.x, a.y) < 0.05 { continue }; let s = k.size.at(u); l.append(.init(b.at, min(20, max(s.x, s.y) * b.grow * b.big.x / 2))) } } }
        guard l.count > 3 else { return (.init(repeating: -1), .init(repeating: 1)) }; var lo = SIMD3<Float>(), hi = lo
        for i in 0..<3 { let a = l.map { $0[i] - $0.w * 0.6 }.sorted(), b = l.map { $0[i] + $0.w * 0.6 }.sorted(); lo[i] = a[a.count / 12]; hi[i] = b[b.count - 1 - b.count / 12] }; return (lo, hi)
    }
    func step(_ all: Float) { var t = min(all, 2); while t > 0 { let d = min(t, 1 / 30); tick(d); t -= d } }
    private func tick(_ dt: Float) {
        time += dt; let here = SIMD3(world.columns.3.x, world.columns.3.y, world.columns.3.z), own = last.map { ($0 == here ? .zero : (here - $0) / dt) } ?? .zero; last = here; let spin = simd_float3x3(columns: (SIMD3(world.columns.0.x, world.columns.0.y, world.columns.0.z), SIMD3(world.columns.1.x, world.columns.1.y, world.columns.1.z), SIMD3(world.columns.2.x, world.columns.2.y, world.columns.2.z)))
        for p in parts {
            let m = p.e.emitter, k = p.e.particle, step = dt * p.rush; var i = 0
            while i < p.bits.count { p.bits[i].age += step; if p.bits[i].age >= p.bits[i].life { p.bits.swapAt(i, p.bits.count - 1); p.bits.removeLast(); continue }
                let t = p.bits[i].age / p.bits[i].life, r = p.bits[i].r, a = simd_mix(k.pull0.at(t), k.pull1.at(t), .init(repeating: r.x)) * p.bits[i].pull, s = simd_mix(k.slow0.at(t), k.slow1.at(t), .init(repeating: r.y)) * p.bits[i].slow
                p.bits[i].go += SIMD3(a.x, a.y, a.z) * step; p.bits[i].go *= SIMD3(exp(-max(0, s.x) * step), exp(-max(0, s.y) * step), exp(-max(0, s.z) * step)); p.bits[i].at += p.bits[i].go * step
                let w = k.spin.at(t); p.bits[i].angle += (w.x + (w.y - w.x) * r.z) * step; if k.moves { let f = k.pace.at(t); p.bits[i].frame += (f.x + (f.y - f.x) * r.w) * step }; i += 1 }
            guard !p.done, time >= p.e.start else { continue }; let t = min(1, p.clock / p.length), rate = m.rate.at(t); if on { p.owed += Float.random(between: .init(rate.x, rate.y)) * step; let q = simd_length(own); if q > 0.05, q < 80 { let w = m.along.at(t); p.owed += Float.random(between: .init(w.x, w.y)) * q * dt } }; p.clock += step
            while p.owed >= 1, p.bits.count < 1500 { p.owed -= 1; guard rate.x > 0 || rate.y > 0 else { p.owed = 0.999; break }
                let l = m.life.at(t), v = m.speed.at(t), z = m.size.at(t), a = m.pull.at(t), s = m.slow.at(t), h = m.inherit.at(t), g = k.turn.at(0), r = SIMD4<Float>.random(in: 0...1), q = SIMD4<Float>.random(in: 0...1), first = min(k.frames.0, k.frames.1), end = max(k.frames.0, k.frames.1), f = Float.random(in: 0...1), w = world * SIMD4(m.from.pick(t) * p.zoom, 1), tint = simd_mix(effect.tint0.at(t), effect.tint1.at(t), .init(repeating: .random(in: 0...1)))
                let kick = Float.random(between: .init(h.x, h.y)) / 100
                p.bits.append(Bit(at: .init(w.x, w.y, w.z), go: spin * (m.aim.pick(t) * Float.random(between: .init(v.x, v.y)) * p.zoom) + own * kick, life: max(0.01, Float.random(between: .init(l.x, l.y))), r: r, q: q, grow: (z.x + (z.y - z.x) * f) / 100, pull: Float.random(between: .init(a.x, a.y)) / 100, slow: Float.random(between: .init(s.x, s.y)) / 100, angle: Float.random(between: .init(g.x, g.y)) * .pi / 180, frame: Float(Int.random(in: first...max(first, end))), tint: effect.tint0.isEmpty ? .one : tint, big: .init(repeating: p.zoom))) }
            if p.owed > 1 { p.owed = 0 }
            if p.clock >= p.length { if effect.loops, on { p.clock = 0 } else { p.done = true } }
        }
        if again, finished, time > 0.6 { start() }
    }
    func show(_ eye: SIMD3<Float>, _ out: inout [(Float, MTLTexture, FxDot)]) {
        for p in parts where !p.bits.isEmpty { let k = p.e.particle; guard let pic = library.picture(k.picture, book) else { continue }; let cells = k.columns * k.rows
            for b in p.bits { let t = b.age / b.life, c = simd_mix(k.tint0.at(t), k.tint1.at(t), .init(repeating: b.q.x)) * b.tint, a = k.alpha.at(t), alpha = max(0, min(1, (a.x + (a.y - a.x) * b.q.y) * b.tint.w)); if alpha < 0.004 { continue }
                let s = k.size.at(t), w = (s.x + (s.z - s.x) * b.q.z) * b.grow * b.big.x, h = (s.y + (s.w - s.y) * b.q.z) * b.grow * b.big.x, x = k.add.at(t), add = k.addsAll ? 1 : max(0, min(1, x.x + (x.y - x.x) * b.q.w)); let last = k.moves && k.frames.2 > k.frames.1 ? min(k.frames.2, cells - 1) : cells - 1, frame = max(0, min(last, Int(b.frame)))
                let far = simd_distance(b.at, eye); out.append((far, pic, FxDot(at: .init(b.at, add), size: .init(w, h, b.angle, k.glows ? k.bright : -k.bright), way: .init(b.go, k.along && simd_length(b.go) > 1e-3 ? 1 : 0), color: .init(c.x, c.y, c.z, alpha), cell: .init(Float(frame % k.columns) / Float(k.columns), Float(frame / k.columns) / Float(k.rows), 1 / Float(k.columns), 1 / Float(k.rows))))) } }
    }
}
extension Float { static func random(between v: SIMD2<Float>) -> Float { v.x + (v.y - v.x) * .random(in: 0...1) } }

/// Needs `Frame` of the main shaders before it.
let effectShaderSource = """
struct FxDot { float4 at; float4 size; float4 way; float4 color; float4 cell; };
struct FxOut { float4 pos [[position]]; float2 uv; float4 color; float add; };
vertex FxOut fxVertex(uint id [[vertex_id]], uint n [[instance_id]], const device FxDot* l [[buffer(0)]], constant Frame& f [[buffer(1)]], constant float4& light [[buffer(2)]]) {
  FxDot d = l[n]; float2 c = float2(id & 1, id >> 1), q = c * 2 - 1; float4x4 t = transpose(f.viewProj); float3 right = normalize(t[0].xyz), up = normalize(t[1].xyz), p = d.at.xyz - f.eye.xyz;
  if (d.way.w > 0) { float3 a = normalize(d.way.xyz), s = cross(a, normalize(p)); if (dot(s, s) > 1e-4) { up = a; right = normalize(s); } }
  float cs = cos(d.size.z), sn = sin(d.size.z); if (d.way.w > 0) { cs = 1; sn = 0; } float2 o = float2(q.x * d.size.x, q.y * d.size.y) * 0.5; o = float2(o.x * cs - o.y * sn, o.x * sn + o.y * cs);
  FxOut v; v.pos = f.viewProj * float4(p + right * o.x + up * o.y, 1); v.uv = d.cell.xy + float2(c.x, 1 - c.y) * d.cell.zw; v.color = float4(pow(max(d.color.rgb, 0.0), 2.2) * (d.size.w > 0 ? float3(light.w * d.size.w) : light.xyz * -d.size.w), d.color.a); v.add = d.at.w; return v;
}
fragment float4 fxFragment(FxOut i [[stage_in]], texture2d<float> t [[texture(0)]], constant float4& k [[buffer(2)]]) {
  constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge); float4 c = t.sample(s, i.uv); float a = c.a * i.color.a; if (a <= 0) discard_fragment();
  float3 o = pow(c.rgb, 2.2) * i.color.rgb; float m = max3(o.r, o.g, o.b);
  // Very bright fire turns towards white, as film does.
  if (k.x > 0.5) { o = mix(o, float3(m), saturate(m / (k.y * 1.4)) * 0.35) / (1 + m / k.y); return float4(o * a, a * (1 - i.add)); }
  return float4(mix(pow(1 - exp(-o * 1.6), 1 / 2.2) * a, pow(0.04 + 1 - exp(-o * a), 1 / 2.2) - 0.2315, i.add), a * (1 - i.add));
}
"""
