import AVFoundation
import Foundation
import simd

extension CityCheck {
    /// `--clip <folder>`: saves pieces of a cutscene as videos and takes photos, then opens the files again to see what is in them.
    @MainActor static func clip(_ out: String) async {
        guard let lib = game, let c = lib.cutscenes.first(where: { $0.id == "intro" }) else { return }; let dir = URL(fileURLWithPath: out); var fails = 0
        func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { fails += 1 } }
        func spread(_ i: CGImage?) -> Double { guard let i else { return 0 }; var px = [UInt8](repeating: 0, count: 64 * 36); CGContext(data: &px, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.draw(i, in: CGRect(x: 0, y: 0, width: 64, height: 36)); let m = px.reduce(0) { $0 + Double($1) } / Double(px.count); return (px.reduce(0) { $0 + pow(Double($1) - m, 2) } / Double(px.count)).squareRoot() }
        /// How much neighbouring points differ: blur makes it smaller.
        func edges(_ i: CGImage) -> Double { let w = 960, h = 540; var px = [UInt8](repeating: 0, count: w * h); CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); var s = 0.0; for y in 0..<h { for x in 1..<w { s += abs(Double(px[y * w + x]) - Double(px[y * w + x - 1])) } }; return s / Double(w * h) }
        let p = CutscenePlayer(c, Assets(lib), autoplay: false); for _ in 0..<3000 where p.stage == nil { try? await Task.sleep(for: .milliseconds(20)) }; guard p.stage != nil else { check(false, "loaded"); return }; p.pause(); p.muted = false

        // Start and end can't cross.
        p.seek(20); p.openClip(); check(p.clip?.start == 20 && p.clip?.end == 30, "a new clip is ten seconds from here"); p.seek(22); p.markEnd(); check(p.clip?.end == 22, "end here"); p.seek(25); p.markStart(); check(p.clip.map { $0.start == 25 && $0.end >= 25.5 } ?? false, "start after the end moves the end"); p.seek(3); p.markEnd(); check(p.clip.map { $0.start < $0.end && $0.end == 3 } ?? false, "end before the start moves the start")

