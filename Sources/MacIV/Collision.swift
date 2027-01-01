import Foundation
import simd

/// The invisible shapes the game walks, drives and shoots against, from .wbn and .wbd files.
struct Collision {
    /// One solid surface kind, with its corners in threes.
    struct Piece { let material: Int; var corners: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [] }
    struct Shape { let name: UInt32, pieces: [Piece], kinds: Set<Int>; var triangles: Int { pieces.reduce(0) { $0 + $1.corners.count / 3 } } }
    private(set) var shapes: [Shape] = []
    /// Faces whose stored direction doesn't fit their corners. Only for the check.
    private(set) var odd = 0

    init?(_ r: Resource, dictionary: Bool) {
        if dictionary { for (h, o) in r.dictionary { add(r, o, h) } } else if let o = r.ptr(8) { add(r, o, 0) }
        guard !shapes.isEmpty else { return nil }
    }
    private mutating func add(_ r: Resource, _ o: Int, _ name: UInt32) { var p: [Int: Piece] = [:], k = Set<Int>(); read(r, o, matrix_identity_float4x4, &p, &k, 0); shapes.append(Shape(name: name, pieces: p.values.sorted { $0.material < $1.material }, kinds: k)) }

    private mutating func read(_ r: Resource, _ o: Int, _ m: simd_float4x4, _ out: inout [Int: Piece], _ kinds: inout Set<Int>, _ depth: Int) {
        let v = r.v, kind = Int(v.u8(o + 4)); kinds.insert(kind); guard depth < 6 else { return }
        func place(_ p: SIMD3<Float>) -> SIMD3<Float> { let q = m * SIMD4<Float>(p, 1); return .init(q.x, q.y, q.z) }
        func face(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ mat: Int) { let n = simd_cross(b - a, c - a), l = simd_length(n); let d = l > 1e-9 ? n / l : SIMD3<Float>(0, 0, 1); out[mat, default: Piece(material: mat)].corners += [a, b, c]; out[mat]!.normals += [d, d, d] }
        switch kind {
        case 12:        // several shapes together, each with its own place
            guard let kids = r.ptr(o + 0x80) else { return }; let places = r.ptr(o + 0x84)
            for i in 0..<min(4096, v.short(o + 0x90)) { guard let k = r.ptr(kids + 4 * i) else { continue }
                var t = matrix_identity_float4x4; if let p = places { let c = (0..<4).map { v.vec3(p + 64 * i + 16 * $0) }; if c.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }), simd_length(c[0]) > 0.5 { t = simd_float4x4(.init(c[0], 0), .init(c[1], 0), .init(c[2], 0), .init(c[3], 1)) } }
                read(r, k, m * t, &out, &kinds, depth + 1) }
        case 4, 10:     // faces with three or four corners
            guard let q = r.ptr(o + 0xB0), let f = r.ptr(o + 0x8C) else { return }; let n = v.int(o + 0xC8), count = v.int(o + 0xCC), step = v.vec3(o + 0x90), mid = v.vec3(o + 0xA0), mats = r.ptr(o + 0xD0), kindsOf = Int(v.u8(o + 0xD8))
            guard n > 2, n <= 65536, count > 0, q + 6 * n <= v.count, f + 32 * count <= v.count else { return }
            let p = (0..<n).map { i in place(mid + step * SIMD3<Float>(Float(v.i16(q + 6 * i)), Float(v.i16(q + 6 * i + 2)), Float(v.i16(q + 6 * i + 4)))) }
            for i in 0..<count { let a = f + 32 * i, c = (0..<4).map { v.short(a + 16 + 2 * $0) }; guard c.allSatisfy({ $0 < n }) else { odd += 1; continue }
                let w = Int(v.u8(a + 12)), mat = mats.map { w < kindsOf ? Int(v.u8($0 + 4 * w)) : 0 } ?? 0
                let want = m * SIMD4<Float>(v.vec3(a), 0), got = simd_cross(p[c[1]] - p[c[0]], p[c[2]] - p[c[0]]), l = simd_length(got); if l > 1e-2, simd_dot(got / l, .init(want.x, want.y, want.z)) < 0.8 { odd += 1 }
                face(p[c[0]], p[c[1]], p[c[2]], mat); if c[3] != 0 { face(p[c[0]], p[c[2]], p[c[3]], mat) } }
        default:        // balls, capsules and boxes: shown as the box around them
            let hi = v.vec3(o + 0x10), lo = v.vec3(o + 0x20); guard hi.x.isFinite, lo.x.isFinite, simd_length(hi - lo) < 1e5 else { return }
            let p = (0..<8).map { place(.init($0 & 1 == 0 ? lo.x : hi.x, $0 & 2 == 0 ? lo.y : hi.y, $0 & 4 == 0 ? lo.z : hi.z)) }
            for s in [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]] { face(p[s[0]], p[s[1]], p[s[2]], 0); face(p[s[0]], p[s[2]], p[s[3]], 0) }
        }
    }

    /// The names of the surfaces, in the order the game counts them.
    static func materials(_ root: URL) -> [String] {
        let t = (try? String(contentsOf: root.appendingPathComponent("common/data/materials/materials.dat"), encoding: .isoLatin1)) ?? ""
        return t.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }.compactMap { l in let w = l.split(whereSeparator: { $0 == " " || $0 == "\t" }); return w.count > 5 ? w[0].lowercased().replacingOccurrences(of: "_", with: " ") : nil }
    }
    /// A steady colour of its own for every surface.
    static func color(_ m: Int) -> SIMD3<Float> { let h = Float((m * 97 + 13) % 360) / 60, x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1), c: [SIMD3<Float>] = [[1, x, 0], [x, 1, 0], [0, 1, x], [0, x, 1], [x, 0, 1], [1, 0, x]]; return c[Int(h) % 6] * 0.55 + 0.35 }

    /// As a model that the preview and the export know how to handle. A mesh can count only 65,536 corners.
    func bundle(_ names: [String], _ shown: (UInt32) -> String?) -> ModelBundle {
        var b = ModelBundle(texture: { _, _ in nil })
        for s in shapes { let title = s.name == 0 ? "everything" : shown(s.name) ?? String(format: "%08x", s.name); var meshes: [Mesh] = []
            for p in s.pieces { let c = Self.color(p.material), rgba = UInt32(c.x * 255) | UInt32(c.y * 255) << 8 | UInt32(c.z * 255) << 16 | 0xFF000000
                for at in stride(from: 0, to: p.corners.count, by: 65535) { let e = min(p.corners.count, at + 65535)
                    let vs = (at..<e).map { i in var x = Vertex(); let q = p.corners[i], n = p.normals[i]; x.px = q.x; x.py = q.y; x.pz = q.z; x.nx = n.x; x.ny = n.y; x.nz = n.z; x.color = rgba; return x }
                    var m = Material(); m.shader = "collision"; m.textures[Material.diffuse] = p.material < names.count ? names[p.material] : "surface \(p.material)"; meshes.append(Mesh(vertices: vs, indices: (0..<UInt16(e - at)).map { $0 }, material: m, skinned: false, bone: 0)) } }
            b.parts.append(.init(id: b.parts.count, name: title, meshes: meshes, own: [:])) }
        return b
    }
}
