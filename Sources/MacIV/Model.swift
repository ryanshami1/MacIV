import Foundation
import simd

func trs(_ p: SIMD3<Float>, _ q: simd_quatf, _ s: SIMD3<Float> = .one) -> simd_float4x4 {
    var m = simd_float4x4(q); m.columns.0 *= s.x; m.columns.1 *= s.y; m.columns.2 *= s.z
    m.columns.3 = .init(p, 1); return m
}
let noRotation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

struct Bone { let name: String; let id: Int; let parent: Int; let pos: SIMD3<Float>; let rot: simd_quatf }

final class Skeleton: @unchecked Sendable {
    let bones: [Bone], bind: [simd_float4x4], inverseBind: [simd_float4x4]
    /// Set when the skeleton comes from another game and moves like one of this game's.
    let borrowed: Borrowed?
    init(_ bones: [Bone], _ bind: [simd_float4x4], _ borrowed: Borrowed?) { self.bones = bones; self.bind = bind; inverseBind = bind.map(\.inverse); helpers = []; self.borrowed = borrowed }
    init?(_ r: Resource, _ s: Int?) {
        guard let s, let b = r.ptr(s) else { return nil }
        let v = r.v; var bones: [Bone] = []
        for i in 0..<v.short(s + 0x14) {
            let o = b + i * 0xE0, parent = r.ptr(o + 0x10).map { ($0 - b) / 0xE0 } ?? -1, q = v.vec4(o + 0x40)
            bones.append(Bone(name: r.str(o), id: v.short(o + 0x16), parent: parent < i ? parent : -1, pos: v.vec3(o + 0x20),
                              rot: simd_length(q) > 0.01 ? simd_quatf(vector: simd_normalize(q)) : noRotation))
        }
        guard !bones.isEmpty else { return nil }
        var g: [simd_float4x4] = []
        for b in bones { let l = trs(b.pos, b.rot); g.append(b.parent >= 0 ? g[b.parent] * l : l) }
        self.bones = bones; bind = g; inverseBind = g.map(\.inverse); borrowed = nil
        // The animations leave out the helper bones that shape shoulders, sleeves and calves, so they are worked out here.
        // They hang off the bone above the limb they follow, so each is tied to that limb's own frame instead.
        let at = Dictionary(bones.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        func tie(_ id: Int, _ limb: Int, swing: Float, twist: Float, end: Int? = nil) -> Helper? {
            guard let r = at[id], let l = at[limb], bones[l].parent >= 0 else { return nil }
            return Helper(bone: r, limb: l, end: end.flatMap { at[$0] }, swing: swing, twist: twist, rel: g[l].inverse * g[r])
        }
        func follow(_ id: Int, _ end: Int, _ share: Float) -> Helper? { at[end].map { bones[$0].parent }.flatMap { $0 >= 0 ? tie(id, bones[$0].id, swing: 1, twist: share, end: end) : nil } }
        helpers = [tie(14496, 1217, swing: 0.5, twist: 0), tie(14752, 1224, swing: 0.5, twist: 0),              // shoulder
                   tie(15857, 1217, swing: 1, twist: 0.4), tie(15873, 1224, swing: 1, twist: 0.4),              // top of the arm
                   follow(14497, 1219, 0.6), follow(14753, 1232, 0.6), follow(14512, 420, 0.4), follow(14768, 425, 0.4)].compactMap { $0 }
    }
    /// Where a bone rests, seen from the first one. Some guns keep that one metres away from the gun itself.
    func rest(_ i: Int) -> simd_float4x4? { bind.indices.contains(i) ? inverseBind[0] * bind[i] : nil }
    private struct Helper { let bone: Int, limb: Int, end: Int?; let swing: Float, twist: Float; let rel: simd_float4x4 }
    private let helpers: [Helper]
    /// Splits a rotation into a swing and a twist about the bone's own (X) axis.
    private static func split(_ d: simd_quatf) -> (swing: simd_quatf, angle: Float) {
        let v = d.vector, l = sqrt(v.x * v.x + v.w * v.w); guard l > 1e-4 else { return (d, 0) }
        var a = 2 * atan2(v.x, v.w); if a > .pi { a -= 2 * .pi } else if a < -.pi { a += 2 * .pi }
        return (d * simd_quatf(ix: v.x / l, iy: 0, iz: 0, r: v.w / l).inverse, a)
    }
    /// Cranes and the like are built from parts that each sit on a bone; this moves a part to where it rests.
    func placed(_ m: Mesh) -> Mesh {
        guard !m.skinned, bind.indices.contains(m.bone), m.bone > 0 else { return m }
        let b = bind[m.bone]; var o = m
        for i in o.vertices.indices { let v = o.vertices[i], p = b * SIMD4<Float>(v.px, v.py, v.pz, 1), n = b * SIMD4<Float>(v.nx, v.ny, v.nz, 0)
            o.vertices[i].px = p.x; o.vertices[i].py = p.y; o.vertices[i].pz = p.z; o.vertices[i].nx = n.x; o.vertices[i].ny = n.y; o.vertices[i].nz = n.z }
        return o
    }
    /// Model-space bone matrices for one or more clips (body first, then face).
    /// `upper` plays another clip from the chest up, for talking on the phone while walking.
    /// `from` is what the body did before, with how much of it is left. `limbs` are turned by hand, with how much that counts.
    func pose(_ clips: [AnimClip], _ t: Float, upper: (AnimClip, Float)? = nil, from: ([AnimClip], Float, (AnimClip, Float)?, Float)? = nil, limbs: [String: (simd_quatf, Float)] = [:], face: [(AnimClip, Float, Float)] = []) -> [simd_float4x4] {
        if let b = borrowed { let d = b.donor.pose(clips, t, upper: upper, from: from, limbs: limbs); if !limbs.isEmpty || keepsDriven { driven = d }; return b.pose(d) }
        let old = from.map { locals($0.0, $0.1, $0.2) }, now = locals(clips, t, upper)
        var g: [simd_float4x4] = [], turn: [simd_quatf] = []; g.reserveCapacity(bones.count); turn.reserveCapacity(bones.count)
        for (i, b) in bones.enumerated() {
            var (p, q) = now[i]; if let o = old?[i], let w = from?.3 { p += (o.0 - p) * w; q = simd_slerp(q, o.1, w) }; if !face.isEmpty, inFace[i] { express(b, face, &p, &q) }; if !limbs.isEmpty, let l = limbs[b.name] { q = l.1 >= 1 ? l.0 : simd_slerp(q, l.0, l.1) }
            turn.append(q); let l = trs(p, q); g.append(b.parent >= 0 ? g[b.parent] * l : l)
        }
        return help(&g, turn)
    }
    /// The bones of the face: everything that hangs off the head.
    private lazy var inFace: [Bool] = { var f = [Bool](repeating: false, count: bones.count); for (i, b) in bones.enumerated() where b.parent >= 0 { f[i] = f[b.parent] || bones[b.parent].name == "Char_Head" }; return f }()
    /// Main characters have a finer face than people in the street.
    lazy var fineFace: Bool = bones.contains { $0.id == 43283 }
    /// Mixes face clips by weight, on top of what the face does already.
    private func express(_ b: Bone, _ face: [(AnimClip, Float, Float)], _ p: inout SIMD3<Float>, _ q: inout simd_quatf) {
        var dp = SIMD3<Float>(), dq = SIMD4<Float>(), wp: Float = 0, wq: Float = 0
        for (c, t, w) in face where w > 0.001 { if let x = c.vector(t, Track.position, b.id) { dp += x * w; wp += w }; if let x = c.rotation(t, Track.rotation, b.id) { let v = simd_dot(x.vector, q.vector) < 0 ? -x.vector : x.vector; dq += v * w; wq += w } }
        if wp > 0.001 { p += (dp / wp - p) * min(1, wp) }; if wq > 0.001, simd_length(dq) > 1e-4 { q = simd_slerp(q, simd_quatf(vector: simd_normalize(dq)), min(1, wq)) }
    }
    /// For a borrowed skeleton: the last pose of the one that drives it, kept while someone is being posed.
    private(set) var driven: [simd_float4x4]?; var keepsDriven = false
    private func locals(_ clips: [AnimClip], _ t: Float, _ upper: (AnimClip, Float)?) -> [(SIMD3<Float>, simd_quatf)] {
        var high = [Bool](repeating: false, count: upper == nil ? 0 : bones.count)
        var out: [(SIMD3<Float>, simd_quatf)] = []; out.reserveCapacity(bones.count)
        for (i, b) in bones.enumerated() {
            var p = b.pos, q = b.rot, clips = clips, t = t
            if let u = upper { high[i] = b.parent >= 0 && high[b.parent] || b.name == "Char_Neck" || b.name == "Char_L_Clavicle" || b.name == "Char_R_Clavicle"; if high[i] { clips = [u.0]; t = u.1 } }
            for c in clips {
                if let x = c.vector(t, Track.position, b.id) { p = x }
                if let x = c.rotation(t, Track.rotation, b.id) { q = x }
            }
            out.append((p, q))
        }
        return out
    }
    private func help(_ g: inout [simd_float4x4], _ turn: [simd_quatf]) -> [simd_float4x4] {
        for h in helpers {
            if let e = h.end {      // follows the limb rigidly, plus a share of the hand's (or foot's) roll
                let a = Self.split(bones[e].rot.inverse * turn[e]).angle
                g[h.bone] = g[h.limb] * simd_float4x4(simd_quatf(angle: a * h.twist, axis: [1, 0, 0])) * h.rel; continue
            }
            let b = bones[h.limb], (s, a) = Self.split(b.rot.inverse * turn[h.limb]), at = g[h.limb].columns.3
            var m = g[b.parent] * simd_float4x4(b.rot * simd_slerp(noRotation, s, h.swing) * simd_quatf(angle: a * h.twist, axis: [1, 0, 0])); m.columns.3 = at; g[h.bone] = m * h.rel
        }
        return g
    }
}

/// Layout shared with the Metal vertex shader.
struct Vertex { var px: Float = 0, py: Float = 0, pz: Float = 0, nx: Float = 0, ny: Float = 0, nz: Float = 1, u: Float = 0, v: Float = 0
    var color: UInt32 = .max, weights: UInt32 = 255, bones: SIMD4<UInt16> = .zero, pad: UInt32 = 0 }

/// `bucket` is the game's own draw order: 0 solid, 1 see-through, 2 decal, 3 cut-out.
struct Material { var shader = "", bucket = 0, textures: [UInt32: String] = [:], values: [UInt32: SIMD4<Float>] = [:]
    static let diffuse: UInt32 = 0x2B5170FD, bump: UInt32 = 0x46B7C64F, spec: UInt32 = 0x608799C6 }
struct Mesh { var vertices: [Vertex], indices: [UInt16], material: Material, skinned: Bool, bone: Int }

struct TextureData { let name: String, width: Int, height: Int, format: UInt32, levels: Int, data: Data; var at = -1 }

enum Models {
    static func textures(_ r: Resource, at o: Int = 0) -> [UInt32: TextureData] {
        guard let k = r.ptr(o + 16), let a = r.ptr(o + 24) else { return [:] }
        var out: [UInt32: TextureData] = [:]
        for i in 0..<r.v.short(o + 20) {
            if let t = r.ptr(a + 4 * i), let x = texture(r, t) { out[r.v.u32(k + 4 * i)] = x }
        }
        return out
    }
    static func texture(_ r: Resource, _ t: Int) -> TextureData? {
        guard let d = r.phys(t + 0x48) ?? r.phys(t + 0x40) ?? texturePointer(r, t) else { return nil }
        let w = r.v.short(t + 0x1C), h = r.v.short(t + 0x1E), f = r.v.u32(t + 0x20), n = max(1, Int(r.v.u8(t + 0x27))); guard w > 0, h > 0 else { return nil }
        var size = 0; for l in 0..<n { size += levelSize(f, w >> l, h >> l) }
        return TextureData(name: textureName(r.str(t + 0x14)), width: w, height: h, format: f, levels: n, data: r.p.slice(d, size), at: d)
    }
    private static func texturePointer(_ r: Resource, _ t: Int) -> Int? { for o in stride(from: 0x40, to: 0x50, by: 4) { if let p = r.phys(t + o) { return p } }; return nil }
    static func blockBytes(_ f: UInt32) -> Int { f == 0x31545844 ? 8 : f == 0x33545844 || f == 0x35545844 ? 16 : 0 }
    static func levelSize(_ f: UInt32, _ w: Int, _ h: Int) -> Int {
        let b = blockBytes(f); if b > 0 { return max(1, (max(w, 1) + 3) / 4) * max(1, (max(h, 1) + 3) / 4) * b }
        return max(w, 1) * max(h, 1) * (f == 50 ? 1 : 4)
    }
    static func textureName(_ s: String) -> String {
        (s.split(separator: "/").last.map(String.init) ?? s).replacingOccurrences(of: ".dds", with: "").lowercased()
    }

