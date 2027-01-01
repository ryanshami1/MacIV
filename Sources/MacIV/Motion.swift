import Foundation
import simd

/// A movement of a whole body, apart from any file: how far each joint has turned since the body stood at rest. Saved as BVH, which Blender and most others read.
struct Motion: Sendable {
    struct Joint: Sendable { let name: String, parent: Int, rest: SIMD3<Float> }
    var joints: [Joint] = [], rate: Float = 30
    /// For every frame: the turn of each joint as seen from outside, and where the first one is.
    var turns: [[simd_quatf]] = [], root: [SIMD3<Float>] = []
    var duration: Float { Float(max(0, turns.count - 1)) / rate }

    init() {}
    /// From finished poses of one of the game's bodies.
    init(_ s: Skeleton, _ poses: [[simd_float4x4]], rate: Float = 30) {
        self.rate = rate; let use = Self.shown(s); var at: [Int: Int] = [:]
        for i in use { at[i] = joints.count; var p = s.bones[i].parent; while p >= 0, at[p] == nil { p = s.bones[p].parent }; let c = s.bind[i].columns.3; joints.append(Joint(name: s.bones[i].name, parent: p < 0 ? -1 : at[p]!, rest: .init(c.x, c.y, c.z))) }
        turns = poses.map { g in use.map { simd_normalize(simd_quatf(g[$0]) * simd_quatf(s.bind[$0]).inverse) } }; root = poses.map { let c = $0[use[0]].columns.3; return .init(c.x, c.y, c.z) }
    }
    init(_ c: AnimClip, _ s: Skeleton) { self.init(s, (0..<c.frames).map { s.pose([c], Float($0)) }, rate: c.frames > 1 && c.duration > 0 ? Float(c.frames - 1) / c.duration : 30) }
    /// The bones worth showing in another program: no helpers and nothing in the face.
    private static func shown(_ s: Skeleton) -> [Int] { let l = s.bones.indices.filter { (s.bones[$0].name.hasPrefix("Char_") || $0 == 0) && !s.bones[$0].name.lowercased().contains("roll") }; return l.isEmpty ? [0] : l }

    // MARK: files

    /// Others have bodies look along Z with Y up, the game along Y with Z up.
    private static func out(_ v: SIMD3<Float>) -> SIMD3<Float> { .init(-v.x, v.z, v.y) }
    private static func into(_ v: SIMD3<Float>) -> SIMD3<Float> { .init(-v.x, v.z, v.y) }
    private static func out(_ q: simd_quatf) -> simd_quatf { simd_quatf(vector: SIMD4(out(q.imag), q.real)) }
    private static func into(_ q: simd_quatf) -> simd_quatf { simd_quatf(vector: SIMD4(into(q.imag), q.real)) }

