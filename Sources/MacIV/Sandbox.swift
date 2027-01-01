import Foundation
import Metal
import QuartzCore
import SwiftUI
import simd

/// Something the player put in the city.
struct Thing: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable { case car, person, object, effect }
    var id = UUID(), kind: Kind, model: String, episode: String, x: Float, y: Float, z: Float, turn: Float = 0, paint: [Int] = [], look: Int = 0, act = "stand"
    /// How a car gets around: "park", "auto" (by itself, on the road) or "path", along `route`.
    var drive: String?, route: [[Float]]?
    /// Limbs turned by hand: each bone's own rotation.
    var limbs: [String: [Float]]?
    var hand: [String: (simd_quatf, Float)] { (limbs ?? [:]).filter { $0.value.count == 4 }.mapValues { (simd_quatf(ix: $0[0], iy: $0[1], iz: $0[2], r: $0[3]), 1) } }
    var at: SIMD3<Float> { get { .init(x, y, z) } set { x = newValue.x; y = newValue.y; z = newValue.z } }
    static let gmod = "gmod"; var isGmod: Bool { episode == Self.gmod }
    var from: Episode { Episode(rawValue: episode) ?? .iv }
}
struct Choice: Identifiable, Hashable { let id: String, title: String, detail: String, model: String, episode: String, kind: Thing.Kind }
struct Spot: Identifiable, Hashable { let id: String, title: String, area: String, x: Float, y: Float }

/// What people in the sandbox can do, using the game's own animations.
struct Act: Identifiable { let id: String, man: (String, String), woman: (String, String)
    static let all: [Act] = [
        Act(id: "stand", man: ("move_m@generic", "idle"), woman: ("move_f@generic", "idle")), Act(id: "walk", man: ("move_m@generic", "walk"), woman: ("move_f@generic", "walk")), Act(id: "run", man: ("move_m@generic", "run"), woman: ("move_f@generic", "run")),
        Act(id: "dance", man: ("amb@dance_maleidl_a", "loop_a"), woman: ("amb@dance_femidl_a", "loop_a")), Act(id: "phone", man: ("amb@phone_m_a", "idle_quick_call"), woman: ("amb@phone_f", "idle_quick_call")),
        Act(id: "text", man: ("amb@phone_m_a", "stand_text"), woman: ("amb@phone_f", "stand_text")), Act(id: "smoke", man: ("amb@smoking", "stand_smoke"), woman: ("amb@smoking", "stand_smoke")),
        Act(id: "lean", man: ("amb@lean_idles", "lean_idle_a"), woman: ("amb@lean_idles", "lean_idle_a")), Act(id: "sit", man: ("amb@beg_sitting", "beggar_sit"), woman: ("amb@beg_sitting", "beggar_sit")),
        Act(id: "cheer", man: ("gestures@male", "we_can_do_it"), woman: ("gestures@male", "we_can_do_it"))] }

/// The city, open to walk and fly around in and to put things into. Nothing here touches the game's files.
@MainActor final class SandboxStage: ObservableObject, SceneSource {
    let assets: Assets
    @Published private(set) var status: String? = "loading the city"
    @Published private(set) var place = ""
    @Published var things: [Thing] = []
    @Published private(set) var note = ""
    /// The scene being made, if any; `outside` is the sandbox as it was before.
    @Published var film: Film?
    @Published var mark: UUID?
    /// The mission being made, and what the next click on the ground is for.
    @Published var quest: Quest?
    @Published var placing: Aim?
    /// The changes to the city while it is being edited, and the part of it that is picked.
    @Published var city: CityEdit?; @Published var brick: Brick?; var cityPast: [CityEdit] = [], held: (SIMD3<Float>, Float)?, savesCity = true
    func undoAll() { undo = [] }
    @Published var posing = false { didSet { joint = nil; body = nil } }
    let reel = FilmClock(); var outside: [Thing]?, through = false, stopExport = false, joint: Joint?, body: Body?, filmFolder = Film.folder, savesFilms = true
    lazy var radar = RadarMap(assets.lib)
    @Published var chosen: UUID? { didSet { if chosen != oldValue { posing = false; if drawing { drawing = false } } } }
    /// What the next click puts down.
    @Published var brush: Choice?
    @Published var hour: Double = 17.4 { didSet { if !ticking { now = hour }; keep() } }
    private var now = 17.4, ticking = false
    @Published var weather = Weather.extraSunny { didSet { keep() } }
    @Published var flowing = false
    @Published var walking = false { didSet { if walking, film != nil { walking = false; return }; camera.keys = []; fall = 0; if walking { drop() } } }
    @Published var effects = true { didSet { keep() } }
    @Published var episode = Episode.iv { didSet { if episode != oldValue { if city != nil { assets.world(oldValue).show(nil); city = nil; brick = nil }; batches = []; lamps = nil; ground = nil; status = "loading the city"; loadedAt = nil; started = false; keep() } } }
    var onExit: (() -> Void)?
    /// Called when someone types the secret word: g, m, o, d.
    var onSecret: (() -> Void)?; private var typed: [UInt16] = []