    static func skeleton(_ r: Resource, _ d: Int) -> Skeleton? { Skeleton(r, r.ptr(d + 12)) }
    static func embedded(_ r: Resource, _ d: Int) -> [UInt32: TextureData] {
        guard let sg = r.ptr(d + 8), let t = r.ptr(sg + 4) else { return [:] }; return textures(r, at: t)
    }

    static func materials(_ r: Resource, _ d: Int) -> [Material] {
        guard let sg = r.ptr(d + 8) else { return [] }
        return r.list(sg + 8).map { s in
            var m = Material(); m.shader = r.str(s + 0x44).lowercased(); m.bucket = Int(r.v.u8(s + 9))
            guard let p = r.ptr(s + 0x14), let ty = r.ptr(s + 0x24), let hs = r.ptr(s + 0x34) else { return m }
            for j in 0..<r.v.int(s + 0x1C) {
                guard let x = r.ptr(p + 4 * j) else { continue }
                let h = r.v.u32(hs + 4 * j), t = r.v.u8(ty + j)
                if t == 0 { m.textures[h] = textureName(r.str(x + 0x14)) } else if t == 1 { m.values[h] = r.v.vec4(x) }
            }
            return m
        }
    }

    /// Lampposts, traffic lights, bins and other things that break are stored in pieces, one per bone.
    static func pieces(_ r: Resource, _ d: Int) -> [Mesh] {
        guard let kids = r.ptr(0xD4) else { return [] }; let mats = materials(r, d)
        return (0..<Int(r.v.u8(0x1F3))).flatMap { i -> [Mesh] in
            guard let k = r.ptr(kids + 4 * i), let q = r.ptr(k + 0x90) else { return [] }
            return meshes(r, q, inherit: mats).map { var m = $0; m.bone = r.v.short(k + 14); return m }
        }
    }

