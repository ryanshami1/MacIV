import Foundation
import simd

struct Placement { let object: UInt32; let position: SIMD3<Float>; let rotation: simd_quatf; let drawDistance: Float }
/// A parking space: where, which way, and a particular car if the game asks for one.
struct Parking { let at: SIMD3<Float>, dir: SIMD3<Float>, model: UInt32 }
struct MapObject { let name: String, txd: String, dictionary: String?, drawDistance: Float
    /// The hours it shows, one bit each: lit windows are separate objects that come on at night.
    var hours: UInt32 = 0xFFFFFF }

/// The game map: object definitions (.ide) and placements (.wpl), read on first use.
final class World: @unchecked Sendable {
    private let lib: GameLibrary
    private(set) var files: [String: FileEntry] = [:]
    private var objects: [UInt32: MapObject] = [:], rooms: [UInt32: [Placement]] = [:], txdParent: [String: String] = [:]
    private(set) var parking: [Parking] = []
    private var placed: [(Placement, isLOD: Bool)] = []
    /// For each placement, the more detailed ones it stands in for, and whether something else stands in for it.
    private var details: [[Int]] = [], hasStandIn: [Bool] = []

    /// The cargo ship at sea in the opening scenes. Scripts add it to the map, so it only appears when the camera is aboard.
    private var ship: [Placement] = []

    init(_ lib: GameLibrary, _ episode: Episode = .iv) {
        self.lib = lib
        let top = lib.root
        var ides = [top.appendingPathComponent("common/data/gtxd.ide"), top.appendingPathComponent("common/data/default.ide")], groups: [[Data]] = []
        var imgs = ["pc/data/cdimages/gtxd.img"], wpls: [String] = []
        // An episode adds its own map files on top of the base game's.
        for e in episode == .iv ? [episode] : [.iv, episode] {
            let base = e.rawValue + "pc/data/maps"
            for p in (FileManager.default.enumerator(atPath: top.appendingPathComponent(base).path)?.allObjects as? [String] ?? []).sorted() {
                let full = base + "/" + p, l = p.lowercased()
                if l.hasSuffix(".img") { imgs.append(full) } else if l.hasSuffix(".ide") { ides.append(top.appendingPathComponent(full)) } else if l.hasSuffix(".wpl") { wpls.append(full) }
            }
        }
        for p in imgs { files.merge(lib.archive(p)) { _, new in new } }
        // Streamed placements refer to their detailed objects' far-away stand-ins by index into the static file.
        let streams = files.keys.filter { $0.hasSuffix(".wpl") }.sorted()
        // An episode's version of a map file replaces the base game's: their object numbers don't match.
        func stem(_ p: String) -> String { (p.split(separator: "/").last ?? "").lowercased() }
        let latest = Dictionary(wpls.enumerated().map { (stem($1), $0) }) { max($0, $1) }
        for (k, p) in wpls.enumerated() where latest[stem(p)] == k {
            guard let d = try? Data(contentsOf: top.appendingPathComponent(p)) else { continue }
            let stem = (p.split(separator: "/").last ?? "").dropLast(4).lowercased() + "_str"
            groups.append([d] + streams.filter { $0.hasPrefix(stem) }.map { files[$0]!.load() })
        }
        for u in ides { readIDE(u) }
        for g in groups {
            let blobs = g.map { Blob($0) }, first = placed.count
            // Stand-ins are always in the static file, which comes first.
            let standIns = blobs[0].u32(0) == 3 ? blobs[0].int(4) : 0
            var links: [(Int, Int)] = []
            for b in blobs where b.u32(0) == 3 {
                let after = 0x44 + b.int(4) * 48; if b.int(8) == 0, b.int(12) == 0, b.int(16) < 4096 { for i in 0..<b.int(16) { let o = after + 56 * i, d = SIMD3<Float>(b.f32(o + 12), b.f32(o + 16), 0); if o + 56 <= b.count, simd_length(d) > 0.1 { parking.append(Parking(at: b.vec3(o), dir: simd_normalize(d), model: b.u32(o + 24))) } } }
                for (i, p) in placements(b).enumerated() {
                    let up = Int(Int32(bitPattern: b.u32(0x44 + i * 48 + 36)))
                    if up >= 0, up < standIns, first + up != placed.count { links.append((placed.count, first + up)) }
                    placed.append((p, false))
                }
            }
            details += Array(repeating: [], count: placed.count - first); hasStandIn += Array(repeating: false, count: placed.count - first)
            for (child, up) in links { details[up].append(child); hasStandIn[child] = true; placed[up].isLOD = true }
        }
        if let f = files["shipintro.wpl"] { ship = placements(Blob(f.load())) }
    }

