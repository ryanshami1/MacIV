import os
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
    /// The city's light, with shadows, sky and sea; without it the scene is lit in a plain way. The game's files don't say at what time a scene plays, so that is the user's choice, kept for each scene. A scene without one has the usual time and weather.
    @Published var effects = CutscenePlayer.kept("sceneEffects", true) { didSet { keep("sceneEffects", effects) } }
    @Published var hour: Float { didSet { if hour != oldValue { choose() } } }
    @Published var weather: Weather { didSet { if weather != oldValue { choose() } } }
    /// Whether this scene has a time and weather of its own.
    @Published private(set) var own = false
    private var settling = false
    private static var usual: (Float, Weather) { (kept("sceneHour", Float(12)), Weather(rawValue: kept("sceneWeather", 0)) ?? .extraSunny) }
    static func sky(_ id: String, in all: [String: [Float]]) -> (Float, Weather)? { guard let v = all[id], v.count == 2, (0..<24).contains(v[0]), let w = Weather(rawValue: Int(max(0, min(99, v[1])))) else { return nil }; return (v[0], w) }
    private static var skies: [String: [Float]] { (kept("sceneSkies", [String: [Double]]()) as [String: [Double]]).mapValues { $0.map(Float.init) } }
    private func choose() { guard !settling else { return }; own = true; var s = Self.skies; s[cut.id] = [hour, Float(weather.rawValue)]; keep("sceneSkies", s.mapValues { $0.map(Double.init) }) }
    /// Back to the usual time and weather.
    func forgetSky() { settling = true; (hour, weather) = Self.usual; settling = false; own = false; var s = Self.skies; s[cut.id] = nil; keep("sceneSkies", s.mapValues { $0.map(Double.init) }) }
    /// Makes this the usual one, for every scene that has none of its own.
    func useEverywhere() { keep("sceneHour", hour); keep("sceneWeather", weather.rawValue); own = false; var s = Self.skies; s[cut.id] = nil; keep("sceneSkies", s.mapValues { $0.map(Double.init) }) }
    private static var tests: Bool { CommandLine.arguments.contains("--unsaved") }
    private static func kept<T>(_ k: String, _ usual: T) -> T { tests ? usual : UserDefaults.standard.object(forKey: k) as? T ?? usual }
    private func keep(_ k: String, _ v: Any) { if !Self.tests { UserDefaults.standard.set(v, forKey: k) } }
    /// Who plays whom in this scene, which is kept for it.
    @Published private(set) var parts: Parts = [:]
    @Published private(set) var dressing = false
    private static var allParts: [String: [String: String]] { kept("sceneParts", [String: [String: String]]()) }
    static func kept(for id: String) -> Parts { (allParts[id] ?? [:]).compactMapValues { Actor($0) } }
    /// Their bodies are read first, so that the scene doesn't stop for it.
    func give(_ part: String?, to a: Actor?) {
        guard saving == nil else { return }; if let part { parts[part] = a } else { parts = [:] }; var s = Self.allParts; s[cut.id] = parts.isEmpty ? nil : parts.mapValues(\.text); keep("sceneParts", s)
        guard let stage else { return }; let p = parts, assets = stage.assets; dressing = true; Task { [weak self] in await Task.detached(priority: .userInitiated) { for x in Set(p.values) { _ = assets.model(x.model, x.episode) } }.value; guard let self, self.parts == p else { return }; stage.parts = p; self.dressing = false }
    }
    let photo = PhotoMode()
    @Published var clip: Clip?
    @Published var saving: Double?
    @Published private(set) var note = ""
    var stopSaving = false
    /// Tells the loading to stop when the scene is closed.
    private final class Quit: @unchecked Sendable { var now: Bool { get { on.withLock { $0 } } set { on.withLock { $0 = newValue } } }; private let on = OSAllocatedUnfairLock(initialState: false) }
    private let quit = Quit()
    /// The surroundings are in too.
    @Published private(set) var whole = false
    private(set) var sound: Sound?
    func say(_ s: String) { note = s; Task { try? await Task.sleep(for: .seconds(6)); if note == s { note = "" } } }
    private var aspect: Float = 1.6
    private let audio = AudioOut(), lines: [(Subtitle, String)]
    var camera = FreeCamera(), hasSound = false, tick = 0.0, closed = false
    /// Waits at this moment while playing, to take a picture of an exact frame.
    var hold: Double?
    var onExit: (() -> Void)?, onEnd: (() -> Void)?, log: ((String) -> Void)?
    private var frames = 0, worst = 0.0, drift = 0.0
    var duration: Double { cut.file.duration }
    var missing: [String] { stage?.missing ?? [] }

    init(_ c: Cutscene, _ assets: Assets, autoplay: Bool = true) {
        cut = c; lines = assets.lib.subtitles(c); let mine = Self.sky(c.id, in: Self.skies); (hour, weather) = mine ?? Self.usual; own = mine != nil
        parts = Self.kept(for: c.id); let who = parts
        Task { [weak self] in
            let say: @Sendable (String) -> Void = { s in Task { @MainActor in if self?.status != nil { self?.status = "loading " + s } } }
            async let sound = Task.detached(priority: .userInitiated) { Sound.timeline(c) }.value
            #if os(iOS)
            // A phone gets everything over Wi-Fi the first time. The scene waits for the city as long as some of it keeps coming.
            let quit = self?.quit ?? .init(), lost: @Sendable (Int) -> Bool = { ReadFile.allMisses != $0 && ReadFile.reachable?() == true && !quit.now }
            let s = await Task.detached(priority: .userInitiated) { () -> Stage in
                assets.turnPage(); var go = 0; while true { let before = ReadFile.allMisses, s = Stage(c, assets, surroundings: false, parts: who, progress: say); go += 1; if go == 4 || !lost(before) { return s }; Thread.sleep(forTimeInterval: 3.2) } }.value
            guard self?.closed == false else { return }; say("the city"); let part = OSAllocatedUnfairLock(initialState: (0, Date()))
            Task { var go = 0; while true { let before = ReadFile.allMisses
                let f = await Task.detached(priority: .userInitiated) { s.surround { d in let p = Int(d * 100), new = part.withLock { x in if p == x.0 { return false }; x = (p, Date()); return true }; if new { say("the city, \(p)%") }; return !quit.now } }.value
                if quit.now { return }; s.show(f); go += 1; if go == 4 || !lost(before) { break }; try? await Task.sleep(for: .seconds(3.2)) }; self?.whole = true }
            let x = await sound; while self?.whole == false, !quit.now, part.withLock({ -$0.1.timeIntervalSinceNow < 20 }) { try? await Task.sleep(for: .milliseconds(50)) }
            #else
            let s = await Task.detached(priority: .userInitiated) { Stage(c, assets, parts: who, progress: say) }.value, x = await sound
            #endif
            guard let self, !self.closed else { return }
            self.stage = s; self.sound = x; self.audio.load(x); let l = assets.lib; self.photo.name = { [weak self] in (self?.cut.name ?? "cutscene") + " photo" }; self.photo.guardFolder = { try Exporter.check($0, l) }
            self.photo.take = { [weak self] w in guard let self, let c = self.view(self.time) else { return nil }; let h = Int((Float(w) / self.aspect).rounded()) & ~1; var f = self.frame(self.time, c, aspect: Float(w) / Float(h)); f.focus = self.photo.focus; return f.picture(w, h) }
            self.hasSound = x != nil; self.silent = x == nil
            self.status = s.camera(0) == nil ? "the game has no animation for this scene, so it can't be played" : nil
            if autoplay, self.status == nil { self.play() }
        }
    }
    func close() { closed = true; quit.now = true; playing = false; stopSaving = true; audio.set(playing: false); audio.load(nil); stage = nil }

    func play() { guard stage != nil, status == nil else { return }; if time >= duration - 0.05 { seek(0) }; audio.seek(time); audio.set(playing: true); playing = true }
    func pause() { playing = false; audio.set(playing: false) }
    func toggle() { playing ? pause() : play() }
    func seek(_ t: Double) { time = max(0, min(duration, t)); shown = time; audio.seek(time); subtitle() }
    func text(_ t: Double) -> String { lines.last { $0.0.start <= t && t < $0.0.start + $0.0.length }?.1 ?? "" }
    /// Where the camera is at a moment: flown, or as the scene has it.
    func view(_ t: Double) -> ViewCamera? { free ? camera.view : stage?.camera(t) }
    func frame(_ t: Double, _ cam: ViewCamera, aspect: Float) -> SceneFrame {
        guard let stage else { return SceneFrame(frame: FrameU()) }; return SceneFrame(frame: stage.frameUniforms(cam, aspect: aspect), lights: stage.lights(t), items: stage.actors(t), batches: stage.batches(t), city: effects ? stage.city(t, cam, hour: hour, weather: weather) : nil, fx: stage.effects(t, cam.eye, weather: effects ? weather : nil))
    }
    func openPhoto() { guard let c = view(time), status == nil else { return }; pause(); clip = nil; free = true; photo.left = { [weak self] in self?.camera.fov = $0 }; photo.open(c.fov) }
    private func subtitle() {
        let l = text(time); if l != line { line = l }
    }

    func render(aspect: Float, dt: Double) -> SceneFrame? {
        guard let stage, saving == nil else { return nil }; self.aspect = aspect
        if playing {
            time += dt * speed
            if hasSound, audio.running {          // follow the sound card; nudge small differences, jump over big ones
                let d = audio.time - time; drift = max(drift, abs(d)); time += abs(d) > 0.12 ? d : d * 0.08
            }
            if let hold { time = min(time, hold) }
            if let c = clip, c.recording { if time < c.end, c.flight.last.map({ $0.t < time }) ?? true { clip!.flight.append(.init(t: time, eye: camera.eye, yaw: camera.yaw, pitch: camera.pitch, fov: camera.fov)) } else if time >= c.end { time = c.end; land(); say("camera recorded, now save the video") } }
            time = max(0, time); if time >= duration { time = duration; log?("finished at \(String(format: "%.2f", time)) of \(String(format: "%.2f", duration))"); pause(); shown = time; if let onEnd, clip == nil { Task { @MainActor in onEnd() } } }
            frames += 1; worst = max(worst, dt)
        }
        tick += dt
        if tick > 0.1 { tick = 0; if playing { shown = time }; subtitle() }
        if let log, playing, frames >= 60 { log(String(format: "t %.2f sound %.2f level %.3f worst frame %.0f ms drift %.0f ms", time, audio.time, audio.level, worst * 1000, drift * 1000)); frames = 0; worst = 0; drift = 0 }
        if free { camera.move(Float(dt)) }
        if photo.on { camera.fov = photo.fov }
        guard let cam = view(time) else { return nil }
        var f = frame(time, cam, aspect: aspect); if photo.on { f.focus = photo.focus }; return f
    }
    func drag(_ dx: Float, _ dy: Float, pan: Bool) { if free { camera.look(dx, dy) } }
    func scroll(_ d: Float) { if free { camera.pace = max(0.5, min(60, camera.pace * exp(d * 0.01))) } }
    func click(_ x: Float, _ y: Float) { if photo.on { photo.look(x, y) } }
    func key(_ k: UInt16, down: Bool, shift: Bool) -> Bool {
        camera.fast = shift
        if FreeCamera.codes.contains(k) { if down { if free { camera.keys.insert(k) } } else { camera.keys.remove(k) }; return true }
        guard down else { return true }
        if photo.on { switch k { case 53, 35: photo.on = false; case 4: photo.bare.toggle(); default: return false }; return true }
        if saving != nil { return true }
        switch k {
        case 35: openPhoto(); case 53 where clip != nil: if clip!.recording { land() } else { clip = nil }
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
    func show(_ g: GPUModel, keep: Bool = false, close: Float = 1) { model = g; if keep { return }; clip = nil
        // Vehicles keep their parts on bones, so measure those too.
        var c = g.center, r = g.radius; if let sk = g.skeleton, !g.wheelBones.isEmpty { let p = sk.bind.map { SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) }; c = p.reduce(.zero, +) / Float(p.count); r = max(r, 2.6) }
        orbit.frame(center: c, radius: r * close); if abs(orbit.yaw) > 100 { orbit.yaw = 0 } }
    /// Moves without starting over when the same clip is already on.
    func move(_ c: AnimClip) { if clip == nil { play(c) } }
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
        // Weapons and other loose things keep the spot their maker had them at in their first bone, often metres away.
        if pose == nil, let b = model.skeleton?.bind.first, model.wheelBones.isEmpty, !model.meshes.contains(where: \.skinned) { world.columns.3 = .init(-Self.spot(b), 1) }
        if let pose { let now = Self.spot(pose[hip]); world.columns.3 = .init(home - simd_select(middle, now, SIMD3<Int32>(travels.x ? -1 : 0, travels.y ? -1 : 0, travels.z ? -1 : 0)), 1) }
        return SceneFrame(frame: f, items: [SceneItem(model: model, world: world, pose: pose)])
    }
    /// Another view that turns along with this one.
    weak var twin: ModelStage?
    func follow(_ s: ModelStage) { orbit = s.orbit }
    func drag(_ dx: Float, _ dy: Float, pan: Bool) { orbit.drag(dx, dy, pan: pan); twin?.follow(self) }
    func scroll(_ d: Float) { orbit.zoom(d); twin?.follow(self) }
    func key(_ k: UInt16, down: Bool, shift: Bool) -> Bool { if k == 49, clip != nil { if down { playing.toggle() }; return true }; return false }
}
