import Foundation
import simd

/// What can be heard from where the camera is: the city, everyone in it, and the sounds of a scene.
@MainActor final class Ears {
    /// How loud the city is next to what people say in a scene.
    private static let city: Float = 2.1
    private unowned let stage: SandboxStage
    let mixer = Mixer()
    var shelf: Shelf?
    /// For saved videos: read every sound before going on, so nothing is missing.
    var patient = false
    private struct Motor { var rpm: Float = 0.15, speed: Float = 0, at: SIMD3<Float>, honked = false, seen = 0 }
    private struct Walk { var at: SIMD3<Float>, gone: Float = 0, left = false, seen = 0 }
    private struct Once { let voice: Int, gain: Float, at: SIMD3<Float>?, who: UUID?, clear: Float, reach: Float, speed: Double }
    private var held: [String: Int] = [:], used = Set<String>(), once: [Once] = [], motors: [UUID: Motor] = [:], walks: [UUID: Walk] = [:], alive = Set<Int>(), spots: [UUID: SIMD3<Float>] = [:], tick = 0
    private var bird = 1.0, chat = 3.0, thunder = 4.0, far = 9.0, talking: [UUID: Double] = [:], clock = 0.0, busy = 0.0
    private var eye = SIMD3<Float>(), right = SIMD3<Float>(1, 0, 0), front = SIMD3<Float>(0, 1, 0)
    init(_ s: SandboxStage) { stage = s }
    /// Mouth movements for what is being said, worked out once per recording.
    private var mouths: [String: Mouth] = [:], making = Set<String>(), speaking: [UUID: (sound: String, from: Double, length: Double)] = [:]
    private func mouth(_ id: String) -> Mouth? {
        if let m = mouths[id] { return m }; let now = patient || stage.reel.exporting != nil; guard now || !making.contains(id), let s = now ? shelf?.read(id) : sound(id) else { return nil }; if mouths.count > 60 { mouths = [:] }
        if now { let m = Mouth(s); mouths[id] = m; return m }
        making.insert(id); Task { [weak self] in let m = await Task.detached(priority: .userInitiated) { Mouth(s) }.value; self?.mouths[id] = m; self?.making.remove(id) }; return nil
    }
    /// How this person's mouth stands now, as weights of `Mouth.shapes`; nil when they say nothing.
    func lips(_ who: UUID) -> [Float]? {
        if let f = stage.film { let t = stage.reel.time; guard let q = (f.cues ?? []).last(where: { $0.who == who && Self.spoken($0.sound) && t >= $0.time && t < $0.time + $0.length }) else { return nil }; return mouth(q.sound)?.at(t - q.time) }
        guard let s = speaking[who] else { return nil }; let t = clock - s.from; if t > s.length { speaking[who] = nil; return nil }; return mouth(s.sound)?.at(t)
    }
    /// Steps and doors come from someone too, but not from their mouth.
    private static func spoken(_ id: String) -> Bool { id.hasPrefix("mine|") || id.lowercased().contains("speech") }

    private func sound(_ id: String) -> Sound? { patient ? shelf?.read(id) : shelf?.fetch(id) }
    static func fall(_ d: Float, _ near: Float, _ reach: Float) -> Float { let x = max(0, 1 - d / reach); return pow(near / (near + max(0, d - 0.5)), 1.35) * min(1, x * 3) }
    private func aim(_ g: Float, _ p: SIMD3<Float>?, near: Float = 5, reach: Float = 90, speed: Double = 1, clear: Float = 1) -> Mixer.Aim {
        guard let p else { return .init(left: g, right: g, speed: speed, clear: clear) }
        let v = p - eye, d = simd_length(v), side = d > 0.1 ? simd_dot(v, right) / d * min(1, d / 2.5) * 0.85 : 0, ahead = d > 0.1 ? simd_dot(v, front) / d : 1, a = (side + 1) * .pi / 4, l = g * Self.fall(d, near, reach) * 1.35
        return .init(left: l * cos(a), right: l * sin(a), speed: speed, clear: clear * max(0.12, 1 - d / reach * 0.8) * (ahead < 0 ? 1 + ahead * 0.35 : 1))
    }
    /// Keeps a sound going for as long as this is called every frame.
    private func hold(_ key: String, _ id: String?, _ a: Mixer.Aim, at time: Double? = nil, loop: Bool = true, mono: Bool = true) {
        guard let id else { return }; if let v = held[key], alive.contains(v) { used.insert(key); mixer.aim(v, a); if let time, let t = mixer.time(v), abs(t - time) > 0.15 { mixer.place(v, time) }; return }
        if !loop, held[key] != nil { used.insert(key); return }                                   // it has run to its end
        guard a.left + a.right > 0.0015, let s = sound(id) else { return }; let from = time ?? Double.random(in: 0..<max(0.001, s.duration)), v = mixer.start(s, a, loop: loop, mono: mono, from: from, soft: loop || from > 0.05); if v > 0 { held[key] = v; alive.insert(v); used.insert(key) }
    }
    private func play(_ id: String?, _ g: Float, at p: SIMD3<Float>?, who: UUID? = nil, near: Float = 4, reach: Float = 60, speed: Double = 1, clear: Float = 1, wait: Double = 0) {
        guard let id, let s = sound(id) else { return }; let a = aim(g, p, near: near, reach: reach, speed: speed, clear: clear); guard a.left + a.right > 0.002 else { return }
        let v = mixer.start(s, a, from: -wait); if v > 0 { once.append(Once(voice: v, gain: g, at: p, who: who, clear: clear, reach: reach, speed: speed)); alive.insert(v) }
    }
    private func any(_ l: [String]) -> String? { l.randomElement().flatMap { shelf?.effect($0) } }

