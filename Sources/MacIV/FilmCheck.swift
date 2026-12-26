import AVFoundation
import Foundation
import simd

extension CityCheck {
    /// `--film <folder>`: makes a small scene the way a player would and checks what comes out, then car paths, posing and the map.
    @MainActor static func film(_ out: String) async {
        guard let lib = game else { return }; let a = Assets(lib), s = SandboxStage(a, at: ([30, 480, 17], 0, -0.12), saves: false), dir = URL(fileURLWithPath: out); var fails = 0
        func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { fails += 1 } }
        func ready() async { let t = Date(); var k = 0; repeat { _ = s.render(aspect: 1.6, dt: 0.001); try? await Task.sleep(for: .milliseconds(15)); k = s.settled && s.crowd.ready ? k + 1 : 0 } while k < 4 && -t.timeIntervalSinceNow < 30 }
        func shot(_ n: String) { if let f = s.render(aspect: 1.6, dt: 0), let i = picture(f, 1280, 800) { Snapshot.write(i, dir.appendingPathComponent(n + ".png")) } }
        let folder = dir.appendingPathComponent("Scenes-" + UUID().uuidString); s.filmFolder = folder; await ready(); guard let r = s.crowd.roads else { check(false, "roads"); return }
        func street(_ p: SIMD3<Float>) -> (at: SIMD3<Float>, dir: SIMD3<Float>, link: Int) { let l = r.lane(p, within: 60)!, d = r.along(l.link); return (r.nodes[r.links[l.link].from].at + d * l.along + Roads.right(d) * r.side(l.link, l.lane), d, l.link) }
        func ground(_ p: SIMD3<Float>) -> SIMD3<Float> { .init(p.x, p.y, s.ground?.below(p + [0, 0, 2], 6) ?? p.z) }
        func choice(_ m: String, _ k: Thing.Kind, _ e: String = "") -> Choice { Choice(id: m, title: m, detail: "", model: m, episode: e, kind: k) }
        let q = street([30, 480, 14]), side = Roads.right(q.dir); s.look(from: q.at - q.dir * 11 + side * 2 + [0, 0, 3], Crowd.yaw(q.dir), -0.14); await ready(); s.alive = false

        // Cars: by themselves, and along a path.
        s.add(choice("admiral", .car), at: ground(q.at)); let car = s.chosen!; check(s.crowd.sent[car] != nil, "a new car drives off by itself"); for _ in 0..<200 { _ = s.render(aspect: 1.6, dt: 1.0 / 30) }; let gone = simd_distance(s.crowd.sent[car]!.at, q.at); check(gone > 10, "it got \(gone) m away in 7 s")
        s.drive("park"); let still = s.settledThings[0].at; for _ in 0..<30 { _ = s.render(aspect: 1.6, dt: 1.0 / 30) }; check(s.crowd.sent[car] == nil && s.settledThings[0].at == still, "parked cars stay")
        s.drive("auto"); for _ in 0..<60 { _ = s.render(aspect: 1.6, dt: 1.0 / 30) }; s.drive("path"); check(s.drawing && simd_distance(s.things[0].at, ground(q.at)) < 0.01, "drawing a path from where the car was put"); s.look(from: q.at - q.dir * 4 + [0, 0, 9], Crowd.yaw(q.dir), -0.55); await ready()
        s.click(0.5, 0.55); s.click(0.55, 0.42); s.click(0.5, 0.3); let points = s.things[0].route ?? []; check(points.count == 3, "three clicks, \(points.count) points"); s.finishPath(); check(s.crowd.sent[car] != nil, "it sets off"); if let e = points.last { for _ in 0..<700 { _ = s.render(aspect: 1.6, dt: 1.0 / 30) }; let d = simd_distance(s.settledThings[0].at, .init(e[0], e[1], e[2])); check(d < 4, "it stops \(d) m from the end of its path") }
        var found = 0, tried = 0, stray = 0, points2 = 0, why: [String: Int] = [:]
        for far in r.near(q.at, 700).filter({ simd_distance(r.nodes[$0].at, q.at) > 200 && r.out($0).contains { r.links[$0].out > 0 } }).enumerated().filter({ $0.offset % 12 == 0 }).map(\.element) { tried += 1; let p = r.nodes[far].at, d = simd_distance(p, q.at); guard let x = r.lane(q.at, facing: q.dir, within: 7) else { why["start", default: 0] += 1; continue }; let y = r.lanes(p, within: 9); if y.isEmpty { why["end", default: 0] += 1; continue }; guard let w = r.route(x, y) else { why["no way", default: 0] += 1; continue }
            var sum: Float = 0; for i in 1..<max(2, w.count) { sum += simd_distance(w[i - 1].at, w[i].at) }; if sum > d * 3 + 60 { why["long", default: 0] += 1; continue }; found += 1; points2 += w.count; stray += w.filter { r.lane($0.at, within: 4) == nil }.count }
        check(found > tried * 9 / 10 && stray < points2 / 20, "far points reached by road: \(found) of \(tried), \(why), \(stray) of \(points2) points off a lane")
        s.remove(); check(s.things.isEmpty, "removed")

