import Foundation
import simd

/// Garry's Mod's model format, turned to face the game's way and measured in metres.
struct SourceModel {
    struct Eye { let bone: Int, at: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>, scale: Float }
    struct Part { var vertices: [Vertex], indices: [UInt16], material: Int, eye: Int? }
    var names: [String] = [], parents: [Int] = [], bind: [simd_float4x4] = [], parts: [Part] = [], eyes: [Eye] = []
    var textures: [String] = [], folders: [String] = [], skin: [Int] = [], skins = 1, choices: [Int] = []
    /// Models are stored facing along -Y; the game faces along +Y.
    static let unit: Float = 0.0254, turn = simd_quatf(angle: .pi, axis: [0, 0, 1])

    private static func bones(_ b: Blob) -> [String] { let n = b.int(156), at = b.int(160); guard n > 0, n <= 256 else { return [] }; return (0..<n).map { b.cstr(at + 216 * $0 + b.int(at + 216 * $0), max: 128) } }
    /// "ValveBiped.Bip01_L_UpperArm" and "Char_L_UpperArm" are both "l_upperarm".
    static func part(_ n: String) -> String {
        var s = n.lowercased(); if let r = s.range(of: "bip01_", options: .backwards) { s = String(s[r.upperBound...]) } else if let r = s.range(of: "bip01 ", options: .backwards) { s = String(s[r.upperBound...]) } else if s.hasPrefix("char_") { s = String(s.dropFirst(5)) } else { return "" }
        s = s.replacingOccurrences(of: " ", with: "_"); return ["spine4": "spine3", "neck1": "neck", "head1": "head"][s] ?? s
    }
    static func kind(_ b: Blob, _ path: String) -> Thing.Kind? {
        guard b.u32(0) == 0x54534449, (44...49).contains(b.u32(4)), b.int(232) > 0 else { return nil }; let n = bones(b); guard !n.isEmpty else { return nil }; let p = Set(n.map(part))
        if ["pelvis", "l_thigh", "r_thigh", "head"].allSatisfy(p.contains), !path.hasSuffix("arms.mdl") { return .person }
        if n.filter({ let x = $0.lowercased(); return x.contains("wheel") && !x.contains("steer") }).count >= 4 { return .car }; return .object
    }

