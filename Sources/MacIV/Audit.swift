import Foundation
import CoreGraphics
import simd

/// Command-line checks that render or export, without opening a window.
enum Audit {
    private static func library() -> GameLibrary? { GameLibrary.guesses().compactMap(GameLibrary.locate).first.flatMap { try? GameLibrary(root: $0) } }

    /// `--audit <folder> <part> <parts>`: renders six frames of every cutscene and prints anything that looks wrong.
    static func run(_ a: [String]) {
        guard a.count > 2, let part = Int(a[1]), let parts = Int(a[2]), let lib = library() else { return }
        let dir = URL(fileURLWithPath: a[0]), w = 320, h = 180
        func pixels(_ i: CGImage) -> [UInt8] { [UInt8](i.dataProvider!.data! as Data) }
        var assets = Assets(lib), used = 0; let size = (lib.cutscenes.count + parts - 1) / parts
        for (n, c) in lib.cutscenes.enumerated() where n / size == part { autoreleasepool {
            // Neighbours share a map, so reuse what's loaded; start afresh now and then to keep memory level.
            used += 1; if used % 15 == 0 { assets = Assets(lib) }
            let s = Stage(c, assets); var notes: [String] = []; if !s.missing.isEmpty { notes.append("missing \(s.missing)") }
            var frames = 0
            for i in 0..<6 {
                let t = c.file.duration * (Double(i) + 0.5) / 6; guard let cam = s.camera(t) else { notes.append("no camera at \(Int(t)) s"); continue }
                func shot(_ all: Bool) -> CGImage? { Renderer.drawAll = all
                    return Snapshot.image(width: w, height: h, clear: Stage.clear) { e in Renderer.shared.draw(e, frame: s.frameUniforms(cam, aspect: 16 / 9), lights: s.lights(t), items: s.actors(t), batches: s.batches(t)) } }
                guard let one = shot(false), let two = shot(true) else { continue }; frames += 1
                let p = pixels(one), q = pixels(two); var diff = 0, hist = [UInt32: Int]()
                for k in stride(from: 0, to: p.count, by: 4) {
                    if abs(Int(p[k]) - Int(q[k])) + abs(Int(p[k + 1]) - Int(q[k + 1])) + abs(Int(p[k + 2]) - Int(q[k + 2])) > 24 { diff += 1 }
                    hist[UInt32(p[k]) << 16 | UInt32(p[k + 1]) << 8 | UInt32(p[k + 2]), default: 0] += 1
                }
                if diff > 20 { notes.append("culling changed \(diff) px at \(Int(t)) s") }
                let flat = Double(hist.values.max() ?? 0) / Double(w * h); if flat > 0.6 { notes.append("\(Int(flat * 100))% one colour at \(Int(t)) s") }
                // The same moment in the city's light, once by day and once by night.
                if let look = s.city(t, cam, hour: i % 2 == 0 ? 12 : 23, weather: .extraSunny) {
                    if let im = SceneFrame(frame: FrameU(), items: s.actors(t), batches: s.batches(t), city: look).picture(w, h) { let p = pixels(im); var hist = [UInt32: Int](), light = 0, white = 0
                        for k in stride(from: 0, to: p.count, by: 4) { hist[UInt32(p[k]) << 16 | UInt32(p[k + 1]) << 8 | UInt32(p[k + 2]), default: 0] += 1; let v = Int(p[k]) + Int(p[k + 1]) + Int(p[k + 2]); light += v; if v > 750 { white += 1 } }
                        let mean = light / (3 * w * h); if mean < 8 { notes.append("city light: nearly black at \(Int(t)) s") }; if white > w * h * 2 / 5 { notes.append("city light: burnt out at \(Int(t)) s") }; let flat = Double(hist.values.max() ?? 0) / Double(w * h); if flat > 0.6 { notes.append("city light: \(Int(flat * 100))% one colour at \(Int(t)) s") }
                        Snapshot.write(im, dir.appendingPathComponent(String(format: "%03d_%dc.png", n, i))) } else { notes.append("city light: no picture at \(Int(t)) s") } }
                Snapshot.write(one, dir.appendingPathComponent(String(format: "%03d_%d.png", n, i)))
            }
            print(n, c.id, "\(frames) frames", notes.isEmpty ? "ok" : notes.joined(separator: "; ")); fflush(stdout)
        } }
    }

