import Foundation
import simd

/// Most cars borrow their body's picture, a few dots of plain colour, from a file that all cars share. To paint on one, it gets pictures of its own.
struct Livery: @unchecked Sendable {
    /// Pictures the car gets, by their new name.
    let own: [String: TextureData]
    /// The body's shine, plain too: the borrowed one is a fine pattern that would show as blotches on the new layout.
    let shine: TextureData?
    private let file: Data, stem: String, names: [Int: String], body: Set<Int>, low: SIMD3<Float>, high: SIMD3<Float>

    /// Nil if the model isn't a car or already has everything itself.
    init?(_ item: GameItem, _ b: ModelBundle) {
        guard item.ext == "wft", item.archive.lowercased().contains("vehicles"), let part = b.parts.first else { return nil }; let d = item.load(); guard let r = Resource(d), let at = r.ptr(0xB4) else { return nil }
        let mats = Models.materials(r, at); var o: [String: TextureData] = [:], n: [Int: String] = [:], w = Set<Int>(); let stem = item.stem; var gleam: TextureData?
        for (i, m) in mats.enumerated() {
            guard let p = m.textures[Material.diffuse], !p.isEmpty, let t = b.texture(p, part.own), b.origin(t) != nil, !b.isHome(t, stem) else { continue }
            if m.shader.contains("paint") { let name = "\(stem)_body"; if o[name] == nil { o[name] = Self.plain(name, t) }; n[i] = name; w.insert(i); if gleam == nil, let x = m.textures[Material.spec].flatMap({ b.texture($0, part.own) }) { gleam = Self.plain("\(stem)_shine", x, 16, 16) } }
        }
        guard !n.isEmpty else { return nil }
        var lo = SIMD3<Float>(repeating: .infinity), hi = -lo; for v in Models.meshes(r, at).flatMap(\.vertices) { let p = SIMD3(v.px, v.py, v.pz); lo = simd_min(lo, p); hi = simd_max(hi, p) }
        file = d; self.stem = stem; shine = gleam; own = o; names = n; body = w; low = lo; high = hi
    }
    private static func plain(_ n: String, _ t: TextureData, _ w: Int = 1024, _ h: Int = 2048) -> TextureData? {
        guard let p = t.pixels() else { return nil }; var s = SIMD4<Int>.zero; for i in stride(from: 0, to: p.bytes.count - 3, by: 4) { for k in 0..<4 { s[k] += Int(p.bytes[i + k]) } }; let c = (0..<4).map { UInt8(s[$0] / max(1, p.bytes.count / 4)) }
        return TextureData(name: n, width: w, height: h, format: 21, levels: 1, data: Data((0..<w * h).flatMap { _ in c }))
    }

    /// Where a place on the car's outside lies in its picture. Each side has a stretch of its own, one below the other.
    private func spot(_ p: SIMD3<Float>, _ side: Int) -> SIMD2<Float> {
        let s = simd_max(high - low, [0.1, 0.1, 0.1]), q = simd_clamp((p - low) / s, .zero, .one), w = s.x, h = s.z, all = 3 * h + 2 * w, gap: Float = 0.006
        let rows: [(Float, Float)] = [(0, h), (h, h), (2 * h, w), (2 * h + w, w), (2 * h + 2 * w, h), (2 * h + 2 * w, h)], r = rows[side]
        let u: Float, v: Float; switch side { case 0: u = q.y; v = 1 - q.z; case 1: u = 1 - q.y; v = 1 - q.z; case 2: u = q.y; v = q.x; case 3: u = q.y; v = 1 - q.x; case 4: u = q.x * 0.5; v = 1 - q.z; default: u = 1 - q.x * 0.5; v = 1 - q.z }
        let x = side < 4 ? gap + u * (1 - 2 * gap) : side == 4 ? gap + u * (1 - 4 * gap) : 1 - gap - (1 - u) * (1 - 4 * gap); return SIMD2(x, (r.0 + v * r.1) / all * (1 - 2 * gap) + gap)
    }
    private static func side(_ n: SIMD3<Float>) -> Int { let a = abs(n); return a.x >= a.y && a.x >= a.z ? (n.x > 0 ? 0 : 1) : a.z >= a.y ? (n.z > 0 ? 2 : 3) : n.y > 0 ? 4 : 5 }

