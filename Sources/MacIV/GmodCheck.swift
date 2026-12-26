import Foundation
import QuartzCore
import simd

extension Audit {
    /// `--gmod list`, `--gmod all`: reads every model; `--gmod <folder> <act> <model>...`: pictures of models, standing and moving.
    static func gmod(_ a: [String]) {
        let t0 = CACurrentMediaTime(), g = Gmod(); let n = Dictionary(grouping: g.entries, by: \.kind).mapValues(\.count); print(g.packs.count, "packs", n, String(format: "%.1f s", CACurrentMediaTime() - t0))
        if a[0] == "list" { for e in g.entries where a.count < 2 || e.path.contains(a[1]) || e.kind.rawValue == a[1] { print(e.kind.rawValue, e.path, "|", e.title, "|", g.packs[e.pack].title) }; return }
        if a[0] == "all" {
            let l = NSLock(); var bad: [String: [String]] = [:], good = 0, pics = 0, none = 0; func note(_ k: String, _ p: String) { l.lock(); bad[k, default: []].append(p); l.unlock() }
            DispatchQueue.concurrentPerform(iterations: g.entries.count) { i in autoreleasepool { let e = g.entries[i], stem = String(e.path.dropLast(4))
                guard let m = g.packs[e.pack].load(e.path), let v = g.find(stem + ".vvd", e.pack) else { note("no vertices", e.path); return }
                guard let x = [".dx90.vtx", ".dx80.vtx", ".sw.vtx", ".vtx"].lazy.compactMap({ g.find(stem + $0, e.pack) }).first else { note("no triangles file", e.path); return }
                guard let s = SourceModel(m, v, x) else { note("unreadable", e.path); return }
                var lo = SIMD3<Float>(repeating: 1e9), hi = -lo, long = 0; for p in s.parts { for q in p.vertices { let z = SIMD3(q.px, q.py, q.pz); if !z.x.isFinite { note("not a number", e.path); return }; lo = simd_min(lo, z); hi = simd_max(hi, z) } }
                let size = simd_length(hi - lo); for p in s.parts { for k in stride(from: 0, to: p.indices.count, by: 3) { func q(_ j: Int) -> SIMD3<Float> { let v = p.vertices[Int(p.indices[k + j])]; return .init(v.px, v.py, v.pz) }; if simd_distance(q(0), q(1)) > size * 0.7, simd_distance(q(0), q(2)) > size * 0.7, s.parts.reduce(0, { $0 + $1.indices.count }) > 3000 { long += 1 } } }; if long > 60 { note("stretched", e.path) }
                if s.names.count > 1, e.kind == .person, hi.z - lo.z < 0.4 || hi.z - lo.z > 6 { note("odd height", e.path + String(format: " %.1f", hi.z - lo.z)) }
                var seen = 0; for p in s.parts { let t = s.skin.indices.contains(p.material) ? s.skin[p.material] : p.material; guard s.textures.indices.contains(t) else { continue }
                    for f in s.folders + [""] { if let x = g.find(GmodPack.clean("materials/" + f + "/" + s.textures[t] + ".vmt"), e.pack) { let m = SourceMaterial(String(decoding: x, as: UTF8.self)) { n in g.find(n.hasPrefix("materials/") ? n : "materials/" + n, e.pack).map { String(decoding: $0, as: UTF8.self) } }
                        if let p = m.picture("$basetexture") ?? m.picture("$iris") { if let d = g.find("materials/" + p + ".vtf", e.pack) { if SourceTexture.read(d.prefix(200) + Data(), "x") == nil, SourceTexture.read(d, "x") == nil { let z = Blob(d); note("picture unreadable", p + " \(z.int(52)) \(z.short(16))x\(z.short(18)) mips \(z.u8(56)) v\(z.int(8)) size \(d.count)") } else { seen += 1 } } }; break } } }
                l.lock(); good += 1; if seen > 0 { pics += 1 } else { none += 1; bad["no picture", default: []].append(e.path + " " + s.folders.joined(separator: ",") + "+" + s.textures.joined(separator: ",")) }; l.unlock() } }
            print("read", good, "of", g.entries.count, "| with pictures", pics, "without", none); for (k, v) in bad.sorted(by: { $0.key < $1.key }) { print(k, v.count, Array(Set(v)).sorted().prefix(14)) }; print(String(format: "%.1f s", CACurrentMediaTime() - t0)); return }
        guard a.count > 2, let lib = GameLibrary.guesses().compactMap(GameLibrary.locate).first.flatMap({ try? GameLibrary(root: $0) }) else { return }; let assets = Assets(lib)
        MainActor.assumeIsolated { let s = SandboxStage(assets, saves: false)
            for q in a.dropFirst(2) { guard let e = g.entries.first(where: { $0.path == q }) ?? g.entries.first(where: { $0.path.contains(q) }) else { print("no", q); continue }
                let t = Thing(kind: e.kind, model: e.path, episode: Thing.gmod, x: 0, y: 0, z: 0, act: a[1]), t1 = CACurrentMediaTime(), m = SandboxStage.build(t, assets); print(e.path, m.meshes.count, "meshes", m.meshes.reduce(0) { $0 + $1.vertexCount }, "vertices", m.skeleton?.bones.count ?? 0, "bones, scale", m.skeleton?.borrowed?.scale ?? 0, "no picture:", m.meshes.filter { $0.diffuse == nil }.count, String(format: "%.2f s", CACurrentMediaTime() - t1))
                var items: [SceneItem] = []; let c = s.clip(t); for k in 0..<4 { let r = simd_quatf(angle: k == 1 ? 1.57 : k == 3 ? 2.6 : 3.14, axis: [0, 0, 1])
                    items.append(SceneItem(model: m, world: trs([Float(k) * max(1.2, m.radius * 1.3), 0, 0], r), pose: k < 2 || c == nil || e.kind != .person ? nil : m.skeleton?.pose([c!], Float(c!.frames) * (k == 2 ? 0 : 0.5)))) }
                let w = max(1.2, m.radius * 1.3), cam = ViewCamera(eye: [w * 1.5, -w * 4.6, m.center.z + (e.kind == .person ? m.radius * 0.8 : 0.3)], rotation: noRotation, fov: 34); var f = FrameU(); f.viewProj = cam.viewProj(aspect: 1.6); f.eye = .init(cam.eye, 0)
                if let i = Snapshot.image(width: 1200, height: 750, clear: (0.3, 0.33, 0.36), { Renderer.shared.draw($0, frame: f, lights: [], items: items, batches: []) }) { Snapshot.write(i, URL(fileURLWithPath: a[0] + "/" + e.path.replacingOccurrences(of: "/", with: "_") + ".png")) } } }
    }
}