    private(set) var camera = FreeCamera(), ground: Ground?
    private(set) var crowd: Crowd!
    /// What can be heard. The speakers are only switched on for the window, not for checks or saved videos.
    private(set) lazy var ears = Ears(self)
    private var speakers: Speakers?
    @Published var hearing = true { didSet { keep() } }
    @Published private(set) var shelf: Shelf?
    func listen(_ s: Shelf, aloud: Bool = true) { guard !closed else { return }; shelf = s; ears.shelf = s; if aloud, speakers == nil { speakers = Speakers(ears.mixer) } }
    /// Metres to open water, when there is some near.
    private(set) var toSea: Float?
    @Published var alive = true { didSet { crowd?.alive = alive; keep() } }
    /// Clicks add points to the chosen car's path.
    @Published var drawing = false
    private var batches: [StaticBatch] = [], lamps: LampGrid?, water: MTLBuffer?, wet: [SIMD4<Float>] = [], cycle: TimeCycle?, cycles: [Episode: TimeCycle] = [:]
    private var loadedAt: SIMD3<Float>?, groundAt: SIMD3<Float>?, loading = false, closed = false, clock = 0.0, fall: Float = 0, tick = 0.0, nearWater = true, dropWanted = false
    private var pulling = false
    private var models: [String: (GPUModel, Float)] = [:], waiting = Set<String>(), clips: [String: AnimClip?] = [:], walkers: [UUID: Walker] = [:]
    struct Past { let things: [Thing], film: Film? }
    var undo: [Past] = []; private var started = false, grabbed: UUID?, moved = false, saving = false
    private struct Walker { var at: SIMD3<Float>, turn: Float, aim: Float, next: Double }
    let spots: [Spot]; private let zones: [(SIMD4<Float>, String, String)]
    static let radius: Float = 240, far: Float = 2600

