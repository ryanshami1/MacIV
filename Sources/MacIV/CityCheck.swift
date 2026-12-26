import Foundation
import Metal
import QuartzCore
import simd

/// Checks for the sandbox: still pictures, and speed and memory while flying.
enum CityCheck {
    static var game: GameLibrary? { GameLibrary.guesses().compactMap(GameLibrary.locate).first.flatMap { try? GameLibrary(root: $0) } }
    static func target(_ w: Int, _ h: Int, shared: Bool) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.colorFormat, width: w, height: h, mipmapped: false); d.usage = .renderTarget; d.storageMode = shared ? .shared : .private; return Renderer.shared.device.makeTexture(descriptor: d)! }
    static func picture(_ f: SceneFrame, _ w: Int, _ h: Int) -> CGImage? {
        let t = target(w, h, shared: true); guard let cb = Renderer.shared.queue.makeCommandBuffer() else { return nil }
        CityRenderer.shared.draw(cb, f, to: t, dt: 1, settled: true); cb.commit(); cb.waitUntilCompleted(); if let e = cb.error { print("gpu error", e) }
        var px = [UInt8](repeating: 0, count: w * h * 4); t.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
    static func part(_ a: [String]) { guard let lib = game else { return }; let w = World(lib, .iv); for n in a { guard let f = w.files[n + ".wft"], let r = Resource(f.load()) else { print(n, "none"); continue }
        let d = r.ptr(0xB4) ?? -1; print(n, "type", r.type, "drawable", d, "meshes", Models.meshes(r, d).count, "lamps", Models.lamps(r, d).count, "skeleton", Models.skeleton(r, d)?.bones.map(\.name) ?? [], "tex", Models.embedded(r, d).values.map(\.name))
        print("  mats", Models.materials(r, d).map(\.shader)); let kids = r.ptr(0xD4) ?? -1, c = Int(r.v.u8(0x1F3)); print("  kids", c)
        for i in 0..<c { if let k = r.ptr(kids + 4 * i) { print("  kid", i, "bone", r.v.short(k + 14), r.ptr(k + 0x90).map { "meshes \(Models.meshes(r, $0, inherit: Models.materials(r, d)).count) lamps \(Models.lamps(r, $0).count)" } ?? "-", r.ptr(k + 0x94).map { "damaged \(Models.meshes(r, $0, inherit: Models.materials(r, d)).count)" } ?? "-") } }
        for o in stride(from: 0xB0, to: 0x260, by: 4) { let c = r.v.short(o + 4); if let p = r.ptr(o), c > 0, c < 20, c <= r.v.short(o + 6), r.v.short(o + 6) < 40 { if o == 0x210 { for q in 0..<c { print("  lamp", (0..<27).map { i in let x = r.v.u32(p + q * 0x6C + 4 * i), f = Float(bitPattern: x); return abs(f) > 1e-4 && abs(f) < 1e5 ? String(format: "%.2f", f) : String(x, radix: 16) }.joined(separator: " ")) } } } } } }
    /// `--fly <hour>`: time per frame at full-screen size and memory on a trip across the city.
    static func fly(_ a: [String]) {
        guard let lib = game, let tc = TimeCycle(lib.root.appendingPathComponent("pc/data/timecyc.dat")) else { return }; let hour = Float(a.first ?? "12") ?? 12
        let assets = Assets(lib), wv = Water.read(lib.root.appendingPathComponent("common/data/water.dat")), water = Renderer.shared.device.makeBuffer(bytes: wv, length: wv.count * 16), out = target(2816, 1584, shared: false); _ = assets.world(.iv)
        let stops: [SIMD3<Float>] = [[-200, 600, 30], [0, 100, 40], [100, -500, 60], [700, -200, 60], [1100, 200, 35], [1500, 700, 40], [900, 1700, 40], [-1200, 900, 40], [-1400, -300, 40]]
        for i in 0..<stops.count { let eye = stops[i], t0 = CACurrentMediaTime(), c = assets.city(eye, .iv, radius: 240, far: 2600), t1 = CACurrentMediaTime(), near = assets.city(eye + [40, 0, 0], .iv, radius: 240, far: 2600), t2 = CACurrentMediaTime(); _ = near; var cpu = 0.0, gpu = 0.0, worst = 0.0
            for k in 0..<6 { let cam = ViewCamera(eye: eye, rotation: simd_quatf(angle: Float(k), axis: [0, 0, 1]) * simd_quatf(angle: -0.15, axis: [1, 0, 0]), fov: 55), s = CACurrentMediaTime(), cb = Renderer.shared.queue.makeCommandBuffer()!
                CityRenderer.shared.draw(cb, SceneFrame(frame: FrameU(), batches: c.batches, city: look(tc, hour, .extraSunny, cam, c.lamps, water)), to: out, dt: 0.016); let m = CACurrentMediaTime() - s; cb.commit(); cb.waitUntilCompleted(); if k == 0 { continue }; cpu += m; let g = cb.gpuEndTime - cb.gpuStartTime; gpu += g; worst = max(worst, max(m, g)) }
            print(eye, String(format: "load %.2f s, next %.2f s | encode %.1f ms, gpu %.1f ms, worst %.1f ms | %d draws | gpu memory %.2f GB", t1 - t0, t2 - t1, cpu / 5 * 1000, gpu / 5 * 1000, worst * 1000, CityRenderer.shared.draws, Double(Renderer.shared.device.currentAllocatedSize) / 1e9)) }
    }
    static func clips(_ a: [String]) { guard let lib = game else { return }; for w in a { if let f = lib.archive("pc/anim/anim.img")[w + ".wad"], let r = Resource(f.load()) { print(w, r.dictionary.map { let c = AnimClip(r, $0.1); let m = c.at(c.frames - 1, Track.moverPosition); return "\(c.name) \(String(format: "%.1f", c.duration))s\(m.map { String(format: " y%.1f", $0.y) } ?? "")" }.joined(separator: ", ")) } else { print(w, "none") } } }
    /// `--missions`: the mission list.
    static func missions() { guard let lib = game else { return }; let t = CACurrentMediaTime(), m = Missions.read(lib); print(m.count, "missions in", CACurrentMediaTime() - t); for x in m { print(x.episode.title, x.number, x.title, "|", x.giver, "|", x.scenes.joined(separator: " ")) }
        let used = Set(m.flatMap(\.scenes)); print("not in a mission:", lib.cutscenes.map(\.id).filter { !used.contains($0) }.joined(separator: " ")) }
    @MainActor static func facing() { guard let lib = game else { return }; let a = Assets(lib), s = SandboxStage(a, saves: false)
        for m in ["m_y_street_01", "f_y_street_02"] { let g = a.model(m, .iv), sk = g.skeleton!; if m.hasPrefix("m") { print(sk.bones.map { "\($0.name)" }.joined(separator: " ")) }
            for x in Act.all { let t = Thing(kind: .person, model: m, episode: "", x: 0, y: 0, z: 0, act: x.id); guard let c = s.clip(t) else { print(m, x.id, "MISSING"); continue }
                func f(_ n: String, _ p: [simd_float4x4]) -> SIMD3<Float> { let i = sk.bones.firstIndex { $0.name.lowercased().contains(n) } ?? 0, c = p[i].columns.3; return .init(c.x, c.y, c.z) }
                print(m, x.id, c.frames, [0, c.frames / 2].map { k -> String in let p = sk.pose([c], Float(k)), r = f("r_thigh", p) - f("l_thigh", p), hip = f("pelvis", p), foot = min(f("r_foot", p).z, f("l_foot", p).z); return String(format: "facing %.0f hip %.2f %.2f %.2f foot %.2f", atan2(r.y, r.x) * 180 / .pi, hip.x, hip.y, hip.z, foot) }, c.vector(0, Track.moverPosition).map { "\($0)" } ?? "-", c.rotation(0, Track.moverRotation).map { "turn \($0.angle * 180 / .pi) \($0.axis)" } ?? "no turn") } } }
    /// `--sandbox <folder>`: places, moves, copies, walks and undoes, as the page does, without saving, and writes pictures.
    @MainActor static func sandbox(_ out: String) async {
        guard let lib = game else { return }; let a = Assets(lib), s = SandboxStage(a, at: ([30, 480, 17], 0, -0.12), saves: false); var fails = 0
        func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { fails += 1 } }
        func run(_ seconds: Double) async { for _ in 0..<Int(seconds * 60) { _ = s.render(aspect: 1.6, dt: 1 / 60.0); if !s.settled { try? await Task.sleep(for: .milliseconds(4)) } } }
        func ready() async { let t = Date(); repeat { _ = s.render(aspect: 1.6, dt: 0.001); try? await Task.sleep(for: .milliseconds(20)) } while !s.settled && -t.timeIntervalSinceNow < 30 }
        func shot(_ n: String) { if let f = s.render(aspect: 1.6, dt: 0), let i = picture(f, 1440, 900) { Snapshot.write(i, URL(fileURLWithPath: out + "/" + n + ".png")) } }
        let c = SandboxStage.choices(lib, a); print("cars", c[.car]!.count, "people", c[.person]!.count, "objects", c[.object]!.count, "places", s.spots.count); print(c[.car]!.prefix(8).map(\.title), c[.person]!.prefix(8).map(\.title), s.spots.prefix(6).map(\.title))
        await ready(); shot("0")
        func put(_ k: Thing.Kind, _ n: String, _ x: Float, _ y: Float) { let had = s.things.count; s.brush = c[k]!.first { $0.model == n }; if s.brush == nil { check(false, "no \(n)") }; s.click(x, y); check(s.things.count == had + 1, "put \(n) at \(s.things.last.map { "\($0.at)" } ?? "-")") }
        put(.car, "admiral", 0.4, 0.75); put(.car, "infernus", 0.62, 0.72); put(.person, "m_y_street_01", 0.5, 0.8); put(.person, "f_y_street_02", 0.56, 0.82); s.edit { $0.act = "dance" }; put(.person, "ig_brucie", 0.3, 0.8); s.edit { $0.act = "phone" }; put(.person, "m_y_street_03", 0.75, 0.78); s.edit { $0.act = "walk" }
        s.brush = nil; s.chosen = nil; await ready(); shot("1"); let w = s.things.last!.at
        s.click(0.4, 0.73); check(s.picked?.model == "admiral", "click picks the car (\(s.picked?.model ?? "nothing"))"); shot("2")
        let from = s.picked?.at ?? .zero; if s.grab(0.4, 0.73) { s.carry(0.45, 0.68); s.letGo() }; check(simd_distance(s.picked?.at ?? .zero, from) > 0.3, "drag moves it"); s.undoLast(); s.click(0.4, 0.73); check(s.picked?.at == from, "undo puts it back")
        s.copy(); check(s.things.count == 7, "copy"); s.remove(); check(s.things.count == 6, "remove"); s.undoLast(); s.undoLast(); check(s.things.count == 6, "undo twice")
        await run(20); let e = s.settledThings.first { $0.model == "m_y_street_03" }?.at; check(simd_distance(w, e ?? w) > 3, "someone strolled from \(w) to \(e ?? w)"); s.chosen = nil; shot("3")
        s.walking = true; await ready(); let z = s.camera.eye.z; _ = s.key(13, down: true, shift: false); await run(6); _ = s.key(13, down: false, shift: false); print("walked to", s.camera.eye, "from height", z); shot("4"); s.walking = false
        for (i, n) in ["Star Junction", "Hove Beach", "Middle Park"].enumerated() { if let p = s.spots.first(where: { $0.title == n }) { s.go(p); await ready(); s.hour = [22.5, 7, 12][i]; await run(0.6); shot("p\(i)"); print(n, "->", s.place) } else { print("no place", n) } }
        // People and things from Garry's Mod, where it is installed.
        let g = a.gmod.choices; if g.values.contains(where: { !$0.isEmpty }) { s.clear(); s.go(Spot(id: "", title: "", area: "", x: 30, y: 480)); s.look(from: [30, 480, 17], 0, -0.12); await ready()
            for (i, n) in [("models/player/kleiner.mdl", "walk"), ("models/player/alyx.mdl", "phone"), ("models/player/norrland/homer.mdl", "dance"), ("models/player/police.mdl", "sit"), ("models/buggy.mdl", ""), ("models/props_junk/wood_crate001a.mdl", "")].enumerated() { guard let c = Thing.Kind.allCases.lazy.compactMap({ k in g[k]!.first { $0.model == n.0 } }).first else { print("no", n.0); continue }; s.brush = c; s.click(0.24 + 0.1 * Float(i), 0.8); if c.kind == .person { s.edit { $0.act = n.1 } } }
            s.brush = nil; s.chosen = nil; await ready(); await run(1.5); shot("g0"); s.hour = 21.5; await run(3); shot("g1"); check(s.things.count == 6, "six things from Garry's Mod")
            // Importing makes a copy that works without the original.
            let store = URL(fileURLWithPath: out + "/store-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: store) }
            if let p = Gmod.steam.first?.appendingPathComponent("common/GarrysMod/garrysmod/cache/workshop/380745554.gma"), FileManager.default.fileExists(atPath: p.path) { do { print(try Gmod.bring(p, into: store)); check(Gmod(store).entry("models/player/norrland/homer.mdl") != nil, "imported addon is found"); do { _ = try Gmod.bring(p, into: store); check(false, "a second import is refused") } catch { check(true, "a second import is refused: \(error.localizedDescription)") } } catch { check(false, "import: \(error.localizedDescription)") } }
            do { _ = try Gmod.bring(URL(fileURLWithPath: "/usr/share/dict/words"), into: store); check(false, "other files are refused") } catch { check(true, "other files are refused") } }
        // Photo mode stops the city, takes a large picture and puts the view back.
        let zoom = s.camera.fov; s.openPhoto(); s.photo.fov = 20; _ = s.render(aspect: 1.6, dt: 0); s.photo.look(0.5, 0.6); _ = s.photo.take?(640); try? await Task.sleep(for: .milliseconds(200)); check(s.photo.focus.blur > 0, "photo: clicking focuses, \(s.photo.focus.at) m"); let big = s.photo.take?(3840); check(big?.width == 3840 && big?.height == 2400, "photo \(big?.width ?? 0) x \(big?.height ?? 0)"); if let big { Snapshot.write(big, URL(fileURLWithPath: out + "/photo.png")) }; s.photo.on = false; check(s.camera.fov == zoom, "photo: the zoom goes back")
        print(fails == 0 ? "all fine" : "\(fails) failed")
    }
    /// `--lamps <x> <y> <z> <radius>`: which models near a place carry lamps, and which look like they should.
    static func lamps(_ a: [String]) { let n = a.compactMap { Float($0) }; guard n.count == 4, let lib = game else { return }; let s = Assets(lib); var seen = Set<String>()
        for i in s.world(.iv).around([.init(n[0], n[1], n[2])], radius: n[3], far: n[3], removing: []) where seen.insert(i.object.name).inserted { let g = s.mapModel(i.object); if !g.lamps.isEmpty || i.object.name.contains("lamp") || i.object.name.contains("light") || i.object.name.contains("lite") { print(i.object.name, g.lamps.count, g.lamps.first.map { "\($0)" } ?? "", g.meshes.map(\.shader)) } } }
    static func look(_ tc: TimeCycle, _ hour: Float, _ w: Weather, _ cam: ViewCamera, _ lamps: LampGrid?, _ water: MTLBuffer?) -> CityLook { CityLook(light: tc.at(hour, w), sun: TimeCycle.sun(hour), night: TimeCycle.night(hour), time: hour * 60, weather: w, camera: cam, lamps: lamps, water: water, distant: far) }
    private static let far = game.flatMap { DistantLights($0.root.appendingPathComponent("pc/data/paths/distantlights.dat")) }

    /// `--city <folder> <name> <x> <y> <z> <yaw> <pitch> <hour:weather>...` (degrees)
    static func run(_ a: [String]) {
        guard a.count > 7, let lib = game, let tc = TimeCycle(lib.root.appendingPathComponent("pc/data/timecyc.dat")) else { return }
        let n = a[2...6].compactMap { Float($0) }, eye = SIMD3(n[0], n[1], n[2]), t0 = Date(), assets = Assets(lib), wv = Water.read(lib.root.appendingPathComponent("common/data/water.dat")), water = Renderer.shared.device.makeBuffer(bytes: wv, length: wv.count * 16)
        _ = assets.world(.iv); print("map", -t0.timeIntervalSinceNow); let c = assets.city(eye, .iv, radius: 240, far: 2600); print("city", -t0.timeIntervalSinceNow, c.batches.count, "models", c.lamps.count, "lamps")
        let cam = ViewCamera(eye: eye, rotation: simd_quatf(angle: n[3] * .pi / 180, axis: [0, 0, 1]) * simd_quatf(angle: n[4] * .pi / 180, axis: [1, 0, 0]), fov: 55)
        for s in a.dropFirst(7) { let p = s.split(separator: ":"), h = Float(p[0]) ?? 12, w = p.count > 1 ? Weather(rawValue: Int(p[1]) ?? 0) ?? .extraSunny : .extraSunny
            if let i = picture(SceneFrame(frame: FrameU(), batches: c.batches, city: look(tc, h, w, cam, c.lamps, water)), 1280, 720) { Snapshot.write(i, URL(fileURLWithPath: a[0]).appendingPathComponent("\(a[1])_\(p[0])_\(w.rawValue).png")) } }
    }
}
