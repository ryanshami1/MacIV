import CoreGraphics
import Foundation
import Metal
import simd

/// Checks the effects: `--effects <folder>` draws some of each kind, in the preview and in the city.
@MainActor enum EffectCheck {
    /// Pictures of a scene just after some of its effects start.
    static func cuts(_ lib: GameLibrary, _ a: Assets, _ out: URL, _ names: [String]) {
        var lost = Set<String>(), all = 0, who = 0; for c in lib.cutscenes { for s in c.file.sections { for e in s.effects { all += 1; if a.effects.find(e.name, c.episode) == nil { lost.insert(e.name) }; if e.model >= 0, !s.models.contains(where: { $0.id == e.model }) { who += 1 } } } }
        print("\(all) effects in cutscenes; not found: \(lost.sorted()); without their holder: \(who)")
        for n in names { guard let c = lib.cutscenes.first(where: { $0.name == n }) else { continue }; let s = Stage(c, a, surroundings: false); var done = Set<String>()
            for e in c.file.sections.flatMap(\.effects) where done.count < 6 && done.insert(e.name).inserted { let t = e.start + 0.12; guard let cam = s.camera(t) else { continue }; let fx = s.effects(t, cam.eye); print(n, e.name, String(format: "%.2f", t), fx == nil ? "nothing" : "\(fx!.runs.reduce(0) { $0 + $1.2 }) particles")
                if let i = Snapshot.image(width: 960, height: 540, clear: (0.2, 0.22, 0.25), { Renderer.shared.draw($0, frame: s.frameUniforms(cam, aspect: 16 / 9), lights: s.lights(t), items: s.actors(t), batches: [], fx: fx) }) { Snapshot.save(i, out.appendingPathComponent("cut_\(n)_\(e.name).png")) } } }
    }
    /// Fire, smoke and rain in the city, by day and by night.
    static func city(_ a: Assets, _ out: URL) async {
        let s = SandboxStage(a, at: ([30, 480, 17], 0, -0.12), saves: false); s.alive = false; let t0 = Date(); repeat { _ = s.compose(aspect: 1.6, dt: 0.001); try? await Task.sleep(for: .milliseconds(20)) } while !s.settled && -t0.timeIntervalSinceNow < 30
        // Each of these has to be seen, by day and by night.
        var bad = 0; func dots(_ i: CGImage) -> [UInt8] { let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); return Array(UnsafeRawBufferPointer(start: c.data!, count: i.width * i.height * 4)) }
        for (h, w) in [(13.0, Weather.sunny), (23.5, .extraSunny)] { s.hour = h; s.weather = w; s.things = []; guard let b = s.compose(aspect: 1.6, dt: 1 / 30)?.picture(960, 600) else { continue }; let plain = dots(b)
            for n in ["exp_fireball", "fire_plume_large", "smoke_plume_window"] { guard let p = s.surface(0.45, 0.62) else { continue }; s.things = []; s.add(Choice(id: n, title: n, detail: "", model: n, episode: "", kind: .effect), at: p); var f: SceneFrame?; for _ in 0..<24 { f = s.compose(aspect: 1.6, dt: 1 / 30) }
                guard let i = f?.picture(960, 600) else { continue }; let d = dots(i); var k = 0; for x in stride(from: 1, to: d.count, by: 4) where abs(Int(d[x]) - Int(plain[x])) > 12 { k += 1 }; if k < 400 { bad += 1 }; print(k < 400 ? "BAD " : "ok  ", "\(Int(h)) o'clock: \(n) changes \(k) dots"); Snapshot.save(i, out.appendingPathComponent("seen_\(Int(h))_\(n).png")) } }; s.things = []
        for (i, n) in ["fire_vehicle", "water_hydrant_top", "ambient_steam_manhole", "exp_vehicle"].enumerated() { let x = 0.2 + 0.2 * Float(i); if let p = s.surface(x, 0.72) ?? s.surface(x, 0.8) { s.add(Choice(id: n, title: n, detail: "", model: n, episode: "", kind: .effect), at: p) } }; print("city: \(s.things.count) effects put down")
        for (n, h, w) in [("day", 13.0, Weather.sunny), ("night", 23.5, .extraSunny), ("rain", 15, .rain), ("storm", 22, .lightning)] { s.hour = h; s.weather = w; var f: SceneFrame?; var worst = 0.0; for _ in 0..<150 { let t = Date(); f = s.compose(aspect: 1.6, dt: 1 / 30); worst = max(worst, -t.timeIntervalSinceNow) }
            print(n, f?.fx.map { "\($0.runs.reduce(0) { $0 + $1.2 }) particles, \($0.runs.count) runs" } ?? "nothing", String(format: "slowest frame %.1f ms", worst * 1000)); if let i = f?.picture(1280, 800) { Snapshot.save(i, out.appendingPathComponent("city_\(n).png")) } }
        print(bad == 0 ? "city: all fine" : "city: \(bad) wrong"); s.close()
    }
    static func run(_ o: String, _ part: String) async {
        guard let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) else { print("no game"); exit(1) }
        let out = URL(fileURLWithPath: o); try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true); let a = Assets(lib), l = a.effects; var bad = 0
        if part == "city" { await city(a, out); return }; if part == "cuts" { cuts(lib, a, out, ["em_7", "fau6_a"]); return }
        func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "BAD ", t); if !ok { bad += 1 } }
        check(l.names.count > 540, "\(l.names.count) effects")
        var none: [String] = [], bare: [String] = []; for (e, n) in l.names { guard let f = l.find(n, e) else { continue }; for v in f.0.events where l.picture(v.particle.picture, f.1) == nil { bare.append(n + "/" + v.particle.picture) }; let r = FxRun(f, l, at: matrix_identity_float4x4); var most = 0; for _ in 0..<90 { r.step(1 / 30); most = max(most, r.count) }; if most == 0 { none.append(n) } }
        check(none.count < 5, "\(none.count) effects never show a particle: \(none.prefix(12))"); check(bare.count < 40, "\(bare.count) without their picture: \(Array(Set(bare)).sorted().prefix(12))")
        let s = FxStage(); for n in CommandLine.arguments.contains("--all") ? l.names.map(\.1) : ["fire_object", "exp_fireball", "exp_grenade", "blood_gun_exit", "muz_machine", "smoke_plume_window", "water_hydrant_top", "ambient_steam_manhole", "fire_vehicle", "veh_wrecked_car", "ambient_electrical_sparks", "drink_champagne_pop"] {
            guard let f = l.find(n) else { continue }; s.show(f, l); let run = s.run!; var best = (0, 0); for k in 0..<60 { run.step(1 / 30); if run.count > best.0 { best = (run.count, k) } }; s.show(f, l); for _ in 0...best.1 { s.run!.step(1 / 30) }
            if let q = s.render(aspect: 1.6, dt: 0), let i = Snapshot.image(width: 480, height: 300, clear: (0.2, 0.22, 0.25), { Renderer.shared.draw($0, frame: q.frame, lights: [], items: [], batches: [], fx: q.fx) }) { Snapshot.save(i, out.appendingPathComponent(n + ".png")) } }
        print(bad == 0 ? "all fine" : "\(bad) wrong"); print("NAMES", l.names.map(\.1).joined(separator: " "))
    }
}
