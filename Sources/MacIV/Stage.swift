import Foundation
import Metal
import simd

/// One loaded cutscene: gives the full scene for any moment in time.
final class Stage: @unchecked Sendable {
    let cut: Cutscene, assets: Assets
    private var clips: [[String: AnimClip]] = []
    private var places: [(batches: [StaticBatch], lamps: LampGrid)] = [], placeOf: [Int] = []
    private var cycle: TimeCycle?, sea: MTLBuffer?
    private(set) var missing: [String] = []
    var duration: Double { cut.file.duration }

    init(_ c: Cutscene, _ a: Assets, surroundings: Bool = true, parts who: Parts = [:], progress: ((String) -> Void)? = nil) {
        cut = c; assets = a; parts = who
        progress?("animation"); let n = c.file.sections.count; var k = [[String: AnimClip]](repeating: [:], count: n); let l = NSLock()
        DispatchQueue.concurrentPerform(iterations: n) { i in let x = a.lib.clips(c, section: i); l.lock(); k[i] = x; l.unlock() }
        clips = k
        progress?("models"); var jobs: [String: (CutModel, CutSection)] = [:]
        for s in c.file.sections { for m in s.models { jobs["\(m.model.lowercased())|\(s.variations[m.id] ?? [])|\(s.vehicleColors[m.id] ?? [])|\(s.pedProps[m.id] ?? [])"] = (m, s) } }
        let list = Array(jobs.values)
        DispatchQueue.concurrentPerform(iterations: list.count) { i in autoreleasepool {
            let g = a.model(list[i].0.model, c.episode, variation: list[i].1.variations[list[i].0.id] ?? [], paint: list[i].1.vehicleColors[list[i].0.id] ?? [], worn: list[i].1.pedProps[list[i].0.id] ?? [])
            if g.meshes.isEmpty { l.lock(); missing.append(list[i].0.model); l.unlock() }
        } }
        for x in Set(who.values) { _ = a.model(x.model, x.episode) }
        let root = a.lib.root; cycle = TimeCycle(root.appendingPathComponent(c.episode.rawValue + "pc/data/timecyc.dat")) ?? TimeCycle(root.appendingPathComponent("pc/data/timecyc.dat"))
        let wet = Water.read(root.appendingPathComponent("common/data/water.dat")); if !wet.isEmpty { sea = Renderer.shared.device.makeBuffer(bytes: wet, length: wet.count * 16) }
        if surroundings { progress?("surroundings"); show(surround()) }
    }
    typealias Surroundings = (places: [(batches: [StaticBatch], lamps: LampGrid)], placeOf: [Int])
    /// Puts the surroundings in. When the scene already plays, only on the main thread, where it is drawn.
    func show(_ s: Surroundings) { places = s.places; placeOf = s.placeOf }
    /// Loads the city around the scene. It can come after the rest. `told` hears how much of it is done, and answers whether to go on.
    func surround(_ told: (@Sendable (Double) -> Bool)? = nil) -> Surroundings {
        let c = cut, a = assets; var places: [(batches: [StaticBatch], lamps: LampGrid)] = [], placeOf: [Int] = []
        // Sections that share a place share its map. What to load follows the camera, which can travel a long way.
        var spots: [(offset: SIMD3<Float>, gone: [String], section: CutSection, eyes: [SIMD3<Float>])] = []
        for (i, s) in c.file.sections.enumerated() {
            let gone = s.removed.map { "\($0.1.lowercased()) \($0.0)" }.sorted(), k = spots.firstIndex { simd_distance($0.offset, s.offset) < 5 && $0.gone == gone } ?? spots.count
            if k == spots.count { spots.append((s.offset, gone, s, [])) }
            placeOf.append(k)
            if let cam = clips[i][s.camera.lowercased()] { for f in stride(from: Float(0), to: Float(cam.frames), by: 10) { if let p = cam.vector(f, Track.camPosition) {
                let e = s.offset + p; if !spots[k].eyes.contains(where: { simd_distance($0, e) < 8 }) { spots[k].eyes.append(e) } } } }
        }
        let all = Double(spots.count); for (k, s) in spots.enumerated() { places.append(a.surroundings(s.eyes.isEmpty ? [s.offset] : s.eyes, c.episode, removing: s.section.removed, told: told.map { t in { t((Double(k) + $0) / all) } })) }
        return (places, placeOf)
    }
    func batches(_ t: Double) -> [StaticBatch] { let i = section(t).0; return placeOf.indices.contains(i) ? places[placeOf[i]].batches : [] }
    var placeCount: Int { places.count }

