import Foundation
#if os(macOS)
import AppKit
#endif

/// What the running game tells about the player, and the numbers from the newest saved game. MacIV reads it on the Mac; i4 shows it.
struct Live: Codable, Equatable {
    struct Stat: Codable, Equatable, Identifiable { let id: Int, name: String, value: Double }
    /// A place on the map, with the number of its picture.
    struct Blip: Codable, Equatable { let x: Double, y: Double, icon: Int }
    struct Save: Codable, Equatable { let title: String, date: Date, stats: [Stat]; var passed: [String]?, wanted: [Int]?, blips: [Blip]?
        /// 0 for GTA IV, 1 for The Lost and Damned, 2 for The Ballad of Gay Tony.
        var part: Int?; var game: Int { part ?? 0 }
        /// How much of the game is done, in percent. Each story has a number of its own for it.
        var done: Double? { value([0, 133, 187][min(2, max(0, game))]) }
        func value(_ id: Int) -> Double? { stats.first { $0.id == id }?.value } }
    /// Whether the game is open right now. If not, the place is where the player was last.
    var playing = false
    var x = 0.0, y = 0.0, z = 0.0, heading = 0.0
    var car = false, inside = false, place = "", clock = "", song = "", artist = ""
    /// Where the player last got out of a car.
    var parked: [Double]?
    /// The way so far: x and y, one after the other.
    var trail: [Double] = []
    /// How often a new line came, to move smoothly in between.
    var every = 5.0, count = 0
    var known: Bool { count > 0 }
    var save: Save?
    /// The newest saves of the other stories, if there are any.
    var others: [Save]?