    private func placements(_ b: Blob) -> [Placement] {
        (0..<b.int(4)).map { i in
            let o = 0x44 + i * 48, turn = World.turn(b.vec4(o + 12)), id = b.u32(o + 28)
            // Outdoor objects store their rotation the other way round from whole interiors and the things inside them.
            return Placement(object: id, position: b.vec3(o), rotation: rooms[id] == nil ? turn.inverse : turn, drawDistance: b.f32(o + 44))
        }
    }
    static func turn(_ q: SIMD4<Float>) -> simd_quatf { simd_length(q) < 0.01 ? noRotation : simd_quatf(vector: simd_normalize(q)) }
    private func readIDE(_ u: URL) {
        guard let t = try? String(contentsOf: u, encoding: .isoLatin1) else { return }
        var sec = "", mlo: UInt32?, list: [Placement] = [], reading = false
        for l in t.split(whereSeparator: \.isNewline) {
            let s = l.trimmingCharacters(in: .whitespaces); if s.isEmpty || s.hasPrefix("#") { continue }
            let w = s.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            if w.count < 2 {
                if s == "mloroomstart" || s == "mloportalstart" { reading = false } else if s == "mloend" { if let m = mlo { rooms[m] = list }; mlo = nil; list = []; reading = false }
                else if s == "end" { sec = "" } else if mlo == nil { sec = s }
                continue
            }
            switch sec {
            case "objs", "tobj", "anim", "tanm":
                let wdd = sec.hasPrefix("t") || sec == "anim" ? w.first(where: { files[$0.lowercased() + ".wdd"] != nil && $0 != w[0] && $0 != w[1] }) : w.last
                objects[joaat(w[0])] = MapObject(name: w[0].lowercased(), txd: w[1].lowercased(), dictionary: wdd.map { $0.lowercased() }.flatMap { $0 == "null" || $0 == "0" || Float($0) != nil ? nil : $0 },
                                                 drawDistance: Float(w[sec == "anim" || sec == "tanm" ? min(3, w.count - 1) : 2]) ?? 100,
                                                 hours: sec == "tobj" || sec == "tanm" ? w.last.flatMap { UInt32($0) }.map { $0 & 0xFFFFFF } ?? 0xFFFFFF : 0xFFFFFF)
            case "txdp": txdParent[w[0].lowercased()] = w[1].lowercased()
            case "mlo":
                if mlo == nil { mlo = joaat(w[0]); reading = true }
                else if reading, w.count >= 8, Float(w[0]) == nil, !w[0].lowercased().contains("_lod"), !w[0].lowercased().hasPrefix("lod") {
                    let f = w.dropFirst().prefix(7).map { Float($0) ?? 0 }
                    list.append(Placement(object: joaat(w[0]), position: .init(f[0], f[1], f[2]), rotation: World.turn(.init(f[3], f[4], f[5], f[6])), drawDistance: -1))
                }
            default: break }
        }
    }

    func objectName(_ h: UInt32) -> String? { objects[h]?.name }
    func object(_ name: String) -> MapObject? { objects[joaat(name)] }
    func parent(_ txd: String) -> String? { txdParent[txd] }

    struct Item { let object: MapObject; let transform: simd_float4x4; var indoors = false }
    /// Everything that can be put down as an object: single models of a handy size are found by name.
    var objectNames: [String] { objects.values.filter { o in !o.name.hasPrefix("lod") && !o.name.hasPrefix("slod") && !o.name.contains("_lod") && (files[o.name + ".wdr"] != nil || files[o.name + ".wft"] != nil || o.dictionary != nil) }.map(\.name).sorted() }
    func around(_ eyes: [SIMD3<Float>], radius: Float, far: Float? = nil, removing: [(SIMD3<Float>, String)]) -> [Item] {
        let far = far ?? radius * 4
        var out: [Item] = [], seen = Set<String>(); let gone = removing.map { ($0.0, joaat($0.1)) }
        func add(_ h: UInt32, _ m: simd_float4x4, indoors: Bool = false) {
            guard let o = objects[h] else { return }
            let c = m.columns.3, at = SIMD3(c.x, c.y, c.z)
            if gone.contains(where: { $0.1 == h && simd_distance($0.0, at) < 2 }) { return }
            // Episode maps repeat some base placements; keep one of each.
            if !seen.insert("\(h) \(Int((c.x * 10).rounded())) \(Int((c.y * 10).rounded())) \(Int((c.z * 10).rounded()))").inserted { return }
            out.append(Item(object: o, transform: m, indoors: indoors))
        }
        func nearest(_ q: SIMD3<Float>) -> Float { eyes.reduce(Float.infinity) { min($0, simd_distance(q, $1)) } }
        let aboard = ship.contains { nearest($0.position) < 25 }
        func reach(_ i: Placement, _ o: MapObject) -> Float { max(o.drawDistance, i.drawDistance) + 20 }
        func matrix(_ i: Placement) -> simd_float4x4 { trs(i.position, i.rotation) }
        /// Whether a placement, or anything it stands in for, is close enough to be shown instead of its own stand-in.
        func close(_ n: Int, _ depth: Int) -> Bool {
            let i = placed[n].0, d = nearest(i.position)
            if rooms[i.object] != nil { return d < 90 }
            guard let o = objects[i.object] else { return false }
            if d < (details[n].isEmpty ? radius : min(far, reach(i, o))) { return true }
            return depth < 4 && details[n].contains { close($0, depth + 1) }
        }
        /// Shows either a stand-in or everything it stands in for: never both, and never neither.
        func show(_ n: Int, _ depth: Int) {
            if depth < 4, details[n].contains(where: { close($0, depth + 1) }) { for k in details[n] { show(k, depth + 1) } }
            else if rooms[placed[n].0.object] == nil { add(placed[n].0.object, matrix(placed[n].0)) }
        }
        /// Whether any part of a stand-in's block is near enough to be seen at all.
        func inSight(_ n: Int, _ depth: Int) -> Bool { nearest(placed[n].0.position) < far || depth < 4 && details[n].contains { inSight($0, depth + 1) } }
        func alone(_ i: Placement) {
            let d = nearest(i.position); guard d < far, let o = objects[i.object] else { return }
            if o.name.hasPrefix("lod") ? d > radius : d < min(radius, reach(i, o)) { add(i.object, matrix(i)) }
        }
        /// Adds the contents of an interior; false if this placement isn't one.
        func interior(_ i: Placement) -> Bool {
            guard let room = rooms[i.object] else { return false }
            if nearest(i.position) < 90 { let m = matrix(i); for r in room { add(r.object, m * trs(r.position, r.rotation), indoors: true) } }
            return true
        }
        for (n, (i, lod)) in placed.enumerated() {
            if interior(i) { continue }
            else if hasStandIn[n] { continue }
            else if !lod { alone(i) }
            else if inSight(n, 0) { show(n, 0) }
        }
        if aboard { for i in ship where !interior(i) { alone(i) } }
        return out
    }
    var counts: String { "\(objects.count) objects, \(rooms.count) interiors, \(placed.count) placements, \(files.count) map files" }
}

