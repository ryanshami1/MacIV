import AVFoundation
import os

/// Plays decoded sound with sample-accurate position, seeking and speed (pitch is kept).
final class AudioOut: @unchecked Sendable {
    private struct State { var sound: Sound?; var frame = 0.0; var on = false }
    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let engine = AVAudioEngine(), stretch = AVAudioUnitTimePitch(), rate = 48000.0
    private(set) var error: String?
    private var watch: NSObjectProtocol?

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!, rate = rate, state = state
        let source = AVAudioSourceNode(format: format) { silence, _, count, list -> OSStatus in
            let out = UnsafeMutableAudioBufferListPointer(list), n = Int(count)
            let l = out[0].mData!.assumingMemoryBound(to: Float.self), r = out[min(1, out.count - 1)].mData!.assumingMemoryBound(to: Float.self)
            let ok: Bool? = state.withLockIfAvailableUnchecked { s in
                guard s.on, let x = s.sound else { return false }
                let step = x.rate / rate, total = x.left.count
                x.left.withUnsafeBufferPointer { a in x.right.withUnsafeBufferPointer { b in
                    for i in 0..<n {
                        let k = Int(s.frame), f = Float(s.frame - Double(k))
                        if k >= 0, k + 1 < total { l[i] = a[k] + (a[k + 1] - a[k]) * f; r[i] = b[k] + (b[k + 1] - b[k]) * f } else { l[i] = 0; r[i] = 0 }
                        s.frame += step
                    }
                } }
                return true
            }
            if ok != true { for i in 0..<n { l[i] = 0; r[i] = 0 }; silence.pointee = true }
            return noErr
        }
        engine.attach(source); engine.attach(stretch)
        engine.connect(source, to: stretch, format: format); engine.connect(stretch, to: engine.mainMixerNode, format: format)
        // Plugging in headphones stops the engine; start it again.
        watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.start() }
        start()
    }
    deinit { if let watch { NotificationCenter.default.removeObserver(watch) }; engine.stop() }
    private func start() { if engine.isRunning { return }; do { try engine.start(); error = nil } catch { self.error = error.localizedDescription } }

    func load(_ s: Sound?) { state.withLockUnchecked { $0.sound = s; $0.frame = 0; $0.on = false }; stretch.reset() }
    func seek(_ t: Double) { state.withLockUnchecked { $0.frame = max(0, t) * ($0.sound?.rate ?? 1) }; stretch.reset() }
    func set(playing: Bool) { if playing { start() }; state.withLockUnchecked { $0.on = playing } }
    var speed: Float { get { stretch.rate } set { stretch.rate = newValue } }
    var volume: Float { get { engine.mainMixerNode.outputVolume } set { engine.mainMixerNode.outputVolume = newValue } }
    var running: Bool { engine.isRunning }
    /// What is being heard right now, in seconds, allowing for the output delay.
    var time: Double { let delay = (engine.outputNode.presentationLatency + stretch.latency) * Double(stretch.rate)
        return state.withLockUnchecked { s in s.frame / (s.sound?.rate ?? 1) - delay } }
    /// Loudest sample handed out around the current position; used to confirm sound is really flowing.
    var level: Float { state.withLockUnchecked { s in guard let x = s.sound else { return 0 }; let k = Int(s.frame); guard k >= 0, k < x.left.count else { return 0 }
        return x.left[k..<min(x.left.count, k + 1600)].reduce(0) { max($0, abs($1)) } } }
}

extension Sound {
    /// The full timeline of a cutscene, put together from the tracks it uses.
    static func timeline(_ c: Cutscene) -> Sound? {
        var rate = 32000.0, L: [Float] = [], R: [Float] = []
        for s in c.sound {
            guard let t = SoundTrack(s.entry, name: s.name), t.usable else { continue }
            if L.isEmpty { rate = t.rate; let n = Int(c.file.duration * rate) + 1; L = .init(repeating: 0, count: n); R = L }
            guard s.from.isFinite, s.at.isFinite, s.length.isFinite, (0..<36000).contains(s.from), (0..<36000).contains(s.at), s.length > 0 else { continue }
            let from = Int(s.from * t.rate), at = Int(s.at * rate), n = min(Int(min(s.length, 1e5) * rate), L.count - at, t.frames - from)
            if n > 0 { for i in 0..<n { L[at + i] = t.left[from + i]; R[at + i] = t.right[from + i] } }
        }
        return L.isEmpty ? nil : Sound(rate: rate, left: L, right: R)
    }
    /// 16-bit stereo WAV.
    var wav: Data {
        var d = Data(capacity: 44 + left.count * 4)
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + left.count * 4); d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(2); u32(Int(rate)); u32(Int(rate) * 4); u16(4); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(left.count * 4)
        var x = [Int16](repeating: 0, count: left.count * 2)
        for i in left.indices { x[2 * i] = Int16(max(-1, min(1, left[i])) * 32767); x[2 * i + 1] = Int16(max(-1, min(1, right[i])) * 32767) }
        x.withUnsafeBytes { d.append(contentsOf: $0) }; return d
    }
}
extension SoundTrack {
    /// False when the data is in some other format (Independence FM's user tracks) and would play as noise.
    var usable: Bool { mismatches * 20 <= max(1, frames / 4096 * channels) }
}
