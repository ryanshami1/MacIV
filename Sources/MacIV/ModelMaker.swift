import Foundation
import simd

/// Puts a shape from outside into one of the game's model files. The file keeps its bones, its materials and everything else about it.
enum ModelMaker {
    struct Result { let data: Data; var notes: [String] = [] }
    /// One stretch of the old model: a material on a bone.
    private struct Slot { let model: Int, geo: Int, shader: Int, bone: Int, skinned: Bool, texture: String, look: String, bucket: Int, count: Int }

    /// `at` is where the model starts in the file. `like` is any texture file of the game, needed when new pictures come along.
    static func replace(_ file: Data, at given: Int? = nil, with shape: Shape, like: Data?, known: (String) -> Bool = { _ in false }) throws -> Result {
        let f = try ResourceFile(file); guard let old = Resource(file) else { throw ViewerError("This model couldn't be read.") }
        let d = given ?? (f.type == 112 ? f.ptr(0xB4) ?? 0 : 0), skeleton = Models.skeleton(old, d), mats = Models.materials(old, d); var notes: [String] = []
        guard let group = f.ptr(d + 8), let first = f.ptr(d + 0x40) else { throw ViewerError("This model has nothing that could be replaced.") }
        let models = f.list(first); var slots: [Slot] = []
        for m in models { let map = f.ptr(m + 0x10); for (i, g) in f.list(m + 4).enumerated() { let s = map.map { f.u16($0 + 2 * i) } ?? 0; slots.append(Slot(model: m, geo: g, shader: s, bone: f.u8(m + 0x17), skinned: f.u8(m + 0x15) == 1, texture: s < mats.count ? mats[s].textures[Material.diffuse] ?? "" : "", look: s < mats.count ? mats[s].shader : "", bucket: s < mats.count ? mats[s].bucket : 0, count: Int(f.u32(g + 0x2C)))) } }
        guard !slots.isEmpty else { throw ViewerError("This model has nothing that could be replaced.") }

        // Which old material each new piece belongs to. Pieces that MacIV exported carry their number.
        var shaders = f.list(group + 8), fresh: [String: Int] = [:], pictures: [TextureShelf.Picture] = []
        let pattern = slots.enumerated().max { a, b in func score(_ s: Slot) -> Int { (s.texture.isEmpty ? 0 : 1 << 28) + (s.look.contains("default") ? 1 << 27 : 0) + (s.bucket == 0 ? 1 << 26 : 0) + min(s.count, 1 << 25) }; return score(a.element) < score(b.element) }!.offset
        struct Piece { let group: Shape.Group, slot: Int, shader: Int }
        func pieces(_ shape: Shape) throws -> [Piece] { try shape.groups.compactMap { g -> Piece? in
            if f.type == 112, g.name.hasPrefix("wheel_") || g.name == "wheel" { if !notes.contains(where: { $0.hasPrefix("wheels") }) { notes.append("wheels stay as they are: a car keeps them apart from its body") }; return nil }
            let n = g.name.split(separator: "_").last.flatMap { Int($0) }.map { $0 - 1 }, name = Exporter.safe(g.material)
            func same(_ s: Slot) -> Bool { Exporter.safe(s.texture.isEmpty ? "plain" : s.texture) == name }
            if let n, slots.indices.contains(n), same(slots[n]) { return Piece(group: g, slot: n, shader: slots[n].shader) }
            if let n = slots.firstIndex(where: same) { return Piece(group: g, slot: n, shader: slots[n].shader) }
            if let s = fresh[g.material] { return Piece(group: g, slot: pattern, shader: s) }
            // A new material: a copy of the most usual one with another picture.
            let look = shape.looks[g.material] ?? Shape.Look(); var title = Exporter.safe((look.picture.map { $0.deletingPathExtension().lastPathComponent } ?? (g.material.isEmpty ? "maciv_plain" : g.material)).lowercased()).replacingOccurrences(of: " ", with: "_")
            title = String(title.unicodeScalars.filter { $0.isASCII }.map(Character.init)); if title.isEmpty { title = "maciv_\(fresh.count)" }
            if !known(title) || look.picture != nil { pictures.append(try look.picture.map { .init(name: title, image: try TextureShelf.read($0).image) } ?? TextureShelf.plain(title, look.color)) }
            let k = shaders.count; shaders.append(try copy(f, shaders[slots[pattern].shader], title)); fresh[g.material] = k; notes.append("new material \(title)"); return Piece(group: g, slot: pattern, shader: k) } }

        let top = try pieces(shape); guard !top.isEmpty else { throw ViewerError("Nothing in there fits this model.") }
        let near = Near(slots.map { ($0.geo, $0.skinned) }, f); var lo = SIMD3<Float>(repeating: .infinity), hi = -lo; let whole = Float(slots.reduce(0) { $0 + $1.count })
        for level in 0..<4 { guard let l = f.ptr(d + 0x40 + 4 * level) else { continue }; let were = f.list(l); guard !were.isEmpty else { continue }
            let share = level == 0 ? 1 : Float(were.reduce(0) { $0 + f.list($1 + 4).reduce(0) { $0 + Int(f.u32($1 + 0x2C)) } }) / max(1, whole), list = level == 0 ? top : try pieces(shape.simpler(share))
            for m in were { for g in f.list(m + 4) { release(f, g) } }
            var made: [Int] = []
            for m in models { let mine = list.filter { slots[$0.slot].model == m }; guard !mine.isEmpty else { continue }; var geos: [Int] = [], map: [UInt16] = [], balls: [SIMD4<Float>] = []
                for p in mine { let s = slots[p.slot], back = s.skinned || s.bone == 0 ? nil : skeleton?.rest(s.bone)?.inverse
                    for part in split(p.group) { let (g, a, b) = geometry(f, s.geo, part, near, s.skinned, back); geos.append(g); map.append(UInt16(p.shader)); let c = (a + b) / 2; balls.append(.init(c, simd_length(b - a) / 2)); if level == 0 { for c in part.corners { lo = min(lo, c.p); hi = max(hi, c.p) } } } }
                let n = f.new(f.bytes(m, 0x20)); f.set(n + 4, to: f.new(pointers: geos)); f.set(n + 8, UInt16(geos.count)); f.set(n + 10, UInt16(geos.count)); f.set(n + 0x1A, UInt16(geos.count)); f.set(n + 0x10, to: f.new(numbers: map))
                if f.ptr(m + 0xC) != nil { var a = SIMD3<Float>(repeating: .infinity), b = -a; for x in balls { let c = SIMD3(x.x, x.y, x.z); a = min(a, c - x.w); b = max(b, c + x.w) }; let c = (a + b) / 2; f.set(n + 0xC, to: f.new(numbers: (balls.count > 1 ? [SIMD4<Float>(c, balls.map { simd_length(SIMD3($0.x, $0.y, $0.z) - c) + $0.w }.max()!)] : []) + balls)) }
                made.append(n) }
            f.set(l, to: f.new(pointers: made)); f.set(l + 4, UInt16(made.count)); f.set(l + 6, UInt16(made.count))
        }
        if !fresh.isEmpty {
            f.set(group + 8, to: f.new(pointers: shaders)); let n = UInt16(shaders.count), was = f.u16(group + 12); f.set(group + 12, n); f.set(group + 14, n)
            for o in [0x40, 0x48] { guard let a = f.ptr(group + o), f.u16(group + o + 4) == was else { continue }; var x = (0..<was).map { f.u32(a + 4 * $0) }; for _ in was..<Int(n) { x.append(x[slots[pattern].shader]) }; f.set(group + o, to: f.new(numbers: x)); f.set(group + o + 4, n); f.set(group + o + 6, n) }
        }
        if !pictures.isEmpty { guard let like, let m = TextureShelf.Marks(like) else { throw ViewerError("MacIV needs one of the game's texture files to make new ones.") }; var s = f.ptr(group + 4)
            if s == nil { var b = [UInt8](repeating: 0, count: 0x20); withUnsafeBytes(of: m.shelf) { b.replaceSubrange(0..<4, with: $0) }; b[12] = 1; s = f.new(b); f.set(group + 4, to: s) }
            try TextureShelf.add(pictures, to: f, at: s!, m) }
        let c = (lo + hi) / 2; f.set(d + 0x10, c); f.set(d + 0x20, lo); f.set(d + 0x30, hi); f.set(d + 0x70, simd_length(hi - lo) / 2)
        return Result(data: try f.data(), notes: notes)
    }

