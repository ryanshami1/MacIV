import Foundation
import simd

extension CityCheck {
    /// `--rides <folder>`: motorbikes, boats and trains, the televisions in the rooms, and what people wear on their wrists.
    @MainActor static func rides(_ out: String) async {
        guard let lib = game else { return }; let a = Assets(lib), s = SandboxStage(a, at: ([30, 480, 17], 0, -0.12), saves: false); var fails = 0
        func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { fails += 1 } }
        func ready() async { let t = Date(); var k = 0; repeat { _ = s.render(aspect: 1.6, dt: 0.001); try? await Task.sleep(for: .milliseconds(15)); k = s.settled && s.crowd.ready ? k + 1 : 0 } while k < 4 && -t.timeIntervalSinceNow < 30 }
        func run(_ t: Double) async { for i in 0..<Int(t * 30) { _ = s.render(aspect: 1.6, dt: 1.0 / 30); if i % 10 == 0 { try? await Task.sleep(for: .milliseconds(3)) } } }
        func shot(_ n: String) { if let f = s.render(aspect: 1.6, dt: 0), let i = picture(f, 1280, 800) { Snapshot.save(i, URL(fileURLWithPath: out + "/" + n + ".png")) } }
        /// Looks at something from its side and a little ahead.
        func watch(_ at: SIMD3<Float>, _ yaw: Float, _ far: Float, _ up: Float, _ side: Float = 1) { let f = Crowd.heading(yaw), r = SIMD3<Float>(f.y, -f.x, 0), e = at + f * far * 0.55 + r * far * side + [0, 0, up], d = at + [0, 0, up * 0.35] - e; s.look(from: e, Crowd.yaw(d), atan2(d.z, simd_length(SIMD2(d.x, d.y)))) }
        await ready(); let all = SandboxStage.choices(lib, a)[.car]!; func pick(_ n: String) -> Choice { all.first { $0.model == n }! }

        // The lines on their own: ten minutes of trains.
        let r = s.crowd.rails!; var t = r.timetable(), stops = 0, close = Float.infinity, odd = 0, was = t; print("rails:", r.tracks.map { String(format: "%@ %.0f m, %d stations", $0.name, $0.length, $0.stops.count) }.joined(separator: "; "), "| trains", t.count)
        for k in 0..<18000 { r.step(&t, 1.0 / 30); for i in t.indices { if t[i].wait > 0, was[i].wait <= 0 { stops += 1 }; if !t[i].s.isFinite || simd_distance(r.tracks[t[i].track].at(t[i].s), r.tracks[was[i].track].at(was[i].s)) > 1.2 { odd += 1 }; if k % 60 == 0, r.tracks[t[i].track].loop { for j in t.indices where j > i && t[j].track == t[i].track { let q = r.tracks[t[i].track], g = q.wrap(t[j].s - t[i].s); close = min(close, min(g, q.length - g)) } } }; was = t }
        check(r.tracks.count == 6 && stops > 60 && odd == 0 && close > 72, "ten minutes of trains: \(stops) stops, never closer than \(Int(close)) m, \(odd) jumps")

        // Motorbikes, sent off and in the traffic.
        let from = s.camera; guard let l = s.crowd.roads!.lane([30, 480, 14], within: 90) else { check(false, "no street"); return }; let road = s.crowd.roads!, p = road.nodes[road.links[l.link].from].at
        for (n, m) in ["pcj", "faggio", "zombieb", "sanchez"].enumerated() { s.clear(); s.add(pick(m), at: p + road.along(l.link) * (l.along + Float(n)) + [0, 0, 0.1]); await run(0.2); await ready(); var lean: Float = 0, fast: Float = 0; for k in 0..<60 where k < 12 || m == "pcj" && lean < 0.12 { await run(0.5); if let c = s.crowd.sent.values.first { lean = max(lean, abs(c.roll)); fast = max(fast, c.speed) } }
            guard let c = s.crowd.sent.values.first else { check(false, "\(m) didn't go: \(s.note ?? "")"); continue }; check(c.kind == .bike && fast > 4 && (m != "pcj" || lean > 0.1) && c.driver != nil, String(format: "%@ rides, up to %.0f m/s, leaning up to %.0f°", m, fast, lean * 57.3)); watch(c.at, c.yaw, 3.2, 1.3); await ready(); if let c = s.crowd.sent.values.first { watch(c.at, c.yaw, 3.2, 1.3) }; shot("bike_\(m)") }
        s.clear(); s.look(from: from.eye, from.yaw, from.pitch); await ready(); await run(20); let bikes = s.crowd.cars.filter { $0.kind == .bike }.count; print("in traffic:", s.crowd.cars.count, "cars,", bikes, "of them motorbikes")

