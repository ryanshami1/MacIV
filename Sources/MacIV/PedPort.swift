import CoreGraphics
import Foundation
import simd

/// One of the game's packed files, taken apart so that something else can be put into it.
struct Unpacked {
    var v: Data, p: Data; private let head: Data
    init?(_ file: Data) { guard let r = Resource(file) else { return nil }; v = Data(bytes: r.v.p, count: r.v.count); p = Data(bytes: r.p.p, count: r.p.count); head = Data(file.prefix(12)) }
    func u32(_ o: Int) -> UInt32 { guard o + 4 <= v.count else { return 0 }; return (0..<4).reduce(0) { $0 | UInt32(v[o + $1]) << UInt32(8 * $1) } }
    func u16(_ o: Int) -> Int { Int(u32(o) & 0xFFFF) }
    func ptr(_ o: Int) -> Int? { let x = u32(o), n = Int(x & 0xFFFFFFF); return x >> 28 == 5 && n < v.count ? n : nil }
    func phys(_ o: Int) -> Int? { let x = u32(o), n = Int(x & 0xFFFFFFF); return x >> 28 == 6 && n < p.count ? n : nil }
    func list(_ o: Int) -> [Int] { guard let a = ptr(o) else { return [] }; return (0..<u16(o + 4)).compactMap { ptr(a + 4 * $0) } }
    func word(_ o: Int) -> String { guard let a = ptr(o) else { return "" }; return String(decoding: v[a...].prefix(200).prefix { $0 != 0 }, as: UTF8.self) }
    mutating func put(_ o: Int, _ x: UInt32) { for k in 0..<4 { v[o + k] = UInt8(truncatingIfNeeded: x >> UInt32(8 * k)) } }
    mutating func put16(_ o: Int, _ x: Int) { v[o] = UInt8(x & 255); v[o + 1] = UInt8(x >> 8 & 255) }
    mutating func put(_ o: Int, _ x: SIMD4<Float>) { for k in 0..<4 { put(o + 4 * k, x[k].bitPattern) } }
    /// Adds a block at the end and says how to point at it.
    mutating func add(_ d: Data) -> UInt32 { v.append(Data(count: (16 - v.count % 16) % 16)); let at = v.count; v.append(d); return 0x50000000 | UInt32(at) }
    mutating func addBig(_ d: Data) -> UInt32 { p.append(Data(count: (4096 - p.count % 4096) % 4096)); let at = p.count; p.append(d); return 0x60000000 | UInt32(at) }
    /// The game loads each half in blocks that may end up far apart in memory. Sixteen units make one whole block, so everything stays together in a single one.
    func file() throws -> Data {
        func room(_ n: Int) -> (Int, UInt32) { var s = 4096, k: UInt32 = 0; while s < n { s *= 2; k += 1 }; return (s, k) }
        let a = room(v.count), b = room(max(1, p.count)); guard a.1 <= 11, b.1 <= 11 else { throw ViewerError("The model is too big for the game.") }
        let old = (0..<4).reduce(UInt32(0)) { $0 | UInt32(head[8 + $1]) << UInt32(8 * $1) }, f = (old & 0xC0000000) | 16 | a.1 << 11 | 16 << 15 | b.1 << 26
        return try Paint.pack(v + Data(count: a.0 - v.count) + p + Data(count: b.0 - p.count), header: head.prefix(8) + Data((0..<4).map { UInt8(truncatingIfNeeded: f >> UInt32(8 * $0)) }))
    }
}

/// Turns people from Garry's Mod into people of the game's own kind. They take the place of rarely seen passers-by, in the copy that is played only.
enum PedPort {
    /// The people who give up their place. All of them are made of one mesh each for head, top and bottom.
    static let places = ["m_m_fedco", "m_o_mpmobboss", "m_m_lawyer_02", "m_m_saxplayer_01", "m_m_dodgydoc", "m_m_fatmob_01", "m_y_barman_01", "m_o_suited"]
    static let archive = "pc/models/cdimages/componentpeds.img"
    struct Figure { var vertices: [Vertex], indices: [UInt16], picture: [UInt8], side: Int }