    /// The game's own zone list gives every neighbourhood a box and a name.
    nonisolated static func neighbourhoods(_ lib: GameLibrary) -> [(SIMD4<Float>, String, String)] {
        var z: [(SIMD4<Float>, String, String)] = []; let root = lib.root, areas = ["broker and dukes", "bohan", "algonquin", "alderney"]
        for l in (try? String(contentsOf: root.appendingPathComponent("common/data/info.zon"), encoding: .isoLatin1))?.split(whereSeparator: \.isNewline) ?? [] {
            let w = l.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }; guard w.count >= 10 else { continue }; let n = (2...7).compactMap { Float(w[$0]) }; guard n.count == 6, let t = lib.words(w[9]) else { continue }
            let cx = (n[0] + n[3]) / 2, cy = (n[1] + n[4]) / 2, k = cx < -880 ? 3 : cx < 330 && cy < 1330 ? 2 : cy > 1330 ? 1 : 0; z.append((.init(n[0], n[1], n[3], n[4]), t, areas[k]))
        }
        return z
    }
    nonisolated static func near(_ z: [(SIMD4<Float>, String, String)], _ x: Float, _ y: Float) -> String { z.filter { x > $0.0.x && y > $0.0.y && x < $0.0.z && y < $0.0.w }.min { ($0.0.z - $0.0.x) * ($0.0.w - $0.0.y) < ($1.0.z - $1.0.x) * ($1.0.w - $1.0.y) }?.1 ?? "liberty city" }
    init(_ a: Assets, at start: (SIMD3<Float>, Float, Float)? = nil, saves: Bool = true) {
        assets = a; saving = false; savesFilms = saves; defer { crowd = Crowd(self, a); crowd.alive = alive }; let lib = a.lib, root = lib.root
        let z = Self.neighbourhoods(lib)
        zones = z; var best: [String: (Float, Spot)] = [:]
        for (b, t, area) in z { let size = (b.z - b.x) * (b.w - b.y); if size > best[t]?.0 ?? 0 { best[t] = (size, Spot(id: t, title: t, area: area, x: (b.x + b.z) / 2, y: (b.y + b.w) / 2)) } }
        spots = best.values.map(\.1).sorted { ($0.area, $0.title) < ($1.area, $1.title) }
        wet = Water.read(root.appendingPathComponent("common/data/water.dat")); if !wet.isEmpty { water = Renderer.shared.device.makeBuffer(bytes: wet, length: wet.count * 16) }
        for e in Episode.allCases { cycles[e] = TimeCycle(root.appendingPathComponent(e.rawValue + "pc/data/timecyc.dat")) }
        camera.eye = [30, 480, 18]; camera.yaw = 0; camera.pitch = -0.06; camera.fov = 55; camera.pace = 22
        if saves { load() }; saving = saves
        if let s = start { camera.eye = s.0; camera.yaw = s.1; camera.pitch = s.2 }
        if cycles[.iv] == nil { status = "the game's light table (pc/data/timecyc.dat) can't be read" }
    }
    /// Loads what is around the camera again.
    func reloadCity() { loadedAt = nil; groundAt = nil; fresh += 1 }
    private var fresh = 0
    /// Shows another light than the game's.
    func lighting(_ c: Climate) { for e in Episode.allCases { if let t = try? String(contentsOf: assets.lib.root.appendingPathComponent(e.rawValue + Climate.Table.light.rawValue), encoding: .isoLatin1) { cycles[e] = TimeCycle(c.apply(.light, to: t)) } } }
    func close() { if city != nil { editCity(false) }; closed = true; speakers?.stop(); speakers = nil; keep(); batches = []; lamps = nil; ground = nil }

    // MARK: the city around the camera

    private func stream() {
        guard !loading, !closed else { return }; let eye = camera.eye, e = episode
        if let l = loadedAt, simd_distance(l, eye) < 28 { return }
        loading = true; let round = fresh; let newGround = groundAt.map { simd_distance($0, eye) > 60 } ?? true || ground == nil, a = assets, old = ground
        Task { [weak self] in
            let (c, g) = await Task.detached(priority: .userInitiated) { () -> (([StaticBatch], LampGrid), Ground?) in let c = a.city(eye, e, radius: SandboxStage.radius, far: SandboxStage.far); return ((c.batches, c.lamps), newGround ? Ground(c.batches, around: eye) : old) }.value
            guard let self, !self.closed else { return }; self.loading = false; guard self.episode == e else { return }
            self.batches = c.0; self.lamps = c.1; self.ground = g; if self.fresh == round { self.loadedAt = eye; if newGround { self.groundAt = eye } }; if self.status != nil { self.status = nil }
            if self.dropWanted, simd_distance(eye, self.camera.eye) < 60 { self.dropWanted = false; self.drop() }
        }
    }
    /// True once the view around the camera is loaded, for tests.
    var settled: Bool { !loading && loadedAt.map { simd_distance($0, camera.eye) < 28 } ?? false && waiting.isEmpty }

    func look(from e: SIMD3<Float>, _ yaw: Float, _ pitch: Float) { camera.eye = e; camera.yaw = yaw; camera.pitch = pitch }
    /// Over a neighbourhood, or straight down to its streets while walking.
    func go(_ s: Spot) { camera.eye = .init(s.x, s.y, 75); camera.pitch = -0.25; camera.keys = []; if walking { dropWanted = true }; note = s.title; loadedAt = nil; crowd.empty() }
    private func drop() { if let z = ground?.below(camera.eye + [0, 0, 1]) ?? ground?.below(camera.eye + [0, 0, 300], 600) { camera.eye.z = max(z, -0.5) + 1.7 } }

    // MARK: things

    /// A model and how far its lowest point is below its middle; nil while it loads.
    func model(_ t: Thing, far: Bool = false) -> (GPUModel, Float)? {
        if t.kind == .effect { return (Self.nothing, 0) }; let far = far && !t.isGmod, k = "\(far ? "far " : "")\(t.kind)|\(t.episode)|\(t.model)|\(t.paint)|\(t.look)"; if let m = models[k] { return m }
        if waiting.insert(k).inserted { let a = assets; Task { [weak self] in
            let m = await Task.detached(priority: .userInitiated) { () -> (GPUModel, Float) in let g = SandboxStage.build(t, a, far: far); return (g, SandboxStage.foot(g, t.kind)) }.value
            self?.models[k] = m; self?.waiting.remove(k); if m.0.meshes.isEmpty { self?.note = t.isGmod ? "\(Gmod.pretty(t.model)) can't be shown: its files are missing or in a form MacIV can't read" : "the game has no picture of \(t.model)" } } }
        // The simpler version will do until the full one is there, and the other way round.
        return models[far ? String(k.dropFirst(4)) : "far " + k]
    }
    /// Forgets a passer-by's model.
    func letGo(_ t: Thing) { let k = "\(t.kind)|\(t.episode)|\(t.model)|\(t.paint)|\(t.look)"; if things.contains(where: { $0.model == t.model && $0.paint == t.paint && $0.look == t.look }) { return }; for x in [k, "far " + k] { if let m = models.removeValue(forKey: x) { assets.letGo(m.0) } } }
    nonisolated static func build(_ t: Thing, _ a: Assets, far: Bool = false) -> GPUModel {
        if t.isGmod { return a.gmodModel(t.model, look: t.look) }
        switch t.kind {
        case .effect: return GPUModel()
        case .object: return a.world(t.from).object(t.model).map { a.mapModel($0, t.from) } ?? GPUModel()
        case .car: return a.model(t.model, t.from, paint: t.paint, level: far ? 1 : 0)
        case .person: if t.model.lowercased() == "player" { return a.model(t.model, t.from, variation: Outfit.pieces(t.from), level: far ? 1 : 0) }; let n = t.look; return a.model(t.model, t.from, variation: n == 0 ? [] : [(0, n % 2, n / 2 % 3), (1, n / 3 % 3, n / 5 % 3), (2, n / 7 % 3, n / 11 % 3)], level: far ? 1 : 0)
        }
    }
    nonisolated static func foot(_ g: GPUModel, _ kind: Thing.Kind) -> Float {
        var low = Float.infinity
        func scan(_ m: GPUMesh, _ at: simd_float4x4?) { let v = m.vb.contents().assumingMemoryBound(to: Vertex.self); for i in 0..<m.vertexCount { let z = at.map { ($0 * SIMD4<Float>(v[i].px, v[i].py, v[i].pz, 1)).z } ?? v[i].pz; low = min(low, z) } }
        if kind == .car, let s = g.skeleton, !g.wheel.isEmpty { for b in g.wheelBones where b < s.bind.count { for w in g.wheel { scan(w, s.bind[b]) } } }
        else { for m in g.meshes where !m.blended || kind == .object { scan(m, kind == .object || m.skinned ? nil : g.skeleton.flatMap { m.bone < $0.bind.count ? $0.bind[m.bone] : nil }) } }
        // A boat lies in the water, not on it.
        if kind == .car, low.isFinite, g.boat { return low * 0.15 }
        return low.isFinite ? low : 0
    }
    private static let nothing = GPUModel()
    /// The effects that are playing: those put down here, and the rain.
    private var runs: [UUID: (String, FxRun)] = [:]; private let rain = Rain(); private var fell = 0.0
    private func cloud(_ dt: Double) -> FxCloud? {
        let l = things.filter { $0.kind == .effect }; if runs.count > l.count { let on = Set(l.map(\.id)); runs = runs.filter { on.contains($0.key) } }; var on: [FxRun] = []
        for t in l { let p = film?.state(t, reel.time), at = p?.at ?? t.at; guard simd_distance(at, camera.eye) < 260 else { runs[t.id] = nil; continue }; let w = trs(at, simd_quatf(angle: p?.turn ?? t.turn, axis: [0, 0, 1])), k = t.episode + t.model
            if runs[t.id]?.0 != k { guard let f = assets.effects.find(t.model, t.from) else { continue }; runs[t.id] = (k, FxRun(f, assets.effects, at: w, again: true)) }; let r = runs[t.id]!.1; r.world = w; r.step(Float(min(dt, 0.1))); on.append(r) }
        fell += min(dt, 0.1); return FxCloud(on, from: camera.eye, rain: rain.dots(camera.eye, time: fell, weather, over: ground))
    }
    /// How high the water stands at a place, if there is any.
    func water(_ p: SIMD3<Float>) -> Float? { for i in stride(from: 0, to: wet.count - 5, by: 6) { let a = wet[i], b = wet[i + 5]; if p.x >= min(a.x, b.x), p.x <= max(a.x, b.x), p.y >= min(a.y, b.y), p.y <= max(a.y, b.y) { return a.z } }; return nil }
    func clip(_ t: Thing, _ act: String? = nil) -> AnimClip? { let id = act ?? t.act; if let i = id.lastIndex(of: "/") { return clip(String(id[..<i]), String(id[id.index(after: i)...])) }; return Act.all.first { $0.id == id }.flatMap { let w = Self.female(t.model) ? $0.woman : $0.man; return clip(w.0, w.1) } }
    func clip(_ file: String, _ name: String) -> AnimClip? {
        let w = (file, name), k = w.0 + "/" + w.1; if let c = clips[k] { return c }
        var c: AnimClip?; if let f = assets.lib.archive("pc/anim/anim.img")[w.0 + ".wad"], let r = Resource(f.load()) { for (_, o) in r.dictionary { let x = AnimClip(r, o); if x.name.lowercased() == w.1 { c = x } } }
        clips[k] = .some(c); return c
    }
    nonisolated static func female(_ m: String) -> Bool { let n = m.lowercased(); if n.hasSuffix(".mdl") { return ["female", "alyx", "mossman", "chell", "girl", "woman"].contains(where: n.contains) }; return n.hasPrefix("f_") || n.contains("_f_") || ["ig_mallorie", "ig_michelle", "ig_kate_mc", "ig_gracie", "ig_alex", "ig_ilyena"].contains { n.hasPrefix($0) } }

    var picked: Thing? { things.first { $0.id == chosen } }
    func push() { undo.append(Past(things: settledThings, film: film)); if undo.count > 100 { undo.removeFirst() } }
    private func change(_ go: () -> Void) { if reel.playing { play() }; push(); let old = things; go(); record(old); keep() }
    func say(_ t: String) { note = t }
    func forgetWalkers() { walkers = [:] }
    func restart() { started = false; walkers = [:] }
    func rename(_ t: String) { film?.title = t; keep() }
    func word(_ id: UUID, _ t: String) { if let i = film?.lines.firstIndex(where: { $0.id == id }) { film!.lines[i].text = t; keep() } }
    func slide(_ id: UUID, _ t: Double) { film?.move(id, to: t); reel.time = max(0, min(film?.length ?? 0, t)); settle() }
    func trash(_ f: Film) { if film?.id == f.id { closeFilm() }; do { try FileManager.default.trashItem(at: filmFolder.appendingPathComponent(f.id.uuidString + ".json"), resultingItemURL: nil) } catch { note = "that scene couldn't be moved to the Trash: \(error.localizedDescription)" } }
    func name(_ t: Thing) -> String { t.isGmod ? Gmod.pretty(t.model) : t.kind == .person ? Self.person(t.model) : t.model.replacingOccurrences(of: "_", with: " ") }
    func jump(_ x: Float, _ y: Float) { let z = crowd.roads.flatMap { r in r.near([x, y, 20], 160).filter { r.nodes[$0].count > 0 }.map { r.nodes[$0].at }.min { simd_length(SIMD2($0.x - x, $0.y - y)) < simd_length(SIMD2($1.x - x, $1.y - y)) }?.z } ?? 10; through = false; camera.eye = .init(x, y, max(z, 0) + (walking ? 3 : 40)); camera.pitch = walking ? 0 : -0.35; camera.keys = []; if walking { dropWanted = true }; loadedAt = nil; crowd.empty() }
    /// Where a point of the city is on screen, from 0 to 1; nil behind the camera.
    func project(_ p: SIMD3<Float>) -> SIMD2<Float>? { let l = camera.rotation.inverse.act(p - camera.eye); guard l.y > 0.15 else { return nil }; let t = tan(camera.fov * .pi / 360) * l.y; return .init((l.x / (t * aspect) + 1) / 2, (1 - l.z / t) / 2) }
    /// Things as they are now, with walkers where they have got to.
    var settledThings: [Thing] { film != nil ? things : things.map { t in var t = t; if let w = walkers[t.id] { t.at = w.at; t.turn = w.turn }; if let c = crowd.sent[t.id] { t.at = c.at; t.turn = c.turn }; return t } }
    func undoLast() { if city != nil { undoCity(); return }; guard let l = undo.popLast() else { note = "nothing to undo"; return }; things = l.things; if film != nil, let f = l.film { film = f; if let m = mark, !f.shots.contains(where: { $0.id == m }), !f.lines.contains(where: { $0.id == m }) { mark = nil }; settle(); if picked == nil { chosen = nil }; keep(); return }; walkers = [:]; recall(); if picked == nil { chosen = nil }; keep() }
    func remove() { guard let c = chosen else { return }; change { things.removeAll { $0.id == c }; walkers[c] = nil; crowd.recall(c); drawing = false; chosen = nil } }
    func clear() { change { things = []; walkers = [:]; chosen = nil } }
    func edit(_ go: (inout Thing) -> Void) { guard let i = things.firstIndex(where: { $0.id == chosen }) else { return }; change { things = settledThings; walkers[things[i].id] = nil; go(&things[i]); if things[i].kind == .car || Crowd.isJet(things[i].model) { send(things[i]) } } }
    private func recall() { for i in crowd.sent.keys { crowd.recall(i) }; for t in things { send(t) } }
    /// Starts a car off, or stops it.
    private func send(_ t: Thing) { crowd.recall(t.id); if film == nil, quest == nil, t.kind == .car || Crowd.isJet(t.model), t.drive == "auto" || t.drive == "path", crowd.ready, let why = crowd.send(t) { note = why } }
    /// How the chosen car drives. Its own path starts from where it is now.
    func drive(_ d: String) { drawing = d == "path"; edit { $0.drive = d; if d == "path" { $0.route = []; if let h = home[$0.id] { $0.at = h.0; $0.turn = h.1 } } } }
    func clearPath() { drive("path") }
    /// Where each car was last put down by hand, before it drove off.
    private var home: [UUID: (SIMD3<Float>, Float)] = [:]
    func turn(_ by: Float) { edit { $0.turn += by } }
    func copy() { guard var t = picked else { return }; t.id = UUID(); let s = SIMD3<Float>(cos(t.turn), sin(t.turn), 0) * (t.kind == .car ? 2.8 : 1.2); t.at += s; if t.kind == .person { t.look = Int.random(in: 1..<10000) }; change { things = settledThings; t.route = nil; if t.drive == "path" { t.drive = "auto" }; things.append(t); chosen = t.id; send(t) } }
    func restyle() { edit { if $0.kind == .car, !$0.isGmod { $0.paint = Self.paint(assets.lib) } else { $0.look = Int.random(in: 1..<10000) } } }
    static func paint(_ l: GameLibrary) -> [Int] { let n = max(1, l.carColors.count), a = Int.random(in: 0..<n); return [a, Bool.random() ? a : Int.random(in: 0..<n)] }
    func add(_ c: Choice, at p: SIMD3<Float>) {
        var t = Thing(kind: c.kind, model: c.model, episode: c.episode, x: p.x, y: p.y, z: p.z, turn: c.kind == .person ? camera.yaw + .pi : camera.yaw + .pi / 2, paint: c.kind == .car ? Self.paint(assets.lib) : [], look: c.kind == .person && c.model.dropFirst().first == "_" ? Int.random(in: 0..<10000) : 0); if t.kind == .car { t.drive = "auto"; if let q = crowd.berth(t) { t.at = q.0; t.turn = q.1 } else if let r = crowd.roads, let l = r.lane(p, facing: Crowd.heading(t.turn), within: 5) { t.turn = Crowd.yaw(r.along(l.link)) } }
        if t.kind == .car { home[t.id] = (t.at, t.turn); if quest != nil { t.drive = "park" } }; change { things.append(t); chosen = t.id; send(t) }
    }

    // MARK: pointing

    var aspect: Float = 1.6
    func ray(_ x: Float, _ y: Float) -> SIMD3<Float> { let t = tan(camera.fov * .pi / 360), q = camera.rotation; return simd_normalize(q.act([0, 1, 0]) + q.act([1, 0, 0]) * (x * 2 - 1) * t * aspect + q.act([0, 0, 1]) * (1 - y * 2) * t) }
    /// Where a point on screen meets the city or the water.
    func surface(_ x: Float, _ y: Float) -> SIMD3<Float>? {
        let d = ray(x, y), h = ground?.hit(camera.eye, d, 260)?.0, w = d.z < 0 && camera.eye.z > 0 ? -camera.eye.z / d.z : .infinity
        if let h, h < w + 0.2 { return camera.eye + d * h }; return w < 260 && nearWater ? camera.eye + d * w : nil
    }
    private func thing(_ x: Float, _ y: Float) -> UUID? {
        let d = ray(x, y); var best: (Float, UUID)?, wall = ground?.hit(camera.eye, d, 260)?.0 ?? 260; wall += 1.5
        for t in settledThings { guard let (g, foot) = model(t) else { continue }; let r = t.kind == .car ? 1.6 : t.kind == .person ? 0.65 : max(0.3, min(g.radius, 8) * 0.75), c = t.at + [0, 0, t.kind == .car ? 0.8 : t.kind == .person ? 0.95 : g.center.z - foot]
            // Cars are long: try three balls along them.
            for k in t.kind == .car ? [Float(-1.6), 0, 1.6] : [0] { let o = c + SIMD3(-sin(t.turn), cos(t.turn), 0) * k - camera.eye, a = simd_dot(o, d), off = simd_length(o - d * a); if a > 0, off < r, a - r < wall, a < best?.0 ?? .infinity { best = (a, t.id) } } }
        return best?.1
    }
    func click(_ x: Float, _ y: Float) {
        if photo.on { photo.look(x, y); return }; if city != nil { brickClick(x, y); return }
        if placing != nil { if let p = surface(x, y) { placed(p) } else { note = "point at the ground" }; return }
        if drawing, chosen != nil { if let p = surface(x, y) { let at = things.first { $0.id == chosen }?.at ?? .zero; push(); crowd.recall(chosen!); if let i = things.firstIndex(where: { $0.id == chosen }) { things[i].at = at; things[i].route = (things[i].route ?? []) + [[p.x, p.y, p.z]]; keep() } } else { note = "point at the ground" }; return }
        if posing { joint = dot(x, y) ?? joint; return }; if let b = brush { if let p = surface(x, y) { add(b, at: p) } else { note = "point at the ground, a roof or the water" } } else { chosen = thing(x, y) }
    }
    func grab(_ x: Float, _ y: Float) -> Bool { if photo.on { return false }; if city != nil { return brickGrab(x, y) }; if reel.playing { play() }; if posing { guard let j = dot(x, y) else { return false }; joint = j; push(); pulling = true; return true }; guard brush == nil, !drawing, let t = thing(x, y) else { return false }; if t != chosen { chosen = t }; grabbed = t; moved = false; return true }
    func carry(_ x: Float, _ y: Float) {
        if city != nil { brickCarry(x, y); return }; if pulling, let j = joint { pull(j, x, y); return }
        guard let g = grabbed, let i = things.firstIndex(where: { $0.id == g }), let p = surface(x, y) else { return }
        if !moved { moved = true; push() }; let old = things; if let w = walkers.removeValue(forKey: g) { things[i].turn = w.turn }; if let c = crowd.sent[g] { things[i].turn = c.turn; crowd.recall(g) }; things[i].at = p
        // In a scene, someone sent across the street arrives facing the way they went.
        if let f = film { if let k = f.keys[g]?.last(where: { $0.time < reel.time - Film.close })?.place ?? (reel.time > Film.close && (f.keys[g] ?? []).isEmpty ? old[i].at : nil), things[i].kind != .object, simd_distance(k, p) > 1 { let d = p - k, y = Crowd.yaw(d); if things[i].kind == .person || cos(y - old[i].turn) > -0.5 { things[i].turn = y } }; record(old) }
    }
    func letGo() { if city != nil { brickLetGo(); return }; pulling = false; if moved { keep(); if let t = things.first(where: { $0.id == grabbed }) { if t.kind == .car { home[t.id] = (t.at, t.turn) }; send(t) } }; grabbed = nil; moved = false }

    func drag(_ dx: Float, _ dy: Float, pan: Bool) { if reel.playing { play() }; through = false; camera.look(dx, dy) }
    func scroll(_ d: Float) { if posing, joint != nil { twist(d * 0.012) } else if walking { camera.fov = max(20, min(75, camera.fov - d * 0.1)) } else { camera.pace = max(2, min(160, camera.pace * exp(d * 0.01))) } }
    func key(_ k: UInt16, down: Bool, shift: Bool) -> Bool {
        camera.fast = shift; if down, !photo.on, film == nil, quest == nil { typed = Array((typed + [k]).suffix(4)); if typed == [5, 46, 31, 2] { typed = []; camera.keys = []; walking.toggle(); onSecret?(); return true } }
        if FreeCamera.codes.contains(k) { if down { if reel.playing { play() }; through = false; camera.keys.insert(k) } else { camera.keys.remove(k) }; return true }
        if photo.on || k == 35 && film == nil && quest == nil { if down { if !photo.on { openPhoto() } else if k == 53 || k == 35 { photo.on = false } else if k == 4 { photo.bare.toggle() } }; return true }
        if city != nil, !walking { if down { return brickKey(k, shift: shift) }; return [123, 124, 125, 126, 15, 51, 117, 53].contains(k) }
        let known: Set<UInt16> = [49, 123, 124, 125, 126, 51, 117, 53, 5, 15]; guard known.contains(k) else { return false }; guard down else { return true }; if k == 49, film != nil { play(); return true }; if k == 51 || k == 117, mark != nil { removeMark(); return true }; if k == 5, film != nil { return true }
        let f = SIMD3<Float>(-sin(camera.yaw), cos(camera.yaw), 0), r = SIMD3<Float>(cos(camera.yaw), sin(camera.yaw), 0), s: Float = shift ? 1 : 0.1
        switch k {
        case 123: edit { $0.at -= r * s }; case 124: edit { $0.at += r * s }; case 125: edit { $0.at -= f * s }; case 126: edit { $0.at += f * s }
        case 15: turn(shift ? -.pi / 12 : .pi / 12); case 51, 117: remove(); case 5: walking.toggle()
        case 49: if walking, fall == 0 { fall = 4.6 }
        case 53: if posing { posing = false } else if drawing { finishPath() } else if brush != nil { brush = nil } else if chosen != nil { chosen = nil } else if film == nil { onExit?() }
        default: break }
        return true
    }

    func finishPath() { drawing = false; if let t = picked { send(t) } }

    // MARK: every frame

    private func walk(_ dt: Float) {
        guard let g = ground else { return }; var c = camera, eye = camera.eye; c.pitch = 0; c.pace = 3.4; c.keys.subtract([12, 14]); c.fast = camera.fast; let was = c.eye; c.move(dt); let step = c.eye - was, l = simd_length(step)
        if l > 0 { let d = step / l; func free(_ d: SIMD3<Float>) -> Bool { [Float(-0.9), -0.1].allSatisfy { g.hit(eye + [0, 0, $0], d, l + 0.35) == nil } }
            if free(d) { eye += step } else { for a in [SIMD3<Float>(d.x > 0 ? 1 : -1, 0, 0), SIMD3<Float>(0, d.y > 0 ? 1 : -1, 0)] { let k = simd_dot(step, a); if k > 0.0001, free(a) { eye += a * k; break } } } }
        let floor = max(g.below(eye + [0, 0, -0.7], 60) ?? -.infinity, nearWater ? -0.6 : -.infinity) + 1.7
        if floor.isFinite { if fall != 0 || eye.z > floor + 0.55 { fall -= 9.8 * dt; eye.z += fall * dt; if eye.z <= floor { eye.z = floor; fall = 0 } } else { eye.z += (floor - eye.z) * min(1, dt * 14) } }
        camera.eye = eye
    }
    private func stroll(_ t: Thing, _ c: AnimClip, _ dt: Float, _ size: Float) -> Walker {
        var w = walkers[t.id] ?? Walker(at: t.at, turn: t.turn, aim: t.turn, next: 0); guard let g = ground, simd_distance(w.at, g.centre) < Ground.reach - 12 else { walkers[t.id] = w; return w }
        let stride = c.vector(Float(c.frames - 1), Track.moverPosition).map { simd_length($0) } ?? 1.4, pace = stride * size / max(0.3, c.duration); var by = w.aim - w.turn; by -= (by / (2 * .pi)).rounded() * 2 * .pi; w.turn += max(-dt * 3, min(dt * 3, by))
        let f = SIMD3<Float>(-sin(w.turn), cos(w.turn), 0)
        if clock > w.next { w.next = clock + 0.18
            // Look a step ahead: turn away from walls, drops, steep steps, cars and other people.
            let floor = g.below(w.at + f * 0.8 + [0, 0, 0.7], 4), wall = g.hit(w.at + [0, 0, 0.9], f, 1.1) != nil, busy = settledThings.contains { o in guard o.id != t.id else { return false }; let d = o.at - w.at; return simd_length(d) < (o.kind == .car ? 3 : 1.1) && simd_dot(d, f) > 0 && abs(d.z) < 2 }
            if wall || busy || floor == nil || abs(floor! - w.at.z) > 0.45 { w.aim = w.turn + (Bool.random() ? 1 : -1) * Float.random(in: 0.9...2.6); w.next = clock + 0.45 } else if Int.random(in: 0..<30) == 0 { w.aim += Float.random(in: -0.6...0.6) } }
        let n = w.at + f * pace * dt * (abs(by) > 0.8 ? 0.25 : 1); if g.hit(w.at + [0, 0, 0.9], f, 0.45) == nil, let z = g.below(n + [0, 0, 0.7], 2.5), abs(z - w.at.z) < 0.6 { w.at = .init(n.x, n.y, w.at.z + (z - w.at.z) * min(1, dt * 10)) }
        walkers[t.id] = w; return w
    }

    let photo = PhotoMode()
    func openPhoto() {
        if reel.playing { play() }; brush = nil; posing = false; if drawing { finishPath() }; chosen = nil; walking = false; through = false; let l = assets.lib
        photo.name = { [weak self] in (self?.place ?? "liberty city") + " photo" }; photo.guardFolder = { try Exporter.check($0, l) }
        photo.take = { [weak self] w in guard let self else { return nil }; let old = self.aspect, h = Int((Float(w) / old).rounded()) & ~1; defer { self.aspect = old }; guard var f = self.compose(aspect: Float(w) / Float(h), dt: 0) else { return nil }; f.focus = self.photo.focus; return f.picture(w, h) }; photo.left = { [weak self] in self?.camera.fov = $0 }; photo.open(camera.fov)
    }
    func render(aspect: Float, dt: Double) -> SceneFrame? { if reel.exporting != nil { return nil }; if photo.on { camera.fov = photo.fov; camera.move(Float(dt)); var f = compose(aspect: aspect, dt: 0); f?.focus = photo.focus; return f }; let f = compose(aspect: aspect, dt: dt); ears.hear(dt); return f }
    /// The game's own list of lights along far streets.
    private(set) lazy var distant: DistantLights? = DistantLights(assets.lib.root.appendingPathComponent("pc/data/paths/distantlights.dat"))
    func compose(aspect: Float, dt: Double) -> SceneFrame? {
        self.aspect = aspect; clock += dt
        if let f = film { if reel.playing { reel.time += dt; if reel.time >= f.length { reel.time = f.length; reel.playing = false; settle() } }; if through, let v = f.view(reel.time) { camera.eye = v.eye; camera.yaw = v.yaw; camera.pitch = v.pitch; camera.fov = v.fov } }
        if walking { walk(Float(min(dt, 0.05))) } else { camera.move(Float(dt)) }
        camera.eye.x = max(-3200, min(3600, camera.eye.x)); camera.eye.y = max(-2800, min(3400, camera.eye.y)); camera.eye.z = max(-60, min(900, camera.eye.z)); stream()
        if flowing { now = (now + dt / 60 * 2).truncatingRemainder(dividingBy: 24); if abs(now - hour) > 0.0167 { ticking = true; hour = now; ticking = false } }
        tick += dt; if tick > 0.5 { tick = 0; let e = camera.eye
            let near = Self.near(zones, e.x, e.y); if near != place { place = near }
            var wetNear = false, sea: Float?; for i in stride(from: 0, to: wet.count - 5, by: 6) where abs(wet[i].z) < 1 { let a = wet[i], b = wet[i + 5]; let dx = max(0, min(a.x, b.x) - e.x, e.x - max(a.x, b.x)), dy = max(0, min(a.y, b.y) - e.y, e.y - max(a.y, b.y)); if max(dx, dy) < 450 { wetNear = true; sea = min(sea ?? 1e9, simd_length(SIMD2(dx, dy))) } }; nearWater = wetNear; toSea = sea }
        guard let table = cycles[episode] ?? cycles[.iv], status == nil || !batches.isEmpty else { return nil }
        let h = Float(now), look = CityLook(light: table.at(h, weather), sun: TimeCycle.sun(h), night: TimeCycle.night(h), time: h * 60, weather: weather, camera: camera.view, lamps: lamps, water: water, shadows: effects, reflections: effects, nearWater: nearWater, drift: Float(clock), beams: TimeCycle.night(h) > 0.02 ? crowd.beams() : [], distant: distant, traffic: crowd.alive)
        if !started, crowd.ready { started = true; recall() }; if status == nil, !photo.on { crowd.step(Float(min(dt, 0.05)), clock) }
        var items = things.compactMap { t -> SceneItem? in
            guard let (g, foot) = model(t), !g.meshes.isEmpty else { return nil }; if let c = crowd.sent[t.id] { let r = c.kind == .heli ? Crowd.rotors(g, c) : (pose: c.kind == .plane ? nil : Crowd.wheels(g, spin: c.spin, steer: c.steer), hidden: []); return SceneItem(model: g, world: Crowd.place(c, foot), pose: r.pose, hidden: r.hidden, isWorld: c.kind == .plane, chosen: t.id == chosen) }; if film != nil { let item = acting(t, g, foot); if posing, t.id == chosen, let s = g.skeleton { s.keepsDriven = true; remember(s, item) }; return item }; var at = t.at, turn = t.turn, pose: [simd_float4x4]?, body = matrix_identity_float4x4
            if t.kind == .person, let c = clip(t), let s = g.skeleton { if (t.act == "walk" || t.act == "run") { let w = stroll(t, c, Float(dt), s.borrowed?.scale ?? 1); at = w.at; turn = w.turn }; let f = Float((clock * 30 + Double(t.look % 60)).truncatingRemainder(dividingBy: Double(max(1, c.frames - 1)))); if posing, t.id == chosen { s.keepsDriven = true }; pose = s.pose([c], f, limbs: t.hand, face: simd_distance(at, camera.eye) < 30 ? face(t, g, t.id, clock) : [])
                // Clips keep the whole body's own shift and turn apart from its bones. Walking forward is done by `stroll`.
                var shift = (c.vector(f, Track.moverPosition) ?? .zero) * (s.borrowed?.scale ?? 1); if (t.act == "walk" || t.act == "run") { shift.y = 0 }; let spin = c.rotation(f, Track.moverRotation); body = trs(shift, spin ?? simd_quatf(angle: 0, axis: [0, 0, 1])) }
            let item = SceneItem(model: g, world: trs(at - [0, 0, foot], simd_quatf(angle: turn, axis: [0, 0, 1])) * body, pose: pose, hidden: t.kind == .car && crowd.kind(t.model) == .heli ? Crowd.rotors(g, nil).hidden : [], isWorld: t.kind == .object, chosen: t.id == chosen && !posing); if posing, t.id == chosen, let s = g.skeleton { remember(s, item) }; return item
        }
        if let b = brickItem { items.append(b) }; items += crowd.riders(); if alive { items += crowd.items() }
        return SceneFrame(frame: FrameU(), items: items, batches: batches, city: look, fx: cloud(dt))
    }

    // MARK: saving

    private struct Saved: Codable { var things: [Thing], hour: Double, weather: Weather, episode: String, eye: [Float], yaw: Float, pitch: Float, effects: Bool, alive: Bool?, hearing: Bool? }
    nonisolated static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/sandbox.json")
    private var keepSoon: Task<Void, Never>?
    func keep() {
        guard saving else { return }; if closed { keepSoon?.cancel(); write(); return }; guard keepSoon == nil else { return }
        keepSoon = Task { [weak self] in try? await Task.sleep(for: .seconds(1)); guard !Task.isCancelled else { return }; self?.write(); self?.keepSoon = nil }
    }
    private func write() {
        if film != nil { saveFilm() }; saveQuest(); let s = Saved(things: outside ?? settledThings, hour: hour, weather: weather, episode: episode.rawValue, eye: [camera.eye.x, camera.eye.y, camera.eye.z], yaw: camera.yaw, pitch: camera.pitch, effects: effects, alive: alive, hearing: hearing)
        do { try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder().encode(s).write(to: Self.file, options: .atomic) } catch { note = "your scene couldn't be saved: \(error.localizedDescription)" }
    }
    private func load() {
        guard let d = try? Data(contentsOf: Self.file), let s = try? JSONDecoder().decode(Saved.self, from: d) else { return }
        things = s.things; hour = s.hour; weather = s.weather; episode = Episode(rawValue: s.episode) ?? .iv; effects = s.effects; alive = s.alive ?? true; hearing = s.hearing ?? true; if s.eye.count == 3 { camera.eye = .init(s.eye[0], s.eye[1], s.eye[2]) }; camera.yaw = s.yaw; camera.pitch = s.pitch
    }

    // MARK: what there is to add

    nonisolated static func choices(_ lib: GameLibrary, _ assets: Assets) -> [Thing.Kind: [Choice]] {
        var out: [Thing.Kind: [Choice]] = [:], seen = Set<String>(), cars: [Choice] = [], people: [Choice] = []
        for e in Episode.allCases {
            var names: [String: String] = [:]
            for l in (try? String(contentsOf: lib.root.appendingPathComponent(e.rawValue + "common/data/vehicles.ide"), encoding: .isoLatin1))?.split(whereSeparator: \.isNewline) ?? [] { let w = l.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }; if w.count > 8 { names[w[0].lowercased()] = lib.words(w[5], e) ?? lib.words(w[4], e) ?? lib.words(w[3], e) } }
            let from = e == .iv ? "" : e.title
            for k in lib.archive(e.rawValue + "pc/models/cdimages/vehicles.img").keys where k.hasSuffix(".wft") { let n = String(k.dropLast(4)); if seen.insert("c" + n).inserted { cars.append(Choice(id: "car " + n, title: names[n] ?? n, detail: [n, from].filter { !$0.isEmpty }.joined(separator: "  "), model: n, episode: e.rawValue, kind: .car)) } }
            for k in lib.archive(e.rawValue + "pc/models/cdimages/componentpeds.img").keys where k.hasSuffix(".wdd") && !k.hasSuffix("_p.wdd") { let n = String(k.dropLast(4)); if seen.insert("p" + n).inserted { people.append(Choice(id: "person " + n, title: person(n), detail: [n, from].filter { !$0.isEmpty }.joined(separator: "  "), model: n, episode: e.rawValue, kind: .person)) } }
        }
        out[.car] = cars.sorted { $0.title.lowercased() < $1.title.lowercased() }; out[.person] = people.sorted { $0.title < $1.title }
        out[.effect] = assets.effects.names.map { Choice(id: "effect \($0.0.rawValue)\($0.1)", title: $0.1.replacingOccurrences(of: "_", with: " "), detail: $0.0 == .iv ? "" : $0.0.title, model: $0.1, episode: $0.0.rawValue, kind: .effect) }
        out[.object] = assets.world(.iv).objectNames.map { Choice(id: "object " + $0, title: $0.replacingOccurrences(of: "_", with: " "), detail: "", model: $0, episode: "", kind: .object) }
        return out
    }
    nonisolated static func person(_ n: String) -> String {
        var w = n.split(separator: "_").map(String.init); guard w.count > 2, ["m", "f"].contains(w[0]), w[1].count == 1 else { return People.name(n, .iv) }
        let who = (w[0] == "m" ? "man" : "woman") + (w[1] == "o" ? ", older" : ""); w.removeFirst(2); return w.joined(separator: " ") + " (\(who))"
    }
}
