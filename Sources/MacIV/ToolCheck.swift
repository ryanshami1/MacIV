import Foundation

/// `--tools [script name]`: reads every script, text table and collision file in the game, and writes the text tables again. With a name, prints that script.
enum ToolCheck {
    static func run(_ a: [String]) {
        guard let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) else { print("no game"); return }
        var bad = 0; func say(_ ok: Bool, _ s: String) { print(ok ? "ok  " : "BAD ", s); if !ok { bad += 1 } }; let lock = NSLock(), x = GameIndex(lib), all = lib.modelNames
        if let n = a.first { guard let i = x.items.first(where: { $0.file == n.lowercased() + ".sco" }), let s = Script(i.load(), lib.key) else { print("no such script"); return }; let w = World(lib, i.episode); print(ScriptText.read(s, model: { w.objectName($0) ?? all[$0] }, words: { lib.words($0, i.episode) }).text); return }

        let sco = x.items.filter { $0.kind == .script }; var lines = 0, lost = 0, off: [(Int, String)] = [], jumps = 0, unknown = Set<UInt32>(), unread: [String] = []
        DispatchQueue.concurrentPerform(iterations: sco.count) { i in autoreleasepool {
            guard let s = Script(sco[i].load(), lib.key) else { lock.lock(); unread.append(sco[i].name); lock.unlock(); return }; let t = ScriptText.read(s), n = t.text
            lock.lock(); lines += n.utf8.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }; lost += t.lost; if t.lost > 0 { off.append((t.lost, sco[i].name)) }; jumps += t.jumps; unknown.formUnion(t.unknown); lock.unlock() } }
        say(unread.isEmpty, "\(sco.count) scripts read, \(lines.formatted()) lines, \(jumps.formatted()) jumps left"); say(lost < lines / 1000, "\(lost) values didn't add up, in \(off.count) scripts \(off.sorted { $0.0 > $1.0 }.prefix(4))"); print("      commands without a name: \(unknown.count), with one: \(Natives.names.count)")

        let gxt = x.items.filter { $0.ext == "gxt" }; var same = 0, count = 0
        DispatchQueue.concurrentPerform(iterations: gxt.count) { i in let d = gxt[i].load(); guard var w = WordFile(d) else { return }; let ok = w.data() == d, n = w.tables.reduce(0) { $0 + $1.lines.count }
            let k = w.tables.count / 2; w.tables[k].lines[0].text = "A longer line than before ~n~ with é and ж"; guard let b = WordFile(w.data()) else { return }; let kept = zip(w.tables, b.tables).allSatisfy { a, b in a.name == b.name && zip(a.lines, b.lines).allSatisfy { $0.key == $1.key && $0.text == $1.text } && a.lines.count == b.lines.count }
            lock.lock(); if ok && kept { same += 1 } else { print("     ", gxt[i].name, ok, kept) }; count += n; lock.unlock() }
        say(same == gxt.count && same > 0, "\(same) of \(gxt.count) text files, \(count.formatted()) lines, come out byte for byte the same, and take a longer line")

        let col = x.items.filter { $0.kind == .collision }; var faces = 0, odd = 0, kinds = Set<Int>(), none: [String] = [], far = 0
        DispatchQueue.concurrentPerform(iterations: col.count) { i in autoreleasepool { guard let r = Resource(col[i].load()), let c = Collision(r, dictionary: col[i].ext == "wbd") else { lock.lock(); none.append(col[i].file); lock.unlock(); return }
            let n = c.shapes.reduce(0) { $0 + $1.triangles }; lock.lock(); faces += n; odd += c.odd; for s in c.shapes { kinds.formUnion(s.kinds); if s.pieces.contains(where: { $0.corners.contains { abs($0.x) > 6000 || abs($0.y) > 6000 || abs($0.z) > 3000 } }) { far += 1 } }; lock.unlock() } }
        say(none.isEmpty && far == 0, "\(col.count) collision files, \(faces.formatted()) triangles, kinds \(kinds.sorted()), \(none.count) empty or unreadable \(none.prefix(4)), \(far) out of the world"); say(odd < faces / 500, "\(odd) faces look another way than the game says"); say(Collision.materials(root).count > 100, "\(Collision.materials(root).count) surfaces have a name")
        print(bad == 0 ? "all good" : "\(bad) problems")
    }
}
