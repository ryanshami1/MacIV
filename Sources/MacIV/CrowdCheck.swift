import Foundation
import QuartzCore
import simd

extension CityCheck {
    /// `--crowd <folder>`: a minute of traffic and people in a few neighbourhoods: collisions, jams, red lights, feet on the pavement, and time spent.
    @MainActor static func crowd(_ out: String) async {
        guard let lib = game else { return }; let a = Assets(lib), s = SandboxStage(a, at: ([30, 480, 17], 0, -0.12), saves: false); var fails = 0
        func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { fails += 1 } }
        func ready() async { let t = Date(); var k = 0; repeat { _ = s.render(aspect: 1.6, dt: 0.001); try? await Task.sleep(for: .milliseconds(20)); k = s.settled && s.crowd.ready ? k + 1 : 0 } while k < 5 && -t.timeIntervalSinceNow < 30 }
        func shot(_ n: String) { if let f = s.render(aspect: 1.6, dt: 0), let i = picture(f, 1440, 900) { Snapshot.save(i, URL(fileURLWithPath: out + "/" + n + ".png")) } }
        let t0 = CACurrentMediaTime(); await ready(); if let r = s.crowd.roads { print("roads", r.nodes.count, "points", r.links.count, "links", r.links.filter(\.stops).count, "guarded by lights,", a.world(.iv).parking.count, "parking spaces", String(format: "%.1f s", CACurrentMediaTime() - t0)) }
        let places: [(String, String, Double)] = [("hatton", "Hatton Gardens", 17.4), ("star", "Star Junction", 13), ("hove", "Hove Beach", 9), ("night", "Lower Easton", 22.5)]
        for (n, zone, hour) in places { guard let q = s.spots.first(where: { $0.title == zone }) else { print("no", zone); continue }; var eye = SIMD3<Float>(q.x, q.y, 30); if let r = s.crowd.roads { eye.z = r.near(eye, 90).map { r.nodes[$0] }.filter { $0.count > 1 }.min { simd_distance($0.at, eye) < simd_distance($1.at, eye) }?.at.z ?? 20 }
            s.look(from: eye + [0, 0, 8], 0, 0); s.crowd.empty(); s.hour = hour; await ready()
            if let r = s.crowd.roads, let l = r.lane(eye, within: 60) { let k = r.links[l.link], d = r.along(l.link), p = r.nodes[k.from].at + d * (l.along - 8) + Roads.right(d) * (r.side(l.link, k.out - 1) + 3.2); s.look(from: [p.x, p.y, p.z + 3.4], Crowd.yaw(d) + 0.18, -0.12); await ready() }
            let first = CACurrentMediaTime(); _ = s.render(aspect: 1.6, dt: 1 / 60.0); let filling = CACurrentMediaTime() - first; await ready(); shot("c_\(n)_0")
            var spent = 0.0, worst = 0.0, hits = 0, scrapes = 0, off = 0, seen = 0, onRoad = 0, feet = 0, still = 0, red = 0, cross = 0, moved: Float = 0; var was: [(SIMD3<Float>, Int)] = []
            for i in 0..<2400 { let t = CACurrentMediaTime(); _ = s.render(aspect: 1.6, dt: 1 / 40.0); let e = CACurrentMediaTime() - t; if s.settled { spent += e; worst = max(worst, e) }; if i % 10 == 0 { try? await Task.sleep(for: .milliseconds(3)) }
                if i % 40 == 0 { let c = s.crowd.cars, r = s.crowd.roads!; for (j, x) in c.enumerated() { seen += 1; moved += x.speed; if x.speed < 0.1 { still += 1 }
                        for y in c.dropFirst(j + 1) where simd_distance(x.at, y.at) < 2.2 { hits += 1 }; if s.crowd.parkedAtKerb.contains(where: { simd_distance($0, x.at) < 1.7 }) { scrapes += 1 }; if r.lane(x.at, within: 60).map({ l in let d = r.along(l.link); return abs(simd_dot(x.at - r.nodes[r.links[l.link].from].at, Roads.right(d)) - r.side(l.link, l.lane)) > 2.6 }) ?? true { off += 1 } }
                    for w in s.crowd.walkers where w.link >= 0 { feet += 1; if let l = r.lane(w.at, within: 1.6), r.links[l.link].length > 0 { onRoad += 1; if r.near(w.at, 17).contains(where: { r.nodes[$0].count > 2 }) { cross += 1 } } } }
                if i == 1200 { shot("c_\(n)_1") } }
            _ = was; was = []; _ = red; red = 0
            print(n, "->", s.place, String(format: "| cars %d (%d parked) people %d | overlaps %.2f%% into parked %.2f%% off lane %.1f%% standing %.0f%% mean %.1f m/s | people on the road %.1f%% (at crossings %.1f%%) | frame %.2f ms, worst %.1f, first fill %.0f ms", s.crowd.cars.count, s.crowd.parkedCount, s.crowd.walkers.count, 100 * Double(hits) / Double(max(1, seen)), 100 * Double(scrapes) / Double(max(1, seen)), 100 * Double(off) / Double(max(1, seen)), 100 * Double(still) / Double(max(1, seen)), Double(moved) / Double(max(1, seen)), 100 * Double(onRoad) / Double(max(1, feet)), 100 * Double(cross) / Double(max(1, feet)), spent / 2400 * 1000, worst * 1000, filling * 1000));
            let was2 = s.camera; s.look(from: was2.eye + Crowd.heading(was2.yaw) * 25 + [0, 0, 38], was2.yaw, -1.35); shot("c_\(n)_up"); s.look(from: was2.eye, was2.yaw, was2.pitch); shot("c_\(n)_2")
            check(s.crowd.cars.count > 1 && s.crowd.walkers.count > 1, "\(n): streets are alive")
            // What the crowd costs on a big screen.
            func cost() -> (Double, Double, Int) { let t = Renderer.target(2816, 1584, shared: false); var c = 0.0, g = 0.0; for k in 0..<14 { let b = CACurrentMediaTime(); guard let f = s.render(aspect: 1.78, dt: 1.0 / 60), let cb = Renderer.shared.queue.makeCommandBuffer() else { continue }; CityRenderer.shared.draw(cb, f, to: t, dt: 1.0 / 60); let e = CACurrentMediaTime() - b; cb.commit(); cb.waitUntilCompleted(); if k > 3 { c += e; g += cb.gpuEndTime - cb.gpuStartTime } }; return (c * 100, g * 100, CityRenderer.shared.draws) }
            let with = cost(); s.alive = false; let none = cost(); s.alive = true; print(String(format: "   big screen: processor %.1f ms (%.1f without), graphics %.1f ms (%.1f without), draws %d (%d), memory %.2f GB", with.0, none.0, with.1, none.1, with.2, none.2, Double(Renderer.shared.device.currentAllocatedSize) / 1e9))
        }
        print(fails == 0 ? "all fine" : "\(fails) failed")
    }
}
