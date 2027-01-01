import Foundation
import simd

/// Traffic and people that fill the streets around the camera by themselves, and the cars the player sends off.
@MainActor final class Crowd {
    struct Car { var look: Thing, at: SIMD3<Float>, yaw: Float, pitch: Float = 0, roll: Float = 0, speed: Float = 0, ways: [Roads.Way], i = 1, link = -1, lane = 0, spin: Float = 0, steer: Float = 0, waited: Float = 0, push: Float = 0, loop = false, done = false, top: Float = 12, braking: Float = 0, stood: Float = 0, driver: Thing? = nil, kind = Kind.car, rail: Rails.Train? = nil, uid = UUID()
        // In the air: where it took off, where it is going, how it moves and what is below it.
        var home: SIMD3<Float>? = nil, goal: SIMD3<Float>? = nil, vel = SIMD3<Float>(), floor: Float = 0
        /// Which way the model faces; the jets are built the other way round.
        var turn: Float { kind == .plane ? yaw - .pi : yaw } }
    enum Kind: String { case car, bike, boat, train, heli, plane }
    /// What flies over the city, and how long until the next one.
    var air: [Car] = [], nextAir: Float = 4
    struct Walker { var look: Thing, at: SIMD3<Float>, yaw: Float, link: Int, from: Int, to: Int, side: Float, off: Float, want: Float, act: String, upper: String? = nil, next = 0.0, stuck = 0, seen: [simd_float4x4]? = nil, age = 0.0, uid = UUID() }
    unowned let stage: SandboxStage; let assets: Assets
    private(set) var cars: [Car] = [], walkers: [Walker] = [], sent: [UUID: Car] = [:], roads: Roads?
    /// Boats keep to the ways over the water, trains to their rails.
    private(set) var boats: [Car] = [], trains: [Rails.Train] = [], water: Roads?, rails: Rails?
    private var kinds: [String: (kind: Kind, clips: String)] = [:], boatPool: [Thing] = [], lastBoat = 0.0; private let wagon = Thing(kind: .car, model: "subway_hi", episode: "", x: 0, y: 0, z: 0), cabin = Thing(kind: .car, model: "cablecar", episode: "", x: 0, y: 0, z: 0)
    func kind(_ model: String) -> Kind { kinds[model.lowercased()]?.kind ?? .car }
    private(set) var time: Float = 0; private var people: Population?, carPool: [Thing] = [], pedPool: [Thing] = [], models: [UInt32: String] = [:], parked: [(at: SIMD3<Float>, dir: SIMD3<Float>, look: Thing)] = [], parkedAt: SIMD3<Float>?, spaces: [Parking] = [], filled = false, clock = 0.0, loading = false, mix = Population.Mix(), sat: [String: [simd_float4x4]] = [:], moved: [String: simd_float4x4] = [:], episode: Episode?, lastCar = 0.0, lastPed = 0.0, checked = 0.0
    var alive = true { didSet { if !alive { empty() } } }
    init(_ s: SandboxStage, _ a: Assets) { stage = s; assets = a }
    /// Starts over, as after moving somewhere else.
    func empty() { cars = []; boats = []; air = []; nextAir = 4; walkers = []; parked = []; parkedAt = nil; filled = false }
    static func heading(_ yaw: Float) -> SIMD3<Float> { .init(-sin(yaw), cos(yaw), 0) }
    static func yaw(_ d: SIMD3<Float>) -> Float { atan2(-d.x, d.y) }

