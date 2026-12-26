import AVFoundation
import AppKit
import CoreMedia
import Metal

extension SandboxStage {
    /// Draws the whole scene frame by frame into an .mp4, waiting for the city wherever the camera goes.
    func export(to u: URL, width: Int = 1920, height: Int = 1080) async throws {
        guard let f = film else { return }; reel.playing = false; reel.exporting = 0; let back = reel.time; defer { reel.exporting = nil; stopExport = false; seek(back) }
        let part = u.deletingLastPathComponent().appendingPathComponent(".maciv-" + UUID().uuidString + ".mp4"); defer { try? FileManager.default.removeItem(at: part) }
        let w = try AVAssetWriter(outputURL: part, fileType: .mp4), i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 16_000_000]])
        i.expectsMediaDataInRealTime = false; let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        w.add(i)
        // The sound is made along with the picture, one frame at a time, by the same code that plays it live.
        let ears = Ears(self), voice = part.deletingPathExtension().appendingPathExtension("m4a"), whole = part.deletingPathExtension().appendingPathExtension("both.mp4"); defer { for u in [voice, whole] { try? FileManager.default.removeItem(at: u) } }
        var song: AVAudioFile?, piece: AVAudioPCMBuffer?
        if let s = shelf, hearing { ears.shelf = s; ears.patient = true; song = try AVAudioFile(forWriting: voice, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Mixer.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 224_000]); piece = song.flatMap { AVAudioPCMBuffer(pcmFormat: $0.processingFormat, frameCapacity: 1600) }; let l = Set((f.cues ?? []).map(\.sound)); await Task.detached { for id in l { _ = s.read(id) } }.value }
        guard w.startWriting() else { throw w.error ?? CocoaError(.fileWriteUnknown) }; w.startSession(atSourceTime: .zero)
        let t = CityCheck.target(width, height, shared: true), n = max(1, Int((f.length * 30).rounded())); through = true
        for k in 0..<n {
            if stopExport { w.cancelWriting(); throw CocoaError(.userCancelled) }; reel.time = Double(k) / 30; var shown = compose(aspect: Float(width) / Float(height), dt: 1.0 / 30); var tries = 0
            while !settled || shown == nil, tries < 400 { tries += 1; try await Task.sleep(for: .milliseconds(20)); shown = compose(aspect: Float(width) / Float(height), dt: 0) }
            guard let shown, let cb = Renderer.shared.queue.makeCommandBuffer() else { throw CocoaError(.featureUnsupported) }; CityRenderer.shared.draw(cb, shown, to: t, dt: 1 / 30, settled: true)
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in cb.addCompletedHandler { _ in c.resume() }; cb.commit() }; if let e = cb.error { w.cancelWriting(); throw e }
            while !i.isReadyForMoreMediaData { if w.status == .failed { throw w.error ?? CocoaError(.fileWriteUnknown) }; try await Task.sleep(for: .milliseconds(3)) }
            var b: CVPixelBuffer?; if let p = a.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, p, &b) }; guard let b else { throw CocoaError(.fileWriteUnknown) }; CVPixelBufferLockBaseAddress(b, [])
            let row = CVPixelBufferGetBytesPerRow(b), base = CVPixelBufferGetBaseAddress(b)!; t.getBytes(base, bytesPerRow: row, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            if let s = f.line(reel.time), let c = CGContext(data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) { Self.write(s, c, width, height) }
            CVPixelBufferUnlockBaseAddress(b, []); if !a.append(b, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: 30)) { throw w.error ?? CocoaError(.fileWriteUnknown) }
            if let song, let piece, let d = piece.floatChannelData { ears.hear(1.0 / 30); for q in 0..<4 { ears.mixer.render(d[0] + q * 400, d[1] + q * 400, 400) }; piece.frameLength = 1600; try song.write(from: piece) }
            reel.exporting = Double(k + 1) / Double(n); if k % 4 == 0 { await Task.yield() }
        }
        i.markAsFinished(); await w.finishWriting(); if w.status != .completed { throw w.error ?? CocoaError(.fileWriteUnknown) }
        var done = part; if song != nil { song = nil; try await Self.join(part, voice, to: whole); done = whole }
        if FileManager.default.fileExists(atPath: u.path) { _ = try FileManager.default.replaceItemAt(u, withItemAt: done) } else { try FileManager.default.moveItem(at: done, to: u) }
    }
    /// Puts the picture and the sound into one file, without squeezing either again.
    private static func join(_ picture: URL, _ sound: URL, to u: URL) async throws {
        let a = AVURLAsset(url: picture), b = AVURLAsset(url: sound), all = AVMutableComposition(), length = try await a.load(.duration)
        guard let v = try await a.loadTracks(withMediaType: .video).first, let s = try await b.loadTracks(withMediaType: .audio).first, let x = all.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid), let y = all.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw CocoaError(.fileWriteUnknown) }
        try x.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: v, at: .zero); try y.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMinimum(length, try await b.load(.duration))), of: s, at: .zero)
        guard let e = AVAssetExportSession(asset: all, presetName: AVAssetExportPresetPassthrough) else { throw CocoaError(.fileWriteUnknown) }; e.outputURL = u; e.outputFileType = .mp4; await e.export(); if e.status != .completed { throw e.error ?? CocoaError(.fileWriteUnknown) }
    }
    private static func write(_ s: String, _ c: CGContext, _ w: Int, _ h: Int) {
        let g = NSGraphicsContext(cgContext: c, flipped: false), old = NSGraphicsContext.current; NSGraphicsContext.current = g; defer { NSGraphicsContext.current = old }; let p = NSMutableParagraphStyle(); p.alignment = .center; let shade = NSShadow(); shade.shadowColor = .black; shade.shadowBlurRadius = 6
        let t = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: CGFloat(h) / 27), .foregroundColor: NSColor.white, .paragraphStyle: p, .shadow: shade]), box = t.boundingRect(with: NSSize(width: Double(w) * 0.8, height: Double(h) * 0.4), options: .usesLineFragmentOrigin)
        t.draw(with: NSRect(x: Double(w) * 0.1, y: Double(h) * 0.06, width: Double(w) * 0.8, height: box.height), options: .usesLineFragmentOrigin)
    }
    func exportFilm() {
        guard let f = film else { return }; let p = NSSavePanel(); p.allowedContentTypes = [.mpeg4Movie]; p.nameFieldStringValue = f.title.replacingOccurrences(of: "/", with: "-") + ".mp4"; guard p.runModal() == .OK, let u = p.url else { return }
        Task { do { try await export(to: u); say("saved \(u.lastPathComponent)") } catch let e as CocoaError where e.code == .userCancelled { say("export stopped") } catch { say("the video couldn't be made: \(error.localizedDescription)") } }
    }
}

/// Every animation in the game, as "file/clip".
enum Moves {
    static func all(_ lib: GameLibrary) -> [String] {
        let f = lib.archive("pc/anim/anim.img").filter { $0.key.hasSuffix(".wad") }.sorted { $0.key < $1.key }, out = Box(count: f.count)
        DispatchQueue.concurrentPerform(iterations: f.count) { i in autoreleasepool { guard let r = Resource(f[i].value.load()) else { return }; let stem = String(f[i].key.dropLast(4)); let l = r.dictionary.map { stem + "/" + AnimClip(r, $0.1).name.lowercased() }.sorted(); out.set(i, l) } }
        return out.lists.flatMap { $0 }
    }
    private final class Box: @unchecked Sendable { var lists: [[String]]; let lock = NSLock(); init(count: Int) { lists = .init(repeating: [], count: count) }; func set(_ i: Int, _ l: [String]) { lock.lock(); lists[i] = l; lock.unlock() } }
}