    static func make(_ g: Figure, wdd: Data, wtd: Data) throws -> (wdd: Data, wtd: Data) {
        guard var m = Unpacked(wdd), let names = m.ptr(16), let all = m.ptr(24), var t = Unpacked(wtd), let pics = t.ptr(24) else { throw ViewerError("The game's own model couldn't be read.") }
        var done = false; let top = joaat("uppr_000_u")
        for i in 0..<m.u16(20) {
            guard let d = m.ptr(all + 4 * i), let lod = m.ptr(d + 0x40), let model = m.list(lod).first, let geo = m.list(model + 4).first, let vb = m.ptr(geo + 12), let ib = m.ptr(geo + 0x1C) else { throw ViewerError("The game's own model isn't made as expected.") }
            for l in 1..<4 { m.put(d + 0x40 + 4 * l, 0); m.put(d + 0x60 + 4 * l, .max) }
            if m.list(model + 4).count > 1 { m.put16(model + 8, 1); m.put16(model + 10, 1); m.put(model + 0x18, m.u32(model + 0x18) & 0xFF00FFFF | 0x10000) }
            if m.u32(names + 4 * i) == top || m.word((m.list((m.ptr(d + 8) ?? 0) + 8).first.flatMap { m.ptr($0 + 0x14) }.flatMap { a in (0..<16).first { m.ptr(a + 4 * $0).map { m.word($0 + 0x14) }?.hasPrefix("uppr_diff") == true }.flatMap { m.ptr(a + 4 * $0) } } ?? 0) + 0x14).hasPrefix("uppr") {
                // Which bones the mesh uses: the game sends at most 48 along with it.
                var used: [UInt16] = [], at: [UInt16: Int] = [:]; for x in g.vertices { for k in 0..<4 where x.weights >> UInt32(8 * k) & 255 > 0 && at[x.bones[k]] == nil { at[x.bones[k]] = used.count; used.append(x.bones[k]) } }
                guard used.count <= 48, g.vertices.count <= 65535, !g.indices.isEmpty else { throw ViewerError("This model has too many parts for the game (\(used.count) bones, \(g.vertices.count) points).") }
                var vs = Data(capacity: g.vertices.count * 60); func f(_ x: Float) { withUnsafeBytes(of: x.bitPattern.littleEndian) { vs.append(contentsOf: $0) } }; var lo = SIMD3<Float>(repeating: 1e9), hi = -lo
                for x in g.vertices { let n = SIMD3(x.nx, x.ny, x.nz), a = simd_cross(n, abs(n.z) < 0.9 ? [0, 0, 1] : [1, 0, 0]), s = simd_length(a) > 1e-5 ? simd_normalize(a) : SIMD3<Float>(1, 0, 0); lo = simd_min(lo, .init(x.px, x.py, x.pz)); hi = simd_max(hi, .init(x.px, x.py, x.pz))
                    f(x.px); f(x.py); f(x.pz); var w = [UInt8](repeating: 0, count: 4), b = w; for (k, to) in [2, 1, 0, 3].enumerated() { let q = UInt8(x.weights >> UInt32(8 * k) & 255); w[to] = q; b[to] = q > 0 ? UInt8(at[x.bones[k]]!) : 0 }; vs.append(contentsOf: w); vs.append(contentsOf: b)
                    f(n.x); f(n.y); f(n.z); vs.append(contentsOf: [0x9A, 0x8C, 0xE6, 0xFF]); f(x.u); f(x.v); f(s.x); f(s.y); f(s.z); f(1) }
                let decl = m.ptr(vb + 16) ?? 0; guard m.u32(vb + 12) == 60, m.u32(decl) == 0x405F else { throw ViewerError("The game's own model keeps its points in another way.") }
                let vp = m.addBig(vs), ip = m.addBig(Data(g.indices.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] })), bp = m.add(Data(used.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] })), n = g.vertices.count
                m.put16(vb + 4, n); m.put(vb + 8, vp); m.put(vb + 24, vp); m.put(ib + 4, UInt32(g.indices.count)); m.put(ib + 8, ip)
                m.put(geo + 0x2C, UInt32(g.indices.count)); m.put(geo + 0x30, UInt32(g.indices.count / 3)); m.put16(geo + 0x34, n); m.put(geo + 0x38, bp); m.put16(geo + 0x3E, used.count)
                let c = (lo + hi) / 2, r = simd_length(hi - lo) / 2; func same(_ o: Int, _ x: SIMD3<Float>) { for k in 0..<3 { m.put(o + 4 * k, x[k].bitPattern) } }; same(d + 0x10, c); same(d + 0x20, lo); same(d + 0x30, hi)
                if let s = m.ptr(model + 8) { m.put(s, SIMD4(c, r)) }; done = true
            } else if let o = m.phys(ib + 8) { for z in 0..<2 * Int(m.u32(ib + 4)) where o + z < m.p.count { m.p[o + z] = 0 } } // every triangle of the other parts becomes a single point
        }
        guard done else { throw ViewerError("The game's own model has no upper body.") }
        // One picture for the whole figure; no bumps and little shine.
        let side = g.side, levels = 1 + Int(log2(Double(side / 8))); var big = Data(), q = g.picture; for l in 0..<levels { let s = side >> l; big += Paint.encode(q, s, s, 0x31545844); if l + 1 < levels { q = half(q, s) } }
        t.p = Data(); let picture = t.addBig(big), flat = Data((0..<(64 * 64 / 16)).flatMap { _ in [UInt8(0x1F), 0x84, 0x1F, 0x84, 0, 0, 0, 0] }), dark = Data((0..<(64 * 64 / 16)).flatMap { _ in [UInt8(0x82), 0x10, 0x82, 0x10, 0, 0, 0, 0] }), fp = t.addBig(flat), dp = t.addBig(dark)
        for i in 0..<t.u16(20) { guard let x = t.ptr(pics + 4 * i) else { continue }; let n = t.word(x + 0x14)
            let (at, s, l): (UInt32, Int, Int) = n.contains("/uppr_diff_") ? (picture, side, levels) : n.contains("_normal_") ? (fp, 64, 1) : (dp, 64, 1)
            t.put16(x + 0x1C, s); t.put16(x + 0x1E, s); t.put(x + 0x20, 0x31545844); t.put16(x + 0x24, s / 2); t.v[x + 0x27] = UInt8(l); t.put(x + 0x48, at) }
        return (try m.file(), try t.file())
    }
    private static func half(_ q: [UInt8], _ s: Int) -> [UInt8] { let h = s / 2; var o = [UInt8](repeating: 0, count: h * h * 4); q.withUnsafeBufferPointer { q in o.withUnsafeMutableBufferPointer { o in for y in 0..<h { for x in 0..<h { for k in 0..<4 { let a = (2 * y * s + 2 * x) * 4 + k; o[(y * h + x) * 4 + k] = UInt8((Int(q[a]) + Int(q[a + 4]) + Int(q[a + s * 4]) + Int(q[a + s * 4 + 4]) + 2) / 4) } } } } }; return o }

    /// Known faces that come with Garry's Mod, for when the player hasn't chosen enough of their own.
    static let known = ["alyx", "barney", "breen", "eli", "gman_high", "kleiner", "mossman", "odessa", "monk", "police", "combine_soldier", "combine_super_soldier", "zombie_classic"]
    /// The chosen people first, then some of the well-known ones, as many as there are places.
    static func guests(_ chosen: [String], _ a: Assets) -> (guests: [GmodGuest], bad: [String]) {
        let own = a.lib.archive(archive); var seen = Set<String>(), out: [GmodGuest] = [], bad: [String] = [], free = places, want = (chosen + known.map { "models/player/" + $0 + ".mdl" }).filter { seen.insert($0).inserted && a.gmod.entry($0) != nil }
        while !free.isEmpty, !want.isEmpty { // side by side; whoever didn't work out leaves the place to the next
            let jobs = Array(zip(want, free)), l = NSLock(); want.removeFirst(jobs.count); var made = [GmodGuest?](repeating: nil, count: jobs.count)
            DispatchQueue.concurrentPerform(iterations: jobs.count) { i in autoreleasepool { let (n, place) = jobs[i]
                do { guard let x = own[place + ".wdd"], let y = own[place + ".wtd"], let s = a.model(place, .iv).skeleton else { throw ViewerError("\(place) isn't in the game.") }
                    let g = try a.gmodFigure(n, on: s), r = try make(g, wdd: x.load(), wtd: y.load()), m = GmodGuest(path: n, title: a.gmod.entry(n)?.title ?? n, place: place, wdd: r.wdd, wtd: r.wtd, about: "\(g.vertices.count) points, picture \(g.side)"); l.lock(); made[i] = m; l.unlock()
                } catch { l.lock(); bad.append(n + ": " + error.localizedDescription); l.unlock() } } }
            let good = made.compactMap { $0 }; out += good; free.removeAll { p in good.contains { $0.place == p } } }
        return (out, bad)
    }
}


