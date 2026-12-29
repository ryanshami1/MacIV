import AVFoundation
import os

/// Sound on its way to the loudspeaker, for the radio and the television. It is asked for bit by bit, and how much was taken says what is heard right now. While a Mac is locked, or has no sound output, nobody asks, and nothing breaks.
final class Voice: @unchecked Sendable {
    private struct Bit { let left: [Float], right: [Float] }
    private struct State { var bits: [Bit] = [], bit = 0, at = 0, taken = 0, on = false }
    private let state = OSAllocatedUnfairLock(uncheckedState: State()), engine = AVAudioEngine(); private var source: AVAudioSourceNode?, rate = 0.0, watch: NSObjectProtocol?
    init() { watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in guard let self, self.state.withLockUnchecked({ $0.on }) else { return }; _ = self.start() } }
    deinit { if let watch { NotificationCenter.default.removeObserver(watch) }; engine.stop() }
    /// False when there is no sound output.
    @discardableResult func start() -> Bool { guard source != nil else { return false }; if !engine.isRunning { try? engine.start() }; return engine.isRunning }
    func stop() { set(false); engine.pause() }
    func tune(_ r: Double) {
        if r == rate { return }; engine.stop(); if let s = source { engine.detach(s) }; rate = r; let f = AVAudioFormat(standardFormatWithSampleRate: r, channels: 2)!, state = state
        let s = AVAudioSourceNode(format: f) { silence, _, count, list -> OSStatus in
            let out = UnsafeMutableAudioBufferListPointer(list), n = Int(count), l = out[0].mData!.assumingMemoryBound(to: Float.self), r = out[min(1, out.count - 1)].mData!.assumingMemoryBound(to: Float.self)
            let k = state.withLockIfAvailableUnchecked { s -> Int in
                guard s.on else { return 0 }; var k = 0
                while k < n, s.bit < s.bits.count { let left = s.bits[s.bit].left.count - s.at, m = min(n - k, left); if m > 0 { s.bits[s.bit].left.withUnsafeBufferPointer { l.advanced(by: k).update(from: $0.baseAddress! + s.at, count: m) }; s.bits[s.bit].right.withUnsafeBufferPointer { r.advanced(by: k).update(from: $0.baseAddress! + s.at, count: m) } }; k += m; s.at += m; if s.at >= s.bits[s.bit].left.count { s.bit += 1; s.at = 0 } }
                s.taken += k; return k } ?? 0
            for i in k..<n { l[i] = 0; r[i] = 0 }; if k == 0 { silence.pointee = true }; return noErr
        }
        source = s; engine.attach(s); engine.connect(s, to: engine.mainMixerNode, format: f)
    }
    func clear() { let old = state.withLockUnchecked { s -> [Bit] in let b = s.bits; s.bits = []; s.bit = 0; s.at = 0; s.taken = 0; return b }; _ = old }
    /// What has been heard is let go here, and not while the loudspeaker is waiting.
    func add(_ l: [Float], _ r: [Float]) { guard !l.isEmpty, l.count == r.count else { return }; let old = state.withLockUnchecked { s -> [Bit] in let b = Array(s.bits.prefix(s.bit)); s.bits.removeFirst(s.bit); s.bit = 0; s.bits.append(Bit(left: l, right: r)); return b }; _ = old }
    /// For checks: what the loudspeaker would get, without one. Comes after `tune` and before `start`.
    func silentRun(_ seconds: Double, _ during: (Int) -> Void) throws -> [Float] {
        let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!; try engine.enableManualRenderingMode(.offline, format: f, maximumFrameCount: 512); defer { engine.stop(); engine.disableManualRenderingMode() }; try engine.start(); var out: [Float] = []
        let b = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 512)!; while Double(out.count) < seconds * rate { during(out.count); guard try engine.renderOffline(512, to: b) == .success else { break }; out += UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)) }; return out
    }
    func set(_ on: Bool) { state.withLockUnchecked { $0.on = on } }
    var volume: Float { get { engine.mainMixerNode.outputVolume } set { engine.mainMixerNode.outputVolume = newValue } }
    var taken: Int { state.withLockUnchecked { $0.taken } }
    /// Seconds heard since the last jump, allowing for the way to the loudspeaker.
    var heard: Double { rate > 0 ? max(0, Double(taken) / rate - engine.outputNode.presentationLatency) : 0 }
}
