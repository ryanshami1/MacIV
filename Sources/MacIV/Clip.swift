import AVFoundation
import SwiftUI
import CoreMedia
import Metal
import simd
import UniformTypeIdentifiers

/// Writes pictures one after another into an .mp4, 30 a second, and joins the sound to them at the end.
@MainActor final class Movie {
    static let rate = 30
    let width: Int, height: Int, part: URL, voice: URL; private let whole: URL, w: AVAssetWriter, i: AVAssetWriterInput, a: AVAssetWriterInputPixelBufferAdaptor, t: MTLTexture
    init(beside u: URL, _ width: Int, _ height: Int) throws {
        self.width = width; self.height = height; part = u.deletingLastPathComponent().appendingPathComponent(".maciv-" + UUID().uuidString + ".mp4"); voice = part.deletingPathExtension().appendingPathExtension("m4a"); whole = part.deletingPathExtension().appendingPathExtension("both.mp4")
        w = try AVAssetWriter(outputURL: part, fileType: .mp4); i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 16_000_000 * width * height / 2_073_600]])
        i.expectsMediaDataInRealTime = false; a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        w.add(i); t = Renderer.target(width, height, shared: true); guard w.startWriting() else { throw w.error ?? CocoaError(.fileWriteUnknown) }; w.startSession(atSourceTime: .zero)
    }
    /// Adds one picture, with a line of text under it if there is one.
    func add(_ k: Int, _ f: SceneFrame, _ line: String?) async throws {
        guard let cb = Renderer.shared.queue.makeCommandBuffer() else { throw CocoaError(.featureUnsupported) }; f.draw(cb, to: t, dt: 1 / Float(Self.rate), settled: true)
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in cb.addCompletedHandler { _ in c.resume() }; cb.commit() }; if let e = cb.error { throw e }
        while !i.isReadyForMoreMediaData { if w.status == .failed { throw w.error ?? CocoaError(.fileWriteUnknown) }; try await Task.sleep(for: .milliseconds(3)) }
        var b: CVPixelBuffer?; if let p = a.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, p, &b) }; guard let b else { throw CocoaError(.fileWriteUnknown) }; CVPixelBufferLockBaseAddress(b, [])
        let row = CVPixelBufferGetBytesPerRow(b), base = CVPixelBufferGetBaseAddress(b)!; t.getBytes(base, bytesPerRow: row, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        if let line, !line.isEmpty, let c = CGContext(data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) { Self.write(line, c, width, height) }
        CVPixelBufferUnlockBaseAddress(b, []); if !a.append(b, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: CMTimeScale(Self.rate))) { throw w.error ?? CocoaError(.fileWriteUnknown) }
    }
    nonisolated func song() throws -> AVAudioFile { try AVAudioFile(forWriting: voice, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Mixer.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 224_000]) }
    /// Puts the finished film in its place. The sound file must be closed by then.
    func finish(_ u: URL, sound: Bool) async throws {
        i.markAsFinished(); await w.finishWriting(); if w.status != .completed { throw w.error ?? CocoaError(.fileWriteUnknown) }; var done = part; if sound { try await Self.join(part, voice, to: whole); done = whole }
        if FileManager.default.fileExists(atPath: u.path) { _ = try FileManager.default.replaceItemAt(u, withItemAt: done) } else { try FileManager.default.moveItem(at: done, to: u) }
    }
    /// Removes the unfinished files; does nothing to a finished film.
    func clean() { if w.status == .writing { w.cancelWriting() }; for u in [part, voice, whole] { try? FileManager.default.removeItem(at: u) } }
    /// Puts the picture and the sound into one file, without squeezing either again.
    private static func join(_ picture: URL, _ sound: URL, to u: URL) async throws {
        let a = AVURLAsset(url: picture), b = AVURLAsset(url: sound), all = AVMutableComposition(), length = try await a.load(.duration)
        guard let v = try await a.loadTracks(withMediaType: .video).first, let s = try await b.loadTracks(withMediaType: .audio).first, let x = all.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid), let y = all.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw CocoaError(.fileWriteUnknown) }
        try x.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: v, at: .zero); try y.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(length, try await b.load(.duration))), of: s, at: .zero)
        guard let e = AVAssetExportSession(asset: all, presetName: AVAssetExportPresetPassthrough) else { throw CocoaError(.fileWriteUnknown) }; e.outputURL = u; e.outputFileType = .mp4; await e.export(); if e.status != .completed { throw e.error ?? CocoaError(.fileWriteUnknown) }
    }
    private static func write(_ s: String, _ c: CGContext, _ w: Int, _ h: Int) {
        #if os(macOS)
        let g = NSGraphicsContext(cgContext: c, flipped: false), old = NSGraphicsContext.current; NSGraphicsContext.current = g; defer { NSGraphicsContext.current = old }; let p = NSMutableParagraphStyle(); p.alignment = .center; let shade = NSShadow(); shade.shadowColor = .black; shade.shadowBlurRadius = 6
        let t = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: CGFloat(h) / 27), .foregroundColor: NSColor.white, .paragraphStyle: p, .shadow: shade]), box = t.boundingRect(with: NSSize(width: Double(w) * 0.8, height: Double(h) * 0.4), options: .usesLineFragmentOrigin)
        t.draw(with: NSRect(x: Double(w) * 0.1, y: Double(h) * 0.06, width: Double(w) * 0.8, height: box.height), options: .usesLineFragmentOrigin)
        #else
        c.saveGState(); defer { c.restoreGState() }; c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1); UIGraphicsPushContext(c); defer { UIGraphicsPopContext() }; let p = NSMutableParagraphStyle(); p.alignment = .center; let shade = NSShadow(); shade.shadowColor = UIColor.black; shade.shadowBlurRadius = 6
        let t = NSAttributedString(string: s, attributes: [.font: UIFont.systemFont(ofSize: CGFloat(h) / 27), .foregroundColor: UIColor.white, .paragraphStyle: p, .shadow: shade]), box = t.boundingRect(with: CGSize(width: Double(w) * 0.8, height: Double(h) * 0.4), options: .usesLineFragmentOrigin, context: nil)
        t.draw(with: CGRect(x: Double(w) * 0.1, y: Double(h) * 0.94 - box.height, width: Double(w) * 0.8, height: box.height), options: .usesLineFragmentOrigin, context: nil)
        #endif
    }
}

