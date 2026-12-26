import Foundation
import simd

/// Moving single limbs by hand, like posing a ragdoll.
extension SandboxStage {
    /// A dot to pull. `turns` is the bone it swings; `reach` also bends the limb above, so hands and feet go where they are put.
    struct Joint { let name: String, dot: String, turns: String, reach: String? }
    static let joints: [Joint] = [Joint(name: "head", dot: "Char_Head", turns: "Char_Head", reach: nil), Joint(name: "chest", dot: "Char_Neck", turns: "Char_Spine1", reach: nil)] + ["L", "R"].flatMap { s in [
        Joint(name: "elbow \(s)", dot: "Char_\(s)_Forearm", turns: "Char_\(s)_UpperArm", reach: nil), Joint(name: "hand \(s)", dot: "Char_\(s)_Hand", turns: "Char_\(s)_Forearm", reach: "Char_\(s)_UpperArm"), Joint(name: "fingers \(s)", dot: "Char_\(s)_Finger2", turns: "Char_\(s)_Hand", reach: nil),
        Joint(name: "knee \(s)", dot: "Char_\(s)_Calf", turns: "Char_\(s)_Thigh", reach: nil), Joint(name: "foot \(s)", dot: "Char_\(s)_Foot", turns: "Char_\(s)_Calf", reach: "Char_\(s)_Thigh"), Joint(name: "toes \(s)", dot: "Char_\(s)_Toe0", turns: "Char_\(s)_Foot", reach: nil)] }

    /// The chosen person's skeleton as last drawn.
    struct Body { let skeleton: Skeleton, driver: Skeleton, pose: [simd_float4x4], drive: [simd_float4x4], world: simd_float4x4
        /// Where a bone is, in the person's own space.
        func at(_ n: String) -> SIMD3<Float>? { let i = skeleton.borrowed == nil ? skeleton.bones.firstIndex { $0.name == n } : skeleton.bones.firstIndex { SourceModel.part($0.name) == SourceModel.part(n) }; return i.map { let c = pose[$0].columns.3; return .init(c.x, c.y, c.z) } }
        func dot(_ j: Joint) -> SIMD3<Float>? { guard let p = at(j.dot) else { return nil }; if j.name == "head", let i = driver.bones.firstIndex(where: { $0.name == "Char_Head" }) { let r = simd_quatf(drive[i]) * simd_quatf(driver.bind[i]).inverse; return p + r.act([0, 0, 0.16]) }; return p }
        func world(_ p: SIMD3<Float>) -> SIMD3<Float> { let q = world * SIMD4(p, 1); return .init(q.x, q.y, q.z) }
    }
    func dots() -> [(Joint, SIMD3<Float>)] { guard posing, let b = body else { return [] }; return Self.joints.compactMap { j in b.dot(j).map { (j, b.world($0)) } } }
    func dot(_ x: Float, _ y: Float) -> Joint? { dots().compactMap { j, p -> (Float, Joint)? in guard let q = project(p) else { return nil }; let d = simd_length(SIMD2((q.x - x) * aspect, q.y - y)); return d < 0.022 ? (d, j) : nil }.min { $0.0 < $1.0 }?.1 }
    /// Pulls a dot to a point on screen, keeping it as far away as it was.
    func pull(_ j: Joint, _ x: Float, _ y: Float) {
        guard let b = body, let p = b.dot(j).map(b.world) else { return }; let d = ray(x, y), f = camera.rotation.act([0, 1, 0]), far = simd_dot(p - camera.eye, f) / max(0.05, simd_dot(d, f)); pull(j, to: camera.eye + d * far)
    }
    func pull(_ j: Joint, to aim: SIMD3<Float>) {
        guard let b = body, let p = b.dot(j) else { return }; let q = b.world.inverse * SIMD4(aim, 1); var target = SIMD3<Float>(q.x, q.y, q.z); func swing(_ a: SIMD3<Float>, _ c: SIMD3<Float>) -> simd_quatf { let l = simd_length(a), m = simd_length(c); guard l > 1e-4, m > 1e-4, simd_dot(a, c) / l / m > -0.9995 else { return noRotation }; return simd_quatf(from: a / l, to: c / m) }
        guard let root = b.at(j.turns) else { return }
        guard let up = j.reach, let s = b.at(up) else { turn([(j.turns, swing(p - root, target - root))]); return }
        // Two bones: find where the elbow or knee has to go, bending the way it bends now.
        let a = simd_distance(s, root), c = simd_distance(root, p), way = target - s, l = simd_length(way); guard l > 0.02 else { return }; let n = way / l, r = max(abs(a - c) + 0.01, min((a + c) * 0.999, l)); target = s + n * r
        var side = (root - s) - n * simd_dot(root - s, n); if simd_length(side) < 0.005 { side = up.contains("Thigh") ? [0, 1, 0] : [0, -1, 0]; side -= n * simd_dot(side, n) }; side = simd_normalize(side)
        let along = (a * a + r * r - c * c) / (2 * r), out = sqrt(max(0, a * a - along * along)), knee = s + n * along + side * out, first = swing(root - s, knee - s); turn([(up, first), (j.turns, swing(first.act(p - root), target - knee) * first)])
    }
    /// Rolls the limb of the last dot around itself.
    func twist(_ by: Float) { guard let j = joint, let b = body, let p = b.dot(j), let r = b.at(j.turns), simd_distance(p, r) > 0.01 else { return }; turn([(j.turns, simd_quatf(angle: by, axis: simd_normalize(p - r)))]) }
    /// Turns bones by an amount given in the person's space and remembers them.
    private func turn(_ l: [(String, simd_quatf)]) {
        guard let b = body, let i = things.firstIndex(where: { $0.id == chosen }) else { return }; var now: [Int: simd_quatf] = [:]; let old = things; func whole(_ k: Int) -> simd_quatf { now[k] ?? simd_normalize(simd_quatf(b.drive[k])) }
        for (n, r) in l { guard let k = b.driver.bones.firstIndex(where: { $0.name == n }) else { continue }; now[k] = simd_normalize(r * simd_quatf(b.drive[k])); let up = b.driver.bones[k].parent; let q = simd_normalize(up >= 0 ? whole(up).inverse * now[k]! : now[k]!); var s = things[i].limbs ?? [:]; s[n] = [q.vector.x, q.vector.y, q.vector.z, q.vector.w]; things[i].limbs = s }
        record(old); keep()
    }
    func resetPose() { edit { $0.limbs = nil }; joint = nil }
    /// Works out the skeleton behind a drawn person, for the dots.
    func remember(_ s: Skeleton, _ item: SceneItem) {
        guard let p = item.pose else { return }; if s.borrowed == nil { body = Body(skeleton: s, driver: s, pose: p, drive: p, world: item.world) } else if let d = s.driven { body = Body(skeleton: s, driver: s.borrowed!.donor, pose: p, drive: d, world: item.world) }
    }
}
