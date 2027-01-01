import AppKit
import Foundation
import simd

/// A compiled mission script, just far enough to change which mission it names.
struct Script {
    private var head: Data, code: [UInt8], rest: Data; private let locked: Bool
    init?(_ raw: Data, _ key: GameKey) {
        let b = Blob(raw); guard raw.count > 24 else { return nil }; let n = b.int(4), m = b.u32(0); guard n > 0, 24 + n <= raw.count, m == 0x0E726373 || m == 0x0D524353 else { return nil }
        locked = m == 0x0E726373; head = raw.subdata(in: 0..<24); let c = raw.subdata(in: 24..<24 + n); code = [UInt8](locked ? key.decrypt(c) : c); rest = raw.subdata(in: (24 + n)..<raw.count)
    }
    var bytes: [UInt8] { code }
    /// Every word in the code with where it stands.
    func words() -> [(at: Int, text: String)] { read().words }
    /// Every command it gives the game, with how many values go in and come back.
    var commands: Set<[UInt32]> { read().commands }
    private func read() -> (words: [(at: Int, text: String)], commands: Set<[UInt32]>) {
        let long: [UInt8: Int] = [34: 4, 35: 4, 36: 4, 40: 2, 41: 4, 42: 4, 45: 6, 46: 4, 47: 3, 48: 2, 69: 1, 70: 1, 71: 1, 72: 1]; var i = 0, out: [(at: Int, text: String)] = [], told = Set<[UInt32]>()
        while i + 1 < code.count { let o = code[i]; if o == 66 { i += 2 + 8 * Int(code[i + 1]) } else if o == 67 { let n = Int(code[i + 1]), e = min(code.count, i + 2 + n); out.append((i, String(decoding: code[(i + 2)..<e].prefix { $0 != 0 }, as: UTF8.self))); i = e } else { if o == 45, i + 6 < code.count { told.insert([(0..<4).reduce(UInt32(0)) { $0 | UInt32(code[i + 3 + $1]) << UInt32(8 * $1) }, UInt32(code[i + 1]), UInt32(code[i + 2])]) }; i += 1 + (o >= 80 ? 0 : long[o] ?? 0) } }
        return (out, told)
    }
    /// Puts another word in place of one: the new one goes at the end of the script, with a jump there and back.
    mutating func replace(_ at: Int, _ new: String) {
        func jump(_ to: Int) -> [UInt8] { [34] + (0..<4).map { UInt8(truncatingIfNeeded: to >> (8 * $0)) } }; let n = Int(code[at + 1]) + 2; guard n >= 5 else { return }; let w = Array(new.utf8) + [0], to = code.count
        code += [67, UInt8(w.count)] + w + jump(at + n); code.replaceSubrange(at..<at + n, with: jump(to) + [UInt8](repeating: 0, count: n - 5))
    }
    /// Where the script says how many islands are open, and what it says: a number, or nil for one worked out on the way. The police block the bridges until it is 3.
    var islands: [(at: Int, size: Int, value: Int?)] {
        let set: [UInt8] = [45, 2, 0, 0x5B, 0x66, 0x64, 0x1B]; guard code.count > 12 else { return [] }
        return (0..<code.count - 12).compactMap { i in guard code[i] == 40, code[i + 1] == 0x6B, code[i + 2] == 1 else { return nil }; for n in [1, 2] where i + 3 + n + 7 <= code.count && Array(code[(i + 3 + n)..<(i + 10 + n)]) == set { return (i + 3, n, n == 1 ? Int(code[i + 3]) - 96 : code[i + 4] == 7 ? 96 - Int(code[i + 3]) : nil) }; return nil }
    }
    /// Opens all of them from the start and keeps them open.
    mutating func openBridges() { for s in islands { code.replaceSubrange(s.at..<s.at + s.size, with: s.size == 1 ? [99] : [93, 7]) } } // 3, or minus 3 turned round where there is room for two
    /// Has this script keep another one running. The game stores in a save where its main script pauses, and goes on from there; so what is added comes right after each pause and never pauses itself, and saves work the same with it and without it.
    mutating func keep(_ name: String) -> Int {
        let long: [UInt8: Int] = [34: 4, 35: 4, 36: 4, 40: 2, 41: 4, 42: 4, 45: 6, 46: 4, 47: 3, 48: 2, 69: 1, 70: 1, 71: 1, 72: 1]; func four(_ v: Int) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }; func value(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(code[at + $1]) << (8 * $1) } }
        var steps: [Int] = [], aims = Set<Int>(), i = 0; while i + 1 < code.count { steps.append(i); let o = code[i]; if [34, 35, 36, 46].contains(o), i + 4 < code.count { aims.insert(value(i + 1)) }
            if o == 66 { let n = Int(code[i + 1]); for k in 0..<n where i + 9 + 8 * k < code.count { aims.insert(value(i + 6 + 8 * k)) }; i += 2 + 8 * n } else if o == 67 { i += 2 + Int(code[i + 1]) } else { i += 1 + (o >= 80 ? 0 : long[o] ?? 0) } }
        let pause: [UInt8] = [45, 1, 0] + four(0x266716AC), word = [67, UInt8(name.utf8.count + 1)] + Array(name.utf8) + [0], old = code.count; func call(_ h: Int, _ take: UInt8, _ give: UInt8) -> [UInt8] { [45, take, give] + four(h) }; var done = 0
        for (k, p) in steps.enumerated() where p + 12 < old && Array(code[p..<p + 7]) == pause {
            // Enough whole steps to make room for a jump, none of them one that something else jumps to or that calls another part.
            var n = k + 1, ok = true; while ok, n < steps.count, steps[n] < p + 12 { ok = ![46, 47, 48, 66, 67].contains(code[steps[n]]) && (n == k + 1 || !aims.contains(steps[n])); n += 1 }; guard ok, n < steps.count else { continue }; let from = p + 7, to = steps[n], here = code.count
            let a = word + call(0x5A1C52C7, 1, 1) + [6], b = word + call(0x6FFE0DFD, 1, 0) + word + call(0x2A171915, 1, 1), c = word + [41] + four(1024) + call(0x4E2260B9, 2, 1) + [44] + word + call(0x09E405DB, 1, 0), end = here + a.count + b.count + c.count + 10
            let moved = Array(code[from..<to]); code.replaceSubrange(from..<to, with: [34] + four(here) + [UInt8](repeating: 0, count: to - from - 5)); code += a + [35] + four(end) + b + [35] + four(end) + c + moved + [34] + four(to); done += 1
        }
        return done
    }
    func data(_ key: GameKey) -> Data { var h = head; let n = code.count; for k in 0..<4 { h[4 + k] = UInt8(truncatingIfNeeded: n >> (8 * k)) }; return h + (locked ? key.encrypt(Data(code)) : Data(code)) + rest }
}