        // Boats: by themselves, and one that was put down.
        let w = s.crowd.water!; print("water:", w.links.count, "ways"); s.look(from: [760, -760, 12], 0.5, -0.1); await ready(); await run(25); let b = s.crowd.boats; check(b.count > 1, "\(b.count) boats around: " + b.map(\.look.model).joined(separator: ", "))
        check(b.allSatisfy { x in s.water(x.at) != nil && abs(x.at.z - (s.water(x.at) ?? 0)) < 0.2 && x.speed > 1 }, "all of them on the water and under way")
        for (k, c) in b.prefix(2).enumerated() { watch(c.at, c.yaw, max(9, (s.model(c.look)?.0.size.y ?? 9) * 1.1), 4); await ready(); if let c = s.crowd.boats.first(where: { $0.uid == c.uid }) { watch(c.at, c.yaw, max(9, (s.model(c.look)?.0.size.y ?? 9) * 1.1), 4) }; shot("boat_\(k)") }
        if let n = w.near([760, -760, 0], 600).first(where: { w.nodes[$0].count > 0 }) { let q = w.nodes[n].at; s.look(from: q + [0, -20, 8], 0, -0.3); await ready(); s.add(pick("jetmax"), at: [q.x, q.y, 0]); await run(8); let c = s.crowd.sent.values.first; check((c?.speed ?? 0) > 3, String(format: "a boat that was put down sails off, %.0f m/s", c?.speed ?? 0)); if let c { watch(c.at, c.yaw, 9, 3); shot("boat_mine") }; s.clear() }

        // Trains in the city.
        for (i, k) in r.tracks.enumerated() where i == 0 || i == 2 || i == 4 { func up() -> Int? { s.crowd.trains.indices.first { s.crowd.trains[$0].track == i && (!k.loop || k.at(s.crowd.trains[$0].s).z > 14) } }; for _ in 0..<20 where up() == nil { await run(4) }; guard let n = up() else { check(false, "\(k.name): no train above the ground"); continue }
            func see() { let q = k.car(s.crowd.trains[n].s); watch(q.at, q.yaw, 17, k.loop ? 6 : -2) }; see(); await ready(); see(); shot("train_\(k.name)"); check(s.crowd.items().contains { $0.model.name == (k.loop ? "subway_hi" : "cablecar") }, "\(k.name): the train is there") }
        let k = r.tracks[0], mid = k.at(k.stops.first.map { $0 + 200 } ?? 100); s.look(from: mid + [0, -15, 8], 0, -0.3); await ready(); s.add(pick("subway_hi"), at: mid - [0, 0, 3]); await run(6); check((s.crowd.sent.values.first?.speed ?? 0) > 3, "a train that was put down runs on its rails"); s.clear()

        // Televisions in the rooms.
        s.alive = false; let world = a.world(.iv), sets = ["cj_tv_2", "cj_tv_9", "gb_tv04", "gb_tv07"], items = world.inside(Set(sets)); print("televisions in the rooms:", Dictionary(items.map { ($0.0, 1) }, uniquingKeysWith: +)); for n in sets { print(" ", n, world.object(n).map { a.mapModel($0).meshes.map { $0.screen } } as Any) }
        check(sets.allSatisfy { n in world.object(n).map { a.mapModel($0).meshes.contains { $0.screen } } ?? false }, "every set has a picture to show"); for _ in 0..<3 { Telly.shared.step() }; check(Telly.shared.film && Telly.shared.shown > 2, "the picture comes from the game's own films")
        for n in sets { guard let i = items.first(where: { $0.0 == n }) else { print("no", n, "stands anywhere"); continue }; let m = i.1, c = SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z), y = SIMD3(m.columns.1.x, m.columns.1.y, 0); let e = c - y * 1.7 + [0, 0, 0.75], d = c + [0, 0, 0.35] - e; s.look(from: e, Crowd.yaw(d), atan2(d.z, 1.7)); await ready(); shot("tv_\(n)") }

        // Watches: at the end of the forearm.
        let g = a.model("cs_mallorie_j", .iv, worn: [(6, 0)]), plain = a.model("cs_mallorie_j", .iv), sk = g.skeleton!, arm = sk.bones.firstIndex { $0.name.lowercased().hasSuffix("l_forearm") }!; let band = g.meshes.filter { !$0.skinned && $0.bone == arm }; check(g.meshes.count > plain.meshes.count && !band.isEmpty, "Mallorie wears her bracelet on the left wrist")
        if let m = band.first { let v = m.vb.contents().assumingMemoryBound(to: Vertex.self); var mid = SIMD3<Float>(); for i in 0..<m.vertexCount { mid += [v[i].px, v[i].py, v[i].pz] }; mid /= Float(m.vertexCount); let q = sk.bind[arm] * SIMD4(mid, 1), h = sk.bind[sk.bones.firstIndex { $0.name.lowercased().hasSuffix("l_hand") }!].columns.3; check(simd_distance(SIMD3(q.x, q.y, q.z), SIMD3(h.x, h.y, h.z)) < 0.06, String(format: "it sits %.0f mm from the hand", 1000 * simd_distance(SIMD3(q.x, q.y, q.z), SIMD3(h.x, h.y, h.z)))) }
        print(fails == 0 ? "all fine" : "\(fails) failed")
    }
}
