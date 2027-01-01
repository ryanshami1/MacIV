import Foundation

extension Edit {
    var on: Bool { !(off ?? false) }
    /// Whether two changes are about the same file, or one is the archive the other is in.
    static func same(_ a: Change, _ b: Change) -> Bool { let x = a.place.lowercased(), y = b.place.lowercased(); return x == y || x.hasPrefix(y + "/") || y.hasPrefix(x + "/") }
    /// Files of each change that a later one changes again, and the title of the one that wins.
    static func beaten(_ l: [Edit]) -> [UUID: [(place: String, by: Edit)]] {
        var last: [String: Edit] = [:], out: [UUID: [(String, Edit)]] = [:]
        for e in l.reversed() where e.on { for c in e.changes { let p = c.place.lowercased(); if let w = last[p] ?? c.archive.flatMap({ last[$0.lowercased()] }) { out[e.id, default: []].append((c.place, w)) } }; for c in e.changes where last[c.place.lowercased()] == nil { last[c.place.lowercased()] = e } }
        return out
    }
}

/// Switching changes on and off, putting them in another order and taking any one of them out, whatever came after it.
extension Workshop {
    func set(_ id: UUID, on: Bool) throws { try arrange { $0.map { ($0.id, $0.id == id ? on : $0.on) } } }
    /// The game as it was, with every mod still in the list; and back.
    func setAll(on: Bool) throws { try arrange { $0.map { ($0.id, on) } } }
    /// Puts a change behind (`by` 1) or before (-1) its neighbour. The later one wins.
    func move(_ id: UUID, by d: Int) throws {
        try arrange { l in var w = l.map { ($0.id, $0.on) }; guard let i = w.firstIndex(where: { $0.0 == id }), w.indices.contains(i + d) else { return w }; w.swapAt(i, i + d); return w }
    }
    /// What one change replaced and what it put there.
    func look(_ id: UUID, _ c: Change) throws -> (old: Data?, new: Data?) {
        lock.lock(); defer { lock.unlock() }; guard let e = state.edits.first(where: { $0.id == id }), let c = e.changes.first(where: { $0.place.lowercased() == c.place.lowercased() }) else { return (nil, nil) }; var r = Reader(self); let chain = state.edits.filter { e in e.on && e.changes.contains { $0.place.lowercased() == c.place.lowercased() } }
        if e.on { return (try kept(e, c.before), try after(e, c, chain, &r)) }; return (try r.now(c), try kept(e, c.after))
    }
    /// Everything a change puts into the game, for packing it as a mod.
    func writes(_ ids: Set<UUID>) throws -> [Write] {
        var out: [Write] = []; for e in edits.reversed() where ids.contains(e.id) { for c in e.changes { let d = try look(e.id, c).new; guard (d == nil) == (c.afterHash == nil) else { throw ViewerError("\(c.name) from “\(e.title)” is gone.") }; out.append(Write(archive: c.archive, name: c.name, data: d)) } }
        var seen = Set<String>(); return out.reversed().filter { seen.insert($0.place.lowercased()).inserted }.reversed()
    }

    private func kept(_ e: Edit, _ f: String?) throws -> Data? { try f.map { try Data(contentsOf: dir.appendingPathComponent(e.id.uuidString).appendingPathComponent($0), options: .mappedIfSafe) } }
    /// Reads files as they are in the game now, each archive's table once.
    private struct Reader { let shop: Workshop; var tables: [String: [String: FileEntry]] = [:]
        init(_ s: Workshop) { shop = s }
        mutating func now(_ c: Change) throws -> Data? {
            guard let a = c.archive else { let u = try shop.url(c.name); return FileManager.default.fileExists(atPath: u.path) ? try Data(contentsOf: u, options: .mappedIfSafe) : nil }
            if tables[a.lowercased()] == nil { tables[a.lowercased()] = FileManager.default.fileExists(atPath: try shop.url(a).path) ? try shop.contents(of: a) : [:] }; return tables[a.lowercased()]![c.name.lowercased()]?.load()
        } }
    /// What an active change put there: the next one on the same file kept it, or it's in the game.
    private func after(_ e: Edit, _ c: Change, _ chain: [Edit], _ r: inout Reader) throws -> Data? {
        guard c.afterHash != nil else { return nil }; if c.after != nil { return try kept(e, c.after) }; let p = c.place.lowercased(); let d: Data?
        if let i = chain.firstIndex(where: { $0.id == e.id }), i + 1 < chain.count { let n = chain[i + 1]; d = try kept(n, n.changes.first { $0.place.lowercased() == p }!.before) } else { d = try r.now(c) }
        guard let d, Self.hash(d) == c.afterHash else { throw ViewerError("\(c.name) isn't as “\(e.title)” left it: something else changed it since. Use “restore everything” to go back to the originals.") }; return d
    }

