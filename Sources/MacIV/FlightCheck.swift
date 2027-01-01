import Foundation
import simd

extension CityCheck {
    /// `--flight <folder>`: helicopters that fly by themselves, along points and in the city's air, and the jets.
    @MainActor static func flight(_ out: String) async {
        guard let lib = game else { return }; try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true); let a = Assets(lib), s = SandboxStage(a, at: ([30, 480, 17], 0, -0.12), saves: false); var fails = 0
        func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { fails += 1 } }
        func ready() async { let t = Date(); var k = 0; repeat { _ = s.render(aspect: 1.6, dt: 0.001); try? await Task.sleep(for: .milliseconds(15)); k = s.settled && s.crowd.ready ? k + 1 : 0 } while k < 4 && -t.timeIntervalSinceNow < 30 }
        /// Gives models that have just come into view the time to load.
        func seen() async { for _ in 0..<60 { _ = s.render(aspect: 1.6, dt: 0); try? await Task.sleep(for: .milliseconds(10)) } }
        func shot(_ n: String) { if let f = s.render(aspect: 1.6, dt: 0), let i = picture(f, 1280, 800) { Snapshot.save(i, URL(fileURLWithPath: out + "/" + n + ".png")) } }
        func watch(_ at: SIMD3<Float>, _ yaw: Float, _ far: Float, _ up: Float) { let f = Crowd.heading(yaw), r = SIMD3<Float>(f.y, -f.x, 0), e = at + f * far * 0.6 + r * far + [0, 0, up], d = at + [0, 0, 1] - e; s.look(from: e, Crowd.yaw(d), atan2(d.z, simd_length(SIMD2(d.x, d.y)))) }
        let far = CommandLine.arguments.contains("--far"); s.hour = far ? 22 : 13; s.weather = .sunny; await ready(); let from = s.camera, all = SandboxStage.choices(lib, a); func pick(_ n: String, _ k: Thing.Kind = .car) -> Choice? { all[k]!.first { $0.model.lowercased() == n } }
        /// Lets it fly, and says how it went: the longest jump, how close it came to roofs, and how high it was.
        func fly(_ time: Double, _ id: UUID, until: (Crowd.Car) -> Bool = { _ in false }) -> (jump: Float, near: Float, top: Float, odd: Bool) {
            var was = s.crowd.sent[id]?.at, jump: Float = 0, near = Float.infinity, top = -Float.infinity, odd = false
            for i in 0..<Int(time * 30) { _ = s.compose(aspect: 1.6, dt: 1 / 30); guard let c = s.crowd.sent[id] else { odd = true; break }; if !c.at.x.isFinite || !c.yaw.isFinite || !c.pitch.isFinite { odd = true; break }
                if let w = was { jump = max(jump, simd_distance(w, c.at)) }; was = c.at; top = max(top, c.at.z); if i % 5 == 0, c.speed > 6, let g = s.ground, let z = g.below(c.at + [0, 0, 300], 600), abs(c.at.x - g.centre.x) < 160, abs(c.at.y - g.centre.y) < 160 { near = min(near, c.at.z - z) }; if until(c) { break } }
            return (jump, near, top, odd) }
        guard let p = s.surface(0.72, 0.62) else { check(false, "no street"); return }

        if !far {
        // Each helicopter by itself: it starts, rises over the roofs and keeps clear of them.
        for (n, m) in ["maverick", "annihilator", "polmav", "tourmav", "buzzard", "swift", "skylift"].enumerated() { guard let c = pick(m) else { check(false, "no \(m)"); continue }; s.things = []; s.look(from: from.eye, from.yaw, from.pitch); s.alive = false; s.add(c, at: p); let id = s.things[0].id
            if n < 6 { s.drive("park"); let t = s.things[0]; watch(t.at, t.turn, 9, 3); for _ in 0..<40 { _ = s.compose(aspect: 1.6, dt: 1 / 30); try? await Task.sleep(for: .milliseconds(4)) }; if n < 2 || n == 4 { shot(m + "_parked") }; s.drive("auto") }
            let r = fly(8, id); if n < 2 || n == 4, let c = s.crowd.sent[id] { watch(c.at, c.yaw, 11, 8); await seen(); shot(m + "_up"); s.look(from: from.eye, from.yaw, from.pitch) }; let q = fly(50, id)
            check(!r.odd && !q.odd && max(r.jump, q.jump) < 1.2 && q.near > 3 && q.top > p.z + 20, "\(m): up to \(Int(q.top - p.z)) m, never closer than \(String(format: "%.1f", q.near)) m to a roof, longest step \(String(format: "%.2f", max(r.jump, q.jump))) m") }

        // Along points, landing on the last one.
        s.things = []; s.look(from: from.eye, from.yaw, from.pitch); s.add(pick("maverick")!, at: p); let id = s.things[0].id; s.drive("path"); let ends = [p + [4, 60, 0], p + [0, 110, 0]].map { q in SIMD3(q.x, q.y, s.ground?.below(q + [0, 0, 30], 60) ?? q.z) }; s.edit { $0.route = ends.map { [$0.x, $0.y, $0.z] } }; s.finishPath()
        let r = fly(90, id, until: \.done), c = s.crowd.sent[id]; check(!r.odd && c?.done == true && c.map { simd_distance($0.at, ends[1]) < 5 } ?? false, "lands on its last point, \(c.map { String(format: "%.1f m off", simd_distance($0.at, ends[1])) } ?? "gone")"); if let c { for _ in 0..<150 { _ = s.compose(aspect: 1.6, dt: 1 / 30) }; print("     landed at", c.at, "ground", ends[1], "thing", s.settledThings.map(\.at)); watch(c.at, c.yaw, 10, 3); await seen(); shot("landed") }
        } else {
        // The jets take off and go round.
        for m in Crowd.jets { guard let c = pick(m, .object) else { check(false, "no \(m)"); continue }; s.things = []; s.look(from: from.eye, from.yaw, from.pitch); s.alive = false; s.add(c, at: p); let id = s.things[0].id; s.drive("auto"); _ = s.compose(aspect: 1.6, dt: 1 / 30); let t = fly(9, id); if let c = s.crowd.sent[id] { s.hour = 13; watch(c.at, c.yaw, m == "ec_jet" ? 16 : 55, 8); for _ in 0..<20 { _ = s.render(aspect: 1.6, dt: 0); try? await Task.sleep(for: .milliseconds(5)) }; shot(m); s.look(from: from.eye, from.yaw, from.pitch) }
            let q = fly(80, id); check(!t.odd && !q.odd && q.top > p.z + 100 && max(t.jump, q.jump) < 3, "\(m): up to \(Int(q.top - p.z)) m, longest step \(String(format: "%.1f", max(t.jump, q.jump))) m") }
        // What the city sends over by itself.
        s.things = []; s.look(from: from.eye, from.yaw, from.pitch); s.alive = true; s.hour = 13; var helis = 0, jets = 0, most = 0, bad = false, slow = 0.0; for i in 0..<9000 { let t = Date(); _ = s.compose(aspect: 1.6, dt: 1 / 30); slow += -t.timeIntervalSinceNow; let l = s.crowd.air; most = max(most, l.count); if l.contains(where: { $0.kind == .heli }) { helis += 1 }; if l.contains(where: { $0.kind == .plane }) { jets += 1 }; if l.contains(where: { !$0.at.x.isFinite }) { bad = true }
            if i == 1200, let c = l.first(where: { $0.kind == .heli }) { let e = c.at + [30, -30, 10]; let d = c.at - e; s.look(from: e, Crowd.yaw(d), atan2(d.z, simd_length(SIMD2(d.x, d.y)))); await seen(); shot("city_heli"); s.hour = 23; shot("city_heli_night"); s.hour = 13; s.look(from: from.eye, from.yaw, from.pitch) } }
        check(!bad && helis > 2000 && jets > 500 && most <= 3, "five minutes of city: a helicopter in the air \(helis / 90)% of the time, a jet \(jets / 90)%, at most \(most) at once, \(String(format: "%.1f", slow / 9)) ms a frame")
        }
        s.close(); print(fails == 0 ? "flight: all fine" : "flight: \(fails) wrong")
    }
}