    private func section(_ t: Double) -> (Int, Float) {
        let s = cut.file.sections, i = s.lastIndex { $0.start <= t + 1e-6 } ?? 0; return (i, Float(max(0, t - s[i].start) * 30))
    }
    /// ORIENT is deliberately unused: the animations are already in map axes (every matching door lines up without it).
    private func origin(_ s: CutSection) -> simd_float4x4 { trs(s.offset, noRotation) }

    /// Blending across a cut between shots would smear everything for one frame, so hold the last frame instead.
    private func frame(_ f: Float, _ cam: AnimClip?) -> Float {
        guard let cam, let a = cam.at(Int(f), Track.camPosition), let b = cam.at(Int(f) + 1, Track.camPosition) else { return f }
        var jump = simd_distance(a, b) > 0.35
        if let p = cam.at(Int(f), Track.camRotation), let q = cam.at(Int(f) + 1, Track.camRotation), abs(simd_dot(p, q)) < 0.996 { jump = true }
        if let p = cam.at(Int(f), Track.fov), let q = cam.at(Int(f) + 1, Track.fov), abs(p.x - q.x) > 3 { jump = true }
        return jump ? f.rounded(.down) : f
    }

    func camera(_ t: Double) -> ViewCamera? {
        let (i, f0) = section(t), s = cut.file.sections[i]; guard i < clips.count, let c = clips[i][s.camera.lowercased()] else { return nil }
        let f = frame(f0, c), o = origin(s); guard let p = c.vector(f, Track.camPosition), let q = c.rotation(f, Track.camRotation) else { return nil }
        let e = o * SIMD4<Float>(p, 1); return ViewCamera(eye: .init(e.x, e.y, e.z), rotation: simd_quatf(o) * q, fov: c.vector(f, Track.fov)?.x ?? 45)
    }

    /// Who plays someone else's part. May only change where the scene is drawn.
    var parts: Parts { didSet { fits = [:] } }
    private var fits: [String: FaceFit?] = [:]
    /// Whoever plays a part, and whose it is if that is someone else.
    private func body(_ m: CutModel, _ s: CutSection) -> (GPUModel, Skeleton?) {
        let g = assets.model(m.model, cut.episode, variation: s.variations[m.id] ?? [], paint: s.vehicleColors[m.id] ?? [], worn: s.pedProps[m.id] ?? [])
        guard let a = parts[m.model.lowercased()] else { return (g, nil) }; let o = assets.model(a.model, a.episode); return o.meshes.isEmpty || o.skeleton == nil ? (g, nil) : (o, g.skeleton)
    }
    private func posed(_ s: Skeleton, _ usual: Skeleton?, _ clips: [AnimClip], _ face: AnimClip?, _ f: Float) -> [simd_float4x4] {
        guard let u = usual else { return s.pose(clips, f) }; var g = s.pose(inPlaceOf: u, clips, f); guard let face else { return g }
        let k = "\(ObjectIdentifier(s)) \(ObjectIdentifier(u)) \(ObjectIdentifier(face))"; let fit = fits[k] ?? { let x = FaceFit(face, from: u, to: s); fits[k] = .some(x); return x }(); fit?.apply(&g); return g
    }

    func actors(_ t: Double) -> [SceneItem] {
        let (i, f0) = section(t), s = cut.file.sections[i]; guard i < clips.count else { return [] }
        let k = clips[i], f = frame(f0, k[s.camera.lowercased()]), o = origin(s)
        return s.models.compactMap { m in
            guard let c = k[m.anim.lowercased()] else { return nil }
            let (g, usual) = body(m, s)
            var w = o; if let p = c.vector(f, Track.moverPosition) { w = w * trs(p, c.rotation(f, Track.moverRotation) ?? noRotation) }
            guard let sk = g.skeleton else { return SceneItem(model: g, world: w * trs(c.vector(f, Track.position) ?? .zero, c.rotation(f, Track.rotation) ?? noRotation), pose: nil) }
            var all = [c]; if let n = m.faceAnim, let x = k[n.lowercased()] { all.append(x) }
            let gone = Set((s.removedBones[m.id] ?? []).compactMap { id in sk.bones.firstIndex { $0.id == id } })
            return SceneItem(model: g, world: w, pose: posed(sk, usual, all, m.faceAnim.flatMap { k[$0.lowercased()] }, f), hidden: gone)
        }
    }