    /// In centimetres, Y up, like most programs write it.
    var bvh: String {
        var kids = [[Int]](repeating: [], count: joints.count), order: [Int] = [], s = "HIERARCHY\n"; for (i, j) in joints.enumerated() where j.parent >= 0 { kids[j.parent].append(i) }
        func f(_ x: Float) -> String { String(format: "%.6f", x) }; func text(_ v: SIMD3<Float>) -> String { "\(f(v.x * 100)) \(f(v.y * 100)) \(f(v.z * 100))" }
        func write(_ i: Int, _ pad: String) { order.append(i); let j = joints[i], o = Self.out(j.parent < 0 ? j.rest : j.rest - joints[j.parent].rest); s += "\(pad)\(j.parent < 0 ? "ROOT" : "JOINT") \(j.name.replacingOccurrences(of: " ", with: "_"))\n\(pad){\n\(pad)\tOFFSET \(text(o))\n\(pad)\tCHANNELS \(j.parent < 0 ? "6 Xposition Yposition Zposition" : "3") Zrotation Xrotation Yrotation\n"
            for k in kids[i] { write(k, pad + "\t") }; if kids[i].isEmpty { let d = j.parent < 0 ? SIMD3<Float>(0, 0, 0.1) : simd_normalize(j.rest - joints[j.parent].rest + [0, 0, 1e-5]) * 0.06; s += "\(pad)\tEnd Site\n\(pad)\t{\n\(pad)\t\tOFFSET \(text(Self.out(d)))\n\(pad)\t}\n" }; s += "\(pad)}\n" }
        for i in joints.indices where joints[i].parent < 0 { write(i, "") }; s += "MOTION\nFrames: \(turns.count)\nFrame Time: \(String(format: "%.6f", 1 / rate))\n"
        for (n, t) in turns.enumerated() { var l: [String] = []; for i in order { let p = joints[i].parent; if p < 0 { let r = Self.out(root[n]) * 100; l += [f(r.x), f(r.y), f(r.z)] }
            let m = simd_float3x3(Self.out(simd_normalize(p < 0 ? t[i] : t[p].inverse * t[i]))), x = asin(max(-1, min(1, m.columns.1.z))), flat = abs(m.columns.1.z) > 0.99999, z = flat ? atan2(m.columns.0.y, m.columns.0.x) : atan2(-m.columns.1.x, m.columns.1.y), y = flat ? 0 : atan2(-m.columns.0.z, m.columns.2.z); l += [z, x, y].map { f($0 * 180 / .pi) } }; s += l.joined(separator: " ") + "\n" }
        return s
    }
    init(bvh u: URL) throws {
        guard let s = (try? String(contentsOf: u, encoding: .utf8)) ?? (try? String(contentsOf: u, encoding: .isoLatin1)) else { throw ViewerError("\(u.lastPathComponent) couldn't be read.") }; func wrong() -> ViewerError { ViewerError("\(u.lastPathComponent) isn't a BVH movement MacIV can read.") }
        let w = s.split(whereSeparator: { $0.isWhitespace }).map(String.init); var i = 0, open: [Int] = [], channels: [(Int, Character, Bool)] = [], offsets: [SIMD3<Float>] = [], names: [String] = [], up: [Int] = []
        while i < w.count, w[i] != "MOTION" { switch w[i] {
            case "ROOT", "JOINT": guard i + 1 < w.count else { throw wrong() }; names.append(w[i + 1]); up.append(open.last ?? -1); offsets.append(.zero); open.append(names.count - 1); i += 2
            case "End": open.append(-2); i += 2
            case "}": _ = open.popLast(); i += 1
            case "OFFSET": guard i + 3 < w.count, let a = Float(w[i + 1]), let b = Float(w[i + 2]), let c = Float(w[i + 3]) else { throw wrong() }; if let o = open.last, o >= 0 { offsets[o] = .init(a, b, c) }; i += 4
            case "CHANNELS": guard i + 1 < w.count, let n = Int(w[i + 1]), n < 10, i + 1 + n < w.count, let o = open.last, o >= 0 else { throw wrong() }; for k in 0..<n { let c = w[i + 2 + k]; channels.append((o, c.first ?? "X", c.lowercased().hasSuffix("position"))) }; i += 2 + n
            default: i += 1 } }
        guard !names.isEmpty, i + 5 < w.count, let f = w.firstIndex(of: "Frames:"), let n = Int(w[f + 1]), let t = w[f...].firstIndex(of: "Time:"), let step = Float(w[t + 1]), step > 0, n > 0, n <= 20000, w.count - t - 2 >= n * channels.count else { throw wrong() }
        var rest = [SIMD3<Float>](repeating: .zero, count: names.count); for k in names.indices { rest[k] = offsets[k] + (up[k] >= 0 ? rest[up[k]] : .zero) }
        // Some write metres and some centimetres; a body is between one and a half and two and a half metres tall.
        let y = rest.map(\.y), tall = (y.max() ?? 0) - (y.min() ?? 0), scale: Float = tall > 20 ? 0.01 : tall > 3.5 ? 1.7 / tall : 1; rate = 1 / step
        joints = names.indices.map { Joint(name: names[$0], parent: up[$0], rest: Self.into(rest[$0] * scale)) }
        for k in 0..<n { var local = [simd_quatf](repeating: noRotation, count: names.count), p = SIMD3<Float>.zero, any = false
            for (c, (j, a, place)) in channels.enumerated() { guard let v = Float(w[t + 2 + k * channels.count + c]), v.isFinite else { throw wrong() }; let axis: SIMD3<Float> = a == "X" || a == "x" ? [1, 0, 0] : a == "Y" || a == "y" ? [0, 1, 0] : [0, 0, 1]
                if place { if up[j] < 0 { p += axis * v; any = true } } else { local[j] = local[j] * simd_quatf(angle: v * .pi / 180, axis: axis) } }
            // Files that say nothing about where the body stands at rest have it stand on the floor.
            if k == 0, any, simd_length(offsets[0]) < 1e-6, p.y > (tall * 0.2) { let up = -(rest.map(\.y).min() ?? 0) * scale; joints = joints.map { Joint(name: $0.name, parent: $0.parent, rest: $0.rest + [0, 0, up]) } }
            var g = local; for j in names.indices where up[j] >= 0 { g[j] = g[up[j]] * local[j] }; turns.append(g.map { simd_normalize(Self.into($0)) }); root.append(any ? Self.into(p * scale) : joints[0].rest) }
    }