    init?(_ mdl: Data, _ vvd: Data, _ vtx: Data, look: Int = 0) {
        let b = Blob(mdl), v = Blob(vvd), x = Blob(vtx); guard b.u32(0) == 0x54534449, v.u32(0) == 0x56534449, x.u32(0) == 7 else { return nil }
        names = Self.bones(b); guard !names.isEmpty else { return nil }; let at = b.int(160), R = simd_float4x4(Self.turn)
        for i in 0..<names.count { let o = at + 216 * i; parents.append(min(Int(Int32(bitPattern: b.u32(o + 4))), i - 1))
            let r = (0..<3).map { b.vec4(o + 96 + 16 * $0) }; var m = simd_float4x4(rows: [r[0], r[1], r[2], .init(0, 0, 0, 1)])
            if abs(m.determinant) < 1e-4 || !m.determinant.isFinite { m = matrix_identity_float4x4 }; m = R * m.inverse; m.columns.3 *= Self.unit; m.columns.3.w = 1; bind.append(m) }
        for i in 0..<min(b.int(204), 1024) { let o = b.int(208) + 64 * i; textures.append(GmodPack.clean(b.cstr(o + b.int(o)))) }
        for i in 0..<min(b.int(212), 256) { folders.append(GmodPack.clean(b.cstr(b.int(b.int(216) + 4 * i)))) }
        let refs = min(b.int(220), 1024); skins = max(1, min(b.int(224), 256)); let s = look % skins; for i in 0..<refs { skin.append(Int(b.i16(b.int(228) + 2 * (s * refs + i)))) }

        // Vertices: full detail, put in order by the fix-up list where there is one.
        let from = v.int(56), total = min(v.int(16), (v.count - from) / 48), fixes = min(v.int(48), 100_000); guard total > 0 else { return nil }; var order: [Int] = []; order.reserveCapacity(total)
        if fixes > 0 { for i in 0..<fixes { let o = v.int(52) + 12 * i, a = v.int(o + 4), n = v.int(o + 8); guard n <= (v.count - from) / 48 else { return nil }; order.append(contentsOf: a..<a + n) } } else { order = Array(0..<total) }
        let count = names.count
        func vertex(_ i: Int) -> Vertex {
            var o = Vertex(); guard order.indices.contains(i) else { return o }; let q = from + 48 * order[i], p = Self.turn.act(v.vec3(q + 16) * Self.unit), n = Self.turn.act(v.vec3(q + 28)); o.px = p.x; o.py = p.y; o.pz = p.z; o.nx = n.x; o.ny = n.y; o.nz = n.z; o.u = v.f32(q + 40); o.v = v.f32(q + 44)
            let k = min(3, max(1, Int(v.u8(q + 15)))); var w: UInt32 = 0, left = 255; for j in 0..<k { let a = j == k - 1 ? left : min(left, max(0, Int((v.f32(q + 4 * j).isFinite ? v.f32(q + 4 * j) : 0) * 255 + 0.5))); left -= a; w |= UInt32(a) << UInt32(8 * j); o.bones[j] = UInt16(min(Int(v.u8(q + 12 + j)), count - 1)) }
            o.weights = w; return o
        }
        var pick = look
        for bp in 0..<min(b.int(232), 256) {
            let o = b.int(236) + 16 * bp, models = b.int(o + 4), vb = x.int(32) + 8 * bp; guard models > 0, models < 1024 else { continue }; choices.append(models)
            let mi = look == 0 ? 0 : pick % models; if models > 1 { pick /= models }
            let m = o + b.int(o + 12) + 148 * mi, vm = vb + x.int(vb + 4) + 8 * mi, lod = vm + x.int(vm + 4), first = b.int(m + 84) / 48; guard x.int(vm) > 0 else { continue }
            var eyeAt: [Int: Int] = [:]
            for e in 0..<min(b.int(m + 100), 16) { let q = m + b.int(m + 104) + 172 * e, bone = b.int(q + 4); guard bone < count else { continue }; let f = b.vec3(q + 40), u = b.vec3(q + 28), r = simd_cross(f, u), iris = b.f32(q + 60); guard simd_length(r) > 0.01, abs(iris) > 1e-4 else { continue }
                // The bone's own frame, back in the format's units.
                func out(_ d: SIMD3<Float>, _ w: Float) -> SIMD3<Float> { let z = bind[bone] * SIMD4<Float>(d * (w > 0 ? Self.unit : 1), w); return .init(z.x, z.y, z.z) }
                let right = simd_normalize(out(r, 0)); eyeAt[e] = eyes.count; eyes.append(Eye(bone: bone, at: out(b.vec3(q + 8), 1), right: right, up: simd_normalize(simd_cross(right, out(f, 0))), scale: iris / Self.unit)) }
            for k in 0..<min(b.int(m + 72), x.int(lod), 1024) {
                let me = m + b.int(m + 76) + 116 * k, vme = lod + x.int(lod + 4) + 9 * k, base = first + b.int(me + 12); var ids: [Int: UInt16] = [:], vs: [Vertex] = [], idx: [UInt16] = []
                func corner(_ id: Int) -> UInt16? { if let i = ids[id] { return i }; guard vs.count < 65535 else { return nil }; let i = UInt16(vs.count); ids[id] = i; vs.append(vertex(base + id)); return i }
                func triangle(_ a: Int, _ b: Int, _ c: Int) { if a != b, b != c, a != c, let a = corner(a), let b = corner(b), let c = corner(c) { idx += [a, b, c] } }
                for g in 0..<min(x.int(vme), 256) { var step = 25 // Newer tools add two fields to each strip group.
                    if x.int(vme) > 1 { let a = vme + x.int(vme + 4) + 25; if x.int(a) > 65536 || x.int(a + 8) > 1 << 20 || a + x.int(a + 4) > x.count { step = 33 } }
                    let sg = vme + x.int(vme + 4) + step * g, nv = x.int(sg), va = sg + x.int(sg + 4), ni = x.int(sg + 8), ia = sg + x.int(sg + 12); guard nv > 0, nv <= 65536, ni <= 1 << 21, ia + 2 * ni <= x.count else { continue }
                    func id(_ i: Int) -> Int { x.short(va + 9 * min(x.short(ia + 2 * i), nv - 1) + 4) }
                    for s in 0..<min(x.int(sg + 16), 4096) { let st = sg + x.int(sg + 20) + (step == 25 ? 27 : 35) * s, n = x.int(st), a = x.int(st + 4); guard a + n <= ni, n > 2 else { continue }
                        if x.u8(st + 18) & 2 != 0 { for i in 0..<n - 2 { i & 1 == 0 ? triangle(id(a + i), id(a + i + 1), id(a + i + 2)) : triangle(id(a + i + 1), id(a + i), id(a + i + 2)) } }
                        else { for i in stride(from: 0, to: n - 2, by: 3) { triangle(id(a + i), id(a + i + 1), id(a + i + 2)) } } }
                }
                guard !idx.isEmpty else { continue }
                // Lighting needs triangles wound the same way as their normals point.
                var lean = 0; for i in stride(from: 0, to: idx.count, by: 3) { func p(_ k: Int) -> SIMD3<Float> { let q = vs[Int(idx[i + k])]; return .init(q.px, q.py, q.pz) }; let q = vs[Int(idx[i])]; lean += simd_dot(simd_cross(p(1) - p(0), p(2) - p(0)), .init(q.nx, q.ny, q.nz)) < 0 ? 1 : -1 }
                if lean > 0 { for i in stride(from: 0, to: idx.count, by: 3) { idx.swapAt(i + 1, i + 2) } }
                parts.append(Part(vertices: vs, indices: idx, material: b.int(me), eye: b.int(me + 24) == 1 ? eyeAt[b.int(me + 28)] : nil))
            }
        }
        if parts.isEmpty { return nil }
    }
    /// Where the iris falls on each point of an eye.
    static func iris(_ e: Eye, _ v: Vertex) -> SIMD2<Float> { let d = SIMD3<Float>(v.px, v.py, v.pz) - e.at; return .init(0.5 - simd_dot(d, e.right) * e.scale, 0.5 - simd_dot(d, e.up) * e.scale) }
}