    /// Works out what the game has to look like for another list of changes, and does it in one go.
    func arrange(_ how: ([Edit]) -> [(UUID, Bool)]) throws {
        lock.lock(); defer { lock.unlock() }; let by = Dictionary(uniqueKeysWithValues: state.edits.map { ($0.id, $0) })
        let want = how(state.edits).compactMap { i, on -> Edit? in var e = by[i]; e?.off = on ? nil : true; return e }
        // Whole archives and files inside them don't mix, so there each change goes out and in by itself, the last one first.
        let old = state.edits.filter(\.on), new = want.filter(\.on), every = Array(Dictionary((old + new).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values), whole = Set(every.flatMap(\.changes).filter { $0.archive == nil }.map { $0.name.lowercased() })
        guard every.flatMap(\.changes).contains(where: { $0.archive.map { whole.contains($0.lowercased()) } ?? false }) else { return try step(want) }
        var k = 0; while k < min(old.count, new.count), old[k].id == new[k].id { k += 1 }
        for e in old[k...].reversed() { try step(state.edits.compactMap { x in var x = x; if x.id == e.id { x.off = true }; return x }) }
        // The records changed on the way, so only the order is taken from the plan.
        let fresh = Dictionary(uniqueKeysWithValues: state.edits.map { ($0.id, $0) }); try step(want.compactMap { e in var x = fresh[e.id]; x?.off = new[..<k].contains { $0.id == e.id } ? nil : true; return x })
        for e in new[k...] { try step(state.edits.map { x in var x = x; if x.id == e.id { x.off = nil }; return x }) }
    }

    private static func packed(_ c: Change) -> Bool { let n = c.name.lowercased(); return c.archive == nil && (n.hasSuffix(".img") || n.hasSuffix(".rpf")) }
    /// Whether an archive that was put in whole holds the same files again, though files in it were changed and put back, which moves them around.
    private func same(_ e: Edit, _ c: Change) throws -> Bool {
        guard Self.packed(c), let f = c.after else { return false }; let u = dir.appendingPathComponent(e.id.uuidString).appendingPathComponent(f), now = try contents(of: c.name), was = try c.name.lowercased().hasSuffix(".rpf") ? Archives.rpf(u, lib.key) : Archives.img(u, lib.key)
        return now.mapValues(\.size) == was.mapValues(\.size) && now.allSatisfy { $0.value.load() == was[$0.key]!.load() }
    }
    /// Before files in an archive change that a mod put in whole, keeps that archive as the mod had it. A clone, so it takes no space.
    func snapshot(_ w: [Write]) throws {
        for a in Set(w.compactMap { $0.archive?.lowercased() }) { for i in state.edits.indices where state.edits[i].on { for k in state.edits[i].changes.indices where Self.packed(state.edits[i].changes[k]) && state.edits[i].changes[k].name.lowercased() == a && state.edits[i].changes[k].after == nil && state.edits[i].changes[k].afterHash != nil {
            let u = try url(a); guard Self.hash(try Data(contentsOf: u, options: .mappedIfSafe)) == state.edits[i].changes[k].afterHash else { continue }; let n = UUID().uuidString, d = dir.appendingPathComponent(state.edits[i].id.uuidString); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try FileManager.default.copyItem(at: u, to: d.appendingPathComponent(n)); state.edits[i].changes[k].after = n } } }
    }

    private func step(_ want: [Edit]) throws {
        let old = state; var new = want, r = Reader(self)
        func chains(_ l: [Edit]) -> [String: [Edit]] { var o: [String: [Edit]] = [:]; for e in l where e.on { for c in e.changes { o[c.place.lowercased(), default: []].append(e) } }; return o }
        let a = chains(old.edits), b = chains(new); var writes: [Write] = [], marks: [Pending.Mark] = []
        func change(_ e: Edit, _ p: String) -> Change { e.changes.first { $0.place.lowercased() == p }! }
        for p in Set(a.keys).union(b.keys).sorted() where (a[p] ?? []).map(\.id) != (b[p] ?? []).map(\.id) {
            let ca = a[p] ?? [], cb = b[p] ?? [], any = change((ca.last ?? cb.last)!, p), now = try r.now(any), h = now.map(Self.hash)
            var broken = false
            if let t = ca.last { let c = change(t, p); if h != c.afterHash, try !same(t, c) { guard !t.finished, h == c.beforeHash else { throw ViewerError("\(c.name) was changed by something else since. Nothing was done; use “restore everything” to go back to the originals.") }; broken = true } }
            func put(_ e: Edit) throws -> Data? { let c = change(e, p); if ca.contains(where: { $0.id == e.id }) { if broken, e.id == ca.last?.id { throw ViewerError("“\(e.title)” was interrupted while it went in. Undo it first.") }; return try after(e, c, ca, &r) }
                let d = try kept(e, c.after); guard d.map(Self.hash) == c.afterHash else { throw ViewerError("\(c.name) from “\(e.title)” is gone. Undo that change and install it again.") }; return d }
            var last = try ca.first.map { try kept($0, change($0, p).before) } ?? now
            func save(_ d: Data?, _ e: Edit) throws -> String? { guard let d else { return nil }; let n = UUID().uuidString, u = dir.appendingPathComponent(e.id.uuidString); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); try d.write(to: u.appendingPathComponent(n)); return n }
            func set(_ e: Edit, _ f: (inout Change) throws -> Void) rethrows { let i = new.firstIndex { $0.id == e.id }!, k = new[i].changes.firstIndex { $0.place.lowercased() == p }!; try f(&new[i].changes[k]) }
            for e in cb { let d = try put(e), was = ca.first { $0.id == e.id }.map { change($0, p) }, hb = last.map(Self.hash)
                if was == nil || was!.beforeHash != hb { let f = try save(last, e); set(e) { $0.before = f; $0.beforeHash = hb } }; set(e) { if !Self.packed($0) { $0.after = nil } }; last = d }
            for e in new where !e.on && ca.contains(where: { $0.id == e.id }) { let f = try change(e, p).after ?? save(try put(e), e); set(e) { $0.after = f; $0.before = nil } }
            let to = last.map(Self.hash); if to != h { writes.append(Write(archive: any.archive, name: any.name, data: last)); marks.append(.init(archive: any.archive, name: any.name, hash: to)) }
        }
        do {
            if writes.isEmpty { state.edits = new; try save() }
            else { try run(writes, keep: nil) { _ in try JSONEncoder().encode(Pending(old: old, marks: marks)).write(to: pendingFile, options: .atomic); state.edits = new; try save() }; try? FileManager.default.removeItem(at: pendingFile) }
        } catch { state = old; try? save(); try? FileManager.default.removeItem(at: pendingFile); tidy(); throw error }
        tidy()
    }
    /// After a crash in the middle: keeps the new list if the game got that far, or goes back to the old one.
    func recover() throws {
        guard let d = try? Data(contentsOf: pendingFile), let p = try? JSONDecoder().decode(Pending.self, from: d) else { return }; var r = Reader(self)
        if !p.marks.allSatisfy({ m in ((try? r.now(Change(archive: m.archive, name: m.name, before: nil, beforeHash: nil, afterHash: nil))) ?? nil).map(Self.hash) == m.hash }) { state = p.old; try save() }
        try FileManager.default.removeItem(at: pendingFile); tidy()
    }
    /// Deletes kept files no change needs any more.
    private func tidy() {
        let f = FileManager.default; for n in (try? f.contentsOfDirectory(atPath: dir.path)) ?? [] { guard let id = UUID(uuidString: n) else { continue }; let u = dir.appendingPathComponent(n)
            guard let e = state.edits.first(where: { $0.id == id }) else { try? f.removeItem(at: u); continue }; let need = Set(e.changes.flatMap { [$0.before, $0.after] }.compactMap { $0 }); for x in (try? f.contentsOfDirectory(atPath: u.path)) ?? [] where !need.contains(x) { try? f.removeItem(at: u.appendingPathComponent(x)) } }
    }
}

