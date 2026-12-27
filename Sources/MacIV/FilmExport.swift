import AVFoundation
import CoreMedia
import Metal

extension SandboxStage {
    /// Draws the whole scene frame by frame into an .mp4, waiting for the city wherever the camera goes.
    func export(to u: URL, width: Int = 1920, height: Int = 1080) async throws {
        guard let f = film else { return }; reel.playing = false; reel.exporting = 0; let back = reel.time; defer { reel.exporting = nil; stopExport = false; seek(back) }
        let m = try Movie(beside: u, width, height), ears = Ears(self); defer { m.clean() }
        // The sound is made along with the picture, one frame at a time, by the same code that plays it live.
        var song: AVAudioFile?, piece: AVAudioPCMBuffer?
        if let s = shelf, hearing { ears.shelf = s; ears.patient = true; song = try m.song(); piece = song.flatMap { AVAudioPCMBuffer(pcmFormat: $0.processingFormat, frameCapacity: 1600) }; let l = Set((f.cues ?? []).map(\.sound)); await Task.detached { for id in l { _ = s.read(id) } }.value }
        let n = max(1, Int((f.length * 30).rounded())), heard = song != nil; through = true
        for k in 0..<n {
            if stopExport { throw CocoaError(.userCancelled) }; reel.time = Double(k) / 30; var shown = compose(aspect: Float(width) / Float(height), dt: 1.0 / 30); var tries = 0
            while !settled || shown == nil, tries < 400 { tries += 1; try await Task.sleep(for: .milliseconds(20)); shown = compose(aspect: Float(width) / Float(height), dt: 0) }
            guard let shown else { throw CocoaError(.featureUnsupported) }; try await m.add(k, shown, f.line(reel.time))
            if let song, let piece, let d = piece.floatChannelData { ears.hear(1.0 / 30); for q in 0..<4 { ears.mixer.render(d[0] + q * 400, d[1] + q * 400, 400) }; piece.frameLength = 1600; try song.write(from: piece) }
            reel.exporting = Double(k + 1) / Double(n); if k % 4 == 0 { await Task.yield() }
        }
        song = nil; try await m.finish(u, sound: heard)
    }
    func exportFilm() {
        guard let f = film else { return }; guard let u = Keep.place(f.title.replacingOccurrences(of: "/", with: "-") + ".mp4", .mpeg4Movie) else { return }
        Task { do { try await export(to: u); say("saved \(u.lastPathComponent)"); Keep.done(u) } catch let e as CocoaError where e.code == .userCancelled { say("export stopped") } catch { say("the video couldn't be made: \(error.localizedDescription)") } }
    }
}

/// Every animation in the game, as "file/clip".
enum Moves {
    /// Standing around.
    static func idle(_ lib: GameLibrary) -> AnimClip? { guard let f = lib.archive("pc/anim/anim.img")["move_m@generic.wad"], let r = Resource(f.load()) else { return nil }; return r.dictionary.lazy.map { AnimClip(r, $0.1) }.first { $0.name.lowercased() == "idle" } }
    static func all(_ lib: GameLibrary) -> [String] {
        let f = lib.archive("pc/anim/anim.img").filter { $0.key.hasSuffix(".wad") }.sorted { $0.key < $1.key }, out = Box(count: f.count)
        DispatchQueue.concurrentPerform(iterations: f.count) { i in autoreleasepool { guard let r = Resource(f[i].value.load()) else { return }; let stem = String(f[i].key.dropLast(4)); let l = r.dictionary.map { stem + "/" + AnimClip(r, $0.1).name.lowercased() }.sorted(); out.set(i, l) } }
        return out.lists.flatMap { $0 }
    }
    private final class Box: @unchecked Sendable { var lists: [[String]]; let lock = NSLock(); init(count: Int) { lists = .init(repeating: [], count: count) }; func set(_ i: Int, _ l: [String]) { lock.lock(); lists[i] = l; lock.unlock() } }
}