        // Posing.
        for (m, e) in [("m_y_street_01", ""), ("models/player/kleiner.mdl", Thing.gmod)] {
            s.add(choice(m, .person, e), at: ground(q.at)); s.look(from: q.at - q.dir * 3 + [0, 0, 1.4], Crowd.yaw(q.dir), -0.12); s.posing = true; await ready(); let d = s.dots(); check(d.count == SandboxStage.joints.count, "\(m): \(d.count) joints"); shot("pose_\(e.isEmpty ? "iv" : "gmod")_0")
            for (n, by) in [("hand R", SIMD3<Float>(0.25, -0.1, 0.45)), ("hand L", [-0.2, -0.1, 0.5]), ("foot L", [-0.1, -0.25, 0.3]), ("elbow L", [-0.1, 0, 0.15]), ("head", [0.08, 0, -0.02])] { guard let (j, p) = s.dots().first(where: { $0.0.name == n }) else { check(false, "no \(n)"); continue }; let aim = p + Roads.right(q.dir) * by.x + q.dir * by.y + [0, 0, by.z]; s.pull(j, to: aim); _ = s.render(aspect: 1.6, dt: 0); let now = s.dots().first { $0.0.name == n }!.1; if j.reach != nil { check(simd_distance(now, aim) < 0.05, "\(n) reaches its place, off by \(simd_distance(now, aim))") } else { let c = s.body!.world(s.body!.at(j.turns)!), best = abs(simd_distance(aim, c) - simd_distance(p, c)); check(simd_distance(now, aim) < best + 0.03, "\(n) follows as far as it can: \(simd_distance(now, aim)) of \(best)") } }
            shot("pose_\(e.isEmpty ? "iv" : "gmod")_1"); s.joint = SandboxStage.joints.first { $0.name == "hand R" }; let before = s.picked?.limbs; s.scroll(30); check(s.picked?.limbs != before, "scrolling twists"); s.undoLast(); s.posing = false; s.resetPose(); check(s.picked?.limbs == nil, "pose cleared"); s.remove()
        }