    /// Reads the lines Liberty Pro Max writes to its log while someone plays.
    mutating func read(_ log: String) {
        var way: [(Double, Double)] = [], was = false, tune: (String, String)?
        for l in log.split(whereSeparator: \.isNewline) {
            if let r = l.range(of: "gtaiv: play: at ") {
                let p = l[r.upperBound...].components(separatedBy: ", "); guard p.count >= 3, let h = p[0].range(of: " heading ") else { continue }; let c = p[0][..<h.lowerBound].split(separator: ",").compactMap { Double($0) }; guard c.count == 3, let d = Double(p[0][h.upperBound...]) else { continue }
                (x, y, z, heading) = (c[0], c[1], c[2], d); car = p[1] == "in a car"; clock = p[2]; inside = p.count > 3 && p[3] != "interior 0"; count += 1; if was, !car, let q = way.last { parked = [q.0, q.1] } else if car { parked = nil }; was = car; if !car { tune = nil }; way.append((x, y))
            } else if let r = l.range(of: "gtaiv: bench: player at ") {
                let p = l[r.upperBound...].components(separatedBy: " heading "); guard p.count == 2 else { continue }; let c = p[0].split(separator: ",").compactMap { Double($0) }; guard c.count == 3, let d = Double(p[1]) else { continue }; (x, y, z, heading) = (c[0], c[1], c[2], d); count += 1; way.append((x, y))
            } else if let r = l.range(of: "now playing: track "), let a = l[r.upperBound...].firstIndex(of: "\"") { tune = Self.song(String(l[l.index(after: a)...].prefix { $0 != "\"" })) }
        }
        (song, artist) = tune.map { ($0.1, $0.0) } ?? ("", ""); var kept: [(Double, Double)] = []; for p in way.suffix(600) where kept.last.map({ hypot($0.0 - p.0, $0.1 - p.1) > 6 }) ?? true { if let q = kept.last, hypot(q.0 - p.0, q.1 - p.1) > 500 { kept = [] }; kept.append(p) }; trail = kept.suffix(150).flatMap { [$0.0, $0.1] }
    }
    /// Artist and song from what ZiT says, "ZiT! Spotted ARTIST: Song". The game spells ZiT in two ways.
    static func song(_ v: String) -> (String, String)? {
        guard v.lowercased().hasPrefix("zit! spotted "), let i = v.range(of: ": ") else { return nil }; let who = v[v.index(v.startIndex, offsetBy: 13)..<i.lowerBound].trimmingCharacters(in: .whitespaces); return (who.lowercased(), v[i.upperBound...].trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// The numbers from a saved game. They stand in its 14th part, in the order of the game's own list, which starts after 20 others.
    static func save(_ d: Data, _ names: [Int: String], _ date: Date) -> Save? {
        let b = Blob(d); guard d.count > 0x200 else { return nil }; var at = 0x110, part = 0; while part < 13 { guard at + 9 < d.count, d[d.startIndex + at] == 66, d[d.startIndex + at + 1] == 76, case let n = b.int(at + 5), n >= 9 else { return nil }; at += n; part += 1 }
        guard at + 9 < d.count, d[d.startIndex + at] == 66, b.int(at + 5) >= 9 + 2100, at + 9 + 2100 <= d.count else { return nil }; let from = at + 9 + 80
        let title = String(decoding: stride(from: 0x14 - 4, to: 0x110, by: 2).map { UInt16(d[d.startIndex + $0]) | UInt16(d[d.startIndex + $0 + 1]) << 8 }.prefix { $0 != 0 }, as: UTF16.self)
        // The episodes save in the same slots, with their name before that of the mission. Their numbers stand in the same list, and those of GTA IV's own people mean nothing there.
        let which = title.hasPrefix("TLAD - ") ? 1 : title.hasPrefix("TBoGT - ") ? 2 : 0, own = which == 0 ? names.filter { $0.key < 1000 } : names.filter { $0.key >= 40 && $0.key < 1000 }.merging(names.filter { $0.key / 1000 == which }.map { ($0.key % 1000, $0.value) }) { $1 }
        let stats = own.keys.sorted().compactMap { i -> Stat? in guard i < 500 else { return nil }; let raw = b.u32(from + 4 * i), v = i < 200 ? Double(Float(bitPattern: raw)) : Double(Int32(bitPattern: raw)); return v.isFinite && abs(v) < 1e10 ? Stat(id: i, name: own[i]!, value: v) : nil }
        var s = Save(title: which == 0 ? title : String(title.dropFirst(which == 1 ? 7 : 8)), date: date, stats: stats, part: which == 0 ? nil : which); guard let p = s.done, (0...100).contains(p) else { return nil }; if which == 0 { story(b, d, &s) }; return s
    }
    /// What the game's main script remembers: missions passed, the most wanted who are done with, and the places on the map. Its numbers stand together in one part; the first name in the police database shows where. Only the complete edition's story of GTA IV is known.
    private static func story(_ b: Blob, _ d: Data, _ s: inout Save) {
        guard let i = d.range(of: Data("PD_CADDY\0".utf8))?.lowerBound else { return }; let base = i - d.startIndex - 4 * 2274; func at(_ k: Int) -> Int { base + 4 * k }
        guard base > 0, at(39000) < b.count, b.int(at(2273)) == 100, b.int(at(26758)) == 210, b.int(at(10324)) == 59, b.int(at(10133)) == 20, case let n = b.int(at(32639)), (1...210).contains(n) else { return }
        s.passed = (0..<n).compactMap { k in let p = at(26759) + 112 * k; guard b.int(p + 8) > 0, b.int(p + 108) & 8 != 0 else { return nil }; return b.cstr(p + 36, max: 32).lowercased() }
        s.wanted = (1...30).filter { b.int(at(2274) + 232 * $0 + 180) != 0 }
        func on(_ t: Int, _ k: Int) -> Bool { k >= 0 && k < b.int(at(10133) + t) && b.int(at(10134) + t + 4 * k) != 0 }; let islands = (0..<4).map { b.int(at(9933) + 4 * $0) != 0 }; func open(_ k: Int) -> Bool { !(0..<4).contains(k) || islands[k] }
        s.blips = (0..<59).compactMap { k in let p = at(10325) + 36 * k; guard open(b.int(p + 28)), on(280, k) || on(168, b.int(p + 16)) || on(84, b.int(p + 12)) || on(0, b.int(p + 12)) else { return nil }; return Blip(x: Double(b.f32(p)), y: Double(b.f32(p + 4)), icon: b.int(p + 20)) }
    }
}

#if os(macOS)
/// Keeps an eye on the game that is running on this Mac. It only reads.
final class LiveReader: @unchecked Sendable {
    private let lock = NSLock(), lib: GameLibrary, zones: [(SIMD4<Float>, String, String)], root: URL; private var last = Live(), looked = Date.distantPast, names: [Int: String]?, kept: [URL: (Date, Live.Save?)] = [:], spot = "", seen = Date.distantPast, steps: [Double] = []
    init(_ l: GameLibrary) { lib = l; root = l.root; zones = SandboxStage.neighbourhoods(l) }
    private static let play = Play.home.appendingPathComponent("gtaiv.log")
    /// The log of a game started from MacIV, and that of Liberty Pro Max's own launcher.
    private static var logs: [URL] { if let a = CommandLine.arguments.firstIndex(of: "--live-log"), a + 1 < CommandLine.arguments.count { return [URL(fileURLWithPath: CommandLine.arguments[a + 1])] }; return [play, FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/gtaiv.log")] }
    private static func date(_ u: URL) -> Date? { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date }
    func now() -> Live {
        lock.lock(); defer { lock.unlock() }; let t = Date(); guard t.timeIntervalSince(looked) > 0.4 else { return last }; looked = t; var l = Live()
        if let (u, d) = Self.logs.compactMap({ u in Self.date(u).map { (u, $0) } }).max(by: { $0.1 < $1.1 }), let f = try? FileHandle(forReadingFrom: u) {
            defer { try? f.close() }; let n = (try? f.seekToEnd()) ?? 0; try? f.seek(toOffset: n > 300_000 ? n - 300_000 : 0); l.read(String(decoding: (try? f.readToEnd()) ?? Data(), as: UTF8.self))
            let now = "\(u.path) \(l.x) \(l.y) \(l.heading) \(l.clock)"; if now != spot { if spot.isEmpty { seen = d } else { let gap = t.timeIntervalSince(seen); if gap < 12 { steps = (steps + [gap]).suffix(6) }; seen = t }; spot = now }
            l.every = steps.isEmpty ? 5 : max(1, steps.reduce(0, +) / Double(steps.count)); let test = CommandLine.arguments.contains("--live-log"); l.playing = l.known && t.timeIntervalSince(seen) < 20 && (test || !NSRunningApplication.runningApplications(withBundleIdentifier: Play.id).isEmpty)
        }
        if l.known { l.place = SandboxStage.near(zones, Float(l.x), Float(l.y)).lowercased() }; let s = saved(); l.save = s.first; l.others = s.count > 1 ? Array(s.dropFirst()) : nil; last = l; return l
    }
    /// The newest saved game, of Liberty Pro Max or of a game started from here.
    static func newest() -> (URL, Date)? { all().first }
    private static func all() -> [(URL, Date)] {
        let f = FileManager.default, way = "gtaiv/drive_c/Documents and Settings/Player/Local Settings/Application Data/Rockstar Games/GTA IV/savegames"; var out: [(URL, Date)] = []
        for h in [f.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0], Play.home] { for u in (f.enumerator(at: h.appendingPathComponent(way), includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []) where u.lastPathComponent.uppercased().hasPrefix("SGTA4") { if let d = date(u) { out.append((u, d)) } } }
        return out.sorted { $0.1 > $1.1 }
    }
    /// What the game calls its numbers. Those of the episodes follow from 1000 and 2000 on.
    static func names(_ root: URL) -> [Int: String] { var n: [Int: String] = [:]; for (k, e) in [Episode.iv, .tlad, .tbogt].enumerated() { if let g = GameText(root.appendingPathComponent(e.rawValue + "common/text/american.gxt")) { let m = g.lines("MAIN"); for i in 0..<510 { if let v = m[joaat("stats_\(i)")] { n[1000 * k + i] = v } } } }; return n }
    /// The newest save of each story, the newest of all first.
    private func saved() -> [Live.Save] {
        if names == nil { names = Self.names(root) }
        var out: [Live.Save] = []; for (u, d) in Self.all() {
            let v: Live.Save?; if let k = kept[u], k.0 == d { v = k.1 } else { v = (try? Data(contentsOf: u)).flatMap { Live.save($0, names ?? [:], d) }; kept[u] = (d, v) }
            if let v, !out.contains(where: { $0.game == v.game }) { out.append(v); if out.count == 3 { break } }
        }; return out
    }
    /// What a game started from MacIV needs so that it can be followed here: its log in a place of its own, and more often where the player is. The song costs a line of text in the game, so only when i4 is in use.
    static func settings(_ i4: Bool) -> [String: String] { ["GTAIV_LOG": play.path].merging(i4 ? ["GTAIV_BENCH": "log", "GTAIV_NOW_PLAYING": "1", "GTAIV_NOW_PLAYING_LOG": "1"] : [:]) { $1 } }
}
#endif