    /// Reads the most detailed level of a drawable.
    /// `level` 1 and up ask for a simpler version, for things far away.
    static func meshes(_ r: Resource, _ d: Int, inherit: [Material] = [], level: Int = 0) -> [Mesh] {
        var mats = materials(r, d); if mats.isEmpty { mats = inherit }
        let lods = (0..<4).compactMap({ r.ptr(d + 0x40 + 4 * $0) }).filter({ !r.list($0).isEmpty }); guard !lods.isEmpty else { return [] }; let lod = lods[min(level, lods.count - 1)]
        let v = r.v; var out: [Mesh] = []
        for m in r.list(lod) {
            let skinned = v.u8(m + 0x15) == 1, bone = Int(v.u8(m + 0x17)), map = r.ptr(m + 0x10)
            for (gi, g) in r.list(m + 4).enumerated() {
                guard let vb = r.ptr(g + 0x0C), let ib = r.ptr(g + 0x1C), let decl = r.ptr(vb + 0x10),
                      let vd = r.phys(vb + 8) ?? r.phys(vb + 0x18), let id = r.phys(ib + 8) else { continue }
                let n = v.short(vb + 4), stride = v.int(vb + 0x0C), flags = v.u32(decl), types = v.u64(decl + 8), ni = v.int(g + 0x2C)
                let bm = r.ptr(g + 0x38), bc = v.short(g + 0x3E) > 0 ? v.short(g + 0x3E) : 256
                var off = [Int](repeating: -1, count: 16), o = 0
                for e in 0..<16 where flags >> UInt32(e) & 1 == 1 {
                    off[e] = o
                    switch (types >> UInt64(4 * e)) & 15 { case 0: o += 2; case 1: o += 4; case 2: o += 6; case 3: o += 8; case 4: o += 4; case 5: o += 8; case 6: o += 12; case 7: o += 16; default: o += 4 }
                }
                guard n > 0, ni > 0, stride >= 12, r.p.count >= vd + n * stride else { continue }
                var vs = [Vertex](repeating: Vertex(), count: n)
                for i in 0..<n {
                    let b = vd + i * stride; var x = Vertex()
                    x.px = r.p.f32(b); x.py = r.p.f32(b + 4); x.pz = r.p.f32(b + 8)
                    if off[3] >= 0 { x.nx = r.p.f32(b + off[3]); x.ny = r.p.f32(b + off[3] + 4); x.nz = r.p.f32(b + off[3] + 8) }
                    if off[6] >= 0 { x.u = r.p.f32(b + off[6]); x.v = r.p.f32(b + off[6] + 4) }
                    if off[4] >= 0 { x.color = r.p.u32(b + off[4]) }
                    if skinned, off[1] >= 0, off[2] >= 0 {
                        x.weights = r.p.u32(b + off[1])
                        for k in 0..<4 { let q = Int(r.p.u8(b + off[2] + k)); x.bones[k] = q < bc && bm != nil ? v.u16(bm! + 2 * q) : UInt16(q) }
                    } else { x.weights = 255; x.bones = .init(UInt16(bone), 0, 0, 0) }
                    vs[i] = x
                }
                var idx = [UInt16](repeating: 0, count: ni); for i in 0..<ni { let q = r.p.u16(id + 2 * i); idx[i] = Int(q) < n ? q : 0 }
                let mi = map.map { v.short($0 + 2 * gi) } ?? 0
                out.append(Mesh(vertices: vs, indices: idx, material: mi < mats.count ? mats[mi] : Material(), skinned: skinned, bone: bone))
            }
        }
        return out
    }
}