    func hear(_ dt: Double) {
        guard dt > 0 else { return }; alive = mixer.beat(); guard let shelf else { return }; mixer.volume = stage.hearing || patient ? 1 : 0; tick += 1; used = []; clock += dt; let c = stage.camera; eye = c.eye; front = Crowd.heading(c.yaw); right = Roads.right(front); let step = Float(max(dt, 1e-4)); spots = [:]
        let playing = stage.film == nil || stage.reel.playing || patient, ready = stage.status == nil
        if ready { city(shelf, dt); traffic(shelf, step, playing); people(shelf, step, playing) }
        if let f = stage.film, stage.reel.playing || patient {
            let t = stage.reel.time
            for q in f.cues ?? [] where t >= q.time && t < q.time + q.length {
                let own = q.who.flatMap { spots[$0] }, end = Float(min(1, max(0, (q.time + q.length - t) / 0.06))), a = q.who == nil ? aim(q.volume * 0.8, nil) : own.map { aim(q.volume * 1.25, $0 + [0, 0, 1.5], near: 9, reach: 160) } ?? aim(q.volume * 0.8, nil)
                hold("cue \(q.id)", q.sound, .init(left: a.left * end, right: a.right * end, clear: a.clear), at: t - q.time, loop: false, mono: q.who != nil) } }
        for k in held.keys where !used.contains(k) { mixer.stop(held[k]!); held[k] = nil }
        once.removeAll { !alive.contains($0.voice) }; for o in once { if let p = o.who.flatMap({ spots[$0] }) ?? o.at { mixer.aim(o.voice, aim(o.gain, p, near: 4, reach: o.reach, speed: o.speed, clear: o.clear)) } }
        if tick % 120 == 0 { motors = motors.filter { tick - $0.value.seen < 240 }; walks = walks.filter { tick - $0.value.seen < 240 }; talking = talking.filter { clock - $0.value < 60 } }
    }

