import AVFoundation
import Foundation

/// The game's own sound tables: they give back the names that the sound archives only keep as number codes.
final class SoundNames: @unchecked Sendable {
    private(set) var words: [UInt32: String] = [:], banks: [UInt32: String] = [:]
    /// What each named sound is made of, by hash: its bytes in the table.
    private var body: [UInt32: Data] = [:]
    /// The sounds every car makes: engine loops, horn, doors.
    private(set) var cars: [String: [UInt32]] = [:]

    /// Entries of a table: name, and where its data is.
    private static func table(_ d: Data) -> (names: [(String, Int, Int)], banks: [String], body: Data)? {
        let b = Blob(d); guard d.count > 16 else { return nil }; let size = b.int(4), t = 8 + size; guard size > 0, t + 8 < d.count else { return nil }
        let len = b.int(t), nb = b.int(t + 4); guard len >= 4, nb >= 0, nb < 100_000, t + 12 + len <= d.count else { return nil }
        var banks: [String] = []; for i in 0..<nb { let o = t + 8 + 4 * nb + b.int(t + 8 + 4 * i); if o < d.count { banks.append(b.cstr(o, max: 90)) } }
        var o = t + 4 + len; let n = b.int(o); o += 8; var names: [(String, Int, Int)] = []; guard n >= 0, n < 200_000 else { return nil }; names.reserveCapacity(n)
        for _ in 0..<n { guard o < d.count else { break }; let l = b.u8(o); guard o + 9 + Int(l) <= d.count else { break }; names.append((String(decoding: d[(d.startIndex + o + 1)..<(d.startIndex + o + 1 + Int(l))], as: UTF8.self), b.int(o + 1 + Int(l)), b.int(o + 5 + Int(l)))); o += 9 + Int(l) }
        return (names, banks, d.subdata(in: (d.startIndex + 8)..<(d.startIndex + 8 + size)))
    }
    private static func files(_ root: URL, _ end: String) -> [URL] {
        ["pc/audio/config", "TLAD/pc/audio/config", "TBoGT/pc/audio/config"].flatMap { f -> [URL] in ((try? FileManager.default.contentsOfDirectory(at: root.appendingPathComponent(f), includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.lowercased().hasSuffix(end) }.sorted { $0.path < $1.path } }
    }
    /// Names of the banks only; quick.
    static func banks(_ root: URL) -> [UInt32: String] {
        var out: [UInt32: String] = [:]
        for u in files(root, "sounds.dat15") { if let d = try? Data(contentsOf: u), let t = table(d) { for n in t.banks { let s = n.split(separator: "\\").last.map(String.init) ?? n; out[joaat(s)] = s } } }
        for u in files(root, "speech.dat") { if let d = try? Data(contentsOf: u) { var cur: [UInt8] = [], tail = -1; for c in d { if (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c) || c == 95 { cur.append(c) } else if c == 92 { cur.append(c); tail = cur.count } else { if tail > 3, cur.count > tail { let s = String(decoding: cur[tail...], as: UTF8.self); out[joaat(s)] = s }; cur.removeAll(keepingCapacity: true); tail = -1 } } } }
        return out
    }
    init(_ root: URL) {
        banks = Self.banks(root)
        for u in Self.files(root, "sounds.dat15") { guard let d = try? Data(contentsOf: u), let t = Self.table(d) else { continue }
            for (n, a, l) in t.names {
                let h = joaat(n); if a >= 0, l > 0, l < 4000, a + l <= t.body.count { body[h] = t.body.subdata(in: a..<(a + l)) }
                // A sound is called after its bank and its recording, so every ending of the name is tried.
                var c = n[...]; while true { let k = joaat(String(c)); if words[k].map({ $0.count > c.count }) ?? true { words[k] = String(c) }; guard let i = c.firstIndex(of: "_") else { break }; c = c[c.index(after: i)...]; if c.count < 2 { break } } } }
        // What people say in passing is called after the situation, which the game's program lists.
        if let d = try? Data(contentsOf: root.appendingPathComponent("GTAIV.exe"), options: .mappedIfSafe) { var seen = Set<String>(), cur: [UInt8] = []
            d.withUnsafeBytes { p in for c in p { if (65...90).contains(c) || (48...57).contains(c) || c == 95 { cur.append(c) } else { if c == 0, cur.count > 3, cur.count < 40, (65...90).contains(cur[0]) { seen.insert(String(decoding: cur, as: UTF8.self)) }; cur.removeAll(keepingCapacity: true) } } }
            for w in seen { for i in 1...12 { let k = joaat(w + (i < 10 ? "_0\(i)" : "_\(i)")); if words[k] == nil { words[k] = w } } } }
        for u in Self.files(root, "game.dat16") { guard let d = try? Data(contentsOf: u), let t = Self.table(d) else { continue }
            for (n, a, l) in t.names where a >= 0 && l == 353 && a + l <= t.body.count && t.body[a] == 0 { let b = Blob(t.body.subdata(in: a..<(a + l))); cars[n.lowercased()] = [146, 18, 22, 26, 30, 210, 214, 218, 206].map { b.u32($0) } } }
    }
    /// A named sound's bytes in the table, and the other sounds it is made of.
    func entry(_ h: UInt32) -> Data? { body[h] }
    func has(_ h: UInt32) -> Bool { body[h] != nil }
    func parts(_ h: UInt32) -> [UInt32] { guard let d = body[h] else { return [] }; let b = Blob(d); var out: [UInt32] = [], o = 1; while o + 4 <= d.count { let v = b.u32(o); if v != h, body[v] != nil { out.append(v); o += 4 } else { o += 1 } }; return out }
    /// The recordings a named sound ends up playing.
    func waves(_ h: UInt32, _ depth: Int = 0) -> [UInt32] {
        guard depth < 5, let d = body[h], d.count >= 8 else { return [] }; let b = Blob(d); if b.u8(0) == 12 { return [b.u32(d.count - 4)] }
        var out: [UInt32] = []; var o = 1; while o + 4 <= d.count { let v = b.u32(o); if v != h, body[v] != nil { out += waves(v, depth + 1); o += 4 } else { o += 1 } }; return out
    }
}

/// Everything there is to hear: what the game's characters say, its music, places and effects, and the player's own files.
final class Shelf: @unchecked Sendable {
    enum Kind: String, CaseIterable, Codable { case line, voice, effect, place, music, mine
        var title: String { switch self { case .line: "lines"; case .voice: "voices"; case .effect: "effects"; case .place: "places"; case .music: "radio"; case .mine: "mine" } } }
    struct Noise: Identifiable, Hashable, Sendable { let id: String, title: String, detail: String, kind: Kind, length: Double; var said = false, find = ""; init(id: String, title: String, detail: String, kind: Kind, length: Double, said: Bool = false) { self.id = id; self.title = title; self.detail = detail; self.kind = kind; self.length = length; self.said = said; find = title.lowercased() + " " + detail.lowercased() } }
    private final class Kept { let sound: Sound; init(_ s: Sound) { sound = s } }
    private struct Place { let entry: FileEntry, hash: UInt32?, name: String }

    let lib: GameLibrary, names: SoundNames
    private(set) var lists: [Kind: [Noise]] = [:]
    /// What each person can say, by the name of their voice.
    private(set) var voices: [String: [Noise]] = [:]
    private var places: [String: Place] = [:], where_: [UInt32: String] = [:]
    private let kept = NSCache<NSString, Kept>(), lock = NSLock(), work = DispatchQueue(label: "sounds", qos: .userInitiated, attributes: .concurrent); private var asked = Set<String>(), missing = Set<String>()
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/Sounds")
    static let playable = ["wav", "mp3", "m4a", "aac", "aif", "aiff", "caf", "flac"]

    init(_ l: GameLibrary, folder: URL = Shelf.folder) {
        lib = l; mine = folder; kept.totalCostLimit = 260 << 20; names = SoundNames(l.root)
        let said = Self.words(l), root = l.root.path; var packs: [String] = []
        for f in ["pc/audio/sfx", "TLAD/pc/audio/sfx", "TBoGT/pc/audio/sfx"] { packs += ((try? FileManager.default.contentsOfDirectory(atPath: root + "/" + f)) ?? []).filter { $0.lowercased().hasSuffix(".rpf") }.sorted().map { f + "/" + $0 } }
        var jobs: [(String, String, FileEntry)] = []; for p in packs { for (k, e) in l.table(p).sorted(by: { $0.key < $1.key }) { jobs.append((p, k, e)) } }
        struct Found { var list: [(Noise, Place)] = [], voice = "" }; var found = [Found](repeating: Found(), count: jobs.count); let known = names
        let scenes = Set(l.cutscenes.map { joaat($0.name) }), gate = NSLock()
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
            let (p, k, e) = jobs[i], pack = (p as NSString).lastPathComponent.lowercased().replacingOccurrences(of: ".rpf", with: ""), code = k.hasPrefix("#") ? UInt32(k.dropFirst()) ?? 0 : joaat(k); if scenes.contains(code) || pack == "cutscenes" { return }
            let bank = known.banks[code] ?? (k.hasPrefix("#") ? String(format: "%08x", code) : k); var f = Found()
            if let b = SoundBank(head: e) {
                let line = pack.contains("scripted_speech"), voice = !line && pack.contains("speech"); if voice { f.voice = bank.lowercased() }
                for q in b.entries where q.duration > 0.02 {
                    let id = "\(p)|\(k)|\(String(q.hash, radix: 16))", w = known.words[q.hash], place = Place(entry: e, hash: q.hash, name: bank)
                    if let t = said[q.hash] { f.list.append((Noise(id: id, title: t, detail: Self.plain(bank), kind: .line, length: q.duration, said: true), place)) }
                    else { let t = w.map(Self.plain) ?? "unnamed " + String(format: "%08x", q.hash); f.list.append((Noise(id: id, title: t, detail: Self.plain(bank), kind: line ? .line : voice ? .voice : .effect, length: q.duration), place)) } }
            } else if let s = SoundTrack.info(e), s.duration > 0.05 {
                let kind: Kind = pack == "ambient_streams" ? .place : .music, from = kind == .place ? "place" : pack.hasPrefix("ep1") ? "the lost and damned" : pack.hasPrefix("ep2") ? "gay tony" : Self.plain(pack).replacingOccurrences(of: "radio ", with: "")
                f.list.append((Noise(id: "\(p)|\(k)", title: Self.plain(bank), detail: from, kind: kind, length: s.duration), Place(entry: e, hash: nil, name: bank))) }
            gate.lock(); found[i] = f; gate.unlock() }
        for f in found { for (n, p) in f.list where places[n.id] == nil { places[n.id] = p; lists[n.kind, default: []].append(n); if let h = p.hash, n.kind == .effect, where_[h] == nil { where_[h] = n.id } }; if !f.voice.isEmpty { voices[f.voice, default: []] += f.list.map(\.0).filter { !$0.title.hasPrefix("unnamed") } } }
        for k in lists.keys { lists[k]!.sort { a, b in let x = a.title.hasPrefix("unnamed"), y = b.title.hasPrefix("unnamed"); return x != y ? y : (a.said != b.said ? a.said : (a.title.lowercased(), a.detail, a.id) < (b.title.lowercased(), b.detail, b.id)) } }
        readMine()
    }
    static func plain(_ s: String) -> String { s.replacingOccurrences(of: "_", with: " ").lowercased() }

    /// The words of every recorded line. The text tables hold the words under a label, and the recording's name under the same label with an "a" after it.
    private static func words(_ l: GameLibrary) -> [UInt32: String] {
        var out: [UInt32: String] = [:]
        for e in Episode.allCases { guard let g = GameText(l.root.appendingPathComponent(e.rawValue + "common/text/american.gxt")) else { continue }
            for t in g.tableNames where t.hasSuffix("AUD") { let m = g.lines(t)
                for (k, v) in m where v.contains(where: \.isLetter) { guard let r = m[ending(k, "a")], r.count > 2, r.count < 30, r.allSatisfy({ $0 == "_" || ($0.isASCII && ($0.isUppercase || $0.isNumber)) }) else { continue }; for i in 1...3 { out[joaat("\(r)_0\(i)")] = v.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n")) } } } }
        return out
    }
    /// The hash of a word whose beginning is only known by its hash.
    static func ending(_ h: UInt32, _ s: String) -> UInt32 {
        var x = h &* 0x3FFF_8001; x ^= (x >> 11) ^ (x >> 22); x = x &* 0x38E3_8E39
        for c in s.utf8 { x = x &+ UInt32(c); x = x &+ (x << 10); x ^= x >> 6 }; x = x &+ (x << 3); x ^= x >> 11; return x &+ (x << 15)
    }

    // MARK: the player's own files

    let mine: URL
    func readMine() {
        let f = ((try? FileManager.default.contentsOfDirectory(at: mine, includingPropertiesForKeys: nil)) ?? []).filter { Self.playable.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent.lowercased() < $1.lastPathComponent.lowercased() }
        let n = f.compactMap { u -> Noise? in guard let a = try? AVAudioFile(forReading: u), a.length > 0 else { return nil }; return Noise(id: "mine|" + u.lastPathComponent, title: u.deletingPathExtension().lastPathComponent, detail: "your file", kind: .mine, length: Double(a.length) / a.processingFormat.sampleRate) }
        lock.lock(); lists[.mine] = n; lock.unlock()
    }
    /// Copies a sound file into MacIV's folder, so scenes keep working when the original moves.
    func bring(_ u: URL) throws -> Noise {
        guard Self.playable.contains(u.pathExtension.lowercased()), let a = try? AVAudioFile(forReading: u), a.length > 0 else { throw Said("\(u.lastPathComponent) isn't a sound MacIV can play") }
        guard Double(a.length) / a.processingFormat.sampleRate <= 1800 else { throw Said("\(u.lastPathComponent) is longer than half an hour") }
        try FileManager.default.createDirectory(at: mine, withIntermediateDirectories: true); let stem = u.deletingPathExtension().lastPathComponent; var to = mine.appendingPathComponent(u.lastPathComponent), i = 2
        while FileManager.default.fileExists(atPath: to.path) { if FileManager.default.contentsEqual(atPath: to.path, andPath: u.path) { break }; to = mine.appendingPathComponent("\(stem) \(i).\(u.pathExtension)"); i += 1 }
        if !FileManager.default.fileExists(atPath: to.path) { try FileManager.default.copyItem(at: u, to: to) }; readMine()
        guard let n = lists[.mine]?.first(where: { $0.id == "mine|" + to.lastPathComponent }) else { throw Said("\(u.lastPathComponent) couldn't be read") }; return n
    }
    struct Said: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

    // MARK: reading them

    func effect(_ wave: UInt32) -> String? { where_[wave] }
    func effect(_ name: String) -> String? { let h = joaat(name); if let i = where_[h] { return i }; lock.lock(); defer { lock.unlock() }; if let i = through[h] { return i.isEmpty ? nil : i }; let i = names.waves(h).lazy.compactMap { self.where_[$0] }.first; through[h] = i ?? ""; return i }
    private var through: [UInt32: String] = [:]
    /// Reads a sound now.
    func read(_ id: String) -> Sound? {
        if let k = kept.object(forKey: id as NSString) { return k.sound }; var s: Sound?
        if id.hasPrefix("mine|") { s = Self.file(mine.appendingPathComponent((String(id.dropFirst(5)) as NSString).lastPathComponent)) }
        else if let p = places[id] {
            if let h = p.hash { if let b = SoundBank(head: p.entry), let e = b.entries.first(where: { $0.hash == h }) { s = b.decode(e, from: p.entry) } }
            else if let t = SoundTrack(p.entry, name: p.name), t.usable { s = Sound(rate: t.rate, left: Array(t.left.prefix(t.frames)), right: Array(t.right.prefix(t.frames))) } }
        if let s, !s.left.isEmpty { kept.setObject(Kept(s), forKey: id as NSString, cost: s.left.count * 8); return s }; lock.lock(); missing.insert(id); lock.unlock(); return nil
    }
    /// The sound if it is ready; otherwise it is read in the background.
    func fetch(_ id: String) -> Sound? {
        if let k = kept.object(forKey: id as NSString) { return k.sound }; lock.lock(); let go = !missing.contains(id) && asked.insert(id).inserted; lock.unlock()
        if go { work.async { [self] in _ = read(id); lock.lock(); asked.remove(id); lock.unlock() } }; return nil
    }
    func isMissing(_ id: String) -> Bool { lock.lock(); defer { lock.unlock() }; return missing.contains(id) }
    static func file(_ u: URL) -> Sound? {
        guard let f = try? AVAudioFile(forReading: u, commonFormat: .pcmFormatFloat32, interleaved: false), f.length > 0, f.length < 1 << 28, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil, let c = b.floatChannelData else { return nil }
        let n = Int(b.frameLength); func side(_ i: Int) -> [Float] { Array(UnsafeBufferPointer(start: c[min(i, Int(f.processingFormat.channelCount) - 1)], count: n)) }; return Sound(rate: f.processingFormat.sampleRate, left: side(0), right: side(1))
    }

    // MARK: who sounds like what

    struct Engine { var idle: String?, low: String?, high: String?, horn: String? }
    private var engines: [String: Engine] = [:]
    func engine(_ model: String) -> Engine {
        lock.lock(); defer { lock.unlock() }; if let e = engines[model] { return e }; let c = names.cars[model] ?? names.cars["admiral"] ?? []
        func one(_ i: Int) -> String? { c.indices.contains(i) ? names.waves(c[i]).lazy.compactMap { self.where_[$0] }.first : nil }
        let e = Engine(idle: one(0) ?? one(1), low: one(3) ?? one(1), high: one(4) ?? one(2), horn: one(5)); engines[model] = e; return e
    }
    /// What this person can say, in their own voice where the game recorded one.
    func voice(_ model: String) -> String? {
        let m = model.lowercased(); lock.lock(); defer { lock.unlock() }; if let v = own[m] { return v.isEmpty ? nil : v }; var v = ""
        if voices[m] != nil { v = m } else if m.hasPrefix("m_") || m.hasPrefix("f_") || m.hasPrefix("ig_") {
            let bare = m.hasPrefix("ig_") ? String(m.dropFirst(3)) : m, l = voices.keys.filter { !$0.hasPrefix("pain") && !$0.contains("_bd") && !$0.contains("_bn") && !$0.contains("_bs") }.sorted()
            v = l.first { $0.hasPrefix(bare) } ?? (bare.count > 6 ? l.first { $0.hasPrefix(bare.dropLast(3)) } : nil) ?? ""
            if v.isEmpty, !m.hasPrefix("ig_") { let same = l.filter { $0.hasPrefix(m.prefix(3)) }; if !same.isEmpty { v = same[Int(joaat(m) % UInt32(same.count))] } } }
        own[m] = v; return v.isEmpty ? nil : v
    }
    private var own: [String: String] = [:]
}
