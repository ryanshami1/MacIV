import Foundation
import Metal
import simd

/// Turns game files into GPU models, with caching.
final class Assets: @unchecked Sendable {
    let lib: GameLibrary, gpu = Renderer.shared
    private var models: [String: GPUModel] = [:], textures: [String: [UInt32: MTLTexture]] = [:], names: [String: [String]] = [:]
    private let lock = NSLock()
    /// When each model and picture was last wanted, so a long flight can let go of what it left behind.
    private var used: [String: Int] = [:], round = 0
    private var worlds: [Episode: World] = [:]
    /// The game's smoke, fire, blood and sparks.
    private(set) lazy var effects: FxLibrary = FxLibrary(lib.root)
    private let worldLock = NSLock()
    func world(_ e: Episode) -> World { worldLock.lock(); defer { worldLock.unlock() }; if let w = worlds[e] { return w }; let before = ReadFile.misses, w = World(lib, e); if ReadFile.misses != before { torn.insert(e) }; worlds[e] = w; return w }
    /// Worlds that couldn't be read completely. The next place that is loaded reads them again, and everything made from them.
    private var torn = Set<Episode>()
    private func mend(_ e: Episode) {
        worldLock.lock(); defer { worldLock.unlock() }; guard torn.remove(e) != nil else { return }; worlds[e] = nil
        lock.lock(); for k in used.keys where k.hasPrefix("map:") { models[k] = nil; textures[k] = nil; names[k] = nil; used[k] = nil }; lock.unlock()
    }
    init(_ l: GameLibrary) { lib = l; Telly.shared.root = l.root }
    private let gmodLock = NSLock(); private var gmodFiles: Gmod?
    /// Garry's Mod's files on this Mac, listed the first time they're wanted.
    var gmod: Gmod { gmodLock.lock(); defer { gmodLock.unlock() }; if let g = gmodFiles { return g }; let g = Gmod(); gmodFiles = g; return g }
    /// Looks again, after an import.
    func forgetGmod() { gmodLock.lock(); gmodFiles = nil; gmodLock.unlock() }

    static let slots = ["head", "uppr", "lowr", "suse", "hand", "feet", "jack", "hair", "sus2", "teef", "face"]

    private func cached<T>(_ get: () -> T?, _ set: (T) -> Void, _ make: () -> T) -> T {
        lock.lock(); if let x = get() { lock.unlock(); return x }; lock.unlock()
        // Something that couldn't be read completely is used, but not kept, so that it is read again the next time.
        let before = ReadFile.misses, v = make(); if ReadFile.misses == before { lock.lock(); set(v); lock.unlock() }; return v
    }
    private func upload(_ t: [UInt32: TextureData]) -> [UInt32: MTLTexture] { t.compactMapValues { gpu.texture($0) } }
    /// A texture dictionary file, plus the names inside it.
    private func dictionary(_ key: String, _ entry: () -> FileEntry?) -> [UInt32: MTLTexture] {
        cached({ if textures[key] != nil { used[key] = round }; return textures[key] }, { textures[key] = $0; used[key] = round }) {
            guard let e = entry(), let r = Resource(e.load()) else { return [:] }
            let t = Models.textures(r); lock.lock(); names[key] = t.values.map(\.name); lock.unlock(); return upload(t)
        }
    }

    private func finish(_ g: GPUModel, _ meshes: [Mesh], paint: [SIMD3<Float>] = [], world: Bool = false, _ look: (String) -> MTLTexture?) {
        var lo = SIMD3<Float>(repeating: 1e9), hi = -lo
        for m in meshes { for v in m.vertices { let p = SIMD3(v.px, v.py, v.pz); lo = min(lo, p); hi = max(hi, p) }
            if m.material.textures[Material.diffuse] == "", !m.material.shader.contains("vehicle") { continue }     // helper geometry with no picture
            if let x = gpu.mesh(m, lookup: { Telly.shared.screen($0, on: g.name) ?? look($0) }, paint: paint, world: world) { g.meshes.append(x) } }
        if hi.x >= lo.x { g.center = (g.meshes.isEmpty ? .zero : (lo + hi) / 2); g.size = hi - lo; g.radius = max(0.1, simd_length(hi - lo) / 2) }
    }

