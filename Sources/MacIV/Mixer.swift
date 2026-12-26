import AVFoundation
import os
import simd

/// Adds up many sounds at once. The same code plays the sandbox live and writes the sound of a saved video.
final class Mixer: @unchecked Sendable {
    static let rate = 48000.0
    /// How loud a sound is on each side, how fast it plays, and how muffled it is (1 is clear).
    struct Aim { var left: Float, right: Float, speed: Double = 1, clear: Float = 1 }
    private struct Voice { let id: Int, sound: Sound, loop: Bool, mono: Bool; var at: Double, aim: Aim, l: Float, r: Float, speed: Double, a: Float = 0, b: Float = 0, dying = false, over = false }
    private struct State { var voices: [Voice] = [], gone: [Voice] = [], next = 1, volume: Float = 1, now: Float = 1, beat = 0.0, held = false }
    private let state: OSAllocatedUnfairLock<State>
    init() { var s = State(); s.voices.reserveCapacity(160); s.gone.reserveCapacity(160); state = OSAllocatedUnfairLock(uncheckedState: s) }

    /// Starts a sound. `from` is in seconds; a negative one waits that long first. `soft` fades it in.
    func start(_ s: Sound, _ aim: Aim, loop: Bool = false, mono: Bool = true, from: Double = 0, soft: Bool = false) -> Int {
        state.withLockUnchecked { q in guard q.voices.count < 150, !s.left.isEmpty else { return 0 }; let id = q.next; q.next += 1; q.voices.append(Voice(id: id, sound: s, loop: loop, mono: mono, at: from * s.rate, aim: aim, l: soft ? 0 : aim.left, r: soft ? 0 : aim.right, speed: aim.speed)); return id } }
    func aim(_ id: Int, _ a: Aim) { state.withLockUnchecked { q in if let i = q.voices.firstIndex(where: { $0.id == id }) { q.voices[i].aim = a } } }
    func stop(_ id: Int) { state.withLockUnchecked { q in if let i = q.voices.firstIndex(where: { $0.id == id }) { q.voices[i].dying = true } } }
    func place(_ id: Int, _ t: Double) { state.withLockUnchecked { q in if let i = q.voices.firstIndex(where: { $0.id == id }) { q.voices[i].at = t * q.voices[i].sound.rate } } }
    func time(_ id: Int) -> Double? { state.withLockUnchecked { q in q.voices.first { $0.id == id }.map { $0.at / $0.sound.rate } } }
    /// Says the picture is still moving, and lets go of finished sounds here rather than on the audio thread.
    func beat() -> Set<Int> { let (old, ids) = state.withLockUnchecked { q -> ([Voice], Set<Int>) in q.beat = CACurrentMediaTime(); let g = q.gone; q.gone = []; q.gone.reserveCapacity(160); return (g, Set(q.voices.map(\.id))) }; _ = old; return ids }
    var volume: Float { get { state.withLockUnchecked { $0.volume } } set { state.withLockUnchecked { $0.volume = newValue } } }
    /// Goes quiet while the picture stands still, for example behind other windows.
    func sleeps() { state.withLockUnchecked { $0.held = true } }
    var count: Int { state.withLockUnchecked { $0.voices.count } }

    func render(_ L: UnsafeMutablePointer<Float>, _ R: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n { L[i] = 0; R[i] = 0 }; guard n > 0 else { return }
        state.withLockUnchecked { q in
            let ease = 1 - exp(-Float(n) / Float(Self.rate) / 0.03), want: Float = q.held && CACurrentMediaTime() - q.beat > 0.4 ? 0 : q.volume, master = q.now + (want - q.now) * ease
            for k in q.voices.indices { Self.add(&q.voices[k], L, R, n, ease) }
            var i = 0; while i < q.voices.count { if q.voices[i].over { q.gone.append(q.voices.remove(at: i)) } else { i += 1 } }
            // Loud moments are rounded off instead of clipped.
            func soft(_ x: Float) -> Float { let a = abs(x); if a <= 0.7 { return x }; let y = 0.7 + 0.29 * (1 - exp(-(a - 0.7) / 0.29)); return x < 0 ? -y : y }
            for i in 0..<n { let g = q.now + (master - q.now) * Float(i) / Float(n); L[i] = soft(L[i] * g); R[i] = soft(R[i] * g) }; q.now = master
        }
    }
    private static func add(_ v: inout Voice, _ L: UnsafeMutablePointer<Float>, _ R: UnsafeMutablePointer<Float>, _ n: Int, _ ease: Float) {
        let total = v.sound.left.count, base = v.sound.rate / rate, tl = v.dying ? 0 : v.aim.left, tr = v.dying ? 0 : v.aim.right, l1 = v.l + (tl - v.l) * ease, r1 = v.r + (tr - v.r) * ease, s1 = v.speed + (v.aim.speed - v.speed) * Double(ease)
        let dl = (l1 - v.l) / Float(n), dr = (r1 - v.r) / Float(n), ds = (s1 - v.speed) / Double(n), clear = min(1, max(0.02, v.aim.clear)); var p = v.at, l = v.l, r = v.r, s = v.speed, a = v.a, b = v.b, done = false
        v.sound.left.withUnsafeBufferPointer { x in v.sound.right.withUnsafeBufferPointer { y in
            for i in 0..<n {
                if p >= 0 {
                    var k = Int(p); if k >= total { if v.loop { p -= Double(total) * (p / Double(total)).rounded(.down); k = min(Int(p), total - 1) } else { done = true; break } }
                    let f = Float(p - Double(k)), j = k + 1 < total ? k + 1 : (v.loop ? 0 : k); var u = x[k] + (x[j] - x[k]) * f, w = y[k] + (y[j] - y[k]) * f; if v.mono { u = (u + w) * 0.5; w = u }
                    a += (u - a) * clear; b += (w - b) * clear; L[i] += a * l; R[i] += b * r
                }
                p += base * s; l += dl; r += dr; s += ds
            } } }
        v.at = p; v.l = l1; v.r = r1; v.speed = s1; v.a = a; v.b = b; if done || (v.dying && l1 < 0.0008 && r1 < 0.0008) { v.over = true }
    }
}

/// Sends a mixer to the Mac's speakers.
final class Speakers {
    private let engine = AVAudioEngine(); private var watch: NSObjectProtocol?
    init(_ m: Mixer) {
        m.sleeps(); let f = AVAudioFormat(standardFormatWithSampleRate: Mixer.rate, channels: 2)!
        let node = AVAudioSourceNode(format: f) { _, _, n, list -> OSStatus in let o = UnsafeMutableAudioBufferListPointer(list); m.render(o[0].mData!.assumingMemoryBound(to: Float.self), o[min(1, o.count - 1)].mData!.assumingMemoryBound(to: Float.self), Int(n)); return noErr }
        engine.attach(node); engine.connect(node, to: engine.mainMixerNode, format: f); watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.start() }; start()
    }
    private func start() { if !engine.isRunning { try? engine.start() } }
    func stop() { if let watch { NotificationCenter.default.removeObserver(watch) }; watch = nil; engine.stop() }
    deinit { stop() }
}