extension World {
    /// Where things of these names stand inside the rooms of the city.
    func inside(_ names: Set<String>) -> [(String, simd_float4x4)] {
        var out: [(String, simd_float4x4)] = []; for (i, _) in placed { guard let room = rooms[i.object] else { continue }; let m = trs(i.position, i.rotation); for r in room { if let o = objects[r.object], names.contains(o.name) { out.append((o.name, m * trs(r.position, r.rotation))) } } }; return out
    }
    /// Debug listing of everything placed near a point.
    func describe(_ p: SIMD3<Float>, _ radius: Float) {
        for (i, lod) in placed where simd_distance(i.position, p) < radius {
            let o = objects[i.object]
            print(String(format: "%.1f", simd_distance(i.position, p)), o?.name ?? "?\(String(i.object, radix: 16))", "txd", o?.txd ?? "", "wdd", o?.dictionary ?? "-", "dist", o?.drawDistance ?? -1, i.drawDistance, lod ? "LOD" : "", rooms[i.object].map { "INTERIOR \($0.count)" } ?? "", o.map { files[$0.name + ".wdr"] != nil } ?? false)
        }
    }
    /// Debug: how one placement hangs together with its stand-ins.
    func tree(_ name: String, from eye: SIMD3<Float>) {
        func show(_ n: Int, _ pad: String) { let i = placed[n].0, o = objects[i.object]
            print(pad + (o?.name ?? "?" + String(i.object, radix: 16)), "d", Int(simd_distance(i.position, eye)), "reach", o?.drawDistance ?? -1, i.drawDistance, rooms[i.object] == nil ? "" : "ROOM", o.map { files[$0.name + ".wdr"] != nil || $0.dictionary != nil } ?? false ? "" : "NOFILE")
            for k in details[n].prefix(6) { show(k, pad + "  ") }; if details[n].count > 6 { print(pad, " ...", details[n].count) } }
        for n in placed.indices where objects[placed[n].0.object]?.name == name { var top = n; while let u = details.firstIndex(where: { $0.contains(top) }) { top = u }; show(top, "") }
    }
    /// Debug: placement files the map doesn't include, which the game's scripts switch on themselves.
    func groups() {
        for (n, f) in files.sorted(by: { $0.key < $1.key }) where n.hasSuffix(".wpl") && !n.contains("_str") {
            let b = Blob(f.load()), c = b.int(4); print(n, "entries", c, (0..<min(c, 4)).map { i in "\(objects[b.u32(0x44 + i * 48 + 28)]?.name ?? "?") \(b.vec3(0x44 + i * 48))" })
        }
    }
    /// Debug: every placement whose name starts with a prefix.
    func find(_ prefix: String) {
        for (i, lod) in placed { guard let o = objects[i.object], o.name.hasPrefix(prefix) else { continue }
            print(o.name, "at", i.position, "txd", o.txd, "wdd", o.dictionary ?? "-", "dist", o.drawDistance, i.drawDistance, lod ? "LOD" : "", "wdr", files[o.name + ".wdr"] != nil, "wft", files[o.name + ".wft"] != nil) }
    }
}