    func model(_ name: String, _ e: Episode, variation: [(slot: Int, drawable: Int, texture: Int)] = [], paint: [Int] = [], worn: [(slot: Int, index: Int)] = [], level: Int = 0) -> GPUModel {
        let n = name.lowercased(), key = "\(level)\(worn.map { "\($0.slot):\($0.index)" })\(e.rawValue)\(n)|\(variation.map { "\($0.slot),\($0.drawable),\($0.texture)" }.joined(separator: ";"))|\(paint)"
        return cached({ if models[key] != nil { used[key] = round }; return models[key] }, { models[key] = $0; used[key] = round }) {
            let g: GPUModel
            if n == "player" { g = player(e, variation) }
            else if let w = lib.find(n + ".wdd", e) { g = ped(n, w, e, variation, level); wear(worn, n, e, g) }
            else if let f = lib.find(n + ".wft", e) { g = vehicle(n, f, e, paint, level) }
            else { g = lib.find(n + ".wdr", e).map { prop(n, $0) { self.lib.find(n + ".wtd", e) } } ?? GPUModel() }
            g.name = n; return g
        }
    }

    func prop(_ n: String, _ f: FileEntry, txd: () -> FileEntry?) -> GPUModel {
        let g = GPUModel(); g.name = n; guard let r = Resource(f.load()) else { return g }
        g.skeleton = Models.skeleton(r, 0); let own = upload(Models.embedded(r, 0)), ext = dictionary("txd:" + n, txd)
        finish(g, Models.meshes(r, 0)) { own[joaat($0)] ?? ext[joaat($0)] }
        return g
    }

    /// Picks the texture letter chosen by the cutscene: head_diff_000_a_whi -> head_diff_000_b_*.
    private func variant(_ name: String, _ letter: Int, among: [String]) -> String {
        let p = name.split(separator: "_"); guard letter > 0, p.count == 5, p[1] == "diff", let c = UnicodeScalar(97 + letter) else { return name }
        let want = "\(p[0])_diff_\(p[2])_\(Character(c))_"; return among.first { $0.hasPrefix(want + p[4]) } ?? among.first { $0.hasPrefix(want) } ?? name
    }

    /// A few files disagree on the last part of a name: head_diff_000_a_uni is stored as head_diff_000_a_whi.
    private func kin(_ name: String, _ among: [String]) -> String? { let p = name.split(separator: "_"); return p.count == 5 ? among.first { $0.hasPrefix(p.dropLast().joined(separator: "_") + "_") } : nil }

    private func ped(_ n: String, _ f: FileEntry, _ e: Episode, _ variation: [(slot: Int, drawable: Int, texture: Int)], _ level: Int) -> GPUModel {
        let g = GPUModel(); guard let r = Resource(f.load()) else { return g }
        if let w = lib.find(n + ".wft", e), let s = Resource(w.load()), let d = s.ptr(0xB4) { g.skeleton = Models.skeleton(s, d) }
        let parts = Dictionary(r.dictionary, uniquingKeysWith: { a, _ in a }), tex = dictionary("ped:\(e.rawValue)\(n)") { lib.find(n + ".wtd", e) }
        lock.lock(); let all = names["ped:\(e.rawValue)\(n)"] ?? []; lock.unlock()
        for (i, slot) in Self.slots.enumerated() {
            let v = variation.last { $0.slot == i }
            func part(_ n: Int) -> Int? { ["u", "r", "m"].lazy.compactMap({ parts[joaat(String(format: "%@_%03d_%@", slot, n, $0))] }).first }
            // A choice the model doesn't have must not leave someone without a head, chest or legs.
            guard let d = part(v?.drawable ?? 0) ?? (i < 3 ? part(0) : nil) else { continue }
            let own = upload(Models.embedded(r, d))
            finish(g, Models.meshes(r, d, level: level)) { t in let q = self.variant(t, v?.texture ?? 0, among: all); return own[joaat(q)] ?? tex[joaat(q)] ?? tex[joaat(t)] ?? self.kin(t, all).flatMap { tex[joaat($0)] } }
        }
        g.center = [0, 0, 0]; g.radius = 1.1; return g
    }