    /// `--exports <folder>`: exports a few files of each kind and confirms the game folder is refused.
    static func exports(_ dir: URL) {
        guard let lib = library() else { return }
        let x = GameIndex(lib), assets = Assets(lib)
        do { try Exporter.check(lib.root, lib); print("FAIL: game folder accepted") } catch { print("game folder refused") }
        do { try Exporter.check(lib.root.appendingPathComponent("pc/new"), lib); print("FAIL: inner folder accepted") } catch { print("inner folder refused") }
        let link = dir.appendingPathComponent("link"); try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: lib.root)
        do { try Exporter.check(link.appendingPathComponent("pc"), lib); print("FAIL: link to game folder accepted") } catch { print("link refused") }
        do { try Exporter.check(URL(fileURLWithPath: lib.root.path.uppercased()), lib); print("FAIL: other letter case accepted") } catch { print("letter case refused") }
        for k in Kind.allCases {
            let all = x.items.filter { $0.kind == k }, pick = stride(from: 0, to: all.count, by: max(1, all.count / 25)).map { all[$0] }
            var good = 0, bad: [String] = []
            let out = dir.appendingPathComponent(k.rawValue); try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            for i in pick { autoreleasepool { do {
                _ = try Exporter.raw([i], to: out, lib)
                switch Preview.open(i, assets) {
                case .model(let b): try Exporter.obj(b, parts: nil, name: i.stem, to: out, lib); good += 1
                case .textures(let t): _ = try Exporter.textures(t, to: out, lib); good += 1
                case .bank(let b): if let e = b.entries.first { try b.decode(e).sound.wav.write(to: out.appendingPathComponent(i.stem + ".wav")) }; good += 1
                case .stream(let s): try s.wav.write(to: out.appendingPathComponent(i.stem + ".wav")); good += 1
                case .failed(let m): bad.append(i.name + ": " + m)
                default: good += 1 }
            } catch { bad.append(i.name + ": " + error.localizedDescription) } } }
            print(k.title, good, "of", pick.count, "ok", bad)
        }
    }

    /// `--props <ped>`: the hats and glasses a character model comes with.
    static func props(_ ped: String) {
        guard let lib = library() else { return }
        for i in GameIndex(lib).items where i.name.lowercased() == ped.lowercased() + "_p.wdd" {
            guard let r = Resource(i.load()) else { continue }; print(i.archive, r.dictionary.count)
            for (h, d) in r.dictionary {
                let n = ["head", "eyes", "ears", "mouth", "lhand", "rhand", "lwrist", "rwrist", "hip", "lfoot", "rfoot"].flatMap { s in (0..<12).flatMap { k in ["p_\(s)_\(String(format: "%03d", k))", "\(s)_\(String(format: "%03d", k))", "p_\(s)_\(String(format: "%03d", k))_u", "p_\(s)_\(String(format: "%03d", k))_r"] } }.first { joaat($0) == h }
                let m = Models.meshes(r, d), v = m.flatMap(\.vertices); guard let f = v.first else { continue }
                let lo = v.reduce(SIMD3(f.px, f.py, f.pz)) { simd_min($0, SIMD3($1.px, $1.py, $1.pz)) }, hi = v.reduce(SIMD3(f.px, f.py, f.pz)) { simd_max($0, SIMD3($1.px, $1.py, $1.pz)) }
                print(String(h, radix: 16), n ?? "?", "min", lo, "max", hi, m.map { "\($0.skinned) bone \($0.bone) \($0.material.textures[Material.diffuse] ?? "-")" })
            }
        }
    }

    /// `--cast`: every character, vehicle and prop in every cutscene that has a surface without its texture.
    static func cast() {
        guard let lib = library() else { return }; let a = Assets(lib); var bad: [String: Set<String>] = [:], seen = 0
        for c in lib.cutscenes { autoreleasepool {
            for s in c.file.sections { for m in s.models { seen += 1
                let g = a.model(m.model, c.episode, variation: s.variations[m.id] ?? [], paint: s.vehicleColors[m.id] ?? [], worn: s.pedProps[m.id] ?? [])
                for x in g.meshes where x.diffuse == nil && !x.textureName.isEmpty { bad["\(m.model.lowercased()) \(x.textureName) \(x.shader)", default: []].insert(c.id) } } }
        } }
        for (k, v) in bad.sorted(by: { $0.key < $1.key }) { print(k, "in", v.count, v.sorted().prefix(3)) }; print(seen, "checked,", bad.count, "surfaces without a texture")
    }
}