    private var runs: [Int: FxRun] = [:], ran = -1.0
    private lazy var plan: [(CutEffect, Int)] = cut.file.sections.enumerated().flatMap { i, s in s.effects.map { ($0, i) } }
    private let rain = Rain(); private var ground: Ground?, groundOf = -1, digging = false
    /// Smoke, blood, flashes and rain at a moment. Jumping to another moment works out how far each effect has got by then.
    func effects(_ t: Double, _ eye: SIMD3<Float>, weather: Weather? = nil) -> FxCloud? {
        let l = assets.effects, dt = t - ran, jumped = dt < 0 || dt > 0.5; ran = t; if jumped { runs = [:] }; let (now, f0) = section(t), s = cut.file.sections[now], k = clips.indices.contains(now) ? clips[now] : [:], f = frame(f0, k[s.camera.lowercased()])
        for (i, (e, sec)) in plan.enumerated() {
            guard e.start <= t, t < max(e.start, e.end) + 12 else { runs[i] = nil; continue }; let old = runs[i]; guard let r = old ?? l.find(e.name, cut.episode).map({ FxRun($0, l, at: matrix_identity_float4x4) }) else { continue }
            if sec == now, let w = holder(e, s, k, f) { r.world = w } else if old == nil { continue }
            r.on = !r.effect.loops || t <= max(e.end, e.start + 0.04); if old == nil { runs[i] = r; let gone = Float(t - e.start), late = Float(max(0, t - max(e.start + 0.04, e.end))); if r.effect.loops, late > 0 { r.on = true; r.step(min(gone - late, 6)); r.on = false; r.step(late) } else { r.step(min(gone, 8)) } } else { r.step(Float(dt)) }
        }
        var drops: [FxDot] = []; if let weather, Rain.amount(weather) > 0 { let p = placeOf.indices.contains(now) ? placeOf[now] : -1
            if p != groundOf, !digging { digging = true; let b = batches(t); DispatchQueue.global(qos: .userInitiated).async { [weak self] in let g = Ground(b, around: eye); DispatchQueue.main.async { self?.ground = g; self?.groundOf = p; self?.digging = false } } }
            if p == groundOf, let ground { drops = rain.dots(eye, time: t, weather, over: ground) } }
        return FxCloud(Array(runs.values), from: eye, rain: drops)
    }
    /// Where an effect sits: on a bone of someone in the scene, or in the scene itself.
    private func holder(_ e: CutEffect, _ s: CutSection, _ k: [String: AnimClip], _ f: Float) -> simd_float4x4? {
        let own = trs(e.at, simd_quatf(angle: e.turn.z, axis: [0, 0, 1]) * simd_quatf(angle: e.turn.y, axis: [0, 1, 0]) * simd_quatf(angle: e.turn.x, axis: [1, 0, 0])), o = origin(s)
        guard let m = s.models.first(where: { $0.id == e.model }), let c = k[m.anim.lowercased()] else { return e.model < 0 ? o * own : nil }
        let (g, usual) = body(m, s); var w = o
        if let p = c.vector(f, Track.moverPosition) { w = w * trs(p, c.rotation(f, Track.moverRotation) ?? noRotation) }
        guard let sk = g.skeleton else { return w * trs(c.vector(f, Track.position) ?? .zero, c.rotation(f, Track.rotation) ?? noRotation) * own }
        let b = sk.bones.firstIndex { $0.id == e.bone } ?? 0; return w * posed(sk, usual, [c], nil, f)[b] * own
    }

    /// Model names in the same order as `actors`.
    func actorNames(_ t: Double) -> [String] {
        let i = section(t).0; guard i < clips.count else { return [] }
        return cut.file.sections[i].models.filter { clips[i][$0.anim.lowercased()] != nil }.map(\.model)
    }