    /// Air, weather, birds, the sea and what is going on far away.
    private func city(_ s: Shelf, _ dt: Double) {
        let h = Float(stage.hour), night = TimeCycle.night(h), high = max(0, eye.z - 12), low = 1 / (1 + high / 55), w = stage.weather
        func bed(_ k: String, _ l: String, _ r: String, _ g: Float, _ clear: Float = 1, _ speed: Double = 1) { guard g > 0.002 else { return }; let g = g * Self.city; hold(k + "l", s.effect(l), .init(left: g, right: g * 0.12, speed: speed, clear: clear)); hold(k + "r", s.effect(r), .init(left: g * 0.12, right: g, speed: speed * 1.013, clear: clear)) }
        bed("air", "ROOM_TONE_L", "ROOM_TONE_R", 0.05 * (0.55 + 0.45 * low), 0.05); let hum = Self.city * (stage.alive ? 0.05 : 0.02) * (1 - 0.45 * night) * (0.5 + 0.5 * low); hold("hum", s.effect("AMBIENT_ROADNOISE_1_AMBIENCE_AMBIENT_ROAD_NOISE_NOISE_WIDE") ?? s.effect("DETAILED_TYRE_CLOSE"), .init(left: hum, right: hum, speed: 0.7, clear: 0.045))
        let rain: Float = w == .rain ? 0.17 : w == .lightning ? 0.22 : w == .drizzle ? 0.06 : 0
        if rain > 0 { bed("rain", "TARMAC_RAIN_LOOP_2_A", "TARMAC_RAIN_LOOP_3_A", rain * (0.4 + 0.6 * low), w == .drizzle ? 0.35 : 0.8); bed("wash", "PLANTS_RAIN_LOOP_1_A", "PLANTS_RAIN_LOOP_2_A", rain * 0.6, 0.3) }
        let wind = (w == .windy ? 0.13 : w == .lightning ? 0.08 : 0.012) + min(0.09, high * 0.0006); let gust = wind * (0.65 + 0.35 * sin(Float(clock) * 0.55) * sin(Float(clock) * 0.23 + 1)); bed("wind", "NORMAL_LOOP_01", "NORMAL_LOOP_02", gust, 0.35)
        if let d = stage.toSea { let g = Ears.fall(d + high, 30, 420) * 0.16; bed("sea", "OCEAN_DISTANCE_L", "OCEAN_DISTANCE_R", g, 0.4) }
        bird -= dt; if bird < 0 { bird = Double.random(in: 1.2...5); if night < 0.4, rain < 0.1, high < 40 { let a = Float.random(in: 0...(2 * .pi)), r = Float.random(in: 9...26), sea = (stage.toSea ?? 999) < 120 && Bool.random(), kinds = sea ? ["SEAGULL_CALL_2", "SEAGULL_CLUCK_A"] : ["STARLING_CALL_A_1", "STARLING_CALL_A_2", "STARLING_CALL_B_1", "STARLING_CALL_B_2", "SPARROW_CHIRP1", "SPARROW_MID_3", "SPARROW_MID_4", "BLUEBIRD_CHIRP_01", "BLUEBIRD_CHIRP_03", "WREN_WARBLE", "WREN_TWEET", "PIGEON_COO_1", "PIGEON_COO_2"], one = any(kinds), p = eye + [cos(a) * r, sin(a) * r, 5]; for i in 0..<Int.random(in: 1...3) { play(one, 0.4, at: p, near: 7, reach: 70, speed: Double.random(in: 0.94...1.08), wait: Double(i) * 0.34) } } }
        if w == .lightning { thunder -= dt; if thunder < 0 { thunder = Double.random(in: 9...24); let near = Bool.random(), g = Float.random(in: 0.25...0.6), n = ["NEAR_STRIKE_1", "NEAR_STRIKE_2", "RUMBLE_NEAR", "DISTANT_STRIKE_1"][Int.random(in: near ? 0...2 : 2...3)]
            for (e, l) in [("_LEFT", true), ("_RIGHT", false)] { if let id = s.effect(n + e), let x = sound(id) { _ = mixer.start(x, .init(left: l ? g : g * 0.2, right: l ? g * 0.2 : g, clear: near ? 0.8 : 0.3)) } } } }
        if stage.alive { far -= dt; if far < 0 { far = Double.random(in: 14...40); let a = Float.random(in: 0...(2 * .pi)), p = eye + [cos(a) * 120, sin(a) * 120, 0]
            if Int.random(in: 0..<4) == 0 { play(s.effect("SIREN_1"), 0.9, at: p, near: 30, reach: 400, speed: 0.98, clear: 0.2) } else if Bool.random() { play(any(["AMBIENT_BRAKE_SQUEAL_1", "AMBIENT_BRAKE_SQUEAL_2"]), 0.4, at: p, near: 30, reach: 400, clear: 0.25) } else { honk(s.engine(["admiral", "taxi", "cavalcade", "bus"].randomElement()!).horn, p, 0.6, near: 30, reach: 400, clear: 0.2) } } }
    }
    /// A horn is a short loop, so a honk is that loop held for a moment.
    private func honk(_ id: String?, _ p: SIMD3<Float>, _ g: Float, near: Float = 9, reach: Float = 160, clear: Float = 1) {
        guard let id, let x = sound(id) else { return }; let long = Double.random(in: 0.25...0.8), n = Int(long * x.rate), l = x.left; guard l.count > 60 else { return }
        var out = [Float](repeating: 0, count: n); let edge = Int(x.rate * 0.012); for i in 0..<n { out[i] = l[i % l.count] * min(1, Float(min(i, n - 1 - i)) / Float(edge)) }; let s = Sound(rate: x.rate, left: out, right: out)
        for k in 0..<Int.random(in: 1...2) { let v = mixer.start(s, aim(g, p, near: near, reach: reach, clear: clear), from: -Double(k) * (long + 0.14)); if v > 0 { once.append(Once(voice: v, gain: g, at: p, who: nil, clear: clear, reach: reach, speed: 1)); alive.insert(v) } }
    }