/// A piece of a cutscene to save as a video. The camera is the scene's own, or one the user flew.
struct Clip {
    struct Shot { let t: Double, eye: SIMD3<Float>, yaw: Float, pitch: Float, fov: Float }
    var start: Double, end: Double, flight: [Shot] = [], recording = false, height = 1080
    static let least = 0.5
    func view(_ t: Double) -> ViewCamera? {
        guard let f = flight.first, let l = flight.last else { return nil }; let k = flight.firstIndex { $0.t > t } ?? flight.count, a = k == 0 ? f : flight[k - 1], b = k == flight.count ? l : flight[k], s = b.t > a.t ? Float(max(0, min(1, (t - a.t) / (b.t - a.t)))) : 0
        var c = FreeCamera(); c.eye = simd_mix(a.eye, b.eye, .init(repeating: s)); c.yaw = a.yaw + (b.yaw - a.yaw) * s; c.pitch = a.pitch + (b.pitch - a.pitch) * s; c.fov = a.fov + (b.fov - a.fov) * s; return c.view
    }
}

extension CutscenePlayer {
    func openClip() { guard stage != nil else { return }; photo.on = false; let s = min(time, max(0, duration - 1)); clip = Clip(start: s, end: min(duration, s + 10)) }
    func markStart() { guard var c = clip else { return }; c.start = min(time, duration - Clip.least); if c.end < c.start + Clip.least { c.end = min(duration, c.start + 10) }; c.flight = []; clip = c }
    func markEnd() { guard var c = clip else { return }; c.end = max(time, Clip.least); if c.start > c.end - Clip.least { c.start = max(0, c.end - 10) }; c.flight = []; clip = c }
    /// Plays the piece while the user flies the camera, and remembers the flight.
    func fly() { guard clip != nil else { return }; if clip!.recording { land(); return }; free = true; clip!.flight = []; clip!.recording = true; speed = 1; seek(clip!.start); play() }
    func land() { clip?.recording = false; pause() }

    func saveClip() {
        guard let c = clip else { return }; guard let u = Keep.place(Exporter.safe(cut.name) + " \(Int(c.start))-\(Int(c.end.rounded(.up))).mp4", .mpeg4Movie) else { return }
        Task { do { try await export(to: u); say("saved \(u.lastPathComponent)"); Keep.done(u, show: true) } catch is CancellationError { say("stopped, nothing was saved") } catch { say("the video couldn't be made: \(error.localizedDescription)") } }
    }
    /// Draws the piece picture by picture, so it comes out smooth however fast this Mac is.
    func export(to u: URL) async throws {
        guard let stage, let c = clip, saving == nil else { return }; try Exporter.check(u, stage.assets.lib); pause(); saving = 0; stopSaving = false; defer { saving = nil }
        let h = c.height, w = h * 16 / 9, m = try Movie(beside: u, w, h); defer { m.clean() }; let n = max(1, Int(((c.end - c.start) * Double(Movie.rate)).rounded())), still = free ? view(time) : nil
        for k in 0..<n {
            if stopSaving { throw CancellationError() }; let t = min(c.end, c.start + Double(k) / Double(Movie.rate)); guard let cam = c.view(t) ?? still ?? stage.camera(t) else { continue }
            var f = frame(t, cam, aspect: Float(w) / Float(h)); f.focus = nil; try await m.add(k, f, showText ? text(t) : nil); saving = Double(k + 1) / Double(n); if k % 4 == 0 { await Task.yield() }
        }
        var heard = false; if let s = sound, !muted { heard = try await Task.detached { try Clip.cut(s, from: c.start, count: Double(n) / Double(Movie.rate), to: m.song()) }.value }
        try await m.finish(u, sound: heard)
    }
}
extension Clip {
    /// Writes a piece of a sound, in the video's own rate.
    static func cut(_ s: Sound, from: Double, count: Double, to f: AVAudioFile) throws -> Bool {
        let rate = Mixer.rate, n = Int(count * rate); guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 4800), let d = b.floatChannelData else { return false }; var k = 0
        while k < n { let m = min(4800, n - k); for i in 0..<m { let p = (from + Double(k + i) / rate) * s.rate, j = Int(p), q = Float(p - Double(j)); if j + 1 < s.left.count { d[0][i] = s.left[j] + (s.left[j + 1] - s.left[j]) * q; d[1][i] = s.right[j] + (s.right[j + 1] - s.right[j]) * q } else { d[0][i] = 0; d[1][i] = 0 } }; b.frameLength = AVAudioFrameCount(m); try f.write(from: b); k += m }
        return true
    }
}