    // MARK: on another body

    /// Which of the usual names belongs to which bone. Names come with all sorts of beginnings, such as "mixamorig:".
    private static let same: [(String, [String])] = {
        var o: [(String, [String])] = [("Char_Pelvis", ["hips", "hip", "pelvis", "root"]), ("Char_Spine", ["spine", "lowerback", "abdomen", "spine0"]), ("Char_Spine1", ["spine1", "chest", "spine01"]), ("Char_Spine2", ["spine2", "upperchest", "chest2", "spine02"]), ("Char_Spine3", ["spine3", "chest3", "spine03"]), ("Char_Neck", ["neck", "neck1", "neck01"]), ("Char_Head", ["head"])]
        let limbs: [(String, [String])] = [("Clavicle", ["shoulder", "collar", "clavicle"]), ("UpperArm", ["arm", "upperarm", "uparm"]), ("Forearm", ["forearm", "lowerarm", "lowarm"]), ("Hand", ["hand", "wrist"]), ("Thigh", ["upleg", "thigh", "upperleg", "hipjoint"]), ("Calf", ["leg", "calf", "shin", "lowerleg", "knee"]), ("Foot", ["foot", "ankle"]), ("Toe0", ["toebase", "toe", "toes", "ball"])]
        for (s, sides) in [("L", ["left", "l"]), ("R", ["right", "r"])] { for (b, names) in limbs { var l: [String] = []; for x in sides { for n in names { l += [x + n, n + x] } }; o.append(("Char_\(s)_\(b)", l)) } }
        return o
    }()
    static func plain(_ n: String) -> String { String((n.split(separator: ":").last.map(String.init) ?? n).lowercased().filter { $0.isLetter || $0.isNumber }) }

    /// The joint that moves each bone of `s`.
    func matches(_ s: Skeleton) -> [Int: Int] {
        var out: [Int: Int] = [:]; let exact = Dictionary(joints.enumerated().map { ($1.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a }), loose = Dictionary(joints.enumerated().map { (Self.plain($1.name), $0) }, uniquingKeysWith: { a, _ in a })
        for (i, b) in s.bones.enumerated() { if let j = exact[b.name.lowercased().replacingOccurrences(of: " ", with: "_")] { out[i] = j } }
        if out.count < 6 { out = [:]; for (n, l) in Self.same { if let i = s.bones.firstIndex(where: { $0.name == n }), let j = l.lazy.compactMap({ loose[$0] }).first { out[i] = j } } }
        return out
    }
    /// The same movement as turns of the game's own bones, and where its hips are, at 30 frames a second or whatever `frames` asks for.
    func locals(_ s: Skeleton) throws -> (turn: [[Int: simd_quatf]], hips: [SIMD3<Float>], bone: Int) {
        let m = matches(s); guard m.count >= 6 else { throw ViewerError("The bones in this movement have names MacIV doesn't know. Export an animation from MacIV first to see the ones it uses.") }
        func spot(_ i: Int) -> SIMD3<Float> { let c = s.bind[i].columns.3; return .init(c.x, c.y, c.z) }
        // Bodies stand differently at rest, some with their arms out. Turn each bone first the way it points in the other body.
        var fix = [Int: simd_quatf](); for (i, j) in m { guard let k = m.first(where: { a, b in s.bones[a].parent == i && joints[b].parent == j || joints[b].parent == j && isBelow(s, a, i) }) else { continue }; let a = spot(k.key) - spot(i), b = joints[k.value].rest - joints[j].rest; if simd_length(a) > 0.02, simd_length(b) > 0.02 { let x = simd_normalize(a), y = simd_normalize(b); if simd_dot(x, y) < 0.9998, simd_dot(x, y) > -0.99 { fix[i] = simd_quatf(from: x, to: y) } } }
        for i in s.bones.indices where m[i] != nil && fix[i] == nil { var p = s.bones[i].parent; while p >= 0, m[p] == nil { p = s.bones[p].parent }; if p >= 0, let f = fix[p], !m.contains(where: { isBelow(s, $0.key, i) }) { fix[i] = f } }
        let rests = s.bind.map { simd_normalize(simd_quatf($0)) }, hip = m.keys.min()!, base = joints[m[hip]!].rest, tallness: Float = abs(base.z) > 0.2 && abs(spot(hip).z - low(s)) > 0.2 ? (spot(hip).z - low(s)) / max(0.2, base.z - (joints.map(\.rest.z).min() ?? 0)) : 1
        return (turns.map { t in var g: [simd_quatf] = [], out: [Int: simd_quatf] = [:]; for (i, b) in s.bones.enumerated() { let up = b.parent >= 0 ? g[b.parent] : noRotation; if let j = m[i] { let w = simd_normalize(t[j] * (fix[i] ?? noRotation) * rests[i]); g.append(w); out[i] = simd_normalize(up.inverse * w) } else { g.append(up * b.rot) } }; return out }, zip(root, turns).map { r, t in let j = m[hip]!; return spot(hip) + ((joints[j].parent < 0 ? r : r + t[0].act(joints[j].rest - joints[0].rest)) - base) * tallness }, hip)
    }
    private func low(_ s: Skeleton) -> Float { s.bind.map(\.columns.3.z).min() ?? 0 }
    private func isBelow(_ s: Skeleton, _ a: Int, _ b: Int) -> Bool { var p = s.bones[a].parent; while p >= 0 { if p == b { return true }; p = s.bones[p].parent }; return false }

    /// Where movements made in MacIV are kept.
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/Movements")
    static func saved() -> [URL] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension.lowercased() == "bvh" }.sorted { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() } }
    func save(_ name: String) throws -> URL { try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true); var n = Exporter.safe(name.isEmpty ? "movement" : name), k = 2; let first = n; while FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent(n + ".bvh").path) { n = "\(first) \(k)"; k += 1 }; let u = Self.folder.appendingPathComponent(n + ".bvh"); try bvh.write(to: u, atomically: true, encoding: .utf8); return u }
}