    /// The car's file, using its own pictures for the names given.
    func model(_ use: Set<String>? = nil) throws -> Data {
        let f = try ResourceFile(file); guard let d = f.ptr(0xB4), let g = f.ptr(d + 8) else { throw ViewerError("This car couldn't be read.") }; let shaders = f.list(g + 8); var wanted = Set<Int>()
        for (i, n) in names where use?.contains(n) ?? true { guard shaders.indices.contains(i) else { continue }; let s = shaders[i]; guard let p = f.ptr(s + 0x14), let k = f.ptr(s + 0x24), let h = f.ptr(s + 0x34) else { continue }
            for j in 0..<Int(f.u32(s + 0x1C)) where f.u8(k + j) == 0 && (f.u32(h + 4 * j) == Material.diffuse || shine != nil && f.u32(h + 4 * j) == Material.spec) { guard let x = f.ptr(p + 4 * j) else { continue }; let c = f.new(f.bytes(x, 0x20)), t = f.new(f.u32(h + 4 * j) == Material.diffuse ? n : shine!.name); f.set(c + 0x14, to: t); f.set(p + 4 * j, to: c) }; if body.contains(i) { wanted.insert(i) } }
        if !wanted.isEmpty { for l in 0..<4 { guard let lod = f.ptr(d + 0x40 + 4 * l) else { continue }; for m in f.list(lod) { guard let map = f.ptr(m + 0x10) else { continue }; for (i, geo) in f.list(m + 4).enumerated() where wanted.contains(f.u16(map + 2 * i)) { try unfold(f, geo) } } } }
        return try f.data()
    }
    /// Gives a stretch of the body its places in the new picture. Corners where two sides meet are doubled, everything else about them stays.
    private func unfold(_ f: ResourceFile, _ g: Int) throws {
        guard let vb = f.ptr(g + 0xC), let ib = f.ptr(g + 0x1C), let e = f.ptr(vb + 0x10), let vd = f.phys(vb + 8), let id = f.phys(ib + 8) else { return }; let step = Int(f.u32(vb + 0xC)), n = f.u16(vb + 4), ni = Int(f.u32(ib + 4)), flags = f.u32(e), kinds = UInt64(f.u32(e + 8)) | UInt64(f.u32(e + 12)) << 32
        var at = -1, o = 0; for k in 0..<16 where flags >> UInt32(k) & 1 == 1 { let t = Int(kinds >> UInt64(4 * k) & 15); if k == 6 { guard t == 5 else { return }; at = o }; o += [2, 4, 6, 8, 4, 8, 12, 16][safe: t] ?? 4 }
        guard at >= 0, step >= 12, at + 8 <= step, vd >= 0, id >= 0, n > 0, ni > 2, vd + n * step <= f.p.count, id + 2 * ni <= f.p.count else { return }; let old = Array(f.p[vd..<vd + n * step]); var faces = (0..<ni).map { Int(f.p[id + 2 * $0]) | Int(f.p[id + 2 * $0 + 1]) << 8 }
        func place(_ i: Int) -> SIMD3<Float> { old.withUnsafeBytes { b in SIMD3((0..<3).map { b.loadUnaligned(fromByteOffset: i * step + 4 * $0, as: Float.self) }) } }
        var out: [UInt8] = [], made: [Int: Int] = [:], count = 0; out.reserveCapacity(old.count * 5 / 4)
        for t in stride(from: 0, to: ni - 2, by: 3) { let c = [faces[t], faces[t + 1], faces[t + 2]]; guard c.allSatisfy({ $0 < n }) else { continue }; let p = c.map(place), s = Self.side(simd_cross(p[1] - p[0], p[2] - p[0]))
            for k in 0..<3 { let key = c[k] * 6 + s; if let x = made[key] { faces[t + k] = x; continue }; made[key] = count; faces[t + k] = count; count += 1; let b = out.count; out += old[c[k] * step..<(c[k] + 1) * step]; let w = spot(p[k], s); out.withUnsafeMutableBytes { $0.storeBytes(of: w.x, toByteOffset: b + at, as: Float.self); $0.storeBytes(of: w.y, toByteOffset: b + at + 4, as: Float.self) } } }
        guard count > 0, count < 65535 else { return }; f.drop(data: vd, n * step); let nd = f.new(data: out); f.set(vb + 4, UInt16(count)); f.set(vb + 8, data: nd); f.set(vb + 0x18, data: nd); f.set(g + 0x34, UInt16(count))
        f.put(data: id, faces.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] })
    }
}
extension ModelBundle {
    /// Whether a picture sits in the texture file that goes with this model.
    func isHome(_ t: TextureData, _ stem: String) -> Bool { homeNames.contains(t.name) }
    /// The same model with pictures of its own.
    func wearing(_ own: [String: TextureData]) -> ModelBundle {
        let look = texture, from = origin; var b = ModelBundle(texture: { n, o in own[n] ?? look(n, o) }); b.origin = { own[$0.name] == nil ? from($0) : nil }; b.parts = parts; b.skeleton = skeleton; b.isCharacter = isCharacter; b.hung = hung; b.homeNames = homeNames; return b
    }
}
