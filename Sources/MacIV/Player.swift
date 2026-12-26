import SwiftUI
import simd

/// Plays one cutscene: owns the clock, the sound and the camera.
@MainActor final class CutscenePlayer: ObservableObject, SceneSource {
    let cut: Cutscene
    @Published private(set) var status: String? = "loading"
    @Published private(set) var playing = false
    @Published private(set) var shown = 0.0           // clock for the interface, updated a few times a second
    @Published private(set) var line = ""
    @Published private(set) var silent = false
    @Published var speed = 1.0 { didSet { audio.speed = Float(speed) } }
    @Published var free = false { didSet { if free, !oldValue, let c = stage?.camera(time) { camera.start(from: c) } } }
    @Published var showText = true
    @Published var muted = false { didSet { audio.volume = muted || quiet ? 0 : 1 } }
    /// Plays without sound, whatever the button says, so tests don't disturb anyone.
    var quiet = false { didSet { audio.volume = muted || quiet ? 0 : 1 } }
    private(set) var stage: Stage?
    private(set) var time = 0.0
    private let audio = AudioOut(), lines: [(Subtitle, String)]
    private var camera = FreeCamera(), hasSound = false, tick = 0.0, closed = false
    /// Waits at this moment while playing, to take a picture of an exact frame.
    var hold: Double?
    var onExit: (() -> Void)?, onEnd: (() -> Void)?, log: ((String) -> Void)?
    private var frames = 0, worst = 0.0, drift = 0.0
    var duration: Double { cut.file.duration }
    var missing: [String] { stage?.missing ?? [] }

    init(_ c: Cutscene, _ assets: Assets, autoplay: Bool = true) {
        cut = c; lines = assets.lib.subtitles(c)
        Task { [weak self] in
            let say: @Sendable (String) -> Void = { s in Task { @MainActor in if self?.status != nil { self?.status = "loading " + s } } }
            async let sound = Task.detached(priority: .userInitiated) { Sound.timeline(c) }.value
            let s = await Task.detached(priority: .userInitiated) { Stage(c, assets, progress: say) }.value, x = await sound
            guard let self, !self.closed else { return }
            self.stage = s; self.audio.load(x); self.hasSound = x != nil; self.silent = x == nil
            self.status = s.camera(0) == nil ? "the game has no animation for this scene, so it can't be played" : nil
            if autoplay, self.status == nil { self.play() }
        }
    }
    func close() { closed = true; playing = false; audio.set(playing: false); audio.load(nil); stage = nil }

    func play() { guard stage != nil, status == nil else { return }; if time >= duration - 0.05 { seek(0) }; audio.seek(time); audio.set(playing: true); playing = true }
    func pause() { playing = false; audio.set(playing: false) }
    func toggle() { playing ? pause() : play() }
    func seek(_ t: Double) { time = max(0, min(duration, t)); shown = time; audio.seek(time); subtitle() }
    private func subtitle() {
        let l = lines.last { $0.0.start <= time && time < $0.0.start + $0.0.length }?.1 ?? ""; if l != line { line = l }
    }

    func render(aspect: Float, dt: Double) -> SceneFrame? {
        guard let stage else { return nil }
        if playing {
            time += dt * speed
            if hasSound, audio.running {          // follow the sound card; nudge small differences, jump over big ones
                let d = audio.time - time; drift = max(drift, abs(d)); time += abs(d) > 0.12 ? d : d * 0.08
            }
            if let hold { time = min(time, hold) }
            time = max(0, time); if time >= duration { time = duration; log?("finished at \(String(format: "%.2f", time)) of \(String(format: "%.2f", duration))"); pause(); shown = time; if let onEnd { Task { @MainActor in onEnd() } } }
            frames += 1; worst = max(worst, dt)
        }
        tick += dt
        if tick > 0.1 { tick = 0; if playing { shown = time }; subtitle() }
        if let log, playing, frames >= 60 { log(String(format: "t %.2f sound %.2f level %.3f worst frame %.0f ms drift %.0f ms", time, audio.time, audio.level, worst * 1000, drift * 1000)); frames = 0; worst = 0; drift = 0 }
        if free { camera.move(Float(dt)) }
        guard let cam = free ? camera.view : stage.camera(time) else { return nil }
        return SceneFrame(frame: stage.frameUniforms(cam, aspect: aspect), lights: stage.lights(time), items: stage.actors(time), batches: stage.batches(time))
    }
    func drag(_ dx: Float, _ dy: Float, pan: Bool) { if free { camera.look(dx, dy) } }
    func scroll(_ d: Float) { if free { camera.pace = max(0.5, min(60, camera.pace * exp(d * 0.01))) } }
    func key(_ k: UInt16, down: Bool, shift: Bool) -> Bool {
        camera.fast = shift
        if FreeCamera.codes.contains(k) { if down { if free { camera.keys.insert(k) } } else { camera.keys.remove(k) }; return true }
        guard down else { return true }
        switch k {
        case 49: toggle(); case 123: seek(time - 5); case 124: seek(time + 5); case 8: free.toggle(); case 53: onExit?()
        default: return false }
        return true
    }
}