extension Assets {
    /// A person from Garry's Mod standing exactly as one of the game's own does, held by that one's bones, with all pictures on one sheet.
    func gmodFigure(_ path: String, on donor: Skeleton) throws -> PedPort.Figure {
        let files = gmod, stem = String(path.dropLast(4)); guard let e = files.entry(path), let m = files.packs[e.pack].load(path), let v = files.find(stem + ".vvd", e.pack), let x = [".dx90.vtx", ".dx80.vtx", ".sw.vtx", ".vtx"].lazy.compactMap({ files.find(stem + $0, e.pack) }).first, let s = SourceModel(m, v, x) else { throw ViewerError("This model can't be read.") }
        guard let b = Borrowed(s.names, s.parents, s.bind, donor) else { throw ViewerError("This model has no bones like a person's.") }
        func text(_ n: String) -> String? { files.find(n, e.pack).map { String(decoding: $0, as: UTF8.self) } }
        func material(_ i: Int) -> SourceMaterial? { let t = s.skin.indices.contains(i) ? s.skin[i] : i; guard s.textures.indices.contains(t) else { return nil }; for f in s.folders + [""] { if let x = text(GmodPack.clean("materials/" + f + "/" + s.textures[t] + ".vmt")) { return SourceMaterial(x) { text($0.hasPrefix("materials/") ? $0 : "materials/" + $0) } } }; return nil }
        func picture(_ n: String?) -> TextureData? { n.flatMap { n in files.find("materials/" + n + ".vtf", e.pack).flatMap { SourceTexture.read($0, n) } } }

        // Each bone of theirs goes where the matching one of the game's is; the ones in between follow.
        let at = b.pose(donor.bind); var moved: [simd_float4x4] = [], holder: [Int] = []
        // The joints of the back sit at other heights in the two games, though the whole back is as long. It keeps its own shape and is only led to the game's neck; so do the collarbones.
        func bone(_ p: String) -> Int? { s.names.firstIndex { SourceModel.part($0) == p } }
        let labels = s.names.map(SourceModel.part), hip = bone("pelvis"), neck = labels.indices.first { labels[$0].hasPrefix("neck") && b.match[$0] != nil }
        func back(_ i: Int) -> SIMD4<Float>? {
            guard let h = hip, let n = neck, labels[i].hasPrefix("spine") || labels[i].hasSuffix("clavicle"), let dh = b.match[h], let dn = b.match[n] else { return nil }
            let own = (at[i].columns.3 - at[h].columns.3) / b.scale, whole = (at[n].columns.3 - at[h].columns.3) / b.scale, want = donor.bind[dn].columns.3 - donor.bind[dh].columns.3; guard whole.z > 0.2 else { return nil }
            var p = donor.bind[dh].columns.3 + own + (want - whole) * min(1, max(0, own.z / whole.z)); p.w = 1; return p
        }
        for i in s.names.indices { let up = s.parents[i]; var g = at[i]
            if let d = b.match[i] { g = simd_float4x4(simd_quatf(at[i])); for k in 0..<3 { g[k] /= b.scale }; g.columns.3 = back(i) ?? donor.bind[d].columns.3; holder.append(d) } else if up >= 0 { g = moved[up] * (s.bind[up].inverse * s.bind[i]); holder.append(holder[up]) } else { for k in 0..<3 { g[k] /= b.scale }; holder.append(0) }
            moved.append(g) }
        let skin = moved.indices.map { moved[$0] * s.bind[$0].inverse }
        // The tips of the fingers and toes go with the joint before when there are too many bones.
        var hold = holder.map { UInt16($0) }; if Set(hold).count > 48 { let tips = Set(donor.bones.indices.filter { let n = SourceModel.part(donor.bones[$0].name); return n.contains("finger") && n.count > 9 && n.hasSuffix("2") }); hold = holder.map { UInt16(tips.contains($0) ? donor.bones[$0].parent : $0) } }

        struct Piece { let part: SourceModel.Part, picture: TextureData?, over: TextureData?, tint: SIMD3<Float>, eye: [SIMD2<Float>]? }; var pieces: [Piece] = []
        for p in s.parts { let mat = material(p.material), own = mat?.picture("$basetexture"), shader = mat?.shader ?? ""; if shader.contains("nodraw") || own?.hasPrefix("tools/") == true || mat?.on("$no_draw") == true { continue }
            let tint = mat?.tint ?? .one
            if let n = p.eye, let iris = picture(mat?.picture("$iris")) { pieces.append(Piece(part: p, picture: shader.contains("refract") || own == nil ? nil : picture(own), over: iris, tint: tint, eye: p.vertices.map { SourceModel.iris(s.eyes[n], $0) })); continue }
            let pic = picture(own) ?? picture(mat?.picture("$basetexture2")); if pic == nil, mat?.on("$translucent") == true || shader.contains("refract") || shader.contains("eye") { continue }; pieces.append(Piece(part: p, picture: pic, over: nil, tint: tint, eye: nil)) }
        guard !pieces.isEmpty else { throw ViewerError("There is nothing to see in this model.") }

        var cells: [String: Int] = [:], drawn: [(Piece, Int)] = []; for p in pieces { let k = (p.picture?.name ?? "-") + "|" + (p.over?.name ?? "") + "\(p.tint)"; if cells[k] == nil { cells[k] = cells.count }; drawn.append((p, cells[k]!)) }
        let across = Int(ceil(sqrt(Double(cells.count)))), side = cells.count > 4 ? 2048 : 1024, cell = side / across, edge = 4; var sheet = [UInt8](repeating: 128, count: side * side * 4), filled = Set<Int>()
        func shrink(_ t: TextureData) -> (width: Int, height: Int, bytes: [UInt8])? { var l = 0; while l + 1 < t.levels, max(t.width, t.height) >> (l + 1) >= cell { l += 1 }; return t.pixels(level: l) }
        for (p, c) in drawn where filled.insert(c).inserted { let a = p.picture.flatMap(shrink), o = p.over.flatMap(shrink), x0 = c % across * cell, y0 = c / across * cell
            var plain = SIMD3<Float>(235, 235, 235); if o != nil, let a { var sum = SIMD3<Float>.zero; for i in 0..<a.width * a.height { sum += .init(Float(a.bytes[4 * i]), Float(a.bytes[4 * i + 1]), Float(a.bytes[4 * i + 2])) }; plain = simd_max(sum / Float(a.width * a.height), .init(repeating: 150)) }
            for y in 0..<cell { for x in 0..<cell { let u = min(max(Float(x - edge) / Float(cell - 2 * edge), 0), 0.9999), w = min(max(Float(y - edge) / Float(cell - 2 * edge), 0), 0.9999); var q = o == nil ? SIMD3<Float>(repeating: 128) : plain
                func look(_ t: (width: Int, height: Int, bytes: [UInt8])) -> (SIMD3<Float>, Float) { let i = 4 * (Int(w * Float(t.height)) * t.width + Int(u * Float(t.width))); return (.init(Float(t.bytes[i]), Float(t.bytes[i + 1]), Float(t.bytes[i + 2])), Float(t.bytes[i + 3]) / 255) }
                if let o { let (z, f) = look(o), rim = x < edge + 2 || y < edge + 2 || x >= cell - edge - 2 || y >= cell - edge - 2; if a == nil { q = z } else if !rim { q += (z - q) * f } } else if let a { q = look(a).0 }
                let i = 4 * ((y0 + y) * side + x0 + x); q *= .init(p.tint.z, p.tint.y, p.tint.x); for k in 0..<3 { sheet[i + k] = UInt8(max(0, min(255, q[k]))) }; sheet[i + 3] = 255 } } }

        var vs: [Vertex] = [], idx: [UInt16] = []
        for (p, c) in drawn { var ids: [SIMD3<Int32>: UInt16] = [:]; let scale = Float(cell - 2 * edge) / Float(side), from = SIMD2<Float>(Float(c % across * cell + edge), Float(c / across * cell + edge)) / Float(side)
            for i in stride(from: 0, to: p.part.indices.count - 2, by: 3) { let t = (0..<3).map { Int(p.part.indices[i + $0]) }, uv = t.map { p.eye?[$0] ?? SIMD2(p.part.vertices[$0].u, p.part.vertices[$0].v) }
                let whole = p.eye != nil ? SIMD2<Float>.zero : SIMD2(floor(uv.map(\.x).reduce(0, +) / 3), floor(uv.map(\.y).reduce(0, +) / 3))
                for k in 0..<3 { let id = SIMD3(Int32(t[k]), Int32(max(-9999, min(9999, whole.x))), Int32(max(-9999, min(9999, whole.y)))); if let n = ids[id] { idx.append(n); continue }; guard vs.count < 65535 else { throw ViewerError("This model has too many points for the game.") }
                    var x = p.part.vertices[t[k]], pos = SIMD4<Float>.zero, nor = SIMD4<Float>.zero, held: [UInt16: Int] = [:]
                    for j in 0..<4 { let w = Int(x.weights >> UInt32(8 * j) & 255); if w == 0 { continue }; let n = Int(x.bones[j]); pos += skin[n] * SIMD4(x.px, x.py, x.pz, 1) * Float(w) / 255; nor += skin[n] * SIMD4(x.nx, x.ny, x.nz, 0) * Float(w) / 255; held[hold[n], default: 0] += w }
                    let l = simd_length(nor), at = simd_clamp(uv[k] - whole, .zero, .one) * scale + from; if l > 1e-6 { nor /= l }; (x.px, x.py, x.pz, x.nx, x.ny, x.nz, x.u, x.v) = (pos.x, pos.y, pos.z, nor.x, nor.y, nor.z, at.x, at.y)
                    x.weights = 0; x.bones = .zero; for (j, h) in held.sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }).prefix(4).enumerated() { x.weights |= UInt32(min(255, h.value)) << UInt32(8 * j); x.bones[j] = h.key }
                    ids[id] = UInt16(vs.count); idx.append(UInt16(vs.count)); vs.append(x) } } }
        return PedPort.Figure(vertices: vs, indices: idx, picture: sheet, side: side)
    }
}
