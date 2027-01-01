import Foundation
import simd

/// Helicopters and planes: those that cross the city by themselves, and those the player sends off.
extension Crowd {
    /// The game's own jets are only scenery there. Their noses point the other way from a car's.
    static let jets = ["cj_plane_1", "ec_jet"]
    static func isJet(_ m: String) -> Bool { jets.contains(m.lowercased()) }
    func flies(_ t: Thing) -> Bool { !t.isGmod && (Self.isJet(t.model) || t.kind == .car && kind(t.model) == .heli) }
    static let choppers = ["maverick", "maverick", "polmav", "tourmav", "annihilator"]

    /// The highest roof or ground around a place; nil where the city isn't loaded.
    private func roof(_ p: SIMD3<Float>, _ wide: Float) -> Float? {
        guard let g = stage.ground, max(abs(p.x - g.centre.x), abs(p.y - g.centre.y)) < Ground.reach - 4 - wide else { return nil }; var top = -Float.infinity
        for d in [SIMD2<Float>(0, 0), [wide, 0], [-wide, 0], [0, wide], [0, -wide]] { top = max(top, g.below([p.x + d.x, p.y + d.y, 600], 700) ?? 0) }; return max(0, top)
    }

    /// Sends off one of the player's own. Points on the ground are flown over; the last one is where a helicopter lands.
    func lift(_ t: Thing) -> Car {
        let jet = Self.isJet(t.model); var c = Car(look: t, at: t.at, yaw: t.turn + (jet ? .pi : 0), ways: []); c.kind = jet ? .plane : .heli; c.top = jet ? 62 : 21; c.home = t.at; c.i = 0
        if t.drive == "path" { c.ways = (t.route ?? []).filter { $0.count == 3 }.map { Roads.Way(at: [$0[0], $0[1], $0[2]]) }; if let l = c.ways.last { c.loop = jet || c.ways.count > 2 && simd_distance(l.at, t.at) < 25 } }
        if !jet { c.driver = newPerson() }; return c
    }

    func fly(_ c: inout Car, _ dt: Float) { if c.kind == .plane { jet(&c, dt) } else { chopper(&c, dt) } }

    private func chopper(_ c: inout Car, _ dt: Float) {
        let own = !c.ways.isEmpty || c.home != nil
        // The rotor needs a moment to get going, and to stop.
        c.stood = max(0, min(1, c.stood + (c.done ? -dt / 5 : dt / 3.5))); c.spin = (c.spin + dt * 34 * c.stood * c.stood).truncatingRemainder(dividingBy: 2 * .pi)
        if c.done { c.speed = 0; c.vel = .zero; c.pitch *= 1 - min(1, dt * 3); c.roll *= 1 - min(1, dt * 3); return }; if c.stood < 1 { return }
        var landing = false, to: SIMD3<Float>
        if c.i < c.ways.count { to = c.ways[c.i].at; let last = c.i == c.ways.count - 1 && !c.loop, far = simd_length(SIMD2(to.x - c.at.x, to.y - c.at.y)); if last { landing = far < 3 || c.push > 0 && far < 7; c.push = landing ? 1 : 0 } else if far < 14 { c.i += 1; if c.i == c.ways.count { c.i = 0 } } }
        else { if c.goal == nil || simd_length(SIMD2(c.goal!.x - c.at.x, c.goal!.y - c.at.y)) < 30 { let o = c.home ?? stage.camera.eye, a = Float.random(in: 0...(2 * .pi)), r = own ? Float.random(in: 60...230) : Float.random(in: 150...900); c.goal = [o.x + cos(a) * r, o.y + sin(a) * r, 0] }; to = c.goal! }
        // Over whatever is below it now and in the next seconds, with room to spare.
        let flat = SIMD2(to.x - c.at.x, to.y - c.at.y), far = simd_length(flat), way = far > 0.1 ? flat / far : .zero, here = roof(c.at, 5) ?? c.floor; c.floor = here; var need = here
        for k: Float in [18, 36, 58, 84] where k < far + 20 { need = max(need, roof(c.at + SIMD3(way.x, way.y, 0) * k, 7) ?? (own ? need : 130)) }
        let height = landing ? to.z : max(own ? 32 : 75, need + 24), up = height - c.at.z, clear = landing ? 0 : max(0, min(1, (c.at.z - need - 6) / 12)), pace = min(c.top, far * 0.35) * clear
        var want = SIMD3(way.x * pace, way.y * pace, max(landing ? -2.4 : -5, min(8, up * 0.6))); if landing { let gap = c.at.z - to.z; want = [flat.x * 0.9, flat.y * 0.9, gap < 4 ? -max(0.5, gap * 0.6) : -2.4]; if gap < 0.06 { c.at.z = to.z; c.done = true; c.push = 0; return } }
        var push = want - c.vel; let most: Float = 4.2; if simd_length(push) > most * dt { push = simd_normalize(push) * most * dt }; c.vel += push; let force = push / max(dt, 1e-4); c.at += c.vel * dt
        // Nose first, down while it speeds up, and into its turns.
        let level = SIMD2(c.vel.x, c.vel.y); c.speed = simd_length(level); if c.speed > 2.5 { var b = Self.yaw([level.x, level.y, 0]) - c.yaw; b -= (b / (2 * .pi)).rounded() * 2 * .pi; c.steer += (max(-0.75, min(0.75, b * 1.3)) - c.steer) * min(1, dt * 2) } else { c.steer *= 1 - min(1, dt * 2) }; c.yaw += c.steer * dt
        let f = Self.heading(c.yaw), r = SIMD3<Float>(f.y, -f.x, 0); let nose = -(c.speed * 0.0065 + simd_dot(force, f) * 0.045), bank = simd_dot(force, r) * 0.05 - c.steer * c.speed * 0.014; c.pitch += (max(-0.36, min(0.3, nose)) - c.pitch) * min(1, dt * 2.2); c.roll += (max(-0.42, min(0.42, bank)) - c.roll) * min(1, dt * 2.2)
    }