    /// Hats, glasses, earpieces and cigarettes: rigid pieces that follow the head.
    private static let places = ["head", "eyes", "ears", "mouth", "lhand", "rhand", "lwrist", "rwrist"]
    /// The bone each of them hangs on. Watches are made to lie at the far end of the forearm.
    private static let holds = ["head", "head", "head", "head", "l_hand", "r_hand", "l_forearm", "r_forearm"]
    private func wear(_ worn: [(slot: Int, index: Int)], _ n: String, _ e: Episode, _ g: GPUModel) {
        guard !worn.isEmpty, let bones = g.skeleton?.bones.map({ $0.name.lowercased() }) else { return }
        // Someone who comes in several outfits, cs_mallorie_d and _j, has one set of things to wear for all of them.
        let parts0 = n.split(separator: "_"), plain = parts0.count > 2 && parts0.last!.count == 1 ? parts0.dropLast().joined(separator: "_") : n
        guard let n = [n, plain].first(where: { lib.find($0 + "_p.wdd", e) != nil }), let f = lib.find(n + "_p.wdd", e), let r = Resource(f.load()) else { return }
        let parts = Dictionary(r.dictionary, uniquingKeysWith: { a, _ in a }), tex = dictionary("worn:\(e.rawValue)\(n)") { lib.find(n + "_p.wtd", e) }
        for place in Set(worn.map(\.slot)) where Self.places.indices.contains(place) {
            guard let bone = bones.firstIndex(where: { $0.hasSuffix(Self.holds[place]) }), let w = worn.last(where: { $0.slot == place }), let d = parts[joaat(String(format: "p_%@_%03d", Self.places[place], w.index))] else { continue }
            let own = upload(Models.embedded(r, d))
            finish(g, Models.meshes(r, d).map { var m = $0; m.bone = bone; m.skinned = false; return m }) { own[joaat($0)] ?? tex[joaat($0)] }
        }
        g.center = [0, 0, 0]; g.radius = 1.1
    }

    private func player(_ e: Episode, _ variation: [(slot: Int, drawable: Int, texture: Int)]) -> GPUModel {
        let g = GPUModel(); if let w = lib.playerFile("player.wft", e), let s = Resource(w.load()), let d = s.ptr(0xB4) { g.skeleton = Models.skeleton(s, d) }
        let all = lib.archive(e.rawValue + "pc/models/cdimages/playerped.rpf").keys.filter { $0.hasSuffix(".wtd") }.map { String($0.dropLast(4)) }.sorted()
        for (i, slot) in Self.slots.enumerated() {
            let v = variation.last { $0.slot == i }
            guard let f = ["u", "r", "m"].lazy.compactMap({ self.lib.playerFile(String(format: "%@_%03d_%@.wdr", slot, v?.drawable ?? 0, $0), e) }).first, let r = Resource(f.load()) else { continue }
            let own = upload(Models.embedded(r, 0))
            finish(g, Models.meshes(r, 0)) { t in
                if let x = own[joaat(t)] { return x }
                let q = self.variant(t, v?.texture ?? 0, among: all), d = self.dictionary("player:\(e.rawValue)\(q)") { self.lib.playerFile(q + ".wtd", e) }
                return d[joaat(q)] ?? d.values.first
            }
        }
        g.center = [0, 0, 0]; g.radius = 1.1; return g
    }

    private func vehicle(_ n: String, _ f: FileEntry, _ e: Episode, _ paint: [Int], _ level: Int) -> GPUModel {
        let g = GPUModel(); guard let r = Resource(f.load()), let d = r.ptr(0xB4) else { return g }
        g.skeleton = Models.skeleton(r, d)
        var chain = [n], c = n; while let p = lib.txdParent(c), chain.count < 6 { chain.append(p); c = p }
        for s in ["vehshare", "vehshare_truck"] where !chain.contains(s) { chain.append(s) }
        let own = upload(Models.embedded(r, d)), dicts = chain.map { q in dictionary("veh:\(e.rawValue)\(q)") { lib.find(q + ".wtd", e) } }
        let look: (String) -> MTLTexture? = { t in own[joaat(t)] ?? dicts.lazy.compactMap { $0[joaat(t)] }.first }
        let cols = (paint.isEmpty ? [1, 1] : paint).map { lib.carColors.indices.contains($0) ? lib.carColors[$0] : SIMD3<Float>(repeating: 0.5) }
        let mats = Models.materials(r, d); finish(g, Models.meshes(r, d, level: level), paint: cols, look)
        if let kids = r.ptr(0xD4), let sk = g.skeleton {
            for i in 0..<Int(r.v.u8(0x1F3)) {
                guard let k = r.ptr(kids + 4 * i) else { continue }
                // A helicopter's still blades are parts of their own.
                let blade = r.v.short(k + 14); if blade < sk.bones.count, sk.bones[blade].name.lowercased().hasPrefix("static_rotor"), let q = r.ptr(k + 0x90) { finish(g, Models.meshes(r, q, inherit: mats, level: level).map { var m = $0; m.bone = blade; m.skinned = false; return m }, paint: cols, look) }
                let bone = r.v.short(k + 14); guard let idx = sk.bones.firstIndex(where: { _ in true }).map({ _ in bone }), idx < sk.bones.count, sk.bones[idx].name.lowercased().hasPrefix("wheel") else { continue }
                g.wheelBones.append(idx)
                if g.wheel.isEmpty, let q = r.ptr(k + 0x90) { g.wheel = Models.meshes(r, q, inherit: mats, level: level).compactMap { gpu.mesh($0, lookup: look, paint: cols) } }
            }
        }
        return g
    }