    private static func release(_ f: ResourceFile, _ g: Int) {
        if let b = f.ptr(g + 0xC), let o = f.phys(b + 8) { f.drop(data: o, f.u16(b + 4) * Int(f.u32(b + 0xC))) }; if let b = f.ptr(g + 0x1C), let o = f.phys(b + 8) { f.drop(data: o, 2 * Int(f.u32(b + 4))) }
    }
    /// The same material with another picture on it.
    private static func copy(_ f: ResourceFile, _ s: Int, _ picture: String) throws -> Int {
        guard let p = f.ptr(s + 0x14), let k = f.ptr(s + 0x24), let h = f.ptr(s + 0x34) else { throw ViewerError("The model's materials couldn't be read.") }
        let n = f.new(f.bytes(s, 0x5C)), count = Int(f.u32(s + 0x1C)); var l = (0..<count).map { f.u32(p + 4 * $0) }
        for i in 0..<count { let t = f.u8(k + i); guard let x = f.ptr(p + 4 * i) else { continue }
            if t == 0 { let c = f.new(f.bytes(x, 0x20)); if f.u32(h + 4 * i) == Material.diffuse { f.set(c + 0x14, to: f.new(picture)) }; l[i] = UInt32(c) | 0x50000000 } else { l[i] = UInt32(f.new(f.bytes(x, 16 * t))) | 0x50000000 } }
        f.set(n + 0x14, to: f.new(numbers: l)); f.set(n + 0x24, to: f.new(f.bytes(k, count))); f.set(n + 0x34, to: f.new(f.bytes(h, 4 * count))); for o in [0x44, 0x48] where f.ptr(s + o) != nil { f.set(n + o, to: f.new(f.str(s + o))) }; return n
    }

