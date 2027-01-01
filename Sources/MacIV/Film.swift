import Foundation
import SwiftUI
import simd

/// A cutscene made by the player: who is where and doing what at which moment, where the camera is, and what is said.
struct Film: Codable, Equatable, Identifiable {
    struct Key: Codable, Equatable, Identifiable { var id = UUID(), time: Double, at: [Float], turn: Float, act: String, limbs: [String: [Float]]? = nil; var place: SIMD3<Float> { .init(at[0], at[1], at[2]) } }
    /// `glide` moves the camera here from the shot before instead of cutting to it.
    struct Shot: Codable, Equatable, Identifiable { var id = UUID(), time: Double, eye: [Float], yaw: Float, pitch: Float, fov: Float, glide = false }
    /// A sound: from someone in the scene, or over everything.
    struct Cue: Codable, Equatable, Identifiable { var id = UUID(), time: Double, length: Double, sound: String, title: String, volume: Float = 1, who: UUID? = nil }
    struct Line: Codable, Equatable, Identifiable { var id = UUID(), time: Double, length: Double, text: String }
    var id = UUID(), title = "untitled scene", length = 10.0, hour = 17.4, weather = Weather.extraSunny, episode = "", eye: [Float] = [], yaw: Float = 0, pitch: Float = 0
    var things: [Thing] = [], keys: [UUID: [Key]] = [:], shots: [Shot] = [], lines: [Line] = [], cues: [Cue]?

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/Scenes")
    var file: URL { Self.folder.appendingPathComponent(id.uuidString + ".json") }
    static func saved(_ folder: URL = Self.folder) -> [Film] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(Film.self, from: $0) } }.filter(\.sound).sorted { $0.title.lowercased() < $1.title.lowercased() } }
    /// Guards against files edited by hand.
    var sound: Bool { length > 0 && keys.values.allSatisfy { $0.allSatisfy { $0.at.count == 3 && ($0.limbs ?? [:]).values.allSatisfy { $0.count == 4 } } } && shots.allSatisfy { $0.eye.count == 3 } && (cues ?? []).allSatisfy { $0.time.isFinite && $0.length > 0 && $0.volume.isFinite } }

    // MARK: editing

    static let close = 0.04
    mutating func put(_ k: Key, _ thing: UUID) { var l = keys[thing] ?? []; if let i = l.firstIndex(where: { abs($0.time - k.time) < Self.close }) { var k = k; k.id = l[i].id; k.time = l[i].time; l[i] = k } else { l.append(k); l.sort { $0.time < $1.time } }; keys[thing] = l; length = max(length, k.time) }
    mutating func put(_ s: Shot) { if let i = shots.firstIndex(where: { abs($0.time - s.time) < Self.close }) { var s = s; s.id = shots[i].id; s.time = shots[i].time; s.glide = shots[i].glide; shots[i] = s } else { shots.append(s); shots.sort { $0.time < $1.time } } }
    mutating func remove(_ id: UUID) { for k in keys.keys { keys[k]?.removeAll { $0.id == id } }; shots.removeAll { $0.id == id }; lines.removeAll { $0.id == id }; cues?.removeAll { $0.id == id } }
    mutating func move(_ id: UUID, to t: Double) { let t = max(0, min(length, t))
        for k in keys.keys { if let i = keys[k]!.firstIndex(where: { $0.id == id }) { keys[k]![i].time = t; keys[k]!.sort { $0.time < $1.time } } }
        if let i = shots.firstIndex(where: { $0.id == id }) { shots[i].time = t; shots.sort { $0.time < $1.time } }; if let i = lines.firstIndex(where: { $0.id == id }) { lines[i].time = t; lines.sort { $0.time < $1.time } }; if let i = cues?.firstIndex(where: { $0.id == id }) { cues![i].time = t; cues!.sort { $0.time < $1.time } } }

    // MARK: playing

    /// What a person does between two keys. Someone who has somewhere to go walks or runs there by themself, and does the rest with the upper body.
    struct Stance: Equatable { var legs: String, upper: String?, since: Double, gone: Float, moving: Bool }
    struct State { var at: SIMD3<Float>, turn: Float, now: Stance, before: Stance?, fade: Float = 0, limbs: [String: (simd_quatf, Float)] = [:], moving = false }
    private static func still(_ a: String) -> String { a == "walk" || a == "run" ? "stand" : a }
    private static func curve(_ t: Double, _ times: [Double], _ v: [SIMD3<Float>], _ i: Int) -> SIMD3<Float> {
        let h = Float(times[i + 1] - times[i]); guard h > 0.001 else { return v[i + 1] }; let u = Float(t - times[i]) / h
        func slope(_ j: Int) -> SIMD3<Float> { guard j > 0, j + 1 < v.count, simd_distance(v[j], v[j - 1]) > 0.02, simd_distance(v[j], v[j + 1]) > 0.02 else { return .zero }; return (v[j + 1] - v[j - 1]) / max(0.01, Float(times[j + 1] - times[j - 1])) }
        let u2 = u * u, u3 = u2 * u; return v[i] * (2 * u3 - 3 * u2 + 1) + slope(i) * h * (u3 - 2 * u2 + u) + v[i + 1] * (3 * u2 - 2 * u3) + slope(i + 1) * h * (u3 - u2)
    }
    static func mix(_ a: Float, _ b: Float, _ u: Float) -> Float { var d = b - a; d -= (d / (2 * .pi)).rounded() * 2 * .pi; return a + d * u }
    static func ease(_ u: Float) -> Float { let x = max(0, min(1, u)); return x * x * (3 - 2 * x) }

    func state(_ t: Thing, _ time: Double) -> State {
        let k = keys[t.id] ?? []; func limbs(_ l: [String: [Float]]?) -> [String: simd_quatf] { (l ?? [:]).mapValues { simd_quatf(ix: $0[0], iy: $0[1], iz: $0[2], r: $0[3]) } }
        guard let first = k.first, let last = k.last else { return State(at: t.at, turn: t.turn, now: Stance(legs: Self.still(t.act), upper: nil, since: 0, gone: 0, moving: false), before: nil, limbs: limbs(t.limbs).mapValues { ($0, 1) }) }
        func yaw(_ i: Int) -> Float? { guard i >= 0, i + 1 < k.count else { return nil }; let d = k[i + 1].place - k[i].place, l = simd_length(SIMD2(d.x, d.y)), h = Float(k[i + 1].time - k[i].time); return l > 0.3 && l / max(h, 0.01) > 0.2 ? atan2(-d.x, d.y) : nil }
        func stance(_ i: Int, _ time: Double) -> Stance {
            var from = i; while from > 0, k[from - 1].act == k[i].act, yaw(from - 1) == nil { from -= 1 }; guard yaw(i) != nil else { return Stance(legs: Self.still(k[i].act), upper: nil, since: k[from].time, gone: 0, moving: false) }
            var gone: Float = 0, j = i - 1; while yaw(j) != nil { gone += simd_distance(k[j].place, k[j + 1].place); j -= 1 }; let d = simd_distance(k[i].place, k[i + 1].place), h = k[i + 1].time - k[i].time; gone += d * Float(max(0, min(1, (time - k[i].time) / h)))
            let a = k[i].act; return Stance(legs: a == "run" || Double(d) / h > 2.6 ? "run" : "walk", upper: ["stand", "walk", "run"].contains(a) ? nil : a, since: k[from].time, gone: gone, moving: true)
        }
        if time <= first.time { return State(at: first.place, turn: first.turn, now: Stance(legs: Self.still(first.act), upper: nil, since: first.time, gone: 0, moving: false), before: nil, limbs: limbs(first.limbs).mapValues { ($0, 1) }) }
        let i = k.lastIndex { $0.time <= time }!, a = k[i], b = i + 1 < k.count ? k[i + 1] : last, h = b.time - a.time, u = h > 0.001 ? Float((time - a.time) / h) : 1, s = Float(time - a.time), left = Float(b.time - time)
        var out = State(at: a.place, turn: a.turn, now: stance(i, time), before: i > 0 ? stance(i - 1, a.time) : nil); if i > 0, s < 0.28 { out.fade = 1 - Self.ease(s / 0.28) } else { out.before = nil }
        // Limbs set by hand glide from one key to the next, and back to the animation where only one key sets them.
        let la = limbs(a.limbs), lb = limbs(b.limbs), e = Self.ease(u); for n in Set(la.keys).union(lb.keys) { if let x = la[n], let y = lb[n] { out.limbs[n] = (simd_slerp(x, y, e), 1) } else if let x = la[n] { out.limbs[n] = (x, 1 - e) } else if let y = lb[n] { out.limbs[n] = (y, e) } }
        guard i + 1 < k.count else { return out }
        switch t.kind {
        case .person:
            out.at = a.place + (b.place - a.place) * u; if let y = yaw(i) { let from = yaw(i - 1) ?? a.turn; out.turn = Self.mix(from, y, Self.ease(s / 0.35)); if yaw(i + 1) == nil, left < 0.35 { out.turn = Self.mix(b.turn, out.turn, Self.ease(left / 0.35)) }; out.moving = true } else { out.turn = Self.mix(yaw(i - 1) != nil ? a.turn : a.turn, b.turn, e) }
        case .object, .effect: out.at = Self.curve(time, k.map(\.time), k.map(\.place), i); out.turn = Self.mix(a.turn, b.turn, u); out.moving = a.at != b.at
        case .car:
            let times = k.map(\.time), v = k.map(\.place); out.at = Self.curve(time, times, v, i); guard yaw(i) != nil else { out.turn = Self.mix(a.turn, b.turn, e); return out }; out.moving = true
            let x = max(a.time, min(b.time - 0.12, time - 0.06)), d = Self.curve(x + 0.12, times, v, i) - Self.curve(x, times, v, i); var y = simd_length(d) > 1e-5 ? atan2(-d.x, d.y) : yaw(i)!
            // A car told to go somewhere behind it backs up instead of spinning round.
            if cos(yaw(i)! - a.turn) < -0.5, cos(b.turn - a.turn) > 0 { y += .pi }
            if yaw(i - 1) == nil { y = Self.mix(a.turn, y, Self.ease(s / min(1.4, Float(h) / 2))) }; if yaw(i + 1) == nil { y = Self.mix(b.turn, y, Self.ease(left / min(1, Float(h) / 2))) }; out.turn = y
            var gone: Float = 0; let n = 16; for j in 0..<n { gone += simd_distance(Self.curve(a.time + Double(u) * h * Double(j) / Double(n), times, v, i), Self.curve(a.time + Double(u) * h * Double(j + 1) / Double(n), times, v, i)) }; out.now.gone = gone
        }
        return out
    }
    func view(_ time: Double) -> (eye: SIMD3<Float>, yaw: Float, pitch: Float, fov: Float)? {
        guard !shots.isEmpty else { return nil }; let i = shots.lastIndex { $0.time <= time } ?? 0, a = shots[i]; func eye(_ s: Shot) -> SIMD3<Float> { .init(s.eye[0], s.eye[1], s.eye[2]) }
        guard i + 1 < shots.count, shots[i + 1].glide, time > a.time else { return (eye(a), a.yaw, a.pitch, a.fov) }; let b = shots[i + 1], linear = Float((time - a.time) / max(0.001, b.time - a.time)), u = Self.ease(linear)
        // A run of glides is one smooth move.
        var lo = i, hi = i + 1; while lo > 0, shots[lo].glide { lo -= 1 }; while hi + 1 < shots.count, shots[hi + 1].glide { hi += 1 }; let run = Array(shots[lo...hi]), one = run.count == 2, at = Self.curve(time, run.map(\.time), run.map(eye), i - lo), w = one ? u : linear
        return (at, Self.mix(a.yaw, b.yaw, w), a.pitch + (b.pitch - a.pitch) * w, a.fov + (b.fov - a.fov) * w)
    }
    func line(_ time: Double) -> String? { lines.last { $0.time <= time && time < $0.time + $0.length }?.text }
}

