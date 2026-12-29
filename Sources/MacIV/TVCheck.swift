import AppKit

/// `--tv raw <video> <first> <count> <pictures file> <sound file>`: unpacks some frames as plain numbers, to compare with another player.
enum TVCheck {
    static func run(_ a: [String]) {
        // `--tv stage`: the scenes that may be shows, with who is in them and how they begin.
        if a[0] == "stage" { guard let l = GameLibrary.guesses().compactMap(GameLibrary.locate).first.flatMap({ try? GameLibrary(root: $0) }) else { return }; for c in l.cutscenes where c.name.hasPrefix("show_") || c.name.hasPrefix("cm") { print(c.id, c.file.duration.clock, Set(c.file.sections.flatMap(\.models).filter { l.kind($0, c.episode) == .character }.map(\.model)).sorted(), l.subtitles(c).prefix(3).map(\.1)) } }
        if a[0] == "raw", a.count > 5 {
            let u = URL(fileURLWithPath: a[1]); guard let t = BinkTables(u.deletingLastPathComponent().deletingLastPathComponent()) ?? GameLibrary.guesses().compactMap(GameLibrary.locate).first.flatMap(BinkTables.init), let f = BinkFile(u) else { print("can't open it"); return }
            let p = BinkPicture(f, t), s = BinkSound(f), from = Int(a[2])!, n = min(f.frames, from + Int(a[3])!); print(f.width, f.height, f.frames, f.rate, f.sound as Any, "whole pictures:", (0..<f.frames).filter(f.whole).count, "starting at", f.start(from)); var v = Data(), w = Data(); let t0 = Date()
            for i in f.start(from)..<n { guard let k = f.packet(i) else { print("no frame", i); return }; p.read(k.picture); let q = s?.read(k.sound) ?? []; if i >= from { for x in p.now { for y in 0..<x.h { v.append(contentsOf: x.px[y * x.stride..<y * x.stride + x.w]) } }; if let c = q.first { for i in c.indices { for z in q { withUnsafeBytes(of: z[i]) { w.append(contentsOf: $0) } } } } } }
            print(String(format: "%.1f ms a frame", -t0.timeIntervalSinceNow * 1000 / Double(n - f.start(from)))); try? v.write(to: URL(fileURLWithPath: a[4])); try? w.write(to: URL(fileURLWithPath: a[5]))
        }
        // `--tv sheet <video> <from> <to> <count> <picture>`: an overview, with the time under each picture.
        if a[0] == "sheet", a.count > 5 {
            let u = URL(fileURLWithPath: a[1]); guard let t = GameLibrary.guesses().compactMap(GameLibrary.locate).first.flatMap(BinkTables.init), let f = BinkFile(u) else { print("can't open it"); return }
            let from = Double(a[2])!, to = min(f.seconds - 1, Double(a[3])!), n = Int(a[4])!, across = 10, w = 176, h = 132, down = (n + across - 1) / across, im = NSImage(size: NSSize(width: across * w, height: down * (h + 14))); im.lockFocus(); NSColor.black.setFill(); NSRect(origin: .zero, size: im.size).fill()
            for i in 0..<n {
                let share: Double = Double(i) / Double(max(1, n - 1)), time: Double = from + (to - from) * share, k = f.start(Int(time * f.rate)), p = BinkPicture(f, t); guard let q = f.packet(k) else { continue }; p.read(q.picture)
                let x = CGFloat((i % across) * w), top = CGFloat((i / across + 1) * (h + 14)), y: CGFloat = im.size.height - top; if let c = p.image() { NSImage(cgImage: c, size: .zero).draw(in: NSRect(x: x, y: y + 14, width: CGFloat(w - 2), height: CGFloat(h - 2))) }
                let at: Double = Double(k) / f.rate; NSAttributedString(string: at.clock, attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 11)]).draw(at: NSPoint(x: x + 2, y: y))
            }
            im.unlockFocus(); if let r = im.tiffRepresentation, let b = NSBitmapImageRep(data: r) { try? b.representation(using: .jpeg, properties: [.compressionFactor: 0.8])?.write(to: URL(fileURLWithPath: a[5])) }
        }
    }
}