    private func load(_ e: Episode) {
        guard !loading else { return }; loading = true; let a = assets
        Task { [weak self] in let r = await Task.detached(priority: .userInitiated) { () -> (Roads, Population, [String: (kind: Kind, clips: String)], [Parking], [UInt32: String], Roads, Rails) in let l = a.lib; var f = l.archive(e.rawValue + "pc/data/cdimages/paths.img"); if f.isEmpty { f = l.archive("pc/data/cdimages/paths.img") }
                var b: [String: (kind: Kind, clips: String)] = [:], names: [UInt32: String] = [:]; for x in Episode.allCases { for s in (try? String(contentsOf: l.root.appendingPathComponent(x.rawValue + "common/data/vehicles.ide"), encoding: .isoLatin1))?.lowercased().split(whereSeparator: \.isNewline) ?? [] { let w = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }; if w.count > 5, let k = Kind(rawValue: w[2]) { if b[w[0]] == nil { b[w[0]] = (k, w[5]) }; if k == .car || k == .bike, x == .iv || x == e { names[joaat(w[0])] = w[0] } } } }
                return (Roads(f), Population(l.root), b, a.world(e).parking, names, Roads(f, boats: true), Rails(l.root)) }.value
            guard let self else { return }; self.roads = r.0; self.people = r.1; self.kinds = r.2; self.water = r.5; self.rails = r.6; self.trains = r.6.timetable(); self.spaces = r.3; self.models = r.4; self.episode = e; self.loading = false; self.sent = [:]; self.empty() }
    }
    var ready: Bool { roads != nil && !loading }

    // MARK: who and what

    private func newCar(parked still: Bool = false) -> Thing? {
        let zone = mix; if carPool.count >= 26, Int.random(in: 0..<12) > 0 { return carPool.filter { kind($0.model) == .car || !still && Int.random(in: 0..<3) == 0 }.randomElement() }
        guard let p = people else { return nil }; var n = Int.random(in: 0..<9) == 0 ? "taxi" : Int.random(in: 0..<16) == 0 ? "police" : Population.pick(zone, p.cars) ?? "admiral"; if !still, Int.random(in: 0..<18) == 0 || carPool.count == 9 && !carPool.contains(where: { kind($0.model) == .bike }) { n = Self.bikes.randomElement()! }; if models[joaat(n)] == nil || still && kind(n) != .car { n = "admiral" }
        let own = ["taxi", "police"].contains(n), t = Thing(kind: .car, model: n, episode: "", x: 0, y: 0, z: 0, paint: own ? [] : SandboxStage.paint(assets.lib)); carPool.append(t)
        if carPool.count > 34, let i = carPool.firstIndex(where: { q in !cars.contains { $0.look.id == q.id } && !parked.contains { $0.look.id == q.id } }) { stage.letGo(carPool.remove(at: i)) }; return t
    }
    static let bikes = ["faggio", "sanchez", "pcj", "nrg900", "zombieb", "bobber", "hellfury"]
    /// What sails around Liberty City: small ones more often than big ones.
    static let fleet = ["jetmax", "squalo", "tropic", "dinghy", "jetmax", "squalo", "tropic", "dinghy", "marquis", "predator", "reefer", "tuga"]
    func newPerson() -> Thing? {
        if pedPool.count >= 18, Int.random(in: 0..<7) > 0 { return pedPool.randomElement() }
        guard let p = people, let n = Population.pick(mix, p.people), assets.lib.find(n + ".wdd", .iv) != nil else { return pedPool.randomElement() }; let t = Thing(kind: .person, model: n, episode: "", x: 0, y: 0, z: 0, look: Int.random(in: 0..<10000)); pedPool.append(t)
        if pedPool.count > 24, let i = pedPool.firstIndex(where: { q in !walkers.contains { $0.look.id == q.id } && !(cars + air + sent.values).contains { $0.driver?.id == q.id } }) { stage.letGo(pedPool.remove(at: i)) }; return t
    }

    // MARK: cars

    private func grow(_ c: inout Car) {
        guard let r = c.kind == .boat ? water : roads, c.link >= 0 else { return }
        while c.ways.count - c.i < 7, c.link >= 0 { guard let n = r.next(c.link) else { c.link = -1; return }; let k = r.lane(from: c.link, c.lane, to: n), t = r.corner(c.link, n); // The street before was laid without knowing the turn, so shorten its end now.
            if t > 1.5, let e = c.ways.last, c.ways.count > c.i { let d = r.along(c.link), a = r.nodes[r.links[c.link].from].at, s = simd_dot(e.at - a, d), to = max(r.links[c.link].length * 0.55, r.links[c.link].length - t); if s > to { c.ways[c.ways.count - 1].at -= d * (s - to) } }
            c.ways += r.points(n, k, trim: (t, 0)); c.link = n; c.lane = k }
        if c.i > 12 { c.ways.removeFirst(c.i - 4); c.i = 4 }
    }
    private func start(_ t: Thing, _ link: Int, _ lane: Int, _ s: Float) -> Car? {
        let sort = kind(t.model); guard let r = sort == .boat ? water : roads else { return nil }; var w = r.points(link, lane, from: s, trim: (0, 0)); guard w.count > 1 else { return nil }; if simd_distance(w[0].at, w[1].at) < 0.5 { w.remove(at: 1) }
        var c = Car(look: t, at: w[0].at, yaw: Self.yaw(r.along(link)), ways: w, link: link, lane: lane); c.kind = sort; c.top = sort == .boat ? Float.random(in: 7...13) : Float.random(in: 10.5...14); if sort == .boat, ["tuga", "reefer", "marquis"].contains(t.model) { c.top *= 0.55 }; grow(&c); return c.ways.count > 2 ? c : nil
    }
    /// Where the car will be a little further on.
    private func ahead(_ c: Car, _ d: Float) -> SIMD3<Float> {
        guard c.i < c.ways.count else { return c.at + Self.heading(c.yaw) * d }; var p = c.at, i = c.i, left = d; let a = c.ways[i - 1].at, b = c.ways[i].at, l = simd_distance(a, b); if l > 0.01 { p = a + (b - a) * max(0, min(1, simd_dot(c.at - a, b - a) / (l * l))) }
        while i < c.ways.count { let q = c.ways[i].at, s = simd_distance(p, q); if s >= left { return p + (q - p) * (left / max(s, 0.001)) }; left -= s; p = q; i += 1; if i == c.ways.count, c.loop { i = 0 } }; return p
    }
    /// Moves a car on; `others` are things to brake for.
    private func drive(_ c: inout Car, _ dt: Float, _ others: [(SIMD3<Float>, Float, SIMD3<Float>)]) {
        func reached() -> Bool { let a = c.ways[c.i - 1].at, b = c.ways[c.i].at, d = b - a, l = simd_length_squared(SIMD2(d.x, d.y)); return l < 0.05 || (d.x * (c.at.x - a.x) + d.y * (c.at.y - a.y)) / l >= 1 }
        while c.i < c.ways.count, reached() { c.i += 1; if c.i == c.ways.count, c.loop { c.i = 1 } }
        if c.i >= c.ways.count { c.done = true; c.speed = max(0, c.speed - 7 * dt); c.at += Self.heading(c.yaw) * c.speed * dt; settle(&c, dt); return }
        let f = Self.heading(c.yaw); var aim = ahead(c, 3.4 + c.speed * 0.42) - c.at; aim.z = 0; var bend = Self.yaw(aim) - c.yaw; bend -= (bend / (2 * .pi)).rounded() * 2 * .pi
        // Slow down for what the road does next, then for lights and for whoever is in the way.
        var top = c.top; for k in [Float(7), 13, 20] { let d = ahead(c, k + 3) - ahead(c, k), l = simd_length(SIMD2(d.x, d.y)); if l > 0.1 { let t = simd_dot(SIMD2(d.x, d.y) / l, SIMD2(f.x, f.y)); if t < 0.95 { top = min(top, max(4.2, 5 + (t + 0.2) * 5) + (k - 7) * 0.35) } } }
        if abs(bend) > 0.35 { top = min(top, max(3, 8 - abs(bend) * 5)) }
        var stop = Float.infinity, gone = simd_distance(c.at, c.ways[c.i].at); for i in c.i..<min(c.ways.count, c.i + 4) { if i > c.i { gone += simd_distance(c.ways[i - 1].at, c.ways[i].at) }; if gone > 32 { break }; let w = c.ways[i]; if w.light != 0 { let k = Signals.colour(w.light, time); if k == 0 || k == 1 && gone > 9 { stop = min(stop, gone - 1.5); break } } }
        let light = stop
        // Someone who has waited too long squeezes past crossing cars, but never through the queue in front.
        do { let path = stride(from: Float(3), through: 5 + c.speed * 1.7, by: 1.6).map { ($0, ahead(c, $0)) }
            for (p, r, v) in others { let d = p - c.at; guard simd_length_squared(d) < 1600, abs(d.z) < 3, simd_dot(d, f) > 0 else { continue }; if c.push > 0, simd_length_squared(v) < 1e-9 || simd_dot(simd_normalize(v), f) < 0.6 { continue }; for (s, q) in path where simd_distance(SIMD2(q.x, q.y), SIMD2(p.x, p.y)) < r + 1.15 { // Follow someone going the same way instead of stopping.
                let same = max(0, simd_dot(v, f)); stop = min(stop, s - 3.2 - r + same * 1.3); break } } }; if c.push > 0 { c.push -= dt }
        if !c.loop, c.link < 0 { var left = simd_distance(c.at, c.ways[c.i].at); for i in c.i..<c.ways.count where i > c.i && left < 40 { left += simd_distance(c.ways[i - 1].at, c.ways[i].at) }; stop = min(stop, left) }
        let want = min(top, stop.isFinite ? sqrt(max(0, 2 * 3.8 * max(0, stop - 0.6))) : top); c.braking += ((want < c.speed - 0.3 || want < 0.1 ? 1 : 0) - c.braking) * min(1, dt * 8); c.speed += max(-9 * dt, min(3.1 * dt, want - c.speed)); if c.speed < 0.05, want < 0.1 { c.speed = 0 }
        // Two cars waiting for each other: one of them goes after a while.
        c.stood = c.speed < 0.3 && light > 40 ? c.stood + dt : max(0, c.stood - dt * 2); if c.speed < 0.3, light > 40 { c.waited += dt; if c.waited > 7 { c.push = 2.5; c.waited = Float.random(in: -4...0) } } else { c.waited = min(c.waited, 0) }
        let reach = max(3, simd_length(aim)), most: Float = c.kind == .boat ? 0.055 : 0.2, curve = max(-most, min(most, 2 * sin(max(-1.5, min(1.5, bend))) / reach)); c.steer += (max(-0.6, min(0.6, atan(curve * 2.7))) - c.steer) * min(1, dt * 9)
        if c.kind == .bike || c.kind == .boat { let lean = c.kind == .bike ? -atan(c.speed * c.speed * curve / 9.8) : -c.speed * curve * 0.3; c.roll += (max(-0.7, min(0.7, lean)) - c.roll) * min(1, dt * 4) }; c.yaw += c.speed * curve * dt; c.at += Self.heading(c.yaw) * c.speed * dt; settle(&c, dt)
        // Off its line for good, for example after a tight corner: carry on from the lane.
        let a = c.ways[max(0, c.i - 1)].at, b = c.ways[min(c.i, c.ways.count - 1)].at, l = simd_distance(a, b); let z = l > 0.01 ? a.z + (b.z - a.z) * max(0, min(1, simd_dot(c.at - a, b - a) / (l * l))) : b.z; if c.kind != .boat, groundAt(c.at) == nil { c.at.z += (z - c.at.z) * min(1, dt * 5) }
    }
    private func groundAt(_ p: SIMD3<Float>) -> Float? { guard let g = stage.ground, max(abs(p.x - g.centre.x), abs(p.y - g.centre.y)) < Ground.reach - 6 else { return nil }; return g.below(p + [0, 0, 1.3], 4) }
    /// Puts all four wheels on the road.
    private func settle(_ c: inout Car, _ dt: Float) {
        if c.kind == .boat { let t = Float(clock) + Float(c.uid.uuid.0), up = c.speed / 13 * 0.055; c.at.z = (stage.water(c.at) ?? 0) + sin(t * 1.3) * 0.06; c.pitch += (up + sin(t * 1.1) * 0.012 - c.pitch) * min(1, dt * 2); return }
        c.spin -= c.speed * dt / 0.34; let f = Self.heading(c.yaw), r = SIMD3<Float>(f.y, -f.x, 0); guard c.speed > 0.01 || c.pitch == 0, let a = groundAt(c.at + f * 1.4), let b = groundAt(c.at - f * 1.4) else { return }
        let k = min(1, dt * 11); if abs((a + b) / 2 - c.at.z) < 1.2 { c.at.z += ((a + b) / 2 - c.at.z) * k; c.pitch += (atan2(a - b, 2.8) - c.pitch) * k }; if c.kind == .car, let l = groundAt(c.at - r * 0.8), let q = groundAt(c.at + r * 0.8), abs(l - q) < 0.5 { c.roll += (atan2(l - q, 1.6) - c.roll) * k }
    }

    // MARK: cars the player placed

    /// Sends a placed car off along its path, or on its own way. Returns why not, if it can't.
    func send(_ t: Thing) -> String? {
        if flies(t) { sent[t.id] = lift(t); return nil }
        guard let r = roads else { return nil }; let f = Self.heading(t.turn), sort = kind(t.model), r0 = sort == .boat ? water ?? r : r
        if t.drive == "path", let p = t.route, !p.isEmpty { let w = Self.ways(t, sort == .boat ? nil : r); guard w.count > 1 else { return nil }; var c = Car(look: t, at: t.at, yaw: t.turn, ways: w); c.kind = sort; if sort == .bike || sort == .boat { c.driver = newPerson() }; c.loop = simd_distance(w[0].at, w[w.count - 1].at) < 16 && w.count > 3; sent[t.id] = c; return nil }
        if sort == .train { guard let rails, let (i, n) = track(t.at) else { return "that train is too far from its rails. Put it on or under them, or give it a path" }; var c = Car(look: t, at: t.at, yaw: t.turn, ways: []); c.kind = .train; c.rail = Rails.Train(track: i, cars: 1, s: n, speed: 0); ride(&c, rails, 0); sent[t.id] = c; return nil }
        if sort == .boat { guard let l = r0.lane(t.at, facing: f, within: 90) else { return "that boat is too far from where boats go. Give it a path instead" }; guard var c = start(t, l.link, l.lane, min(r0.links[l.link].length * 0.9, l.along + 20)) else { return nil }; c.at = t.at; c.yaw = t.turn; c.ways.insert(Roads.Way(at: t.at), at: 0); c.i = 1; c.driver = newPerson(); sent[t.id] = c; return nil }
        guard let l = r.lane(t.at, facing: f) else { return "that car is too far from a road to drive by itself. Give it a path instead" }
        guard var c = start(t, l.link, l.lane, min(r.links[l.link].length * 0.9, l.along + 8)) else { return nil }; c.at = t.at; c.yaw = t.turn; c.ways.insert(Roads.Way(at: t.at), at: 0); c.i = 1; if sort == .bike { c.driver = newPerson() }; sent[t.id] = c; return nil
    }
    /// The line nearest to a place, and where on it that is.
    private func track(_ p: SIMD3<Float>) -> (Int, Float)? { guard let r = rails else { return nil }; let n = r.tracks.indices.map { ($0, r.tracks[$0].nearest(p)) }.min { $0.1.off < $1.1.off }; return n.flatMap { $0.1.off < 40 ? ($0.0, $0.1.s) : nil } }
    private func ride(_ c: inout Car, _ r: Rails, _ dt: Float) { guard var t = c.rail else { return }; let k = r.tracks[t.track]; if k.loop { Rails.ride(&t, k, dt) }; c.rail = t; c.speed = t.speed; let q = k.car(t.s); (c.at, c.yaw, c.pitch) = q }
    /// Where a boat or a train belongs that was put down close by: along the way, or on the rails.
    func berth(_ t: Thing) -> (SIMD3<Float>, Float)? {
        switch kind(t.model) {
        case .train: guard let (i, s) = track(t.at), let q = rails?.tracks[i].car(s) else { return nil }; return (q.at, q.yaw)
        case .boat: guard let w = water, let l = w.lane(t.at, facing: Self.heading(t.turn), within: 60) else { return (t.at, t.turn) }; return (t.at, Self.yaw(w.along(l.link)))
        default: return nil }
    }
    /// The player's points joined up: by road where both ends are on one, otherwise in a smooth line.
    static func ways(_ t: Thing, _ r: Roads?) -> [Roads.Way] {
        let p = [t.at] + (t.route ?? []).filter { $0.count == 3 }.map { SIMD3<Float>($0[0], $0[1], $0[2]) }; var out = [Roads.Way(at: p[0])]; guard p.count > 1 else { return out }; var f = simd_length(p[1] - p[0]) > 0.1 ? simd_normalize(p[1] - p[0]) : heading(t.turn)
        for i in 1..<p.count { let a = p[i - 1], b = p[i], d = simd_distance(a, b); if d < 0.5 { continue }
            if d > 26, let r, let x = r.lane(a, facing: f, within: 7), let w = r.route(x, r.lanes(b, within: 9)), w.reduce((0, a), { ($0.0 + simd_distance($0.1, $1.at), $1.at) }).0 < d * 3 + 60 { out += w.filter { simd_distance($0.at, a) > 3 && simd_distance($0.at, b) > 3 }; out.append(Roads.Way(at: b)) }
            else { let e = i + 1 < p.count ? p[i + 1] : b, z = i > 1 ? p[i - 2] : a - f * d * 0.5; for k in 1...max(2, Int(d / 3)) { let u = Float(k) / Float(max(2, Int(d / 3))), u2 = u * u, u3 = u2 * u; let m = (b - z) * 0.5, n = (e - a) * 0.5; out.append(Roads.Way(at: a * (2 * u3 - 3 * u2 + 1) + m * (u3 - 2 * u2 + u) + b * (3 * u2 - 2 * u3) + n * (u3 - u2))) } }
            let q = out.count > 1 ? out[out.count - 1].at - out[out.count - 2].at : f; if simd_length(q) > 0.01 { f = simd_normalize(q) } }
        return out
    }
    func recallAll() { sent = [:] }
    /// The line a car with its own path will take, worked out again only when it changes.
    func path(_ t: Thing) -> [SIMD3<Float>] { if let l = line, l.0 == t.id, l.1 == t.at, l.2 == t.route ?? [] { return l.3 }; let p = flies(t) ? [t.at] + (t.route ?? []).filter { $0.count == 3 }.map { SIMD3($0[0], $0[1], $0[2]) } : Self.ways(t, kind(t.model) == .boat ? nil : roads).map(\.at); line = (t.id, t.at, t.route ?? [], p); return p }
    private var line: (UUID, SIMD3<Float>, [[Float]], [SIMD3<Float>])?
    func recall(_ id: UUID) { sent[id] = nil }
    var parkedCount: Int { parked.count }; var parkedAtKerb: [SIMD3<Float>] { parked.map(\.at) }

    // MARK: people

    /// Finds the pavement beside a street by feeling for the kerb.
    private func pavement(_ from: SIMD3<Float>, _ out: SIMD3<Float>) -> Float? {
        guard let g = stage.ground, var last = g.below(from + [0, 0, 2.5], 6) else { return nil }; var k: Float = 1
        while k < 17 { let p = from + out * k; guard let z = g.below(.init(p.x, p.y, last + 1), 3) else { return nil }; let up = z - last
            if up > 0.06, up < 0.45, let far = g.below(.init(p.x, p.y, z + 1) + out * 1.4, 2), abs(far - z) < 0.3, g.hit(.init(p.x, p.y, z + 0.9), out, 1.8) == nil { return k + Float.random(in: 0.7...1.6) }; if abs(up) > 0.7 { return nil }; last = z; k += 0.5 }; return nil
    }
    private func line(_ w: Walker) -> (SIMD3<Float>, SIMD3<Float>, Float) { let r = roads!, a = r.nodes[w.from].at, b = r.nodes[w.to].at; var d = b - a; d.z = 0; let l = max(0.1, simd_length(d)); return (a, d / l, l) }
    private func onward(_ w: inout Walker) {
        guard let r = roads else { return }; let d = line(w).1; let o = r.out(w.to).filter { r.links[$0].to != w.from }
        // Mostly keep to this pavement and round the corner; now and then go straight over the road. Only where there is pavement to go to.
        var ways: [(Int, Int, Float, Float)] = []
        for l in o { var end = r.links[l].to, len = r.links[l].length, last = l; let a = r.nodes[w.to].at
            while len < 18, let n = r.out(end).filter({ r.links[$0].to != r.links[last].from }).max(by: { simd_dot(r.along($0), r.along(l)) < simd_dot(r.along($1), r.along(l)) }), simd_dot(r.along(n), r.along(l)) > 0.85 { len += r.links[n].length; end = r.links[n].to; last = n }
            var e = r.nodes[end].at - a; e.z = 0; let size = simd_length(e); guard size > 3 else { continue }; e /= size; let at = Roads.right(e) * w.side, mine = simd_dot(w.at - a, at), s = min(size - 1, max(simd_dot(w.at - a, e) + 4, 9)); guard let k = pavement(a + (r.nodes[end].at - a) * (s / size), at), abs(k - mine) < 5 else { continue }
            var t = atan2(simd_dot(e, Roads.right(d)), simd_dot(e, d)); if w.side < 0 { t = -t }; ways.append((end, l, t, k)) }
        guard let round = ways.max(by: { $0.2 < $1.2 }), let on = ways.min(by: { abs($0.2) < abs($1.2) }) else { swap(&w.from, &w.to); w.side = -w.side; return }
        let x = Int.random(in: 0..<10) < 7 ? round : on; w.from = w.to; w.to = x.0; w.link = x.1; w.want = x.3; w.off = simd_dot(w.at - r.nodes[w.from].at, Roads.right(line(w).1) * w.side)
    }
    private func walk(_ w: inout Walker, _ dt: Float) {
        guard let c = stage.clip(w.look, w.act) else { return }; let far = c.vector(Float(c.frames - 1), Track.moverPosition).map { simd_length($0) } ?? 1.4, pace = far / max(0.3, c.duration); w.off += max(-dt, min(dt, w.want - w.off))
        var (a, d, l) = line(w); var s = simd_dot(w.at - a, d); if s > l - 0.6 || s > l - w.off && willTurn(w) { onward(&w); (a, d, l) = line(w); s = simd_dot(w.at - a, d) }
        let to = a + d * min(l, max(-w.off, s) + 2.6) + Roads.right(d) * w.side * w.off - w.at; var by = Self.yaw(to) - w.yaw; by -= (by / (2 * .pi)).rounded() * 2 * .pi; w.yaw += max(-dt * 2.8, min(dt * 2.8, by)); let f = Self.heading(w.yaw)
        if clock > w.next { w.next = clock + 0.35; if let g = stage.ground, g.hit(w.at + [0, 0, 0.8], f, 1.5) != nil { // Something in the way: sidestep to whichever side is open.
            let r = Roads.right(d) * w.side; w.stuck += 1; w.want += g.hit(w.at + [0, 0, 0.8] + r * 0.9, f, 1.6) == nil ? 0.9 : -0.9; if w.stuck > 5 { swap(&w.from, &w.to); w.side = -w.side; w.stuck = 0 } } else { w.stuck = max(0, w.stuck - 1) } }
        let n = w.at + f * pace * dt * (abs(by) > 1 ? 0.35 : 1); w.at.x = n.x; w.at.y = n.y; if let z = groundAt(n) { w.at.z += (z - w.at.z) * min(1, dt * 10) }
    }
    private func willTurn(_ w: Walker) -> Bool { guard let r = roads, r.nodes[w.to].count > 2 else { return false }; let d = line(w).1; return r.out(w.to).contains { simd_dot(r.along($0), Roads.right(d)) * w.side > 0.6 && r.links[$0].to != w.from } }

    // MARK: filling the streets

    private func inView(_ p: SIMD3<Float>) -> Bool { let d = p - stage.camera.eye, l = simd_length(d); return l < 1 || simd_dot(d / l, stage.camera.rotation.act([0, 1, 0])) > 0.55 }
    private func fill(_ eye: SIMD3<Float>) {
        guard let r = roads, let g = stage.ground, simd_distance(g.centre, eye) < 70, eye.z < 160 else { return }; let first = !filled; filled = true; if stage.place != "" || first { mix = people?.mix(stage.place, stage.hour) ?? mix }
        let nCars = min(84, max(10, Int(Float(mix.cars) * 4.2))), nPeople = min(44, max(3, mix.people * 14 / 10)); cars.removeAll { simd_distance($0.at, eye) > 185 || $0.done || $0.stood > 14 && (!inView($0.at) || simd_distance($0.at, eye) > 90) || $0.stood > 40 }; walkers.removeAll { simd_distance($0.at, eye) > 125 || abs($0.at.z - eye.z) > 60 && simd_distance($0.at, eye) > 90 }
        if cars.count < nCars { let near = r.near(eye, first ? 150 : 165).filter { n in r.nodes[n].count > 0 && r.out(n).contains { r.links[$0].out > 0 } }
            for _ in 0..<(first ? 420 : 5) where cars.count < nCars { // Streets close by, in view and with more lanes fill up first.
                func worth(_ n: Int) -> Float { let p = r.nodes[n].at; return simd_distance(p, eye) * (inView(p) ? 0.55 : 1) - Float(r.out(n).reduce(0) { max($0, r.links[$1].out) }) * 14 }
                guard let n = (0..<3).compactMap({ _ in near.randomElement() }).min(by: { worth($0) < worth($1) }), let l = r.out(n).filter({ r.links[$0].out > 0 }).randomElement() else { break }; let k = Int.random(in: 0..<r.links[l].out), s = Float.random(in: 0...0.8) * r.links[l].length, p = r.nodes[n].at + r.along(l) * s + Roads.right(r.along(l)) * r.side(l, k), d = simd_distance(p, eye)
                if d < 9 || !first && (d < 45 || d < 95 && inView(p)) || abs(p.z - eye.z) > 80 { continue }; if (cars.map(\.at) + stage.settledThings.map(\.at) + sent.values.map(\.at)).contains(where: { simd_distance($0, p) < 10 }) || !first && cars.contains(where: { $0.speed < 0.5 && simd_distance($0.at, p) < 26 }) { continue }
                guard let t = newCar(), var c = start(t, l, k, s) else { continue }; c.speed = first ? 6 : 9; c.driver = newPerson(); if let z = groundAt(c.at) { c.at.z = z }; cars.append(c) } }
        if walkers.count < nPeople { let near = r.near(eye, 105).filter { r.nodes[$0].count > 0 }, idle = first ? r.near(eye, 90).filter { r.nodes[$0].count == 0 && !r.nodes[$0].boat } : []
            for _ in 0..<(first ? 120 : 1) where walkers.count < nPeople {
                if first, !idle.isEmpty, walkers.count < nPeople / 4, Bool.random(), let n = idle.randomElement(), let z = groundAt(r.nodes[n].at), abs(z - r.nodes[n].at.z) < 1, let t = newPerson() { let p = r.nodes[n].at; if walkers.contains(where: { simd_distance($0.at, p) < 1.2 }) || r.lane(p, within: 2.5) != nil { continue }; walkers.append(Walker(look: t, at: .init(p.x, p.y, z), yaw: Float.random(in: 0...6.28), link: -1, from: 0, to: 0, side: 1, off: 0, want: 0, act: ["stand", "phone", "text", "smoke", "stand"].randomElement()!, age: Double.random(in: 0...20))); continue }
                guard let n = near.randomElement(), let l = r.out(n).randomElement(), r.links[l].length > 6, let t = newPerson() else { continue }; let side: Float = Bool.random() ? 1 : -1, d = r.along(l), q = r.nodes[n].at + d * Float.random(in: 2...r.links[l].length - 2), e = simd_distance(q, eye); if !first && (e < 28 || e < 75 && inView(q)) { continue }
                guard let k = pavement(q, Roads.right(d) * side) else { continue }; var p = q + Roads.right(d) * side * k; guard let z = g.below(.init(p.x, p.y, q.z + 1.6), 3), !walkers.contains(where: { simd_distance($0.at, p) < 1 }) else { continue }; p.z = z; let run = Int.random(in: 0..<18) == 0
                walkers.append(Walker(look: t, at: p, yaw: Self.yaw(d), link: l, from: r.links[l].from, to: r.links[l].to, side: side, off: k, want: k, act: run ? "run" : "walk", upper: run ? nil : [nil, nil, nil, nil, nil, "phone", "text"].randomElement()!, age: Double.random(in: 0...20))) } }
        // Cars parked at the kerb, in the game's own spaces.
        if parkedAt.map({ simd_distance($0, eye) > 25 }) ?? true { parkedAt = eye; let old = Dictionary(parked.map { ("\(Int($0.at.x)) \(Int($0.at.y))", $0) }, uniquingKeysWith: { a, _ in a })
            parked = spaces.filter { simd_distance($0.at, eye) < 170 }.sorted { simd_distance($0.at, eye) < simd_distance($1.at, eye) }.prefix(84).compactMap { s in if let o = old["\(Int(s.at.x)) \(Int(s.at.y))"] { return o }; if Int(abs(s.at.x) * 7 + abs(s.at.y) * 3) % 9 == 0 { return nil }; if s.model != 0, models[s.model] == nil { return nil }; if roads?.lane(s.at, within: 1.9) != nil { return nil }
                guard let t = s.model != 0 && s.model != 0xFFFFFFFF ? Thing(kind: .car, model: models[s.model]!, episode: "", x: 0, y: 0, z: 0) : carPool.filter({ !["taxi", "police"].contains($0.model) && kind($0.model) == .car }).randomElement() ?? newCar(parked: true) else { return nil }; var p = s.at; if let z = groundAt(p) { p.z = z }; return (p, s.dir, t) } }
    }

    func step(_ dt: Float, _ now: Double) {
        clock = now; time = Float(now); let e = stage.episode, eye = stage.camera.eye; if episode != e { load(e); return }; guard stage.ground != nil else { return }
        if alive { if !filled || clock - checked > 0.12 { checked = clock; fill(eye) } }; if dt <= 0 { return }
        var busy: [(UUID?, SIMD3<Float>, Float, SIMD3<Float>)] = []
        // A car is long: two balls each.
        func block(_ id: UUID?, _ at: SIMD3<Float>, _ yaw: Float, _ v: Float) { let f = Self.heading(yaw); busy.append((id, at + f * 1.2, 0.95, f * max(v, 0.01))); busy.append((id, at - f * 1.3, 0.95, f * max(v, 0.01))) }
        for c in cars { block(c.look.id, c.at, c.yaw, c.speed) }; for c in parked { block(nil, c.at, Self.yaw(c.dir), 0) }; for t in stage.settledThings { if t.kind == .car { block(t.id, t.at, t.turn, sent[t.id]?.speed ?? 0) } else { busy.append((t.id, t.at, t.kind == .person ? 0.5 : 0.8, .zero)) } }
        for w in walkers { busy.append((nil, w.at, 0.5, .zero)) }; if stage.walking { busy.append((nil, eye - [0, 0, 1.6], 0.6, .zero)) }
        // Only what is close matters to anyone, so everything is sorted into squares first.
        let size: Float = 42; func square(_ p: SIMD3<Float>) -> SIMD2<Int32> { .init(Int32((p.x / size).rounded(.down)), Int32((p.y / size).rounded(.down))) }; var squares: [SIMD2<Int32>: [Int]] = [:]; for i in busy.indices { squares[square(busy[i].1), default: []].append(i) }; let all = busy
        func round(_ p: SIMD3<Float>) -> [(UUID?, SIMD3<Float>, Float, SIMD3<Float>)] { let k = square(p); var o: [(UUID?, SIMD3<Float>, Float, SIMD3<Float>)] = []; for x in Int32(-1)...1 { for y in Int32(-1)...1 { for i in squares[k &+ .init(x, y)] ?? [] where simd_distance_squared(all[i].1, p) < 1700 { o.append(all[i]) } } }; return o }
        // Two cars from the pool can share a look, so a car skips what is on top of it, not what shares its name.
        for i in cars.indices { let at = cars[i].at, yaw = cars[i].yaw, f = Self.heading(yaw), near = round(at).filter { simd_distance($0.1, at + f * 1.2) > 0.05 && simd_distance($0.1, at - f * 1.3) > 0.05 }.map { ($0.1, $0.2, $0.3) }; grow(&cars[i]); drive(&cars[i], dt, near) }
        if alive { sky(dt); sail(eye); if let r = rails { r.step(&trains, dt) } }
        for i in boats.indices { let at = boats[i].at, near = boats.indices.filter { $0 != i }.map { (boats[$0].at, Float(4), Self.heading(boats[$0].yaw) * boats[$0].speed) }.filter { simd_distance($0.0, at) < 40 }; grow(&boats[i]); drive(&boats[i], dt, near) }
        for (id, _) in sent { guard let t = stage.things.first(where: { $0.id == id }), t.drive != nil, t.drive != "park" else { sent[id] = nil; continue }; if sent[id]!.rail != nil, let r = rails { ride(&sent[id]!, r, dt); continue }; if sent[id]!.kind == .heli || sent[id]!.kind == .plane { fly(&sent[id]!, dt); continue }; let near = round(sent[id]!.at).filter { $0.0 != id }.map { ($0.1, $0.2, $0.3) }; grow(&sent[id]!); drive(&sent[id]!, dt, near) }
        for i in walkers.indices { walkers[i].age += Double(dt); if walkers[i].link >= 0 { walk(&walkers[i], dt) } }
    }

    /// Keeps a few boats on the water around.
    private func sail(_ eye: SIMD3<Float>) {
        boats.removeAll { simd_distance($0.at, eye) > 620 || $0.done || $0.stood > 30 }; guard let w = water, boats.count < 7, clock - lastBoat > 0.4 || lastBoat == 0 || lastBoat > clock else { return }; let first = boats.isEmpty; lastBoat = clock; let near = w.near(eye, 520).filter { n in w.out(n).contains { w.links[$0].out > 0 } }; guard !near.isEmpty else { return }
        for _ in 0..<(first ? 14 : 1) where boats.count < min(7, 1 + near.count / 5) { guard let n = near.randomElement(), let l = w.out(n).filter({ w.links[$0].out > 0 }).randomElement() else { break }; let p = w.nodes[n].at; if boats.contains(where: { simd_distance($0.at, p) < 45 }) || !first && (inView(p) && simd_distance(p, eye) < 380 || simd_distance(p, eye) < 90) { continue }
            if boatPool.count < 5 { boatPool.append(Thing(kind: .car, model: Self.fleet.randomElement()!, episode: "", x: 0, y: 0, z: 0, paint: SandboxStage.paint(assets.lib))) }; guard let t = boatPool.randomElement(), var c = start(t, l, 0, 0) else { continue }; c.speed = c.top * 0.7; c.driver = newPerson(); c.at.z = stage.water(c.at) ?? 0; boats.append(c) }
    }

    // MARK: showing them

    /// Turns and steers the wheels.
    static func wheels(_ g: GPUModel, spin: Float, steer: Float) -> [simd_float4x4]? {
        guard let s = g.skeleton, !g.wheelBones.isEmpty else { return nil }; var p = s.bind; let r = simd_quatf(angle: spin, axis: [1, 0, 0])
        // A motorbike turns its whole fork, and the wheel goes round with it.
        if let k = g.forks.first(where: { $0 < p.count }) { let c = s.bind[k].columns.3, o = SIMD3<Float>(c.x, c.y, c.z), q = simd_quatf(angle: steer, axis: [0, 0, 1]), turn = trs(o, q) * trs(-o, noRotation); for i in p.indices { let n = s.bones[i].name.lowercased(), front = p[i].columns.3.y > 0.3; if g.wheelBones.contains(i) { let m = p[i].columns.3, w = trs([m.x, m.y, m.z], r * simd_quatf(s.bind[i])); p[i] = front ? turn * w : w } else if n.hasPrefix("forks_") || n.hasPrefix("hbgrip") || n.hasPrefix("headlight") && front { p[i] = turn * p[i] } }; return p }
        for b in g.wheelBones where b < p.count { let c = p[b].columns.3, front = c.y > 0.3; p[b] = trs(.init(c.x, c.y, c.z), (front ? simd_quatf(angle: steer, axis: [0, 0, 1]) : noRotation) * r * simd_quatf(s.bind[b])) }; return p
    }
    static func place(_ c: Car, _ foot: Float) -> simd_float4x4 { trs(c.at, simd_quatf(angle: c.yaw, axis: [0, 0, 1]) * simd_quatf(angle: c.pitch, axis: [1, 0, 0]) * simd_quatf(angle: c.roll, axis: [0, 1, 0]) * (c.kind == .plane ? simd_quatf(angle: .pi, axis: [0, 0, 1]) : noRotation)) * trs([0, 0, -foot], noRotation) }
    func items() -> [SceneItem] {
        var out: [SceneItem] = []; let eye = stage.camera.eye
        for c in cars { guard let (g, foot) = stage.model(c.look, far: simd_distance(c.at, eye) > 38), !g.meshes.isEmpty else { continue }; let w = Self.place(c, foot); out.append(SceneItem(model: g, world: w, pose: Self.wheels(g, spin: c.spin, steer: c.steer)))
            if let d = c.driver, simd_distance(c.at, eye) < (c.kind == .bike ? 130 : 45), let s = seat(d, g, w, c) { out.append(s) } }
        for c in boats { guard let (g, foot) = stage.model(c.look, far: simd_distance(c.at, eye) > 90), !g.meshes.isEmpty else { continue }; let w = Self.place(c, foot); out.append(SceneItem(model: g, world: w, pose: nil)); if let d = c.driver, simd_distance(c.at, eye) < 120, let s = seat(d, g, w, c) { out.append(s) } }
        if let r = rails { for t in trains { let k = r.tracks[t.track], look = k.loop ? wagon : cabin; for i in 0..<t.cars { let q = k.loop ? k.car(t.s + (Float(i) - Float(t.cars - 1) / 2) * Rails.long) : (at: k.at(t.s), yaw: atan2(-(k.points[k.points.count - 1] - k.points[0]).x, (k.points[k.points.count - 1] - k.points[0]).y), pitch: Float(0)); guard simd_distance(q.at, eye) < 420, let (g, foot) = stage.model(look, far: simd_distance(q.at, eye) > 90), !g.meshes.isEmpty else { continue }
            out.append(SceneItem(model: g, world: trs(q.at, simd_quatf(angle: q.yaw, axis: [0, 0, 1]) * simd_quatf(angle: q.pitch, axis: [1, 0, 0])) * trs([0, 0, k.loop ? -foot : 0], noRotation), pose: nil)) } } }
        out += airItems()
        for p in parked { guard let (g, foot) = stage.model(p.look, far: simd_distance(p.at, eye) > 38), !g.meshes.isEmpty else { continue }; out.append(SceneItem(model: g, world: trs(p.at - [0, 0, foot], simd_quatf(angle: Self.yaw(p.dir), axis: [0, 0, 1])), pose: nil)) }
        for i in walkers.indices { let w = walkers[i], d = simd_distance(w.at, eye); guard let (g, foot) = stage.model(w.look, far: d > 22), !g.meshes.isEmpty, let s = g.skeleton, let c = stage.clip(w.look, w.act) else { continue }
            func frame(_ c: AnimClip) -> Float { Float((w.age * 30).truncatingRemainder(dividingBy: Double(max(1, c.frames - 1)))) }; let f = frame(c); var pose = w.seen
            if pose == nil || d < 60 && inView(w.at) || d < 12 { let top = w.upper.flatMap { stage.clip(w.look, $0) }; pose = s.pose([c], f, upper: top.map { ($0, frame($0)) }, face: d < 16 ? stage.face(w.look, g, w.uid, w.age) : []); walkers[i].seen = pose }
            var shift = c.vector(f, Track.moverPosition) ?? .zero; if w.link >= 0 { shift.y = 0 }
            out.append(SceneItem(model: g, world: trs(w.at - [0, 0, foot], simd_quatf(angle: w.yaw, axis: [0, 0, 1])) * trs(shift, c.rotation(f, Track.moverRotation) ?? noRotation), pose: pose)) }
        return out
    }
    /// Whoever steers the motorbikes and boats the player sent off.
    func riders() -> [SceneItem] { sent.values.compactMap { c in guard let d = c.driver, let (g, foot) = stage.model(c.look), !g.meshes.isEmpty else { return nil }; return seat(d, g, Self.place(c, foot), c) } }
    /// Head, tail and brake lights of everything that drives.
    func beams() -> [CityLightU] {
        var out: [CityLightU] = []; let eye = stage.camera.eye
        for c in (cars + sent.values).filter({ ($0.kind == .car || $0.kind == .bike) && simd_distance($0.at, eye) < 260 }).sorted(by: { simd_distance_squared($0.at, eye) < simd_distance_squared($1.at, eye) }) { guard let (g, foot) = stage.model(c.look, far: true), !g.meshes.isEmpty else { continue }
            let f = Self.heading(c.yaw), r = SIMD3<Float>(f.y, -f.x, 0), long = min(12, max(3, g.size.y)) / 2, wide = c.kind == .bike ? 0.04 : min(3, max(1.4, g.size.x)) / 2 * 0.72, up = SIMD3<Float>(0, 0, max(0.5, min(0.95, foot + 0.12))), dir = simd_normalize(f + [0, 0, -0.16]), to = eye - c.at, front = simd_dot(to, f) > 0
            out.append(CityLightU(at: .init(c.at + up + f * (long - 0.1), 24), color: .init(5.2, 5, 4.1, 0), aim: .init(dir, 0.80)))
            let face = min(1, abs(simd_dot(simd_normalize(to), f)) * 1.6), stop = c.braking > 0.4 || c.speed < 0.1
            for k in [Float(-1), 1] { let p = c.at + up + r * wide * k + f * (front ? long + 0.05 : -long - 0.05), s: Float = front ? 0.42 : stop ? 0.3 : 0.2; out.append(CityLightU(at: .init(p, 0.5), color: .init(front ? [8, 7.7, 6.4] : stop ? [9, 0.7, 0.4] : [3.4, 0.22, 0.12], s * face), aim: .init(0, 0, 0, 2))) } }
        return out + airLights()
    }
    /// Someone behind the wheel.
    func seat(_ d: Thing, _ car: GPUModel, _ world: simd_float4x4, _ c: Car) -> SceneItem? {
        let place = c.kind == .bike ? "seat_f" : "seat_dside_f", set = kinds[c.look.model.lowercased()]?.clips ?? "veh@std", id = d.model + " " + set
        guard let b = car.skeleton?.bones.firstIndex(where: { $0.name.lowercased() == place }), let s = car.skeleton?.bind[b], let (g, _) = stage.model(d, far: true), let k = g.skeleton else { return nil }; if sat[id] == nil { guard let c = stage.clip(c.kind == .car ? "veh@std" : set, "sit_drive") ?? stage.clip(set, "still") ?? stage.clip("veh@std", "sit_drive") else { return nil }; sat[id] = k.pose([c], 0); moved[id] = trs(c.vector(0, Track.moverPosition) ?? .zero, c.rotation(0, Track.moverRotation) ?? noRotation) }
        return SceneItem(model: g, world: world * s * (moved[id] ?? matrix_identity_float4x4), pose: sat[id])
    }
}