    private func jet(_ c: inout Car, _ dt: Float) {
        // A take-off first, then round and round, or from point to point.
        let start = c.home, down = start.map { c.at.z < $0.z + 1 } ?? false; c.speed = min(c.top, c.speed + 7 * dt); if down, c.speed < 46 { c.at += Self.heading(c.yaw) * c.speed * dt; return }
        var want: Float = 0, height = max(170, (start?.z ?? 0) + 150)
        if start == nil { height = c.floor } else if !c.ways.isEmpty { let to = c.ways[c.i % c.ways.count].at; height = max(110, to.z + 90); if simd_length(SIMD2(to.x - c.at.x, to.y - c.at.y)) < 190 { c.i = (c.i + 1) % c.ways.count }; want = Self.yaw([to.x - c.at.x, to.y - c.at.y, 0]) - c.yaw }
        else if let s = start { let d = SIMD2(s.x - c.at.x, s.y - c.at.y), l = simd_length(d), out = max(-1, min(1, (l - 520) / 260)); want = Self.yaw([d.x, d.y, 0]) - .pi / 2 * (1 - out) - c.yaw; if l < 60 { want = 0 } }
        want -= (want / (2 * .pi)).rounded() * 2 * .pi; let high = start == nil || c.at.z > (start?.z ?? 0) + 35; c.steer += ((high ? max(-0.17, min(0.17, want * 0.5)) : 0) - c.steer) * min(1, dt * 0.9); c.yaw += c.steer * dt; c.roll += (-c.steer * 3.1 - c.roll) * min(1, dt * 1.4)
        c.pitch += (max(-0.1, min(0.2, (height - c.at.z) * 0.008)) - c.pitch) * min(1, dt * 0.8); c.at += (Self.heading(c.yaw) * cos(c.pitch) + [0, 0, sin(c.pitch)]) * c.speed * dt
    }

