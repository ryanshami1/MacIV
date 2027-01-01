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
    // The city editor adds to these while others read, so they are only touched under the lock.
    private let lock = NSLock()
    private var store: [String: FileEntry] = [:], kinds: [UInt32: MapObject] = [:]
    private(set) var files: [String: FileEntry] { get { lock.lock(); defer { lock.unlock() }; return store } set { lock.lock(); store = newValue; lock.unlock() } }
    private var objects: [UInt32: MapObject] { get { lock.lock(); defer { lock.unlock() }; return kinds } set { lock.lock(); kinds = newValue; lock.unlock() } }
    /// What the city editor changed: other places for things, nil for ones taken away, and new ones.
    private var changed: [Int: Placement?] = [:], extra: [Placement] = [], own = Set<String>()
    /// Where each placement is listed: which file, and which number.
    private var sheets: [String] = [], listed: [(sheet: Int32, index: Int32)] = [], up: [Int: Int] = [:], keys: [String: Int] = [:]
    private var rooms: [UInt32: [Placement]] = [:], txdParent: [String: String] = [:]
    private(set) var parking: [Parking] = []
    private var placed: [(Placement, isLOD: Bool)] = []
    /// For each placement, the more detailed ones it stands in for, and whether something else stands in for it.
    private var details: [[Int]] = [], hasStandIn: [Bool] = []

    /// The cargo ship at sea in the opening scenes. Scripts add it to the map, so it only appears when the camera is aboard.
    private var ship: [Placement] = []

    init(_ lib: GameLibrary, _ episode: Episode = .iv) {
        self.lib = lib
        let top = lib.root
        var names: [[String]] = [], ides = [top.appendingPathComponent("common/data/gtxd.ide"), top.appendingPathComponent("common/data/default.ide")], groups: [[Data]] = []
        var imgs = ["pc/data/cdimages/gtxd.img"], wpls: [String] = []
        // An episode adds its own map files on top of the base game's.
        for e in episode == .iv ? [episode] : [.iv, episode] {
            let base = e.rawValue + "pc/data/maps"
            for p in (FileManager.default.enumerator(atPath: top.appendingPathComponent(base).path)?.allObjects as? [String] ?? []).sorted() {
                let full = base + "/" + p, l = p.lowercased()
                if l.hasSuffix(".img") { imgs.append(full) } else if l.hasSuffix(".ide") { ides.append(top.appendingPathComponent(full)) } else if l.hasSuffix(".wpl") { wpls.append(full) }
            }
        }
        var all: [String: FileEntry] = [:], home: [String: String] = [:], known: [UInt32: MapObject] = [:]; for p in imgs { let t = lib.archive(p); for k in t.keys where k.hasSuffix(".wpl") { home[k] = p + "/" + k }; all.merge(t) { _, new in new } }; files = all
        // Streamed placements refer to their detailed objects' far-away stand-ins by index into the static file.
        let streams = all.keys.filter { $0.hasSuffix(".wpl") }.sorted()
        // An episode's version of a map file replaces the base game's: their object numbers don't match.
        func stem(_ p: String) -> String { (p.split(separator: "/").last ?? "").lowercased() }
        let latest = Dictionary(wpls.enumerated().map { (stem($1), $0) }) { max($0, $1) }
        for (k, p) in wpls.enumerated() where latest[stem(p)] == k {
            guard let d = try? Data(contentsOf: top.appendingPathComponent(p)) else { continue }
            let stem = (p.split(separator: "/").last ?? "").dropLast(4).lowercased() + "_str"
            let mine = streams.filter { $0.hasPrefix(stem) }; groups.append([d] + mine.map { all[$0]!.load() }); names.append([p] + mine.map { home[$0]! })
        }
        for u in ides { readIDE(u, all, &known) }; objects = known
        for (gi, g) in groups.enumerated() {
            let blobs = g.map { Blob($0) }, first = placed.count
            // Stand-ins are always in the static file, which comes first.
            let standIns = blobs[0].u32(0) == 3 ? blobs[0].int(4) : 0
            var links: [(Int, Int)] = []
            for (bi, b) in blobs.enumerated() where b.u32(0) == 3 { let sheet = Int32(sheets.count); sheets.append(names[gi][bi])
                let after = 0x44 + b.int(4) * 48; if b.int(8) == 0, b.int(12) == 0, b.int(16) < 4096 { for i in 0..<b.int(16) { let o = after + 56 * i, d = SIMD3<Float>(b.f32(o + 12), b.f32(o + 16), 0); if o + 56 <= b.count, simd_length(d) > 0.1 { parking.append(Parking(at: b.vec3(o), dir: simd_normalize(d), model: b.u32(o + 24))) } } }
                for (i, p) in placements(b).enumerated() {
                    let up = Int(Int32(bitPattern: b.u32(0x44 + i * 48 + 36)))
                    if up >= 0, up < standIns, first + up != placed.count { links.append((placed.count, first + up)) }
                    placed.append((p, false)); listed.append((sheet, Int32(i)))
                }
            }
            details += Array(repeating: [], count: placed.count - first); hasStandIn += Array(repeating: false, count: placed.count - first)
            for (child, up) in links { details[up].append(child); hasStandIn[child] = true; placed[up].isLOD = true; self.up[child] = up }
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
    private func readIDE(_ u: URL, _ files: [String: FileEntry], _ objects: inout [UInt32: MapObject]) {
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

    struct Item { let object: MapObject; let transform: simd_float4x4; var indoors = false
        /// Its number among the placements, or -1 and down for added ones; nil for what is in a room.
        var source: Int? }
    /// Everything that can be put down as an object: single models of a handy size are found by name.
    var objectNames: [String] { objects.values.filter { o in !o.name.hasPrefix("lod") && !o.name.hasPrefix("slod") && !o.name.contains("_lod") && (files[o.name + ".wdr"] != nil || files[o.name + ".wft"] != nil || o.dictionary != nil) }.map(\.name).sorted() }
    func around(_ eyes: [SIMD3<Float>], radius: Float, far: Float? = nil, removing: [(SIMD3<Float>, String)]) -> [Item] {
        let far = far ?? radius * 4; lock.lock(); let objects = kinds, changed = self.changed, extra = self.extra; lock.unlock(); let none = Placement(object: 0, position: .init(repeating: 1e9), rotation: noRotation, drawDistance: 0)
        /// A placement as it is now.
        func now(_ n: Int) -> Placement { if !changed.isEmpty, let c = changed[n] { return c ?? none }; return placed[n].0 }
        var out: [Item] = [], seen = Set<String>(); let gone = removing.map { ($0.0, joaat($0.1)) }
        func add(_ h: UInt32, _ m: simd_float4x4, indoors: Bool = false, _ source: Int? = nil) {
            guard let o = objects[h] else { return }
            let c = m.columns.3, at = SIMD3(c.x, c.y, c.z)
            if gone.contains(where: { $0.1 == h && simd_distance($0.0, at) < 2 }) { return }
            // Episode maps repeat some base placements; keep one of each.
            if !seen.insert("\(h) \(Int((c.x * 10).rounded())) \(Int((c.y * 10).rounded())) \(Int((c.z * 10).rounded()))").inserted { return }
            out.append(Item(object: o, transform: m, indoors: indoors, source: source))
        }
        func nearest(_ q: SIMD3<Float>) -> Float { eyes.reduce(Float.infinity) { min($0, simd_distance(q, $1)) } }
        let aboard = ship.contains { nearest($0.position) < 25 }
        func reach(_ i: Placement, _ o: MapObject) -> Float { max(o.drawDistance, i.drawDistance) + 20 }
        func matrix(_ i: Placement) -> simd_float4x4 { trs(i.position, i.rotation) }
        /// Whether a placement, or anything it stands in for, is close enough to be shown instead of its own stand-in.
        func close(_ n: Int, _ depth: Int) -> Bool {
            let i = now(n), d = nearest(i.position)
            if rooms[i.object] != nil { return d < 90 }
            guard let o = objects[i.object] else { return false }
            if d < (details[n].isEmpty ? radius : min(far, reach(i, o))) { return true }
            return depth < 4 && details[n].contains { close($0, depth + 1) }
        }
        /// Shows either a stand-in or everything it stands in for: never both, and never neither.
        func show(_ n: Int, _ depth: Int) {
            if depth < 4, details[n].contains(where: { close($0, depth + 1) }) { for k in details[n] { show(k, depth + 1) } }
            else { let i = now(n); if rooms[i.object] == nil { add(i.object, matrix(i), n) } }
        }
        /// Whether any part of a stand-in's block is near enough to be seen at all.
        func inSight(_ n: Int, _ depth: Int) -> Bool { nearest(now(n).position) < far || depth < 4 && details[n].contains { inSight($0, depth + 1) } }
        func alone(_ i: Placement, _ n: Int? = nil) {
            let d = nearest(i.position); guard d < far, let o = objects[i.object] else { return }
            if o.name.hasPrefix("lod") ? d > radius : d < min(radius, reach(i, o)) { add(i.object, matrix(i), n) }
        }
        /// Adds the contents of an interior; false if this placement isn't one.
        func interior(_ i: Placement) -> Bool {
            guard let room = rooms[i.object] else { return false }
            if nearest(i.position) < 90 { let m = matrix(i); for r in room { add(r.object, m * trs(r.position, r.rotation), indoors: true) } }
            return true
        }
        for (n, (p, lod)) in placed.enumerated() { let i = changed.isEmpty ? p : now(n)
            if interior(i) { continue }
            else if hasStandIn[n] { continue }
            else if !lod { alone(i, n) }
            else if inSight(n, 0) { show(n, 0) }
        }
        for (k, i) in extra.enumerated() where !interior(i) { alone(i, -1 - k) }
        if aboard { for i in ship where !interior(i) { alone(i) } }
        return out
    }
    // MARK: the city editor

    /// `file#number` of a placement, which stays the same as long as the game's files do.
    func key(_ n: Int) -> String? { listed.indices.contains(n) ? sheets[Int(listed[n].sheet)] + "#\(listed[n].index)" : nil }
    func original(_ n: Int) -> Placement? { placed.indices.contains(n) ? placed[n].0 : nil }
    func isRoom(_ h: UInt32) -> Bool { rooms[h] != nil }
    /// Where every changed placement ends up, nil for the ones that are gone. A stand-in for the distance goes along when it stands in for nothing else.
    func outcome(_ e: CityEdit) -> [Int: Placement?] {
        lock.lock(); if keys.isEmpty { for n in listed.indices { keys[sheets[Int(listed[n].sheet)] + "#\(listed[n].index)"] = n } }; let keys = self.keys; lock.unlock()
        var out: [Int: Placement?] = [:]
        for (k, m) in e.moved { guard let n = keys[k], joaat(m.object) == placed[n].0.object, m.at.count == 3 else { continue }; let old = placed[n].0, to = trs(.init(m.at[0], m.at[1], m.at[2]), CityEdit.turn(m.turn)), shift = to * trs(old.position, old.rotation).inverse; var c: Int? = n, depth = 0
            while let x = c, depth < 5 { let p = placed[x].0; if m.gone { out[x] = .some(nil) } else { let t = shift * trs(p.position, p.rotation), q = t.columns.3; out[x] = Placement(object: p.object, position: .init(q.x, q.y, q.z), rotation: simd_normalize(simd_quatf(t)), drawDistance: p.drawDistance) }; let u = up[x]; c = u.flatMap { details[$0].count == 1 ? $0 : nil }; depth += 1 } }
        return out
    }
    func show(_ e: CityEdit?, models: URL = CityEdit.folder) {
        let c = e.map(outcome) ?? [:], x = (e?.added ?? []).map { a in Placement(object: joaat(a.object), position: a.at.count == 3 ? .init(a.at[0], a.at[1], a.at[2]) : .init(repeating: 1e9), rotation: CityEdit.turn(a.turn), drawDistance: -1) }; lock.lock(); defer { lock.unlock() }; changed = c; extra = x
        for m in e?.made ?? [] where !own.contains(m.name) { let u = models.appendingPathComponent(m.name + ".wdr"); guard let f = try? ReadFile(u), let n = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? Int else { continue }; own.insert(m.name); store[m.name + ".wdr"] = FileEntry(archive: f, offset: 0, size: n); kinds[joaat(m.name)] = MapObject(name: m.name, txd: "null", dictionary: nil, drawDistance: m.reach) }
    }
    /// The list in an archive that has the thing nearest to a point, and its number there.
    func neighbour(_ p: SIMD3<Float>) -> (String, Int)? {
        var best: (Float, Int)?; for n in placed.indices where !placed[n].isLOD { let d = simd_distance_squared(placed[n].0.position, p); if d < best?.0 ?? 250_000, sheets[Int(listed[n].sheet)].lowercased().contains(".img/") { best = (d, n) } }; return best.map { (sheets[Int(listed[$0.1].sheet)], Int(listed[$0.1].index)) }
    }
    /// Some place where an object already stands.
    func example(_ h: UInt32) -> (String, Int)? { placed.indices.first { placed[$0].0.object == h }.map { (sheets[Int(listed[$0].sheet)], Int(listed[$0].index)) } }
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