/// A material: which pictures to use and how to blend them.
struct SourceMaterial {
    var shader = "", values: [String: String] = [:]
    init(_ text: String, include: (String) -> String?) {
        var words: [(String, Bool)] = [], s = Substring(text)
        while let c = s.first {
            if c.isWhitespace { s = s.dropFirst() } else if s.hasPrefix("//") { s = s.drop { !$0.isNewline } }
            else if c == "\"" { s = s.dropFirst(); let w = s.prefix { $0 != "\"" && !$0.isNewline }; words.append((String(w), true)); s = s.dropFirst(w.count); if s.first == "\"" { s = s.dropFirst() } }
            else if c == "{" || c == "}" { words.append((String(c), false)); s = s.dropFirst() } else { let w = s.prefix { !$0.isWhitespace && !"{}\"".contains($0) }; words.append((String(w), true)); s = s.dropFirst(w.count) }
        }
        var depth = 0, i = 0, block = ""
        while i < words.count { let (w, plain) = words[i]
            if !plain { depth += w == "{" ? 1 : -1; i += 1; continue }
            if depth == 0 { if shader.isEmpty { shader = w.lowercased() }; i += 1; continue }
            if i + 1 < words.count, !words[i + 1].1 { block = w.lowercased(); i += 1; continue }
            if i + 1 < words.count { if depth == 1 || (depth == 2 && ["insert", "replace"].contains(block)) { let k = w.lowercased(); if values[k] == nil || depth == 2 { values[k] = words[i + 1].0 } }; i += 2 } else { i += 1 } }
        if shader == "patch", let p = values["include"], let t = include(GmodPack.clean(p)) { let base = SourceMaterial(t, include: { _ in nil }); shader = base.shader; values.merge(base.values) { a, _ in a } }
    }
    func on(_ k: String) -> Bool { values[k].map { (Float($0.trimmingCharacters(in: .whitespaces)) ?? 0) != 0 } ?? false }
    func picture(_ k: String) -> String? { values[k].map { var x = GmodPack.clean($0.trimmingCharacters(in: .whitespaces)); if x.hasSuffix(".vtf") { x = String(x.dropLast(4)) }; return x }.flatMap { $0.isEmpty ? nil : $0 } }
    var tint: SIMD3<Float>? {
        guard let v = values["$color2"] ?? values["$color"] else { return nil }; let n = v.split { !"0123456789.-".contains($0) }.compactMap { Float($0) }; guard n.count == 3 else { return nil }
        return SIMD3(n[0], n[1], n[2]) / (v.contains("{") ? 255 : 1)
    }
}