    private func traffic(_ s: Shelf, _ dt: Float, _ playing: Bool) {
        struct Ride { let id: UUID, model: String, at: SIMD3<Float>, on: Bool, waited: Float }; var l: [Ride] = []
        if stage.alive { for c in stage.crowd.cars + stage.crowd.boats { l.append(Ride(id: c.uid, model: c.look.isGmod ? "" : c.look.model, at: c.at, on: true, waited: c.waited)) } }
        for t in stage.things where t.kind == .car { if let c = stage.crowd.sent[t.id] { spots[t.id] = c.at; l.append(Ride(id: t.id, model: t.isGmod ? "" : t.model, at: c.at, on: !c.done, waited: c.waited)) }
            else if let f = stage.film { let k = f.keys[t.id] ?? [], q = f.state(t, stage.reel.time); spots[t.id] = q.at; l.append(Ride(id: t.id, model: t.isGmod ? "" : t.model, at: q.at, on: playing && k.count > 1 && k.contains { simd_distance($0.place, k[0].place) > 1 }, waited: 0)) } else { spots[t.id] = t.at } }
        // Helicopters sound as the game has them: the rotor, the tail and the engine. Jets have no sound of their own, so theirs is the engine alone, deep and far.
        let flying = l.filter { r in stage.crowd.kind(r.model) == .heli }; l.removeAll { r in stage.crowd.kind(r.model) == .heli }
        for (id, at, jet) in flying.filter(\.on).map({ ($0.id, $0.at, false) }) + (stage.alive ? stage.crowd.air.map { ($0.uid, $0.at, $0.kind == .plane) } : []) + stage.crowd.sent.filter({ $0.value.kind == .plane && !$0.value.done }).map({ ($0.key, $0.value.at, true) }) {
            let d = simd_distance(at, eye); guard d < (jet ? 900 : 420) else { continue }; let k = id.uuidString
            if jet { hold(k + "j", s.effect("HELI_EXHAUST"), aim(0.8 * Self.city, at, near: 90, reach: 900, speed: 0.55)); continue }
            hold(k + "r", s.effect("HELI_ROTOR"), aim(0.8 * Self.city, at, near: 26, reach: 420)); if d < 150 { hold(k + "e", s.effect("HELI_EXHAUST"), aim(0.35 * Self.city, at, near: 14, reach: 150)); hold(k + "q", s.effect("HELI_REAR_ROTOR"), aim(0.3 * Self.city, at, near: 14, reach: 150)) } }
        let near = l.map { (simd_distance($0.at, eye), $0) }.filter { $0.0 < 95 }.sorted { $0.0 < $1.0 }.prefix(9), wet = stage.weather == .rain || stage.weather == .lightning
        for (d, r) in near {
            var m = motors[r.id] ?? Motor(at: r.at); let moved = simd_distance(m.at, r.at), v = moved > 6 ? m.speed : min(60, moved / dt); m.speed += (v - m.speed) * min(1, dt * 8); let away = d > 1 ? (simd_distance(r.at, eye) - simd_distance(m.at, eye)) / dt : 0; m.at = r.at; m.seen = tick
            // Where the engine is within its gear.
            let g: [Float] = [0, 5, 10, 16, 24, 34, 60], i = max(0, (g.lastIndex { $0 <= m.speed } ?? 0)), low = g[min(i, 5)], top = g[min(i + 1, 6)], want = m.speed < 0.4 ? 0.12 : (i == 0 ? 0.2 + 0.6 * m.speed / 5 : 0.42 + 0.42 * (m.speed - low) / (top - low)); m.rpm += (want - m.rpm) * min(1, dt * 5)
            let e = s.engine(r.model), bend = Double(max(0.88, min(1.12, 340 / (340 + max(-35, min(35, moved > 6 ? 0 : away)))))), move = min(1, m.speed / 2.2), up = max(0, min(1, (m.rpm - 0.45) / 0.35)), key = r.id.uuidString
            if r.on || m.speed > 0.3 { let base = 0.3 * Self.city
                hold(key + "i", e.idle, aim(base * (1 - move * 0.92), r.at, speed: bend * Double(0.95 + m.rpm * 0.3))); if move > 0.02 { hold(key + "a", e.low, aim(base * 0.95 * move * (1 - up * 0.75), r.at, speed: bend * Double(0.55 + m.rpm * 0.75))); hold(key + "b", e.high, aim(base * 0.7 * move * up, r.at, speed: bend * Double(0.35 + m.rpm * 0.65))) } }
            if m.speed > 1 { hold(key + "t", s.effect(wet ? "WET_ROAD_LOOP_A" : "DETAILED_TYRE_CLOSE"), aim(Self.city * (wet ? 0.36 : 0.2) * min(1, m.speed / 13), r.at, speed: bend * Double(0.75 + min(0.5, m.speed / 40)))) }
            if r.waited > 3.5, !m.honked { m.honked = true; if Int.random(in: 0..<3) > 0 { honk(e.horn, r.at + [0, 0, 1], 0.9) } } else if r.waited <= 0 { m.honked = false }
            motors[r.id] = m }
    }