    /// The game counts corners with 16 bits.
    private static func split(_ g: Shape.Group) -> [Shape.Group] {
        guard g.corners.count > 65000 else { return [g] }; var out: [Shape.Group] = [], n = Shape.Group(name: g.name, material: g.material), map: [Int: Int] = [:]
        for i in stride(from: 0, to: g.faces.count - 2, by: 3) { if n.corners.count > 64990 { out.append(n); n = Shape.Group(name: g.name, material: g.material); map = [:] }; for k in 0..<3 { let c = g.faces[i + k]; if map[c] == nil { map[c] = n.corners.count; n.corners.append(g.corners[c]) }; n.faces.append(map[c]!) } }
        out.append(n); return out
    }

    /// Finds the old corner closest to a new one. What a shape from outside doesn't say, such as which bones a corner follows, comes from there.
    private final class Near {
        struct Source { let bytes: [UInt8], stride: Int, bones: [UInt16], layout: UInt64, at: [SIMD3<Float>], facing: [SIMD3<Float>], pictured: [SIMD2<Float>] }
        private(set) var all: [Int: Source] = [:]; private var cells: [String: ([SIMD3<Int32>: [(Int, Int)]], Float)] = [:]
        init(_ l: [(Int, Bool)], _ f: ResourceFile) {
            for (g, _) in l { guard all[g] == nil, let b = f.ptr(g + 0xC), let o = f.phys(b + 8), let e = f.ptr(b + 0x10) else { continue }; let n = f.u16(b + 4), s = Int(f.u32(b + 0xC)), flags = f.u32(e), kinds = UInt64(f.u32(e + 8)); var nn = -1, tt = -1, w = 0; for k in 0..<7 where flags >> UInt32(k) & 1 == 1 { if k == 3, kinds >> 12 & 15 == 6 { nn = w }; if k == 6, kinds >> 24 & 15 == 5 { tt = w }; w += [2, 4, 6, 8, 4, 8, 12, 16][safe: Int(kinds >> UInt64(4 * k) & 15)] ?? 4 }
                let x = Array(f.p[o..<min(f.p.count, o + n * s)])
                all[g] = Source(bytes: x, stride: s, bones: f.ptr(g + 0x38).map { q in (0..<f.u16(g + 0x3E)).map { UInt16(f.u16(q + 2 * $0)) } } ?? [], layout: UInt64(f.u32(e)) << 32 | UInt64(s), at: x.withUnsafeBytes { r in (0..<x.count / s).map { i in .init(r.loadUnaligned(fromByteOffset: i * s, as: Float.self), r.loadUnaligned(fromByteOffset: i * s + 4, as: Float.self), r.loadUnaligned(fromByteOffset: i * s + 8, as: Float.self)) } },
                    facing: nn < 0 ? [] : x.withUnsafeBytes { r in (0..<x.count / s).map { i in .init(r.loadUnaligned(fromByteOffset: i * s + nn, as: Float.self), r.loadUnaligned(fromByteOffset: i * s + nn + 4, as: Float.self), r.loadUnaligned(fromByteOffset: i * s + nn + 8, as: Float.self)) } }, pictured: tt < 0 ? [] : x.withUnsafeBytes { r in (0..<x.count / s).map { i in .init(r.loadUnaligned(fromByteOffset: i * s + tt, as: Float.self), r.loadUnaligned(fromByteOffset: i * s + tt + 4, as: Float.self)) } }) }
        }
        /// Skinned pieces look through every old piece built the same way, others only through their own.
        func finder(_ g: Int, _ skinned: Bool) -> (Shape.Corner) -> (Int, Int) {
            let layout = all[g]!.layout, key = skinned ? "\(layout)" : "g\(g)", list = skinned ? all.filter { $0.value.layout == layout }.map(\.key).sorted() : [g]
            if cells[key] == nil { var lo = SIMD3<Float>(repeating: .infinity), hi = -lo, n = 0; for k in list { for p in all[k]!.at { lo = min(lo, p); hi = max(hi, p); n += 1 } }; let cell = max(1e-4, simd_length(hi - lo) / max(4, Float(n).squareRoot())); var c: [SIMD3<Int32>: [(Int, Int)]] = [:]
                for k in list { for (i, p) in all[k]!.at.enumerated() { let q = p / cell; c[.init(Int32(q.x.rounded(.down)), Int32(q.y.rounded(.down)), Int32(q.z.rounded(.down))), default: []].append((k, i)) } }; cells[key] = (c, cell) }
            let (c, cell) = cells[key]!; return { [all] corner in let p = corner.p
                // Where several old corners share a place, the one that looks the same way in the same piece wins.
                func away(_ k: Int, _ i: Int) -> Float { let s = all[k]!; return simd_distance_squared(s.at[i], p) + cell * cell * 1e-3 * ((s.facing.isEmpty ? 0 : 1 - simd_dot(s.facing[i], corner.n)) + (k == g ? 0 : 0.1) + (s.pictured.isEmpty ? 0 : min(1, simd_distance(s.pictured[i], corner.t)))) }
                let q = p / cell, m = SIMD3<Int32>(Int32(max(-1e6, min(1e6, q.x)).rounded(.down)), Int32(max(-1e6, min(1e6, q.y)).rounded(.down)), Int32(max(-1e6, min(1e6, q.z)).rounded(.down))); var best = (list[0], 0), far = Float.infinity
                for r in Int32(0)...6 { if far < Float(r - 1) * cell * Float(r - 1) * cell { break }
                    for x in -r...r { for y in -r...r { for z in -r...r where max(abs(x), abs(y), abs(z)) == r { for (k, i) in c[m &+ .init(x, y, z)] ?? [] { let d = away(k, i); if d < far { far = d; best = (k, i) } } } } } }
                if far == .infinity { for k in list { for i in all[k]!.at.indices { let d = away(k, i); if d < far { far = d; best = (k, i) } } } }; return best }
        }
    }