#if os(macOS)
/// Writes a movement into one of the game's animation files.
enum AnimMaker {
    /// `clip` is where the animation stands in the file. It keeps its name and moves the same bones as before, which is how the game recognises it. With `name` the old one stays and a new one is added.
    static func put(_ file: Data, clip o: Int, _ m: Motion, _ s: Skeleton, name: String? = nil, like: Data? = nil) throws -> Data {
        let f = try ResourceFile(file); guard f.type == 1, let r = Resource(file), let blocks = f.ptr(o + 20), let first = f.ptr(blocks), let keys = f.ptr(first) else { throw ViewerError("This animation couldn't be read.") }
        let old = AnimClip(r, o), list = (0..<f.u16(first + 4)).compactMap { f.ptr(keys + 4 * $0) }, (turn, hips, hip) = try m.locals(s), n = max(2, min(8000, Int((m.duration * 30).rounded()) + 1))
        var marks: [Int: UInt32] = [:]; for d in [file, like].compactMap({ $0 }) { if let q = Resource(d) { scan(q, &marks) } }; guard let packed = marks[6] else { throw ViewerError("This file has no animation MacIV can take as a pattern.") }
        let at = Dictionary(s.bones.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        func pick(_ i: Int) -> (Int, Int, Float) { let x: Float = min(Float(turn.count - 1), Float(i) / 30 * m.rate), a = Int(x); return (a, min(turn.count - 1, a + 1), x - Float(a)) }
        // What every track holds at every frame.
        struct Row { let head: [UInt8]; var parts: [[Float]] }
        let rows = list.map { k -> Row in let h = f.bytes(k, 4), track = Int(h[0]), id = Int(h[2]) | Int(h[3]) << 8, kind = h[1] & 15; var l: [SIMD4<Float>] = []
            for i in 0..<n { let (a, b, u) = pick(i); var v: SIMD4<Float>
                if track == Track.rotation, let bone = at[id], let x = turn[a][bone], let y = turn[b][bone] { v = simd_slerp(x, y, u).vector } else if track == Track.rotation, let bone = at[id], bone > hip { v = s.bones[bone].rot.vector }
                else if track == Track.position, at[id] == hip { let p = hips[a] + (hips[b] - hips[a]) * u; let up = s.bones[hip].parent, q = up >= 0 ? s.inverseBind[up] * SIMD4<Float>(p, 1) : SIMD4<Float>(p, 1); v = .init(q.x, q.y, q.z, 0) }
                else { v = old.at(track == Track.moverPosition || track == Track.moverRotation ? 0 : min(old.frames - 1, i * max(1, old.frames - 1) / max(1, n - 1)), track, id) ?? (kind == 1 ? [0, 0, 0, 1] : .zero) }
                if kind == 1, let p = l.last, simd_dot(p, v) < 0 { v = -v }; l.append(v) }
            return Row(head: [h[0], kind | 0x10, h[2], h[3]], parts: (0..<(kind == 1 ? 4 : kind == 3 ? 1 : 3)).map { c in l.map { $0[c] } }) }
        // One block: a list, then each track with its numbers right behind it.
        var b = [UInt8](repeating: 0, count: 16 + 4 * rows.count), tracks: [Int] = []; func w32(_ x: UInt32, _ at: Int? = nil) { let q = withUnsafeBytes(of: x) { Array($0) }; if let at { b.replaceSubrange(at..<at + 4, with: q) } else { b += q } }; func wf(_ x: Float) { w32(x.bitPattern) }
        var links: [(Int, Int)] = []     // places holding a pointer, and what they point at
        for (i, row) in rows.enumerated() { links.append((16 + 4 * i, b.count)); let k = b.count; tracks.append(k); b += row.head; for _ in 0..<4 { w32(0) }; w32(UInt32(row.parts.count))
            for (c, x) in row.parts.enumerated() { links.append((k + 4 + 4 * c, b.count)); let lo = x.min()!, hi = x.max()!
                if hi - lo < 1e-6, let still = marks[4] { w32(still); w32(0x400); wf(lo) }
                else { let bits = 16, top: Float = 65535, scale = max(hi - lo, 1e-9) / top; w32(packed); w32(0x600); links.append((b.count, b.count + 20)); w32(0); w32(UInt32(bits)); w32(UInt32(n)); wf(scale); wf(lo); for v in x { let q = UInt16(max(0, min(top, ((v - lo) / scale).rounded()))); b += [UInt8(q & 255), UInt8(q >> 8)] }; while b.count % 4 != 0 { b.append(0) }; w32(0) } } }
        while b.count % 16 != 0 { b.append(0) }; w32(UInt32(b.count), 8); w32(UInt32(n), 12); b[4] = UInt8(rows.count & 255); b[5] = UInt8(rows.count >> 8); b[6] = b[4]; b[7] = b[5]
        let block = f.new(b); f.set(block, to: block + 16); for (a, t) in links { f.set(block + a, to: block + t) }
        // The animation also has a record for each bone that points at the same tracks. Every animation needs its own: with one that is shared or still points at the old tracks, the game stops.
        guard let table = f.ptr(o + 32) else { throw ViewerError("This animation couldn't be read.") }; let notes = (0..<f.u16(o + 36)).compactMap { f.ptr(table + 4 * $0) }; guard notes.count == rows.count, list.count == rows.count else { throw ViewerError("This animation is built in a way MacIV can't change.") }
        let span = UInt32((n + 16) / 16 * 16 - 1), fresh = notes.enumerated().map { i, t -> Int in let c = f.new(f.bytes(t, 16)); f.set(c + 4, span); f.set(c + 8, to: f.new(pointers: [block + tracks[i]])); f.set(c + 12, UInt16(1)); f.set(c + 14, UInt16(1)); return c }
        let clip = name == nil ? o : f.new(f.bytes(o, 0x30)); f.set(clip + 32, to: f.new(pointers: fresh)); f.set(clip + 8, UInt16(n)); f.set(clip + 10, UInt16((n + 16) / 16 * 16 - 1)); f.set(clip + 12, Float(n - 1) / 30); f.set(clip + 20, to: f.new(pointers: [block])); f.set(clip + 24, UInt16(1)); f.set(clip + 26, UInt16(1))
        if let name { let clean = Exporter.safe(name.lowercased()), h = joaat(clean); guard let k = f.ptr(16), let a = f.ptr(24) else { throw ViewerError("This animation file couldn't be read.") }; var all = (0..<f.u16(20)).compactMap { i in f.ptr(a + 4 * i).map { (f.u32(k + 4 * i), $0) } }; guard !all.contains(where: { $0.0 == h }) else { throw ViewerError("There's already an animation called \(clean) in here.") }
            f.set(clip + 28, to: f.new("pack:/\(clean).anim")); all.append((h, clip)); all.sort { $0.0 < $1.0 }; let c = UInt16(all.count); f.set(16, to: f.new(numbers: all.map(\.0))); f.set(20, c); f.set(22, c); f.set(24, to: f.new(pointers: all.map(\.1))); f.set(28, c); f.set(30, c) }
        return try f.data()
    }
    /// The marks the game's ways of keeping numbers carry.
    private static func scan(_ r: Resource, _ m: inout [Int: UInt32]) { for (_, a) in r.dictionary { for b in r.list(a + 20) { for c in r.list(b) { for k in 0..<4 { if let x = r.ptr(c + 4 + 4 * k) { let t = Int(r.v.u8(x + 5)); if m[t] == nil { m[t] = r.v.u32(x) } } } }; if m[6] != nil, m[4] != nil { return } } } }
}
#endif