/// Opens a mission in the real game. The game itself is left as it is: a changed copy of its script archive goes into a folder of MacIV's own, where Liberty Pro Max also keeps
/// separate saves for it, so neither the installed game nor anyone's own saves are touched.
enum Play {
    static let id = "io.github.awis13.liberty-pro-max"
    static var app: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
    static let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/Play")
    private static let archive = "common/data/cdimages/script.img"
    /// Where the changed files go. When two mods bring the same file, the last one by name wins; for what is inside an archive it is the first one. So there are two folders, one before and one after everyone else's.
    static let mine = "gtaiv/drive_c/mods/~MacIV", first = "gtaiv/drive_c/mods/!!MacIV"
    static func prefix(_ e: Episode) -> String { switch e { case .iv: return "M_"; case .tlad: return "E1M_"; case .tbogt: return "E2M_" } }

    /// Writes the changed copy: the first mission of a new game becomes this one.
    static func prepare(_ m: Mission, _ lib: GameLibrary, in home: URL = home) throws {
        if m.number == 1 { try write(m.episode, lib, home) { _ in true }; return }
        try write(m.episode, lib, home) { s in let p = prefix(m.episode), w = s.words(); guard let a = w.firstIndex(where: { $0.text == p + "1" }), a + 1 < w.count, let b = w.firstIndex(where: { $0.text == p + "\(m.number)" }), b + 1 < w.count, m.id == m.episode.rawValue + w[b + 1].text.lowercased() else { return false }
            let label = w[b].text, script = w[b + 1].text; s.replace(w[a].at, label); s.replace(w[a + 1].at, script); return true }
    }
    /// The same with a script made by MacIV in place of the first mission.
    private static func prepare(_ made: Data, _ e: Episode, _ lib: GameLibrary, _ home: URL) throws {
        try write(e, lib, home, [ArchiveOp(name: "maciv.sco", data: made)]) { s in let w = s.words(); guard let a = w.firstIndex(where: { $0.text == prefix(e) + "1" }), a + 1 < w.count else { return false }; s.replace(w[a + 1].at, "maciv"); return true }
    }
    static func prepare(_ q: Quest, _ lib: GameLibrary, in home: URL = home) throws {
        let k = knower(lib, q.from); if let p = q.problem(k) { throw ViewerError("The mission isn't ready: " + p + ".") }; try prepare(q.compile(lib.key, outfit: q.from == .iv ? [] : Outfit.pieces(q.from), k), q.from, lib, home)
    }
    /// Free roaming, from a place in MacIV's sandbox and with what stands around there.
    static func prepare(sandbox q: Quest, _ e: Episode, _ lib: GameLibrary, gmod: [GmodGuest]? = nil, show: Int = 0, drive: UUID? = nil, files: [String: Data] = [:], in home: URL = home) throws {
        var q = q, kinds = Set<String>(); q.from = e; let knows = knower(lib, e); if let gmod { q.things = q.things.map { t in guard t.isGmod, let g = gmod.first(where: { $0.path == t.model }) else { return t }; var t = t; t.model = g.place; t.episode = ""; return t } }
        let near = q.things.filter { q.usable($0, knows) && hypot($0.x - q.start[0], $0.y - q.start[1]) < 150 }.sorted { hypot($0.x - q.start[0], $0.y - q.start[1]) < hypot($1.x - q.start[0], $1.y - q.start[1]) }
        q.things = Array(near.filter { let m = $0.model.lowercased(); if !kinds.contains(m), kinds.count == 14 { return false }; kinds.insert(m); return true }.prefix(40)); try prepare(q.compile(lib.key, free: true, gmod: gmod.map { GmodList(lib, guests: $0) }, show: show, outfit: Outfit.pieces(e), drive: drive, knows), e, lib, home)
        for (n, d) in files { let to = home.appendingPathComponent(mine + "/" + n); try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try d.write(to: to) }
        if let gmod, !gmod.isEmpty { let to = home.appendingPathComponent(first + "/" + PedPort.archive); try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true); try Rewriter.excerpt(gmod.flatMap(\.files), of: lib.root.appendingPathComponent(PedPort.archive), to: to, lib.key) }
    }
    static func prepare(_ c: Cutscene, _ lib: GameLibrary, in home: URL = home) throws { try prepare(Self.show(c, lib.key), c.episode, lib, home) }
    /// A script that plays one cutscene and then leaves the player in the city.
    static func show(_ c: Cutscene, _ key: GameKey) -> Data {
        let a = Assembler(), me = 1, index = 0, p = c.file.sections.first?.offset ?? .zero; func wait(_ ms: Int32) { a.int(ms); a.call(0x266716AC, 1, 0) }; func place() { a.float(p.x); a.float(p.y); a.float(p.z) }
        func until(_ hash: UInt32) { let again = a.label(), done = a.label(); a.mark(again); a.call(hash, 0, 1); a.not(); a.unless(done); wait(0); a.jump(again); a.mark(done) }
        a.enter(); wait(0); a.call(0x62E319C6, 0, 1); a.call(0x5996315E, 1, 1); a.set(index); a.get(index); a.address(me); a.call(0x511454A9, 2, 0)
        for _ in 0..<10 { a.get(me); place(); a.call(0x689D0F5F, 4, 0); wait(50) }
        a.word(c.name); a.call(0x53591DD7, 1, 0); until(0x5DE43980); a.int(0); a.call(0x4E68316C, 1, 0); a.call(0x1D8C324A, 0, 0); a.int(500); a.call(0x04D72200, 1, 0); until(0x4ECE1AD2); a.word(c.name); a.call(0x62EF058E, 1, 0)
        a.int(500); a.call(0x04D72200, 1, 0); a.get(index); a.int(1); a.call(0x1A6203EA, 2, 0); let rest = a.label(); a.mark(rest); wait(100); a.jump(rest); return a.script(locals: 8, key)
    }
    private static func clear(_ home: URL) throws { let f = FileManager.default; for n in [mine, first, "gtaiv/drive_c/mods/MacIV", "game"] { let u = home.appendingPathComponent(n); if f.fileExists(atPath: u.path) { try f.removeItem(at: u) } } }
    private static func write(_ e: Episode, _ lib: GameLibrary, _ home: URL, _ more: [ArchiveOp] = [], _ change: (inout Script) -> Bool) throws {
        try clear(home); let f = FileManager.default, file = e.rawValue + archive, to = home.appendingPathComponent(e == .iv ? first : "game").appendingPathComponent(file)
        guard let main = lib.archive(file)["main.sco"], var s = Script(main.load(), lib.key), change(&s) else { throw ViewerError("MacIV can't find where the game starts its missions.") }
        s.openBridges(); let others = ["elizabeta2.sco"].compactMap { n in lib.archive(file)[n].flatMap { Script($0.load(), lib.key) }.map { t in var t = t; t.openBridges(); return ArchiveOp(name: n, data: t.data(lib.key)) } }; let track = Tracker.on ? Tracker.files(&s, lib.key) : []
        if e == .iv { try f.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true) } else { try links(lib.root, home.appendingPathComponent("game"), around: file) }
        try f.copyItem(at: lib.root.appendingPathComponent(file), to: to); try f.setAttributes([.posixPermissions: 0o644], ofItemAtPath: to.path); try Rewriter.apply([ArchiveOp(name: "main.sco", data: s.data(lib.key))] + others + more + track, to: to, lib.key)
    }
    /// A folder that leads to the installed game's files, all but one, which is left out for a changed copy. Liberty Pro Max reads changed archives of the main game from its mods folder, but not those of the episodes.
    private static func links(_ game: URL, _ to: URL, around file: String) throws {
        let f = FileManager.default; var a = game, b = to, way = file.split(separator: "/").map(String.init)
        while !way.isEmpty { let next = way.removeFirst(); try f.createDirectory(at: b, withIntermediateDirectories: true); for n in try f.contentsOfDirectory(atPath: a.path) where n.lowercased() != next.lowercased() { try f.createSymbolicLink(at: b.appendingPathComponent(n), withDestinationURL: a.appendingPathComponent(n)) }; a.appendPathComponent(next); b.appendPathComponent(next) }
    }
    /// Sets aside saves from missions played before, so the game starts afresh, and brings the player's own picture and control settings along the first time.
    static func settle(_ home: URL = home) throws {
        let f = FileManager.default, user = "gtaiv/drive_c/Documents and Settings/Player/Local Settings/Application Data/Rockstar Games/GTA IV", here = home.appendingPathComponent(user), theirs = f.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(user)
        let mine = here.appendingPathComponent("Settings"), old = theirs.appendingPathComponent("Settings"); if !f.fileExists(atPath: mine.path), f.fileExists(atPath: old.path) { try f.createDirectory(at: here, withIntermediateDirectories: true); try f.copyItem(at: old, to: mine) }
        let aside = home.appendingPathComponent("earlier saves"); for u in (f.enumerator(at: here.appendingPathComponent("savegames"), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []) where u.lastPathComponent.uppercased().hasPrefix("SGTA") { try f.createDirectory(at: aside, withIntermediateDirectories: true); try f.moveItem(at: u, to: aside.appendingPathComponent("\(Int(Date().timeIntervalSince1970)) \(u.lastPathComponent)")) }
    }
    /// Lets the player's Liberty Pro Max mods work here too, unless they have mods switched off there. Only links are made and removed, never the mods themselves.
    static func bring(_ mods: PortMods, on: Bool, in home: URL = home) throws {
        let f = FileManager.default, here = home.appendingPathComponent("gtaiv/drive_c/mods"); try f.createDirectory(at: here, withIntermediateDirectories: true)
        for n in try f.contentsOfDirectory(atPath: here.path) { let u = here.appendingPathComponent(n); if (try? f.destinationOfSymbolicLink(atPath: u.path)) != nil { try f.removeItem(at: u) } }
        if on { for m in mods.list() where !f.fileExists(atPath: here.appendingPathComponent(m.name).path) { try f.createSymbolicLink(at: here.appendingPathComponent(m.name), withDestinationURL: mods.dir.appendingPathComponent(m.name)) } }
    }
    /// Which of the three games are here.
    static func games(_ lib: GameLibrary) -> [Episode] { Episode.allCases.filter { $0 == .iv || !lib.archive($0.rawValue + archive).isEmpty } }
    /// Tells which people, cars and objects there are in one of the games.
    static func knower(_ lib: GameLibrary, _ e: Episode) -> (Thing) -> Bool { var w: World?; return { t in let m = t.model.lowercased(); if t.kind == .object { if w == nil { w = World(lib, e) }; return w!.object(m) != nil }; return [".wdd", ".wft"].contains { lib.find(m + $0, e) != nil } } }
    /// A drive in one car, with its changes, on a long street.
    static func trial(_ c: Garage.Car, _ lib: GameLibrary) throws -> (Quest, UUID) {
        let roads = Roads(lib.archive("pc/data/cdimages/paths.img")); guard let l = roads.lane([904, -510, 16], within: 60) else { throw ViewerError("MacIV can't find a street to drive on.") }; let k = roads.links[l.link], d = roads.along(l.link), o = roads.nodes[k.from].at + d * l.along + [0, 0, 0.2], a = o + Roads.right(d) * 3, turn = atan2(-d.x, d.y)
        var q = Quest(); q.title = ""; q.start = [a.x, a.y, a.z]; q.turn = turn; q.hour = 13; let t = Thing(kind: .car, model: c.choice.model, episode: "", x: o.x, y: o.y, z: o.z, turn: turn); q.things = [t]; return (q, t.id)
    }
    @MainActor static func open(car c: Garage.Car, _ files: [String: Data], _ lib: GameLibrary) async throws { try await open(.iv, lib, ["GTAIV_TRAINER": "1"]) { let (q, id) = try trial(c, lib); try prepare(sandbox: q, .iv, lib, drive: id, files: files) } }
    /// A free walk through the city with changed weapons. As in the sandbox, there is one of every kind.
    static func range(_ lib: GameLibrary) throws -> Quest { let roads = Roads(lib.archive("pc/data/cdimages/paths.img")); guard let l = roads.lane([904, -510, 16], within: 60) else { throw ViewerError("MacIV can't find a street to start on.") }; let k = roads.links[l.link], d = roads.along(l.link), a = roads.nodes[k.from].at + d * l.along + Roads.right(d) * 5 + [0, 0, 0.2]; var q = Quest(); q.title = ""; q.start = [a.x, a.y, a.z]; q.turn = atan2(-d.x, d.y); q.hour = 13; return q }
    @MainActor static func open(armed files: [String: Data], _ lib: GameLibrary) async throws { try await open(.iv, lib, ["GTAIV_TRAINER": "1"]) { try prepare(sandbox: range(lib), .iv, lib, files: files) } }
    @MainActor static func open(_ q: Quest, _ lib: GameLibrary) async throws { try await open(q.from, lib) { try prepare(q, lib) } }
    @MainActor static func open(sandbox q: Quest, _ e: Episode, _ lib: GameLibrary) async throws { try await open(e, lib, ["GTAIV_TRAINER": "1"]) { try prepare(sandbox: q, e, lib) } }
    /// The same with a spawn menu, physics gun and tool gun after Garry's Mod, and its people if that game is on this Mac.
    @MainActor static func open(garry q: Quest, _ a: Assets) async throws { try await open(.iv, a.lib, ["GTAIV_TRAINER": "1"]) { try prepare(sandbox: q, .iv, a.lib, gmod: PedPort.guests(q.things.filter { $0.isGmod && $0.kind == .person }.sorted { hypot($0.x - q.start[0], $0.y - q.start[1]) < hypot($1.x - q.start[0], $1.y - q.start[1]) }.map(\.model), a).guests) } }
    @MainActor static func open(_ c: Cutscene, _ lib: GameLibrary) async throws { try await open(c.episode, lib) { try prepare(c, lib) } }
    @MainActor static func open(_ m: Mission, _ lib: GameLibrary) async throws { try await open(m.episode, lib) { try prepare(m, lib) } }
    /// What Liberty Pro Max's own launcher would switch on. Without this it draws in a simpler way that, for one, doesn't cut the small map into a circle.
    static func looks(_ theirs: UserDefaults?) -> [String: String] {
        var e = ["GTAIV_GFX": "metal", "RECOMP_UPSCALER": "taa", "RECOMP_SHARPNESS": "0.75"]; if theirs?.integer(forKey: "AutoHdr") == 3 { e["RECOMP_HDR"] = "1"; e["RECOMP_HDR_PEAK"] = "6.0"; e["RECOMP_HDR_KNEE"] = "0.45"; e["RECOMP_HDR_SATURATION"] = "1.0" }
        for (k, v) in ["PadIcons": "GTAIV_PAD_ICONS", "PadFeedback": "GTAIV_PAD_FEEDBACK", "PhoneCheats": "GTAIV_PHONE_CHEATS", "TurnIndicators": "GTAIV_TURN_INDICATORS", "Trainer": "GTAIV_TRAINER"] where theirs?.bool(forKey: k) == true { e[v] = "1" }; return e
    }
    /// Where the game is started from.
    static func folder(_ e: Episode, _ lib: GameLibrary, _ home: URL = home) -> URL { let l = home.appendingPathComponent("game"); return e != .iv && FileManager.default.fileExists(atPath: l.path) ? l : lib.root }
    @MainActor private static func open(_ e: Episode, _ lib: GameLibrary, _ more: [String: String] = [:], _ ready: @escaping @Sendable () throws -> Void) async throws {
        guard let app else { throw ViewerError("Playing a mission needs Liberty Pro Max, which isn't on this Mac.") }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty { throw ViewerError("Liberty Pro Max is already open. Close it first, then play the mission.") }
        try await Task.detached(priority: .userInitiated) { try settle(); try bring(PortMods(), on: UserDefaults(suiteName: id)?.object(forKey: "Mods") as? Bool ?? true); try ready() }.value
        let c = NSWorkspace.OpenConfiguration(); c.arguments = ["--no-launcher", "--game-dir", folder(e, lib).path] + (e == .iv ? [] : ["--", "-episode", e == .tlad ? "1" : "2"])
        c.environment = looks(UserDefaults(suiteName: id)).merging(["XDG_DATA_HOME": home.path, "GTAIV_MODS": "1", "GTAIV_SKIP_INTRO": "1", "GTAIV_FULLSCREEN": "desktop", "GTAIV_CONTINUE": "1", "GTAIV_EPISODES": e == .iv ? "0" : "1"]) { $1 }.merging(LiveReader.settings(UserDefaults.standard.bool(forKey: "i4On"))) { $1 }.merging(more) { $1 }; c.createsNewApplicationInstance = true
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: c)
    }
}
