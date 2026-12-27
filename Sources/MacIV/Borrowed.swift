import Foundation
import Metal
import simd

/// Lets a skeleton with other bones move to GTA IV's animations, by turning each bone as much as the matching one turns.
struct Borrowed: @unchecked Sendable {
    let donor: Skeleton, scale: Float
    let match: [Int?]; private let fixed: [simd_quatf], local: [simd_float4x4], parents: [Int], bind: [simd_float4x4], hips: Int, donorHips: Int

    init?(_ names: [String], _ parents: [Int], _ bind: [simd_float4x4], _ donor: Skeleton) {
        var labels = names.map(SourceModel.part)
        // Blocky figures have arms of one piece: their "forearm" is the whole arm.
        for s in ["l_", "r_"] where !labels.contains(s + "upperarm") { labels = labels.map { $0 == s + "forearm" ? s + "upperarm" : $0 == s + "hand" ? s + "forearm" : $0 } }
        func index(_ n: [String]) -> [String: Int] { var o: [String: Int] = [:]; for (i, p) in n.enumerated() { if !p.isEmpty, o[p] == nil { o[p] = i } }; return o }
        let mine = index(labels), theirs = index(donor.bones.map { SourceModel.part($0.name) }); guard let h = mine["pelvis"], let dh = theirs["pelvis"] else { return nil }
        func at(_ p: String) -> SIMD3<Float>? { mine[p].map { let c = bind[$0].columns.3; return .init(c.x, c.y, c.z) } }
        func their(_ p: String) -> SIMD3<Float>? { theirs[p].map { let c = donor.bind[$0].columns.3; return .init(c.x, c.y, c.z) } }
        // The two bodies stand differently at rest, so first bring each limb of this one to where the other holds it.
        var fix: [String: simd_quatf] = [:]
        func reach(_ p: String, _ to: String, from: simd_quatf, flat: Bool = false) -> simd_quatf {
            guard let a = at(p), let b = at(to), let c = their(p), let d = their(to) else { return from }; var x = from.act(b - a), y = d - c; if flat { x.z = 0; y.z = 0 }
            guard simd_length(x) > 1e-4, simd_length(y) > 1e-4 else { return from }; x = simd_normalize(x); y = simd_normalize(y); return simd_dot(x, y) < -0.999 ? from : simd_quatf(from: x, to: y) * from
        }
        for s in ["l_", "r_"] {
            let thigh = reach(s + "thigh", s + "calf", from: noRotation), calf = reach(s + "calf", s + "foot", from: thigh), foot = reach(s + "foot", s + "toe0", from: noRotation, flat: true)
            let upper = reach(s + "upperarm", s + "forearm", from: noRotation), fore = reach(s + "forearm", s + "hand", from: upper); var hand = fore
            fix[s + "thigh"] = thigh; fix[s + "calf"] = calf; fix[s + "foot"] = foot; fix[s + "toe0"] = foot; fix[s + "upperarm"] = upper; fix[s + "forearm"] = fore
            func palm(_ get: (String) -> SIMD3<Float>?, _ last: String) -> simd_float3x3? { guard let w = get(s + "hand"), let m = get(s + "finger2"), let i = get(s + "finger1"), let l = get(s + last) else { return nil }
                let x = m - w, n = simd_cross(x, l - i); guard simd_length(x) > 1e-3, simd_length(n) > 1e-6 else { return nil }; let a = simd_normalize(x), c = simd_normalize(n); return .init(a, simd_cross(c, a), c) }
            if let a = palm(at, mine[s + "finger4"] != nil ? "finger4" : "finger3"), let b = palm(their, "finger3") { hand = simd_quatf(b * a.transpose) }
            fix[s + "hand"] = hand
            for f in 0..<5 { let d = min(f, 3), one = s + "finger\(f)"; var q = hand
                for (k, j) in ["", "1", "2"].enumerated() { if k < 2, let a = at(one + j), let b = at(one + ["1", "2"][k]), let c = their(s + "finger\(d)" + j), let e = their(s + "finger\(d)" + ["1", "2"][k]) { let x = q.act(b - a), y = e - c; if simd_length(x) > 1e-4, simd_length(y) > 1e-4 { q = simd_quatf(from: simd_normalize(x), to: simd_normalize(y)) * q } }; fix[one + j] = q } }
        }
        var m: [Int?] = [], f: [simd_quatf] = [], l: [simd_float4x4] = []
        for i in names.indices { let p = labels[i], own = !p.isEmpty && mine[p] == i, d = own ? theirs[p] ?? (p.contains("finger4") ? theirs[p.replacingOccurrences(of: "finger4", with: "finger3")] : nil) : nil
            m.append(d); f.append((fix[p] ?? noRotation) * simd_quatf(bind[i])); l.append(parents[i] >= 0 ? bind[parents[i]].inverse * bind[i] : bind[i]) }
        match = m; fixed = f; local = l; self.parents = parents; self.bind = bind; hips = h; donorHips = dh; self.donor = donor
        let tall = (at("pelvis")!.z - min(at("l_foot")?.z ?? 0, at("r_foot")?.z ?? 0)), other = their("pelvis")!.z - (their("l_foot")?.z ?? 0); scale = tall > 0.05 && other > 0.05 ? tall / other : 1
    }
    func pose(_ p: [simd_float4x4]) -> [simd_float4x4] {
        var g: [simd_float4x4] = []; g.reserveCapacity(match.count)
        for i in match.indices { let up = parents[i]; var m = up >= 0 ? g[up] * local[i] : local[i]
            if let d = match[i] { var r = simd_float4x4(simd_quatf(p[d]) * simd_quatf(donor.bind[d]).inverse * fixed[i])
                if i == hips { var s = (p[d].columns.3 - donor.bind[d].columns.3) * scale + bind[i].columns.3; s.w = 1; r.columns.3 = s } else { r.columns.3 = m.columns.3 }; m = r }
            g.append(m) }
        return g
    }
}