/// The moment being shown. Kept apart so that playing only redraws what follows the time.
@MainActor final class FilmClock: ObservableObject { @Published var time = 0.0; @Published var playing = false; @Published var exporting: Double? }

extension SandboxStage {
    // MARK: scenes

    /// Starts a scene from what is in the sandbox now, or opens a saved one. The sandbox itself is kept aside and comes back afterwards.
    func open(_ f: Film?) {
        if film != nil { closeFilm() }; closeQuest(); if walking { walking = false }; outside = settledThings; flowing = false; brush = nil; chosen = nil; drawing = false; posing = false; crowd.recallAll(); forgetWalkers(); undo = []
        if let f { film = f; things = f.things; hour = f.hour; weather = f.weather; episode = Episode(rawValue: f.episode) ?? .iv; if f.eye.count == 3 { look(from: .init(f.eye[0], f.eye[1], f.eye[2]), f.yaw, f.pitch) } }
        else { var n = Film(); n.things = outside!; n.hour = hour; n.weather = weather; n.episode = episode.rawValue; let used = Set(Film.saved(filmFolder).map(\.title)); var i = 1; while used.contains("scene \(i)") { i += 1 }; n.title = "scene \(i)"; film = n; things = n.things }
        through = !(film?.shots.isEmpty ?? true); seek(0); keep()
    }
    func closeFilm() { guard film != nil else { return }; reel.playing = false; saveFilm(); film = nil; mark = nil; posing = false; through = false; chosen = nil; things = outside ?? []; outside = nil; undo = []; restart(); keep() }
    func saveFilm() {
        guard var f = film, savesFilms else { return }; f.things = things; f.hour = hour; f.weather = weather; f.episode = episode.rawValue; f.eye = [camera.eye.x, camera.eye.y, camera.eye.z]; f.yaw = camera.yaw; f.pitch = camera.pitch
        do { try FileManager.default.createDirectory(at: filmFolder, withIntermediateDirectories: true); try JSONEncoder().encode(f).write(to: filmFolder.appendingPathComponent(f.id.uuidString + ".json"), options: .atomic) } catch { say("the scene couldn't be saved: \(error.localizedDescription)") }
    }
    /// Shows a moment of the scene and puts everyone where they are then, ready to be moved.
    func seek(_ t: Double) { guard let f = film else { return }; reel.time = max(0, min(f.length, t)); through = !f.shots.isEmpty; settle() }
    func settle() { guard let f = film else { return }; for i in things.indices where !(f.keys[things[i].id] ?? []).isEmpty { let s = f.state(things[i], reel.time), k = f.keys[things[i].id]!, a = k.last { $0.time <= reel.time } ?? k[0]; things[i].at = s.at; things[i].turn = s.turn; things[i].act = a.act; let l = s.limbs.filter { $0.value.1 > 0.5 }.mapValues { [$0.0.vector.x, $0.0.vector.y, $0.0.vector.z, $0.0.vector.w] }; things[i].limbs = l.isEmpty ? nil : l } }
    func play() { guard let f = film else { return }; if reel.playing { reel.playing = false; settle(); return }; if reel.time >= f.length - 0.05 { reel.time = 0 }; posing = false; through = !f.shots.isEmpty; reel.playing = true }
    /// Every change to someone becomes a key at the moment being shown.
    func record(_ old: [Thing]) {
        guard var f = film else { return }; let t = reel.time; func key(_ x: Thing, _ t: Double) -> Film.Key { Film.Key(time: t, at: [x.x, x.y, x.z], turn: x.turn, act: x.act, limbs: x.limbs) }
        for x in things { guard let o = old.first(where: { $0.id == x.id }), o.at != x.at || o.turn != x.turn || o.act != x.act || o.limbs != x.limbs else { continue }; if (f.keys[x.id] ?? []).isEmpty, t > Film.close { f.put(key(o, 0), x.id) }; f.put(key(x, t), x.id) }
        for id in f.keys.keys where !things.contains(where: { $0.id == id }) { f.keys[id] = nil }; for i in (f.cues ?? []).indices { if let w = f.cues![i].who, !things.contains(where: { $0.id == w }) { f.cues![i].who = nil } }; if f != film { film = f }
    }
    func filmEdit(_ go: (inout Film) -> Void) { guard var f = film else { return }; push(); go(&f); film = f; settle(); keep() }
    func keyHere() { guard let t = picked else { return }; filmEdit { $0.put(Film.Key(time: reel.time, at: [t.x, t.y, t.z], turn: t.turn, act: t.act, limbs: t.limbs), t.id) } }
    func shoot() { let c = camera; filmEdit { $0.put(Film.Shot(time: reel.time, eye: [c.eye.x, c.eye.y, c.eye.z], yaw: c.yaw, pitch: c.pitch, fov: c.fov)) }; mark = film?.shots.first { abs($0.time - reel.time) < Film.close }?.id; through = true }
    func say() { let l = Film.Line(time: reel.time, length: 3, text: "new line"); filmEdit { $0.lines.append(l); $0.lines.sort { $0.time < $1.time } }; mark = l.id }
    /// Adds a sound at the moment shown. What someone says also becomes a subtitle.
    func sound(_ n: Shelf.Noise) {
        guard let f = film else { return }; let t = min(reel.time, max(0, f.length - 0.2)), q = Film.Cue(time: t, length: n.length, sound: n.id, title: n.title, volume: n.kind == .music || n.kind == .place ? 0.5 : 1, who: n.kind == .music || n.kind == .place || n.kind == .mine ? nil : picked?.id)
        filmEdit { f in f.cues = ((f.cues ?? []) + [q]).sorted { $0.time < $1.time }; if n.kind == .line || n.kind == .voice { f.length = min(600, max(f.length, (t + n.length).rounded(.up))) }; if n.said { f.lines.append(.init(time: t, length: max(1, n.length + 0.2), text: n.title)); f.lines.sort { $0.time < $1.time } } }; mark = q.id
    }
    func cue(_ go: (inout Film.Cue) -> Void) { guard let m = mark else { return }; filmEdit { f in if let i = f.cues?.firstIndex(where: { $0.id == m }) { go(&f.cues![i]) } } }
    func removeMark() { guard let m = mark else { return }; filmEdit { $0.remove(m) }; mark = nil }

