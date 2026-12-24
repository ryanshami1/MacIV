import Foundation
import simd

/// Command-line check of every cutscene: `MacIV --survey [name]`.
enum Survey {
    static func run(_ a: [String]) {
        guard let root = GameLibrary.bundledGuess.compactMap(GameLibrary.locate).first else { print("game not found"); return }
        do {
            let t0 = Date(), lib = try GameLibrary(root: root)
            print("\(lib.cutscenes.count) cutscenes in \(String(format: "%.2f", -t0.timeIntervalSinceNow)) s, \(lib.carColors.count) paint colours")
            let todo = lib.cutscenes.filter { a.isEmpty || a.contains($0.id) }, lock = NSLock()
            var notes = [String](repeating: "", count: todo.count)
            // One core is left free so the Mac stays usable.
            let queue = OperationQueue(); queue.maxConcurrentOperationCount = max(1, ProcessInfo.processInfo.activeProcessorCount - 1)
            for (ci, c) in todo.enumerated() { queue.addOperation { autoreleasepool {
                var p: [String] = [], worn: [String] = []
                if c.sound.isEmpty { p.append("no sound") }
                for s in c.sound { if let t = SoundTrack(s.entry, name: s.name) {
                        if t.mismatches > 0 { p.append("\(t.mismatches) audio chunks differ") }
                        if zip(t.left, t.right).allSatisfy({ abs($0) + abs($1) < 0.002 }) { p.append("audio is silent") }
                        if s.from + 0.5 > t.duration { p.append("audio too short") }
                    } else { p.append("audio unreadable") } }
                let subs = lib.subtitles(c); if subs.count < c.file.subtitles.count { p.append("\(c.file.subtitles.count - subs.count)/\(c.file.subtitles.count) subtitles without text") }
                for (i, s) in c.file.sections.enumerated() {
                    for (id, w) in s.pedProps { if let m = s.models.first(where: { $0.id == id })?.model.lowercased(), m != "player" { for x in w { worn.append("\(c.id) \(m) \(x.slot):\(x.index)") } } }
                    let k = lib.clips(c, section: i)
                    if k.isEmpty { p.append("section \(i): no animation file \(s.anim)"); continue }
                    if let cam = k[s.camera.lowercased()] { if cam.at(0, Track.camPosition) == nil { p.append("section \(i): camera without track") }
                        if abs(Double(cam.duration) - s.duration) > 0.1 { p.append("section \(i): length \(s.duration) vs \(cam.duration)") } } else { p.append("section \(i): no camera") }
                    for m in s.models { if k[m.anim.lowercased()] == nil { p.append("section \(i): no anim \(m.anim)") }
                        if lib.kind(m, c.episode) == .missing { p.append("no model \(m.model)") } }
                    for l in s.lights where k[l.lowercased()] == nil { p.append("section \(i): no light \(l)") }
                }
                if ProcessInfo.processInfo.environment["WORN"] != nil { lock.lock(); worn.forEach { print("worn", $0) }; lock.unlock() }
                if !p.isEmpty { lock.lock(); notes[ci] = c.id + " — " + p.joined(separator: "; "); lock.unlock() }
                if !a.isEmpty { print(c.file.duration, c.sound.map { "\($0.name) from \($0.from) at \($0.at)" }, subs.prefix(3).map(\.1), c.file.sections[0].models.map { "\($0.model):\(lib.kind($0, c.episode))" }) }
            } } }
            queue.waitUntilAllOperationsAreFinished()
            let n = notes.filter { !$0.isEmpty }; n.forEach { print($0) }
            print("\(n.count) of \(todo.count) with notes")
        } catch { print("error:", error.localizedDescription) }
    }
}