    // MARK: map

    private func mapTexture(_ txd: String, _ h: UInt32, _ e: Episode, _ world: World) -> MTLTexture? {
        var t: String? = txd, n = 0
        while let c = t, n < 8 { if let x = dictionary("map:\(e.rawValue)" + c, { world.files[c + ".wtd"] })[h] { return x }; t = world.parent(c); n += 1 }
        return nil
    }
    func mapModel(_ o: MapObject, _ e: Episode = .iv) -> GPUModel {
        let world = world(e), key = "map:\(e.rawValue)" + o.name
        return cached({ if models[key] != nil { used[key] = round }; return models[key] }, { models[key] = $0; used[key] = round }) {
            let g = GPUModel(); g.name = o.name; g.hours = o.hours
            if let d = o.dictionary, let f = world.files[d + ".wdd"], let r = Resource(f.load()), let at = r.dictionary.first(where: { $0.0 == joaat(o.name) })?.1 {
                let own = upload(Models.embedded(r, at)), sk = Models.skeleton(r, at); g.lamps = Models.lamps(r, at); finish(g, Models.meshes(r, at).map { sk?.placed($0) ?? $0 }, world: true) { own[joaat($0)] ?? self.mapTexture(o.txd, joaat($0), e, world) }
            } else if let f = world.files[o.name + ".wdr"] ?? world.files[o.name + ".wft"], let r = Resource(f.load()) {
                let at = f.size > 0 && r.type == 112 ? r.ptr(0xB4) ?? 0 : 0, own = upload(Models.embedded(r, at))
                g.skeleton = Models.skeleton(r, at); g.lamps = Models.lamps(r, at); var parts = Models.meshes(r, at); if at > 0, parts.isEmpty { parts = Models.pieces(r, at) }; if at > 0 { g.lamps += Models.pieceLamps(r, g.skeleton) }
                finish(g, parts.map { g.skeleton?.placed($0) ?? $0 }, world: true) { own[joaat($0)] ?? self.mapTexture(o.txd, joaat($0), e, world) }
            }
            return g
        }
    }
    func surroundings(_ p: [SIMD3<Float>], _ e: Episode, radius: Float = 220, removing: [(SIMD3<Float>, String)], told: (@Sendable (Double) -> Bool)? = nil) -> (batches: [StaticBatch], lamps: LampGrid) {
        var groups: [String: (MapObject, [simd_float4x4])] = [:], inside = Set<String>(), lamps: [CityLightU] = []; mend(e)
        for i in world(e).around(p, radius: radius, far: 2600, removing: removing) { if i.indoors { inside.insert(i.object.name) }; groups[i.object.name, default: (i.object, [])].1.append(i.transform) }
        let list = groups.sorted { $0.key < $1.key }.map(\.value); var out = [StaticBatch?](repeating: nil, count: list.count), done = 0; let l = NSLock()
        DispatchQueue.concurrentPerform(iterations: list.count) { i in autoreleasepool {
            if let told { l.lock(); done += 1; let d = Double(done) / Double(list.count); l.unlock(); if !told(d) { return } }
            let (o, at) = list[i], g = self.mapModel(o, e); if g.meshes.isEmpty { return }
            if let b = gpu.device.makeBuffer(bytes: at, length: at.count * 64) { let lit = g.lamps.isEmpty ? [] : at.flatMap { m in g.lamps.compactMap { $0.placed(m, always: inside.contains(o.name)) } }; l.lock(); var s = StaticBatch(model: g, buffer: b, count: at.count); s.indoors = inside.contains(o.name); out[i] = s; lamps += lit; l.unlock() }
        } }
        return (out.compactMap { $0 }, LampGrid(lamps, around: p.reduce(.zero, +) / Float(max(1, p.count))))
    }