    private static func geometry(_ f: ResourceFile, _ old: Int, _ g: Shape.Group, _ near: Near, _ skinned: Bool, _ back: simd_float4x4?) -> (Int, SIMD3<Float>, SIMD3<Float>) {
        let vb = f.ptr(old + 0xC)!, ib = f.ptr(old + 0x1C)!, e = f.ptr(vb + 0x10)!, stride = Int(f.u32(vb + 0xC)), flags = f.u32(e), kinds = UInt64(f.u32(e + 8)) | UInt64(f.u32(e + 12)) << 32
        var off = [Int](repeating: -1, count: 16), kind = [Int](repeating: 0, count: 16), o = 0; for k in 0..<16 where flags >> UInt32(k) & 1 == 1 { off[k] = o; kind[k] = Int(kinds >> UInt64(4 * k) & 15); o += [2, 4, 6, 8, 4, 8, 12, 16][safe: kind[k]] ?? 4 }
        // Directions along the picture, for bumps.
        var tan = [SIMD3<Float>](repeating: .zero, count: g.corners.count), bin = tan
        if off[14] >= 0 || off[15] >= 0 { for i in Swift.stride(from: 0, to: g.faces.count - 2, by: 3) { let c = (0..<3).map { g.corners[g.faces[i + $0]] }, a = c[1].p - c[0].p, b = c[2].p - c[0].p, s = c[1].t - c[0].t, t = c[2].t - c[0].t, r = s.x * t.y - t.x * s.y; guard abs(r) > 1e-12 else { continue }
            for k in 0..<3 { tan[g.faces[i + k]] += (a * t.y - b * s.y) / r; bin[g.faces[i + k]] += (b * s.x - a * t.x) / r } } }
        let find = near.finder(old, skinned); var out = [UInt8](repeating: 0, count: g.corners.count * stride), lo = SIMD3<Float>(repeating: .infinity), hi = -lo, bones: [UInt16] = [], place: [UInt16: Int] = [:]
        let own = near.all[old]!.bones; if skinned { bones = own; for (i, b) in own.enumerated() { place[b] = i } }
        out.withUnsafeMutableBytes { w in
            func put(_ at: Int, _ k: Int, _ x: [Float]) { let n = [1, 2, 3, 4, 1, 2, 3, 4][safe: k] ?? 0; for i in 0..<n { let v = i < x.count ? x[i] : 0; if k < 4 { w.storeBytes(of: Self.half(v), toByteOffset: at + 2 * i, as: UInt16.self) } else { w.storeBytes(of: v, toByteOffset: at + 4 * i, as: Float.self) } } }
            for (i, c) in g.corners.enumerated() { let at = i * stride, (src, j) = find(c), s = near.all[src]!; for k in 0..<min(stride, s.stride) { w[at + k] = s.bytes[j * s.stride + k] }
                if skinned, off[1] >= 0, off[2] >= 0, !s.bones.isEmpty { for k in 0..<4 { let q = Int(w[at + off[2] + k]); let b = q < s.bones.count ? s.bones[q] : 0; if w[at + off[1] + k] == 0 { w[at + off[2] + k] = 0; continue }; if place[b] == nil, bones.count < 255 { place[b] = bones.count; bones.append(b) }; w[at + off[2] + k] = UInt8(place[b] ?? 0) } }
                var p = c.p, n = c.n, t = tan[i]; if let back { let q = back * SIMD4<Float>(p, 1), m = back * SIMD4<Float>(n, 0), z = back * SIMD4<Float>(t, 0); p = .init(q.x, q.y, q.z); n = .init(m.x, m.y, m.z); t = .init(z.x, z.y, z.z) }
                lo = min(lo, p); hi = max(hi, p); put(at, kind[0], [p.x, p.y, p.z, 1]); if off[3] >= 0 { put(at + off[3], kind[3], [n.x, n.y, n.z, 0]) }
                for k in 6..<14 where off[k] >= 0 { put(at + off[k], kind[k], [c.t.x, c.t.y, 0, 0]) }
                t -= n * simd_dot(n, t); t = simd_length(t) > 1e-9 ? simd_normalize(t) : simd_normalize(simd_cross(abs(n.z) < 0.9 ? [0, 0, 1] : [1, 0, 0], n)); let hand: Float = simd_dot(simd_cross(c.n, tan[i]), bin[i]) < 0 ? -1 : 1
                if off[14] >= 0 { put(at + off[14], kind[14], [t.x, t.y, t.z, hand]) }; if off[15] >= 0 { let b = simd_cross(n, t) * hand; put(at + off[15], kind[15], [b.x, b.y, b.z, 0]) } }
        }
        let n = f.new(f.bytes(old, 0x50)), b = f.new(f.bytes(vb, 0x40)), x = f.new(f.bytes(ib, 0x30)), d = f.new(data: out), q = f.new(data: g.faces.withUnsafeBufferPointer { l in l.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] } })
        f.set(b + 4, UInt16(g.corners.count)); f.set(b + 8, data: d); f.set(b + 0x18, data: d); f.set(x + 4, UInt32(g.faces.count)); f.set(x + 8, data: q)
        f.set(b + 0x10, to: f.new(f.bytes(e, 16))); f.set(n + 0xC, to: b); f.set(n + 0x1C, to: x); f.set(n + 0x2C, UInt32(g.faces.count)); f.set(n + 0x30, UInt32(g.faces.count / 3)); f.set(n + 0x34, UInt16(g.corners.count)); if skinned, !bones.isEmpty { f.set(n + 0x38, to: f.new(numbers: bones)); f.set(n + 0x3E, UInt16(bones.count)) }
        return (n, lo, hi)
    }
    private static func half(_ f: Float) -> UInt16 { let b = f.bitPattern, s = UInt16(b >> 16 & 0x8000), e = Int(b >> 23 & 255) - 112, m = b >> 13 & 0x3FF; return e <= 0 ? s : e > 30 ? s | 0x7BFF : s | UInt16(e) << 10 | UInt16(m) }
}