        // A scene.
        let start = ground(q.at + side * 1.5); s.add(choice("m_y_street_01", .person), at: start); let man = s.chosen!; s.add(choice("models/player/kleiner.mdl", .person, Thing.gmod), at: ground(q.at + q.dir * 9 - side * 1.5)); let doc = s.chosen!; s.add(choice("taxi", .car), at: ground(q.at + q.dir * 2 - side * 5)); let taxi = s.chosen!
        let outside = s.settledThings; s.open(nil); check(s.film != nil && s.things.count == 3 && s.crowd.sent.isEmpty, "scene opened with 3 in it"); await ready()
        func to(_ id: UUID, _ t: Double, _ p: SIMD3<Float>, _ act: String? = nil) { s.seek(t); s.chosen = id; s.edit { $0.at = p; if let act { $0.act = act } } }
        let end = ground(q.at + q.dir * 7.5 + side * 0.4); to(man, 4, end, "phone"); check(s.film!.keys[man]?.count == 2, "moving him made a first and a second key"); to(man, 6, end + q.dir * 0, "models" == "" ? nil : "cheer"); to(taxi, 1, s.things[2].at); to(taxi, 5, ground(q.at + q.dir * 22 - side * 5)); s.seek(5); s.chosen = doc; s.edit { $0.act = "dance" }
        s.look(from: q.at - q.dir * 6 + side * 3 + [0, 0, 1.8], Crowd.yaw(q.dir), -0.05); s.seek(0); s.shoot(); s.look(from: q.at + q.dir * 12 + side * 2 + [0, 0, 1.7], Crowd.yaw(-q.dir), -0.03); s.seek(3); s.through = false; s.look(from: q.at + q.dir * 12 + side * 2 + [0, 0, 1.7], Crowd.yaw(-q.dir), -0.03); s.shoot(); s.seek(6); s.through = false; s.look(from: q.at + q.dir * 11 - side * 3 + [0, 0, 2.2], Crowd.yaw(-q.dir) - 0.4, -0.08); s.shoot(); let last = s.mark; s.filmEdit { f in if let i = f.shots.firstIndex(where: { $0.id == last }) { f.shots[i].glide = true } }
        s.seek(1); s.say(); if let m = s.mark { s.word(m, "Is this thing on?") }; check(s.film!.shots.count == 3 && s.film!.lines.count == 1, "3 shots, 1 line"); s.filmEdit { $0.length = 8 }
        var jump: Float = 0, spin: Float = 0, was: Film.State?; for i in 0...240 { let st = s.film!.state(s.things[0], Double(i) / 30); if let w = was { jump = max(jump, simd_distance(st.at, w.at)); var d = st.turn - w.turn; d -= (d / (2 * .pi)).rounded() * 2 * .pi; spin = max(spin, abs(d)) }; was = st }; check(jump < 0.15 && spin < 0.6, "he never jumps (\(jump) m) or snaps round (\(spin)) between frames")
        let mid = s.film!.state(s.things[0], 2); check(mid.now.legs == "walk" && mid.moving, "he walks there by himself: \(mid.now.legs) at \(simd_distance(start, end) / 4) m/s"); let taxiMid = s.film!.state(s.things[2], 3); check(cos(taxiMid.turn - Crowd.yaw(q.dir)) > 0.98, "the taxi faces the way it drives")
        for t in [0.5, 2, 3.5, 5, 7] { s.seek(t); await ready(); shot(String(format: "film_%.1f", t)) }
        s.seek(0); s.play(); check(s.reel.playing, "playing"); for _ in 0..<300 { _ = s.render(aspect: 1.6, dt: 1.0 / 30) }; check(!s.reel.playing && s.reel.time == 8, "stops at the end"); let count = s.film!.keys[man]!.count; s.seek(2); s.chosen = man; s.keyHere(); check(s.film!.keys[man]!.count == count + 1, "key added"); s.undoLast(); check(s.film!.keys[man]!.count == count, "undo takes the key back")
        s.savesFilms = true; s.saveFilm(); s.savesFilms = false; let saved = Film.saved(folder); check(saved.count == 1 && saved[0].keys == s.film!.keys && saved[0].shots == s.film!.shots, "saved and read back")
        do { let u = dir.appendingPathComponent("scene.mp4"); s.filmEdit { f in f.length = 6 }; let t = Date(); try await s.export(to: u, width: 1280, height: 720); let v = AVURLAsset(url: u), d = try await v.load(.duration).seconds, z = try await v.loadTracks(withMediaType: .video).first?.load(.naturalSize); check(abs(d - 6) < 0.1 && z?.width == 1280, "video of \(d) s, made in \(-t.timeIntervalSinceNow) s"); let g = AVAssetImageGenerator(asset: v); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero; for x in [1.5, 4.5] { Snapshot.write(try await g.image(at: CMTime(seconds: x, preferredTimescale: 600)).image, dir.appendingPathComponent("video_\(x).png")) } } catch { check(false, "export: \(error)") }
        s.closeFilm(); check(s.film == nil && s.things == outside, "the sandbox is as it was"); s.open(saved[0]); check(s.things.count == 3 && s.film?.title == saved[0].title, "opened again"); s.closeFilm()

        let t = Date(), m = Moves.all(lib); check(m.count > 3000, "\(m.count) animations listed in \(-t.timeIntervalSinceNow) s"); s.radar.readAll(); for _ in 0..<300 where s.radar.whole == nil { try? await Task.sleep(for: .milliseconds(20)) }; if let w = s.radar.whole { Snapshot.write(w, dir.appendingPathComponent("map.png")) }; check(s.radar.whole != nil, "map read")
        print(fails == 0 ? "all fine" : "\(fails) failed")
    }
}