    /// The city around one point: detailed nearby, stand-ins out to `far`, and the lamps.
    func city(_ eye: SIMD3<Float>, _ e: Episode, radius: Float, far: Float) -> (batches: [StaticBatch], lamps: LampGrid) {
        mend(e); lock.lock(); round += 1; lock.unlock()
        var groups: [String: (MapObject, [simd_float4x4])] = [:], inside = Set<String>()
        for i in world(e).around([eye], radius: radius, far: far, removing: []) { if i.indoors { inside.insert(i.object.name) }; groups[i.object.name, default: (i.object, [])].1.append(i.transform) }
        let list = groups.sorted { $0.key < $1.key }.map(\.value); var out = [StaticBatch?](repeating: nil, count: list.count), lamps: [CityLightU] = []; let l = NSLock()
        DispatchQueue.concurrentPerform(iterations: list.count) { i in autoreleasepool {
            let (o, at) = list[i], g = self.mapModel(o, e), b = g.meshes.isEmpty ? nil : gpu.device.makeBuffer(bytes: at, length: at.count * 64).map { StaticBatch(model: g, buffer: $0, count: at.count) }
            let lit = g.lamps.isEmpty ? [] : at.flatMap { m in g.lamps.compactMap { $0.placed(m, always: inside.contains(o.name)) } }
            l.lock(); out[i] = b; lamps += lit; l.unlock()
        } }
        trim(); return (out.compactMap { $0 }, LampGrid(lamps, around: eye))
    }
    /// Before another cutscene: what the last few didn't use goes when room gets short. The people and cars of old scenes go too.
    func turnPage() {
        lock.lock(); round += 1; lock.unlock(); trim(); lock.lock(); defer { lock.unlock() }; guard gpu.device.currentAllocatedSize > 900_000_000 else { return }
        for (k, n) in used where !k.hasPrefix("map:") && n < round - 3 { models[k] = nil; textures[k] = nil; names[k] = nil; used[k] = nil }
    }
    /// Forgets a model that isn't on the street any more.
    func letGo(_ g: GPUModel) { lock.lock(); for (k, v) in models where v === g { models[k] = nil }; lock.unlock() }
    /// Lets go of map models and pictures not wanted lately, once there are a lot of them.
    private func trim() {
        #if os(iOS)
        let some = 900_000_000, many = 1_400_000_000   // a phone closes an app that takes too much
        #else
        let some = 1_600_000_000, many = 2_800_000_000
        #endif
        lock.lock(); defer { lock.unlock() }; let size = gpu.device.currentAllocatedSize; guard size > some else { return }
        let keep = size > many ? 1 : 4
        for (k, n) in used where k.hasPrefix("map:") && n < round - keep { models[k] = nil; textures[k] = nil; names[k] = nil; used[k] = nil }
    }
}
extension Lamp {
    func placed(_ m: simd_float4x4, always: Bool = false) -> CityLightU? {
        let p = m * SIMD4<Float>(at, 1), d = m * SIMD4<Float>(aim, 0), n = simd_normalize(SIMD3(d.x, d.y, d.z))
        // Traffic lights hold all three colours; the shader lights the one whose turn it is, from a code: street, then colour.
        if signal { let k = color.x > 0.9 && color.y < 0.1 ? 0 : color.y > 0.9 && color.x < 0.1 ? 2 : 1; return CityLightU(at: .init(p.x, p.y, p.z, range), color: .init(color * power, max(0.05, min(3, corona)) + Float(1000 * (1 + k + (abs(n.x) > abs(n.y) ? 3 : 0)))), aim: .init(n, spot ? cos(cone * .pi / 180) : 2)) }
        return CityLightU(at: .init(p.x, p.y, p.z, range), color: .init(color * power, max(0, min(3, corona)) + (always ? 100 : 0)), aim: .init(n, spot ? cos(cone * .pi / 180) : 2))
    }
}