    private static let shoes = ["LEATHER_CONCRETECLEAN_HEEL_0", "RUBBERHARD_CONCRETECLEAN_HEEL_0", "RUBBERSOFT_CONCRETECLEAN_HEEL_0"]
    private func people(_ s: Shelf, _ dt: Float, _ playing: Bool) {
        struct One { let id: UUID, look: Thing, at: SIMD3<Float>, act: String, mine: Bool }; var l: [One] = []
        if stage.alive { for w in stage.crowd.walkers { l.append(One(id: w.uid, look: w.look, at: w.at, act: w.upper ?? w.act, mine: false)) } }
        for t in stage.film != nil ? stage.things : stage.settledThings where t.kind == .person { let p = stage.film.map { $0.state(t, stage.reel.time).at } ?? t.at; spots[t.id] = p; l.append(One(id: t.id, look: t, at: p, act: t.act, mine: true)) }
        for o in l where o.at != .zero { if !o.mine { spots[o.id] = o.at } }
        if stage.walking { l.append(One(id: Self.me, look: Thing(kind: .person, model: "m_y_street_01", episode: "", x: 0, y: 0, z: 0), at: eye - [0, 0, 1.7], act: "walk", mine: true)) }
        var close: [One] = []
        for o in l { let d = simd_distance(o.at, eye); guard d < 24 else { continue }; if d < 15, o.id != Self.me { close.append(o) }
            var w = walks[o.id] ?? Walk(at: o.at); let v = SIMD2(o.at.x - w.at.x, o.at.y - w.at.y), g = simd_length(v); w.at = o.at; w.seen = tick; defer { walks[o.id] = w }; guard g < 0.9, g > 0 else { continue }; w.gone += g; let fast = g / dt > 2.3, stride: Float = fast ? 1.15 : 0.74; guard w.gone > stride else { continue }; w.gone -= stride; w.left.toggle()
            let n = joaat(o.look.model), heels = o.look.model.lowercased().hasPrefix("f_y") && n % 2 == 0, wet = stage.weather == .rain || stage.weather == .lightning, name = heels ? "HIGHHEELS_CONCRETECLEAN_HEEL_0\(Int.random(in: 1...3))" : Self.shoes[Int(n % 3)] + "\(Int.random(in: 1...3))"
            play(s.effect(name), (fast ? 0.8 : 0.5) * (o.id == Self.me ? 0.6 : 1), at: o.at, near: 3, reach: 24, speed: Double.random(in: 0.93...1.07), clear: wet ? 0.6 : 0.9) }
        // In a scene people only say what they are given to say.
        guard stage.film == nil else { return }; chat -= Double(dt); busy -= Double(dt); guard chat < 0 else { return }; chat = Double.random(in: 2.5...7)
        let free = close.filter { talking[$0.id].map { clock - $0 > 12 } ?? true }; guard let o = free.randomElement(), let v = s.voice(o.look.model), let all = s.voices[v] else { return }
        let phone = o.act.contains("phone") || o.act.contains("call"), kinds = phone ? ["mobile chat", "mobile uh huh", "two way phone chat", "mobile intro"] : simd_distance(o.at, eye) < 2.4 && stage.walking ? ["excuse me", "generic hi", "bump"] : ["generic hi", "conv gang state", "conv smoke state", "conv biz state", "cough", "generic yes", "generic no", "thanks"]
        guard let line = all.filter({ kinds.contains($0.title) && $0.length < 7 }).randomElement() else { return }; talking[o.id] = clock; if let s = sound(line.id) { speaking[o.id] = (line.id, clock, s.duration) }; play(line.id, 1.0, at: o.at + [0, 0, 1.6], who: o.id, near: 4, reach: 34)
    }
    private static let me = UUID()
    /// A sound chosen from the list, played on its own.
    private var trial: (id: String, voice: Int)?
    func hush() { if let t = trial { mixer.stop(t.voice) }; trial = nil }
    func test(_ s: Sound, _ id: String) { hush(); let v = mixer.start(s, .init(left: 0.8, right: 0.8), mono: false); if v > 0 { trial = (id, v); alive.insert(v) } }
}
