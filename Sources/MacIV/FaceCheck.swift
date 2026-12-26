import Foundation
import simd

extension CityCheck {
    /// `--faces <folder> <model>...`: every mouth shape on each face, side by side.
    @MainActor static func faces(_ a: [String]) async {
        guard let lib = game, a.count > 1 else { return }; let s = SandboxStage(Assets(lib), at: ([30, 480, 17], 0, -0.12), saves: false), dir = URL(fileURLWithPath: a[0]), shapes = ["rest", "a", "e", "ouwq", "mbp", "fv", "s", "lth"]; s.alive = false; s.hour = 13
        for m in a.dropFirst() {
            let t = Thing(kind: .person, model: m, episode: "", x: 0, y: 0, z: 0); var k = 0; while s.model(t) == nil, k < 400 { try? await Task.sleep(for: .milliseconds(15)); k += 1 }
            guard let (g, _) = s.model(t), let sk = g.skeleton, let stand = s.clip(t, "stand"), let h = sk.bones.firstIndex(where: { $0.name == "Char_Head" }) else { print(m, "no model"); continue }
            let kids = sk.bones.indices.filter { sk.bones[$0].parent == h }.map { "\(sk.bones[$0].name) \(sk.bones[$0].id)" }; print(m, sk.bones.count, "bones; on the head:", kids.count, kids.prefix(40))
            func kidAt(_ p: [simd_float4x4]) -> SIMD3<Float> { var o = SIMD3<Float>(), n: Float = 0; for i in sk.bones.indices where sk.bones[i].parent == h { let c = p[i].columns.3; o += .init(c.x, c.y, c.z); n += 1 }; return o / max(1, n) }
            for set in [sk.fineFace ? "_hi" : "_lo"] { let file = "visemes@" + (SandboxStage.female(m) ? "f" : "m") + set, clips = shapes.map { s.clip(file, $0) }; if let c = clips[1] { let ids = Set(sk.bones.map(\.id)); print("  ", file, c.keys.count, "tracks,", Set(c.keys.map(\.id)).intersection(ids).count, "bones match,", c.keys.prefix(6).map { "\($0.track):\($0.id)" }) }
                for (i, c) in clips.enumerated() { guard let c else { continue }; let p = sk.pose([stand], 0, face: [(c, 0, 1)]), q = p[h].columns.3, item = SceneItem(model: g, world: matrix_identity_float4x4, pose: p), mid = SIMD3(q.x, q.y, q.z), ahead = simd_normalize(kidAt(p) - mid), flat = simd_normalize(SIMD3(ahead.x, ahead.y, 0)), aim = mid + flat * 0.08 + [0, 0, 0.03], eye = aim + simd_normalize(flat + Roads.right(flat) * 0.45) * 0.52
                    let cam = ViewCamera(eye: eye, rotation: simd_quatf(angle: Crowd.yaw(aim - eye), axis: [0, 0, 1]), fov: 34), tc = TimeCycle(lib.root.appendingPathComponent("pc/data/timecyc.dat"))!
                    var l = look(tc, 13, .cloudy, cam, nil, nil); l.shadows = false; if let i2 = picture(SceneFrame(frame: FrameU(), items: [item], batches: [], city: l), 300, 340) { Snapshot.write(i2, dir.appendingPathComponent("\(m)\(set)_\(i).png")) } } }
        }
    }
}