extension PortMods.Mod {
    /// The name without the number that keeps it in its place.
    var title: String { PortMods.plain(name) }
}
/// Order and switches for Liberty Pro Max, which reads the folders by name, so a later name wins. What is off waits in a hidden folder it doesn't look into.
extension PortMods {
    static func plain(_ n: String) -> String { n.count > 3 && n.prefix(2).allSatisfy(\.isNumber) && n.dropFirst(2).first == " " ? String(n.dropFirst(3)) : n }
    private var shelf: PortMods { PortMods(dir.appendingPathComponent(".maciv-off")) }
    func resting() -> [Mod] { shelf.list() }
    private func free() throws { if Workshop.running() { throw ViewerError("The game is running. Quit it first, then try again.") } }
    func set(_ m: Mod, on: Bool, _ lib: GameLibrary) throws {
        try free(); let f = FileManager.default, from = (on ? shelf : self).dir.appendingPathComponent(m.name), to = (on ? self : shelf).dir.appendingPathComponent(m.name)
        if on, let c = clash(shelf.touches(m, lib.key), except: m.title, lib) { throw c }
        guard !f.fileExists(atPath: to.path) else { throw ViewerError("There's another “\(m.name)” that is \(on ? "on" : "off"). Take one of them out first.") }
        try f.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try f.moveItem(at: from, to: to)
        if (try? f.contentsOfDirectory(atPath: shelf.dir.path))?.filter({ $0 != ".DS_Store" }).isEmpty == true { try? f.removeItem(at: shelf.dir) }
    }
    func setAll(on: Bool, _ lib: GameLibrary) throws { for m in on ? resting() : list() { try set(m, on: on, lib) } }
    /// Moves a mod one place on, by numbering the folders.
    func move(_ m: Mod, by d: Int) throws {
        try free(); var l = list(); guard let i = l.firstIndex(where: { $0.name == m.name }), l.indices.contains(i + d) else { return }; l.swapAt(i, i + d); let f = FileManager.default, tmp = ".maciv-" + UUID().uuidString; var done: [(String, String)] = []
        func go(_ a: String, _ b: String) throws { if a == b { return }; try f.moveItem(at: dir.appendingPathComponent(a), to: dir.appendingPathComponent(b)); done.append((a, b)) }
        // Out of the way first, because the new names can be the old ones of others.
        do { for (k, x) in l.enumerated() { try go(x.name, "\(tmp)-\(k)") }; for (k, x) in l.enumerated() { try go("\(tmp)-\(k)", String(format: "%02d ", k + 1) + x.title) } }
        catch { for (a, b) in done.reversed() { try? f.moveItem(at: dir.appendingPathComponent(b), to: dir.appendingPathComponent(a)) }; throw error }
    }
    /// Files of each mod that a later one has too, with the title of the one that wins.
    func beaten(_ lib: GameLibrary) -> [String: [(place: String, by: String)]] {
        var last: [String: String] = [:], out: [String: [(String, String)]] = [:]; for m in list().reversed() { let t = touches(m, lib.key); for p in t.sorted() { if let w = last[p] { out[m.name, default: []].append((p, w)) } else { last[p] = m.title } } }; return out
    }
    /// The game and Liberty Pro Max look up what is in archives by name only, so two mods can't both bring the same one.
    func clash(_ t: Set<String>, except: String, _ lib: GameLibrary) -> ViewerError? {
        for m in list() where m.title.lowercased() != except.lowercased() { if let c = touches(m, lib.key).intersection(t).filter({ $0.hasPrefix("in archives: ") }).sorted().first { return ViewerError("“\(m.title)” already changes \(c.dropFirst(13)), and Liberty Pro Max can use only one of the two. Switch “\(m.title)” off first.") } }; return nil
    }
    /// What a mod brings, file by file: from its small archives only what's inside, from whole ones only what differs from the game.
    func writes(_ m: Mod, _ lib: GameLibrary, on: Bool = true) throws -> [Write] {
        let home = (on ? self : shelf).dir.appendingPathComponent(m.name); var out: [Write] = []
        for p in m.files { let l = p.lowercased(), k = Self.key(p), u = home.appendingPathComponent(p), real = lib.spelling(k)
            if l.hasSuffix(".img") { for (n, f) in try Archives.img(u, lib.key).sorted(by: { $0.key < $1.key }) { out.append(Write(archive: real, name: n, data: f.load())) } }
            else if l.hasSuffix(".rpf"), case let was = lib.archive(real), !was.isEmpty { for (n, f) in try Archives.rpf(u, lib.key).sorted(by: { $0.key < $1.key }) { let d = f.load(); if let w = was[n], w.size == f.size, w.load() == d { continue }; out.append(Write(archive: real, name: n, data: d)) } }
            else { out.append(Write(archive: nil, name: real, data: try Data(contentsOf: u, options: .mappedIfSafe))) } }
        return out
    }
}
extension GameLibrary {
    /// A path in the letters the install uses, as far as it exists.
    func spelling(_ p: String) -> String {
        var u = root, out: [String] = []; for c in p.split(separator: "/").map(String.init) { let n = (try? FileManager.default.contentsOfDirectory(atPath: u.path))?.first { $0.lowercased() == c.lowercased() } ?? c; out.append(n); u.appendPathComponent(n) }; return out.joined(separator: "/")
    }
    func now(_ w: Write) -> Data? { if let a = w.archive { return archive(a)[w.name.lowercased()]?.load() }; return try? Data(contentsOf: root.appendingPathComponent(w.name), options: .mappedIfSafe) }
}