        // The scene's camera, with sound; then a flown one.
        func film(_ n: String, _ s: Double, _ e: Double, _ h: Int) async -> [CGImage] {
            p.clip?.start = s; p.clip?.end = e; p.clip?.height = h; let u = dir.appendingPathComponent(n + ".mp4"); try? FileManager.default.removeItem(at: u); let began = Date()
            do { try await p.export(to: u) } catch { check(false, "\(n): \(error)"); return [] }
            let a = AVURLAsset(url: u), length = (try? await a.load(.duration).seconds) ?? 0, v = try? await a.loadTracks(withMediaType: .video).first, size = (try? await v?.load(.naturalSize)) ?? .zero, sound = try? await a.loadTracks(withMediaType: .audio).first
            check(abs(length - (e - s)) < 0.1 && Int(size.height) == h, String(format: "%@: %.2f s, %.0f x %.0f, made in %.1f s", n, length, size.width, size.height, -began.timeIntervalSinceNow)); check((sound != nil) == (p.sound != nil), "\(n): sound \(sound != nil)")
            let g = AVAssetImageGenerator(asset: a); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero; var all: [CGImage] = []
            for q in [0.05, (e - s) / 2, e - s - 0.1] { if let i = try? await g.image(at: CMTime(seconds: q, preferredTimescale: 600)).image { all.append(i) } }; for (k, i) in all.enumerated() { Snapshot.write(i, dir.appendingPathComponent("\(n)-\(k).png")) }; check(all.count == 3 && all.allSatisfy { spread($0) > 8 }, "\(n): something to see in it"); return all
        }
        _ = await film("scene", 60, 62, 720)
        if let f = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: Mixer.rate, channels: 2)!, frameCapacity: 96000), let s = p.sound, let u = Optional(dir.appendingPathComponent("cut.m4a")) {
            try? FileManager.default.removeItem(at: u); do { let w = try AVAudioFile(forWriting: u, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Mixer.rate, AVNumberOfChannelsKey: 2]); _ = try Clip.cut(s, from: 60, count: 2, to: w) } catch { check(false, "sound: \(error)") }
            if let r = try? AVAudioFile(forReading: u) { try? r.read(into: f); var loud: Float = 0; for k in 0..<Int(f.frameLength) { loud = max(loud, abs(f.floatChannelData![0][k])) }; check(loud > 0.005 && loud <= 1.2, "sound in it, loudest \(loud)") } }
        p.seek(60); p.free = true; let v = p.camera; p.clip!.flight = [.init(t: 60, eye: v.eye, yaw: v.yaw, pitch: v.pitch, fov: v.fov), .init(t: 61, eye: v.eye + [0, 0, 1.5], yaw: v.yaw + 0.7, pitch: v.pitch, fov: v.fov)]
        let mid = p.clip!.view(60.5); check(mid.map { simd_distance($0.eye, v.eye + [0, 0, 0.75]) < 0.001 } ?? false && p.clip!.view(99).map { simd_distance($0.eye, v.eye + [0, 0, 1.5]) < 0.001 } ?? false, "the camera follows the flight and stays at its end")
        let flown = await film("flown", 60, 61, 720); if flown.count == 3 { check(abs(edges(flown[0]) - edges(flown[2])) > 0.01, "the flown camera moves") }

        // The recording itself: what the window does while the user flies.
        p.clip!.start = 60; p.clip!.end = 61; p.fly(); var n = 0; while p.clip?.recording == true, n < 600 { n += 1; p.camera.eye.x += 0.01; _ = p.render(aspect: 1.6, dt: 1.0 / 60); try? await Task.sleep(for: .milliseconds(4)) }
        check(p.clip?.recording == false && (p.clip?.flight.count ?? 0) > 10 && !p.playing, "recording stops by itself, \(p.clip?.flight.count ?? 0) points"); let l = p.clip?.flight ?? []; check(zip(l, l.dropFirst()).allSatisfy { $0.t < $1.t }, "its points are in order")

        // Stopping, and places it must not write to.
        let u = dir.appendingPathComponent("stopped.mp4"); p.clip?.end = 70; async let going: Bool = { do { try await p.export(to: u); return false } catch is CancellationError { return true } catch { return false } }(); while p.saving ?? 0 == 0 { try? await Task.sleep(for: .milliseconds(5)) }; p.stopSaving = true; let stopped = await going
        check(stopped && !FileManager.default.fileExists(atPath: u.path) && p.saving == nil, "stopping leaves no video"); let left = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(".maciv") }; check(left.isEmpty, "no leftovers \(left)")
        var refused = false; do { try await p.export(to: lib.root.appendingPathComponent("x.mp4")) } catch { refused = true }; check(refused && !FileManager.default.fileExists(atPath: lib.root.appendingPathComponent("x.mp4").path), "never into the game folder")

        // Photos.
        p.clip = nil; p.free = false; p.seek(75); p.effects = true; p.openPhoto(); _ = p.render(aspect: 16.0 / 9, dt: 0); p.photo.look(0.5, 0.5); _ = p.photo.take?(640); for _ in 0..<100 where p.photo.focus.blur == 0 { try? await Task.sleep(for: .milliseconds(10)) }
        check(p.photo.focus.blur > 0 && p.photo.focus.at > 0.1, String(format: "clicking focuses, %.2f m away", p.photo.focus.at)); var seen: [Bool: [Double]] = [:]
        for fancy in [true, false] { p.effects = fancy; for b in [Float(0), 1] { p.photo.focus.blur = b; p.photo.wide = 3840; let f = dir.appendingPathComponent("photo-\(fancy ? "city" : "plain")-\(b > 0 ? "blur" : "sharp").png")
            do { try p.photo.write(f) } catch { check(false, "photo: \(error)"); continue }; if let i = CGImageSourceCreateWithURL(f as CFURL, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) { check(i.width == 3840 && i.height == 2160 && spread(i) > 8, "photo \(i.width) x \(i.height)"); seen[fancy, default: []].append(edges(i)) } } }
        for (k, e) in seen where e.count == 2 { check(e[1] < e[0] * 0.97, String(format: "blur softens the %@ picture, %.2f to %.2f", k ? "city" : "plain", e[0], e[1])) }
        p.effects = true; p.photo.wide = 7680; let t = Date(), big = p.photo.take?(7680); check(big?.width == 7680 && spread(big) > 8, String(format: "8K in %.1f s", -t.timeIntervalSinceNow))
        var kept = false; do { try p.photo.write(lib.root.appendingPathComponent("x.png")) } catch { kept = true }; check(kept && !FileManager.default.fileExists(atPath: lib.root.appendingPathComponent("x.png").path), "no photo into the game folder"); let zoom = p.photo.fov; p.photo.fov = 12; _ = p.render(aspect: 1.6, dt: 0); p.photo.on = false; check(abs(p.camera.fov - zoom) < 0.01, "the zoom goes back"); p.close()
        print(fails == 0 ? "all good" : "\(fails) FAILED")
    }
}