/// Valve's picture format, turned into what the rest of the app uses.
enum SourceTexture {
    static func read(_ d: Data, _ name: String) -> TextureData? {
        let b = Blob(d); guard b.u32(0) == 0x465456 else { return nil }; let minor = b.int(8), w = b.short(16), h = b.short(18), frames = max(1, b.short(24)), f = b.int(52), mips = max(1, min(Int(b.u8(56)), 15)); guard w > 0, h > 0, w <= 8192, h <= 8192 else { return nil }
        let cube = b.u32(20) & 0x4000 != 0; func size(_ f: Int, _ w: Int, _ h: Int) -> Int? {
            let w = max(1, w), h = max(1, h), blocks = ((w + 3) / 4) * ((h + 3) / 4)
            switch f { case 13, 20: return blocks * 8; case 14, 15: return blocks * 16; case 0, 1, 11, 12, 16: return w * h * 4; case 2, 3, 9, 10: return w * h * 3; case 4, 6, 17, 18, 19, 21, 22: return w * h * 2; case 5, 7, 8: return w * h; case 24, 25: return w * h * 8; default: return nil } }
        var at = b.int(12); let low = b.u32(57) == 0xFFFFFFFF || b.u8(61) == 0 ? 0 : size(b.int(57), Int(b.u8(61)), Int(b.u8(62))) ?? 0
        if minor >= 3 { var found = false; for i in 0..<min(b.int(68), 32) where b.u32(80 + 8 * i) & 0xFFFFFF == 0x30 { at = b.int(84 + 8 * i); found = true }; if !found { at += low } } else { at += low }
        // Smallest first in the file; the whole picture is at the end.
        let copies = frames * (cube ? (minor < 5 ? 7 : 6) : 1); var spans: [(Int, Int)] = []; for m in stride(from: mips - 1, through: 0, by: -1) { guard let s = size(f, w >> m, h >> m) else { return nil }; spans.append((at, s)); at += s * copies }; spans.reverse()
        guard spans[0].0 + spans[0].1 <= b.count else { return nil }; var out = Data(); var keep = 0
        for (o, s) in spans { guard o + s <= b.count else { break }; keep += 1
            if [13, 14, 15, 20].contains(f) { out.append(b.slice(o, s)); continue }
            let m = keep - 1, n = max(1, w >> m) * max(1, h >> m); var px = [UInt8](repeating: 255, count: 4 * n)
            for i in 0..<n { var r: UInt8 = 0, g: UInt8 = 0, bl: UInt8 = 0, a: UInt8 = 255; func c(_ k: Int, _ z: Int) -> UInt8 { b.u8(o + i * z + k) }
                switch f {
                case 0: (r, g, bl, a) = (c(0, 4), c(1, 4), c(2, 4), c(3, 4)); case 1: (a, bl, g, r) = (c(0, 4), c(1, 4), c(2, 4), c(3, 4)); case 11: (g, bl, a, r) = (c(0, 4), c(1, 4), c(2, 4), c(3, 4)); case 12: (bl, g, r, a) = (c(0, 4), c(1, 4), c(2, 4), c(3, 4)); case 16: (bl, g, r) = (c(0, 4), c(1, 4), c(2, 4))
                case 2, 9: (r, g, bl) = (c(0, 3), c(1, 3), c(2, 3)); case 3, 10: (bl, g, r) = (c(0, 3), c(1, 3), c(2, 3)); case 5: r = c(0, 1); g = r; bl = r; case 6: r = c(0, 2); g = r; bl = r; a = c(1, 2); case 8: (r, g, bl, a) = (255, 255, 255, c(0, 1))
                case 4, 17: let q = b.u16(o + 2 * i), hi = UInt8(q >> 11), lo = UInt8(q & 31); g = UInt8((q >> 5 & 63) * 255 / 63); (r, bl) = f == 17 ? (UInt8(Int(hi) * 255 / 31), UInt8(Int(lo) * 255 / 31)) : (UInt8(Int(lo) * 255 / 31), UInt8(Int(hi) * 255 / 31))
                case 18, 21: let q = Int(b.u16(o + 2 * i)); (bl, g, r) = (UInt8((q & 31) * 255 / 31), UInt8((q >> 5 & 31) * 255 / 31), UInt8((q >> 10 & 31) * 255 / 31)); if f == 21 { a = q >> 15 == 0 ? 0 : 255 }
                case 19: let q = Int(b.u16(o + 2 * i)); (bl, g, r, a) = (UInt8((q & 15) * 17), UInt8((q >> 4 & 15) * 17), UInt8((q >> 8 & 15) * 17), UInt8((q >> 12) * 17))
                case 24: func half(_ k: Int) -> UInt8 { let v = Float(Float16(bitPattern: b.u16(o + 8 * i + 2 * k))); return UInt8(max(0, min(1, v.isFinite ? v : 0)) * 255) }; (r, g, bl, a) = (half(0), half(1), half(2), half(3)); case 25: (r, g, bl, a) = (c(1, 8), c(3, 8), c(5, 8), c(7, 8)); default: return nil }
                px[4 * i] = bl; px[4 * i + 1] = g; px[4 * i + 2] = r; px[4 * i + 3] = a }
            out.append(contentsOf: px) }
        let kind: UInt32 = f == 13 || f == 20 ? 0x31545844 : f == 14 ? 0x33545844 : f == 15 ? 0x35545844 : 21; return TextureData(name: name, width: w, height: h, format: kind, levels: keep, data: out)
    }
    /// The iris with clear space around it, since pictures repeat past their edges.
    static func iris(_ t: TextureData) -> TextureData? {
        var l = 0; while l + 1 < t.levels, max(t.width, t.height) >> l > 256 { l += 1 }; guard let p = t.pixels(level: l), p.width <= 1024, p.height <= 1024 else { return nil }
        let w = p.width * 4, h = p.height * 4; var o = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<p.height { for x in 0..<p.width { let i = 4 * (y * p.width + x), j = 4 * ((y + p.height * 3 / 2) * w + x + p.width * 3 / 2); for k in 0..<4 { o[j + k] = p.bytes[i + k] }; if x == 0 || y == 0 || x == p.width - 1 || y == p.height - 1 { o[j + 3] = 0 } } }
        return TextureData(name: t.name + " iris", width: w, height: h, format: 21, levels: 1, data: Data(o))
    }
}