extension Skeleton {
    /// A skeleton from another game. With a donor, it plays the donor's animations.
    convenience init(_ s: SourceModel, donor: Skeleton?) {
        let bones = s.names.indices.map { i -> Bone in let l = s.parents[i] >= 0 ? s.bind[s.parents[i]].inverse * s.bind[i] : s.bind[i]; return Bone(name: s.names[i], id: 0x10000 + i, parent: s.parents[i], pos: .init(l.columns.3.x, l.columns.3.y, l.columns.3.z), rot: simd_quatf(l)) }
        self.init(bones, s.bind, donor.flatMap { Borrowed(s.names, s.parents, s.bind, $0) })
    }
}

extension Assets {
    /// A model from Garry's Mod. `look` picks its skin and parts; 0 is how it normally looks.
    func gmodModel(_ path: String, look: Int = 0) -> GPUModel {
        let g = GPUModel(), files = gmod; guard let e = files.entry(path) else { return g }; let stem = String(path.dropLast(4))
        guard let m = files.packs[e.pack].load(path), let v = files.find(stem + ".vvd", e.pack), let x = [".dx90.vtx", ".dx80.vtx", ".sw.vtx", ".vtx"].lazy.compactMap({ files.find(stem + $0, e.pack) }).first, let s = SourceModel(m, v, x, look: look) else { return g }
        g.name = path; g.skeleton = Skeleton(s, donor: e.kind == .person ? model("m_y_street_01", .iv).skeleton : nil)
        func text(_ n: String) -> String? { files.find(n, e.pack).map { String(decoding: $0, as: UTF8.self) } }
        func material(_ i: Int) -> SourceMaterial? {
            let t = s.skin.indices.contains(i) ? s.skin[i] : i; guard s.textures.indices.contains(t) else { return nil }; let n = s.textures[t]
            for f in s.folders + [""] { if let x = text(GmodPack.clean("materials/" + f + "/" + n + ".vmt")) { return SourceMaterial(x) { text($0.hasPrefix("materials/") ? $0 : "materials/" + $0) } } }; return nil }
        func picture(_ n: String?) -> (MTLTexture, TextureData)? { guard let n, let d = files.find("materials/" + n + ".vtf", e.pack), let t = SourceTexture.read(d, n), let x = gpu.texture(t) else { return nil }; return (x, t) }
        var pictures: [String: (MTLTexture, TextureData)?] = [:], lo = SIMD3<Float>(repeating: 1e9), hi = -lo
        func cached(_ n: String?) -> (MTLTexture, TextureData)? { guard let n else { return nil }; if let p = pictures[n] { return p }; let p = picture(n); pictures[n] = .some(p); return p }
        for p in s.parts {
            let mat = material(p.material), own = mat?.picture("$basetexture"), iris = mat?.picture("$iris"), shader = mat?.shader ?? ""; if shader.contains("nodraw") || own?.hasPrefix("tools/") == true || mat?.on("$no_draw") == true { continue }
            for q in p.vertices { let a = SIMD3<Float>(q.px, q.py, q.pz); lo = simd_min(lo, a); hi = simd_max(hi, a) }
            func add(_ vs: [Vertex], _ idx: [UInt16], _ kind: String, _ t: MTLTexture?, normal: MTLTexture? = nil) {
                var k = Material(); k.shader = kind; guard !idx.isEmpty, let y = gpu.mesh(Mesh(vertices: vs, indices: idx, material: k, skinned: true, bone: 0), lookup: { _ in nil }) else { return }
                y.diffuse = t; y.u.hasDiffuse = t == nil ? 0 : 1; y.normal = normal; y.u.hasNormal = normal == nil ? 0 : 1; y.textureName = own ?? ""; if let c = mat?.tint { y.u.tint = .init(pow(simd_max(c, .zero), .init(repeating: 2.2)), 1) }; g.meshes.append(y) }
            if let n = p.eye, let iris { let uv = p.vertices.map { SourceModel.iris(s.eyes[n], $0) }; let pic = cached(iris)
                if shader.contains("refract") || own == nil { var vs = p.vertices; for i in vs.indices { vs[i].u = max(0.002, min(0.998, uv[i].x)); vs[i].v = max(0.002, min(0.998, uv[i].y)) }; add(vs, p.indices, "ped", pic?.0) }
                else { add(p.vertices, p.indices, "ped", cached(own)?.0); if let t = pic.flatMap({ SourceTexture.iris($0.1) }).flatMap({ gpu.texture($0) }) {
                    var vs = p.vertices, idx: [UInt16] = []; for i in vs.indices { vs[i].u = uv[i].x / 4 + 0.375; vs[i].v = uv[i].y / 4 + 0.375 }
                    for i in stride(from: 0, to: p.indices.count, by: 3) { let c = (0..<3).map { uv[Int(p.indices[i + $0])] }; if c.map(\.x).max()! > 0, c.map(\.x).min()! < 1, c.map(\.y).max()! > 0, c.map(\.y).min()! < 1, c.allSatisfy({ abs($0.x - 0.5) < 1.9 && abs($0.y - 0.5) < 1.9 }) { idx += p.indices[i..<i + 3] } }
                    add(vs, idx, "ped_alpha", t) } }
                continue }
            let bump = (mat?.on("$ssbump") == true ? nil : cached(mat?.picture("$bumpmap") ?? mat?.picture("$normalmap")))?.0, pic = cached(own) ?? cached(mat?.picture("$basetexture2"))
            if pic == nil, mat?.on("$translucent") == true || shader.contains("refract") || shader.contains("eye") { continue }     // glass effects with no picture of their own
            let kind = mat?.on("$additive") == true || mat?.on("$translucent") == true ? "ped_alpha" : mat?.on("$alphatest") == true ? "ped_cutout" : "ped"
            add(p.vertices, p.indices, kind, pic?.0, normal: bump)
        }
        if e.kind == .car, let k = g.skeleton { g.wheelBones = k.bones.indices.filter { let n = k.bones[$0].name.lowercased(); return n.contains("wheel") && !n.contains("steer") } }
        if hi.x >= lo.x { g.center = (lo + hi) / 2; g.radius = max(0.1, simd_length(hi - lo) / 2) }; if e.kind == .person { g.center = .zero; g.radius = max(1.1, hi.z * 0.7) }
        return g
    }
}