    func lights(_ t: Double) -> [LightU] {
        let (i, f0) = section(t), s = cut.file.sections[i]; guard i < clips.count else { return [] }
        let f = frame(f0, clips[i][s.camera.lowercased()]).rounded(.down), o = origin(s)
        return s.lights.compactMap { n in
            guard let c = clips[i][n.lowercased()], let p = c.vector(f, Track.position), let col = c.vector(f, Track.lightColor), let d = c.vector(f, Track.lightDirection),
                  let pow = c.vector(f, Track.lightIntensity)?.x, let r = c.vector(f, Track.lightFalloff)?.x, pow > 0, r > 0 else { return nil }
            let cone = c.vector(f, Track.lightCone)?.x ?? 60, w = o * SIMD4<Float>(p, 1), q = simd_normalize(o * SIMD4<Float>(d, 0))
            return LightU(posRange: .init(w.x, w.y, w.z, r), color: .init(col * min(pow, 30) * 0.12, 1), dirCos: .init(q.x, q.y, q.z, cos(min(cone, 89) * .pi / 180)))
        }
    }

    /// The same moment lit the way the game lights its city, with sun shadows, sky and sea. Nil when the game's table of light can't be read.
    func city(_ t: Double, _ cam: ViewCamera, hour: Float, weather: Weather) -> CityLook? {
        guard let cycle else { return nil }; let i = section(t).0, night = TimeCycle.night(hour); var light = cycle.at(hour, weather)
        // A cut to another shot changes the light at once; walking through a door does it over a moment.
        let old = last, turn = old.map { abs(simd_dot($0.cam.rotation.vector, cam.rotation.vector)) } ?? 0, jumped = old == nil || simd_distance(old!.cam.eye, cam.eye) > 1.5 || turn < 0.985
        if old == nil || simd_distance(roofAt, cam.eye) > 0.25 { roofAt = cam.eye; roofed = batches(t).contains { $0.indoors && ($0.above(cam.eye) ?? 99) < 30 } }
        let want: Float = roofed ? 1 : 0; inside = jumped ? want : inside + max(-0.05, min(0.05, want - inside)); last = (cam, t)
        let e = Self.E, o = Self.O; light.bloom *= o[0] + (e[0] - o[0]) * inside; light.grey *= o[1] + (e[1] - o[1]) * inside; let k = o[2] + (Self.K - o[2]) * inside
        light.grey *= 1 - inside * Self.gloom(night, weather)   // the exposure evens out every room, so night and bad weather have to be put back
        let own = lights(t).map { l in var l = l; let c = SIMD3(l.color.x, l.color.y, l.color.z) / 0.12; l.color = .init(c * k, 1); return l }
        return CityLook(light: light, sun: TimeCycle.sun(hour), night: night, time: hour * 60, weather: weather, camera: cam, lamps: placeOf.indices.contains(i) ? places[placeOf[i]].lamps : nil, water: sea, nearWater: inside < 1, drift: Float(t), spots: own, reach: [6, 45, 340], jumped: jumped, lampPower: 1 - (1 - e[2]) * inside)
    }
    /// How much darker a room is at night, or by day with no sun outside.
    static func gloom(_ night: Float, _ w: Weather) -> Float { 0.42 * night + 0.14 * w.cover * (1 - night) }
    private var last: (cam: ViewCamera, t: Double)?, roofAt = SIMD3<Float>(repeating: 1e9), roofed = false, inside: Float = 0
    /// How strong a scene's own lights are next to the city's, and what a room does to glow, exposure and its lamps, which are tuned for streets. `O` is the same outdoors: glow, exposure and the scene's lights, so faces and sunlit ground don't burn out.
    private static let K: Float = 0.28, E: [Float] = [0.3, 0.95, 0.5], O: [Float] = [0.5, 0.95, 0.15]

    func frameUniforms(_ cam: ViewCamera, aspect: Float) -> FrameU {
        var f = FrameU(); f.viewProj = cam.viewProj(aspect: aspect); f.eye = .init(cam.eye, 1); f.fog = .init(0.42, 0.47, 0.53, 900); return f
    }
    static let clear = (0.60, 0.66, 0.72)
}