    /// Now and then a helicopter over the city, and a jet high above it.
    func sky(_ dt: Float) {
        let eye = stage.camera.eye; for i in air.indices { fly(&air[i], dt) }; air.removeAll { simd_length(SIMD2($0.at.x - eye.x, $0.at.y - eye.y)) > ($0.kind == .plane ? 2300 : 1300) }
        nextAir -= dt; guard nextAir < 0 else { return }; nextAir = Float.random(in: 14...40); let a = Float.random(in: 0...(2 * .pi)), jets = air.filter { $0.kind == .plane }.count, side = SIMD3<Float>(cos(a), sin(a), 0)
        if jets == 0, Bool.random() {
            let from = eye + side * 1900 + SIMD3(-side.y, side.x, 0) * Float.random(in: -500...500), t = Thing(kind: .object, model: Self.jets[Int.random(in: 0..<4) == 0 ? 1 : 0], episode: "", x: 0, y: 0, z: 0); var c = Car(look: t, at: [from.x, from.y, 0], yaw: Self.yaw(-side) + .random(in: -0.15...0.15), ways: []); c.kind = .plane; c.top = 78; c.speed = 78; c.floor = .random(in: 330...520); c.at.z = c.floor; air.append(c)
        } else if air.count - jets < 2 {
            let t = Thing(kind: .car, model: Self.choppers.randomElement()!, episode: "", x: 0, y: 0, z: 0), from = eye + side * 760; var c = Car(look: t, at: [from.x, from.y, 150], yaw: Self.yaw(-side), ways: []); c.kind = .heli; c.top = .random(in: 24...34); c.stood = 1; c.vel = -side * c.top; c.floor = 100; c.i = 0; c.driver = newPerson(); c.goal = eye + SIMD3(.random(in: -160...160), .random(in: -160...160), 0); air.append(c) }
    }

    /// The still blades of a parked helicopter, or the turning ones of a flying one.
    static func rotors(_ g: GPUModel, _ c: Car?) -> (pose: [simd_float4x4]?, hidden: Set<Int>) {
        guard let s = g.skeleton else { return (nil, []) }; var p = s.bind, gone = Set<Int>(); let fast = (c?.stood ?? 0) > 0.55, turn = c?.spin ?? 0
        for (i, b) in s.bones.enumerated() where i < p.count { let n = b.name.lowercased(); guard n.hasPrefix("static_rotor") || n.hasPrefix("moving_rotor") else { continue }
            if !fast, n.hasPrefix("moving") { gone.insert(i); continue }; let m = s.bind[i], at = SIMD3<Float>(m.columns.3.x, m.columns.3.y, m.columns.3.z), rear = n.hasSuffix("2"); p[i] = trs(at, simd_quatf(angle: rear ? turn * 1.7 : turn, axis: rear ? [1, 0, 0] : [0, 0, 1])) * trs(-at, noRotation) * m }
        return (p, gone)
    }
    func airItems() -> [SceneItem] {
        air.compactMap { c in let d = simd_distance(c.at, stage.camera.eye); guard let (g, foot) = stage.model(c.look, far: d > 160), !g.meshes.isEmpty else { return nil }; if c.kind == .plane { return SceneItem(model: g, world: Self.place(c, foot), pose: nil, isWorld: true) }; let r = Self.rotors(g, c); return SceneItem(model: g, world: Self.place(c, foot), pose: r.pose, hidden: r.hidden) }
        + air.filter { $0.kind == .heli && simd_distance($0.at, stage.camera.eye) < 70 }.compactMap { c in guard let d = c.driver, let (g, foot) = stage.model(c.look) else { return nil }; return seat(d, g, Self.place(c, foot), c) }
    }
    /// Red, green and white lights that aircraft carry; the white one flashes.
    func airLights() -> [CityLightU] {
        var out: [CityLightU] = []; for c in air + sent.values.filter({ $0.kind == .heli && $0.stood > 0 || $0.kind == .plane }) { guard simd_distance(c.at, stage.camera.eye) < 1500, let (g, _) = stage.model(c.look, far: true) else { continue }
            let f = Self.heading(c.yaw), r = SIMD3<Float>(f.y, -f.x, 0), wide = max(1.2, g.size.x / 2) * (c.kind == .plane ? 0.95 : 0.5), long = g.size.y / 2, up = SIMD3<Float>(0, 0, c.kind == .plane ? 0 : 1.4), big: Float = c.kind == .plane ? 2.2 : 0.7
            let flash = (time + Float(c.uid.uuid.0) * 0.1).truncatingRemainder(dividingBy: 1.1) < 0.09
            func lamp(_ p: SIMD3<Float>, _ k: SIMD3<Float>, _ s: Float) { out.append(CityLightU(at: .init(c.at + up + p, 0.5), color: .init(k, s), aim: .init(0, 0, 0, 2))) }
            lamp(-r * wide, [9, 0.5, 0.3], big * 0.6); lamp(r * wide, [0.4, 8, 1.4], big * 0.6); if flash { lamp(-f * long * 0.9, [14, 14, 14], big * 1.3); lamp([0, 0, -0.8], [12, 0.6, 0.4], big) } }
        return out
    }
}