/// A single model, optionally moving with an animation.
@MainActor final class ModelStage: ObservableObject, SceneSource {
    private var orbit = OrbitCamera(), model: GPUModel?
    private var clip: AnimClip?
    private(set) var time: Float = 0
    @Published var playing = true
    @Published private(set) var shown: Float = 0
    func show(_ g: GPUModel) { model = g; clip = nil
        // Vehicles keep their parts on bones, so measure those too.
        var c = g.center, r = g.radius; if let sk = g.skeleton, !g.wheelBones.isEmpty { let p = sk.bind.map { SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) }; c = p.reduce(.zero, +) / Float(p.count); r = max(r, 2.6) }
        orbit.frame(center: c, radius: r); if abs(orbit.yaw) > 100 { orbit.yaw = 0 } }
    func play(_ c: AnimClip) { clip = c; time = 0; playing = true; measure() }
    /// Clips can start anywhere and travel: keep the hips where the camera looks.
    private var hip = 0, home = SIMD3<Float>(), middle = SIMD3<Float>(), travels = (x: false, y: false, z: false)
    private func measure() {
        guard let sk = model?.skeleton, let c = clip, let h = sk.bones.firstIndex(where: { $0.id != 0 }) else { return }; hip = h; home = Self.spot(sk.bind[h])
        let n = max(1, c.frames), p = stride(from: 0, to: n, by: max(1, n / 40)).map { Self.spot(sk.pose([c], Float($0))[h]) }
        let lo = p.reduce(p[0]) { simd_min($0, $1) }, hi = p.reduce(p[0]) { simd_max($0, $1) }; middle = (lo + hi) / 2; let d = hi - lo; travels = (d.x > 0.6, d.y > 0.6, d.z > 0.6)
    }
    private static func spot(_ m: simd_float4x4) -> SIMD3<Float> { .init(m.columns.3.x, m.columns.3.y, m.columns.3.z) }
    func seek(_ t: Float) { time = t; shown = t }
    func render(aspect: Float, dt: Double) -> SceneFrame? {
        guard let model else { return nil }
        if let clip, playing { time += Float(dt) * 30; if time >= Float(clip.frames) { time = 0 }; if abs(shown - time) > 3 { shown = time } }
        let cam = orbit.view; var f = FrameU(); f.viewProj = cam.viewProj(aspect: aspect, near: max(0.005, orbit.distance * 0.01), far: orbit.distance * 60); f.eye = .init(cam.eye, 1)
        f.ambientTop = .init(0.75, 0.77, 0.8, 0); f.ambientBottom = .init(0.45, 0.43, 0.42, 0); let k = cam.rotation.act(simd_normalize([0.5, -1, 0.7])); f.keyDir = .init(k, 0)
        let pose = clip.flatMap { c in model.skeleton?.pose([c], time) }; var world = matrix_identity_float4x4
        if let pose { let now = Self.spot(pose[hip]); world.columns.3 = .init(home - simd_select(middle, now, SIMD3<Int32>(travels.x ? -1 : 0, travels.y ? -1 : 0, travels.z ? -1 : 0)), 1) }
        return SceneFrame(frame: f, items: [SceneItem(model: model, world: world, pose: pose)])
    }
    func drag(_ dx: Float, _ dy: Float, pan: Bool) { orbit.drag(dx, dy, pan: pan) }
    func scroll(_ d: Float) { orbit.zoom(d) }
    func key(_ k: UInt16, down: Bool, shift: Bool) -> Bool { if k == 49, clip != nil { if down { playing.toggle() }; return true }; return false }
}