    /// What the chosen person does in the whole scene, or how they stand in the sandbox, as a movement that can go into the game's animations.
    func movement() -> Motion? {
        guard let t = picked, t.kind == .person, let g = model(t)?.0, let s = g.skeleton, s.borrowed == nil else { return nil }
        guard let f = film else { guard let b = body else { return nil }; return Motion(s, [b.pose, b.pose]) }
        let was = reel.time; defer { reel.time = was }; let a = f.state(t, 0); let start = trs(a.at, simd_quatf(angle: a.turn, axis: [0, 0, 1])).inverse; var l: [[simd_float4x4]] = []
        for i in 0...Int(f.length * 30) { reel.time = Double(i) / 30; let x = acting(t, g, 0); guard let p = x.pose else { return nil }; let m = start * x.world; l.append(p.map { m * $0 }) }
        return Motion(s, l)
    }
    /// One of the scene's things as it looks at the moment shown.
    func acting(_ t: Thing, _ g: GPUModel, _ foot: Float) -> SceneItem {
        let f = film!, time = reel.time, s = f.state(t, time); var at = s.at
        // Whoever starts and ends on the ground stays on it in between.
        if s.moving, t.kind != .object, let k = f.keys[t.id], let gr = ground, let z = gr.below(at + [0, 0, 0.9], 2), let i = k.lastIndex(where: { $0.time <= time }), i + 1 < k.count, [k[i], k[i + 1]].allSatisfy({ q in gr.below(q.place + [0, 0, 0.6], 1.4).map { abs($0 - q.at[2]) < 0.12 } ?? false }) { at.z = z }
        guard t.kind == .person, let sk = g.skeleton else {
            if t.kind == .car { var c = Crowd.Car(look: t, at: at, yaw: s.turn, ways: []); c.spin = -s.now.gone / 0.34; let d = Crowd.heading(s.turn); if s.moving, let gr = ground, let a = gr.below(at + d * 1.4 + [0, 0, 1], 3), let b = gr.below(at - d * 1.4 + [0, 0, 1], 3), abs(a - b) < 1.6 { c.pitch = atan2(a - b, 2.8); c.at.z = (a + b) / 2 }
                if s.moving { let n = f.state(t, min(f.length, time + 0.15)); var b = n.turn - s.turn; b -= (b / (2 * .pi)).rounded() * 2 * .pi; let gone = max(0.3, simd_distance(n.at, s.at)); c.steer = max(-0.55, min(0.55, atan(b / gone * 2.7))) }
                // A helicopter's blades turn while it is off the ground.
                if crowd.kind(t.model) == .heli { c.pitch = 0; c.at = at; c.stood = s.moving || (ground?.below(at + [0, 0, 0.5], 400)).map { at.z - $0 > 0.6 } ?? true ? 1 : 0; c.spin = c.stood * Float((Double(time) * 34).truncatingRemainder(dividingBy: 2 * .pi)); let r = Crowd.rotors(g, c); return SceneItem(model: g, world: Crowd.place(c, foot), pose: r.pose, hidden: r.hidden, chosen: t.id == chosen && !reel.playing && reel.exporting == nil) }
                return SceneItem(model: g, world: Crowd.place(c, foot), pose: Crowd.wheels(g, spin: c.spin, steer: c.steer), chosen: t.id == chosen && !reel.playing && reel.exporting == nil) }
            return SceneItem(model: g, world: trs(at - [0, 0, foot], simd_quatf(angle: s.turn, axis: [0, 0, 1])), pose: nil, isWorld: t.kind == .object, chosen: t.id == chosen && !reel.playing && reel.exporting == nil) }
        let size = sk.borrowed?.scale ?? 1
        func layer(_ x: Film.Stance) -> (AnimClip, Float, (AnimClip, Float)?, simd_float4x4)? { guard let c = clip(t, x.legs) ?? clip(t, "stand") else { return nil }; let n = Double(max(1, c.frames - 1)); func at(_ c: AnimClip) -> Float { Float(max(0, time - x.since) * 30).truncatingRemainder(dividingBy: Float(max(1, c.frames - 1))) }
            var fr = at(c), shift = SIMD3<Float>(); if x.moving { let stride = max(0.3, c.vector(Float(c.frames - 1), Track.moverPosition).map { simd_length($0) } ?? 1.4) * size; fr = Float((Double(x.gone / stride) * n).truncatingRemainder(dividingBy: n)) }
            shift = (c.vector(fr, Track.moverPosition) ?? .zero) * size; if x.moving { shift.y = 0 }; return (c, fr, x.upper.flatMap { clip(t, $0) }.map { ($0, at($0)) }, trs(shift, c.rotation(fr, Track.moverRotation) ?? noRotation)) }
        guard let a = layer(s.now) else { return SceneItem(model: g, world: trs(at - [0, 0, foot], simd_quatf(angle: s.turn, axis: [0, 0, 1])), pose: nil, chosen: t.id == chosen) }; var body = a.3, from: ([AnimClip], Float, (AnimClip, Float)?, Float)?
        if s.fade > 0, let b = s.before, b.legs != s.now.legs || b.upper != s.now.upper, let x = layer(b) { from = ([x.0], x.1, x.2, s.fade); body.columns.3 = a.3.columns.3 + (x.3.columns.3 - a.3.columns.3) * s.fade }
        return SceneItem(model: g, world: trs(at - [0, 0, foot], simd_quatf(angle: s.turn, axis: [0, 0, 1])) * body, pose: sk.pose([a.0], a.1, upper: a.2, from: from, limbs: s.limbs, face: simd_distance(at, camera.eye) < 30 ? face(t, g, t.id, time) : []), chosen: t.id == chosen && !reel.playing && reel.exporting == nil && !posing)
    }
}
