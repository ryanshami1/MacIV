import Foundation

/// Reads a piece of a file at a time, so gigabytes of addons never have to be loaded.
final class Reader: @unchecked Sendable {
    private let fd: Int32; let size: Int
    init?(_ path: String) { fd = Darwin.open(path, O_RDONLY); guard fd >= 0 else { return nil }; size = Int(max(0, lseek(fd, 0, SEEK_END))) }
    deinit { if fd >= 0 { Darwin.close(fd) } }
    func read(_ at: Int, _ n: Int) -> Data {
        let n = min(n, size - at); guard at >= 0, n > 0 else { return Data() }; var d = Data(count: n)
        let got = d.withUnsafeMutableBytes { pread(fd, $0.baseAddress!, n, off_t(at)) }; return got == n ? d : Data()
    }
}

/// One place GMod files come from: an addon, one of the game's own packs, or a plain folder.
final class GmodPack: @unchecked Sendable {
    struct Item { let part: Int, at: Int, size: Int, head: Data }
    let title: String, id: String; private(set) var files: [String: Item] = [:]
    /// The names addons give their playermodels, by model path.
    private(set) var names: [String: String] = [:]
    private var parts: [Int: Reader] = [:], folder: URL?, dir = "", loose: [String] = []; private let lock = NSLock()
    private static let wanted: Set<String> = ["mdl", "vvd", "vtx", "vmt", "vtf"]

    func has(_ n: String) -> Bool { files[n] != nil }
    func load(_ n: String, most: Int = .max) -> Data? {
        guard let f = files[n] else { return nil }; if f.size == 0 { return f.head }
        if let u = folder { return Reader(u.appendingPathComponent(loose[f.part]).path)?.read(0, min(f.size, most)) }
        lock.lock(); if parts[f.part] == nil { parts[f.part] = Reader(dir.replacingOccurrences(of: "_dir.vpk", with: String(format: "_%03d.vpk", f.part))) }; let r = parts[f.part]; lock.unlock()
        return r.map { f.head + $0.read(f.at, min(f.size, most)) }
    }
    private func learn(_ lua: Data) {
        guard lua.range(of: Data("AddValidModel".utf8)) != nil else { return }; let s = String(decoding: lua, as: UTF8.self) as NSString
        let re = try! NSRegularExpression(pattern: "AddValidModel\\s*\\(\\s*([\"'])(.*?)\\1\\s*,\\s*([\"'])(.*?)\\3")
        for m in re.matches(in: s as String, range: NSRange(location: 0, length: s.length)) { names[Self.clean(s.substring(with: m.range(at: 4)))] = s.substring(with: m.range(at: 2)) }
    }
    static func clean(_ s: String) -> String { var x = s.replacingOccurrences(of: "\\", with: "/").lowercased(); while x.contains("//") { x = x.replacingOccurrences(of: "//", with: "/") }; return x.hasPrefix("/") ? String(x.dropFirst()) : x }

    /// Some addons keep their files a few folders down, as in gamemodes/x/content/models/….
    private static func rooted(_ k: String) -> String { let at = ["models/", "materials/"].compactMap { s in k.hasPrefix(s) ? k.startIndex : k.range(of: "/" + s).map { k.index(after: $0.lowerBound) } }.min(); return at.map { String(k[$0...]) } ?? k }
    /// An addon, as the Workshop delivers them.
    init?(gma u: URL) {
        guard let r = Reader(u.path), r.size > 40 else { return nil }; var b = Blob(r.read(0, min(r.size, 1 << 18))); guard b.u32(0) == 0x44414D47 else { return nil }
        var o = 21, whole = b.count == r.size
        func text(_ most: Int) -> String {
            while true { var e = o; while e < b.count, e - o < most, b.u8(e) != 0 { e += 1 }
                if e >= b.count, !whole { let n = min(r.size, b.count * 4); b = Blob(r.read(0, n)); whole = n == r.size; continue }
                let s = String(decoding: b.slice(o, e - o), as: UTF8.self); o = e + 1; return s }
        }
        if b.u8(4) > 1 { while o < b.count, !text(4096).isEmpty {} }
        title = text(1 << 16); _ = text(1 << 20); _ = text(4096); o += 4; id = u.lastPathComponent; dir = u.path
        var list: [(String, Int)] = []
        while true { if o + 1200 > b.count, !whole { let n = min(r.size, b.count * 4); b = Blob(r.read(0, n)); whole = n == r.size; if b.count == 0 { return nil } }
            guard o + 4 <= b.count, b.u32(o) != 0 else { o += 4; break }; o += 4; let n = text(2048), size = Int(clamping: b.u64(o)); o += 12; guard size <= r.size, list.count < 500_000 else { return nil }; list.append((Self.clean(n), size)) }
        parts[0] = r
        for (n, size) in list { let e = n.split(separator: ".").last.map(String.init) ?? ""; if Self.wanted.contains(e) { files[Self.rooted(n)] = Item(part: 0, at: o, size: size, head: Data()) } else if e == "lua", size < 1 << 20 { learn(r.read(o, size)) }; o += size }
    }
    /// One of the game's own packs.
    init?(vpk u: URL, title: String) {
        guard let d = try? Data(contentsOf: u), d.count > 28 else { return nil }; let b = Blob(d); guard b.u32(0) == 0x55AA1234 else { return nil }
        self.title = title; id = u.lastPathComponent; dir = u.path; var o = b.u32(4) == 1 ? 12 : 28; let base = o + b.int(8); parts[0x7FFF] = Reader(u.path)
        func text() -> String { let s = b.cstr(o, max: 1024); o += s.utf8.count + 1; return s }
        while o < base { let e = text(); if e.isEmpty { break }; let keep = Self.wanted.contains(e)
            while o < base { let p = text(); if p.isEmpty { break }
                while o < base { let n = text(); if n.isEmpty { break }; let pre = b.short(o + 4), part = b.short(o + 6), at = b.int(o + 8), size = b.int(o + 12); o += 18
                    if keep { files[(p + "/" + n + "." + e).lowercased()] = Item(part: part, at: part == 0x7FFF ? base + at : at, size: size, head: b.slice(o, pre)) }; o += pre } } }
    }
    /// An unpacked addon: a folder with `models` and `materials` in it.
    init?(folder u: URL, title: String? = nil) {
        guard let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles]) else { return nil }
        self.title = title ?? u.lastPathComponent; id = u.lastPathComponent; folder = u; let skip = u.standardizedFileURL.path.count + 1
        for case let f as URL in e { let x = f.pathExtension.lowercased(); guard Self.wanted.contains(x) || x == "lua", let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true, let size = v.fileSize else { continue }
            if x == "lua" { if size < 1 << 20, let d = try? Data(contentsOf: f) { learn(d) }; continue }
            let p = String(f.standardizedFileURL.path.dropFirst(skip))
            loose.append(p); files[Self.rooted(Self.clean(p))] = Item(part: loose.count - 1, at: 0, size: size, head: Data()) }
        if files.isEmpty { return nil }
    }
}

/// Everything Garry's Mod can show: its own content, the player's addons, and what was imported into MacIV. Only read, never changed.
final class Gmod: @unchecked Sendable {
    struct Entry { let path: String, title: String, pack: Int, kind: Thing.Kind }
    let packs: [GmodPack], entries: [Entry]; private let byPath: [String: Entry]
    static let store = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/GMod")
    /// Steam's folders on this Mac, its own and any inside CrossOver.
    static var steam: [URL] {
        let s = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0], b = s.appendingPathComponent("CrossOver/Bottles")
        var out = [s.appendingPathComponent("Steam/steamapps")]
        for x in (try? FileManager.default.contentsOfDirectory(at: b, includingPropertiesForKeys: nil)) ?? [] { out.append(x.appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps")) }
        return out.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("common/GarrysMod/garrysmod").path) }
    }

    init(_ store: URL = Gmod.store) {
        let fm = FileManager.default; func list(_ u: URL) -> [URL] { ((try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path } }
        func isFolder(_ u: URL) -> Bool { var d: ObjCBool = false; return fm.fileExists(atPath: u.path, isDirectory: &d) && d.boolValue }
        var jobs: [() -> GmodPack?] = [], seen = Set<String>()
        func addon(_ u: URL, _ id: String) { if isFolder(u) { jobs.append { GmodPack(folder: u) } } else if u.pathExtension.lowercased() == "gma", seen.insert(id).inserted { jobs.append { GmodPack(gma: u) } } }
        for u in list(store) { addon(u, u.lastPathComponent) }
        for s in Self.steam {
            let g = s.appendingPathComponent("common/GarrysMod"), m = g.appendingPathComponent("garrysmod")
            for d in list(s.appendingPathComponent("workshop/content/4000")) { for f in list(d) where f.pathExtension == "gma" { addon(f, d.lastPathComponent + ".gma") } }
            // Old Workshop addons arrive squeezed; the game unpacks them into its cache.
            for f in list(m.appendingPathComponent("addons")) + list(m.appendingPathComponent("cache/workshop")) { addon(f, f.lastPathComponent) }
            for f in list(m) + list(g.appendingPathComponent("sourceengine")) where f.lastPathComponent.hasSuffix("_dir.vpk") && !f.lastPathComponent.contains("sound") {
                let n = f.lastPathComponent; jobs.append { GmodPack(vpk: f, title: n.contains("cstrike") ? "counter-strike" : n.contains("hl2") ? "half-life 2" : "garry's mod") } }
        }
        var made = [GmodPack?](repeating: nil, count: jobs.count); let l = NSLock()
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in autoreleasepool { let p = jobs[i](); l.lock(); made[i] = p; l.unlock() } }
        let all = made.compactMap { $0 }; packs = all
        var named: [String: String] = [:]; for p in all { named.merge(p.names) { a, _ in a } }
        var found = [[Entry]](repeating: [], count: all.count)
        DispatchQueue.concurrentPerform(iterations: all.count) { i in autoreleasepool {
            let e = all[i].files.keys.filter { $0.hasSuffix(".mdl") }.sorted().compactMap { n -> Entry? in
                let stem = String(n.dropLast(4)); guard all[i].has(stem + ".vvd"), let d = all[i].load(n), let k = SourceModel.kind(Blob(d), n) else { return nil }
                return Entry(path: n, title: named[n] ?? Self.pretty(stem), pack: i, kind: k) }
            l.lock(); found[i] = e; l.unlock() } }
        var by: [String: Entry] = [:]; for e in found.joined() where by[e.path] == nil { by[e.path] = e }
        byPath = by; entries = by.values.sorted { ($0.title.lowercased(), $0.path) < ($1.title.lowercased(), $1.path) }
    }
    static func pretty(_ s: String) -> String { (s.split(separator: "/").last.map(String.init) ?? s).replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces) }

    func entry(_ path: String) -> Entry? { byPath[path] }
    /// A file, looked for in the addon it belongs to first.
    func find(_ n: String, _ first: Int) -> Data? {
        if packs.indices.contains(first), let d = packs[first].load(n) { return d }
        for p in packs where p.has(n) { return p.load(n) }; return nil
    }
    var choices: [Thing.Kind: [Choice]] {
        var out: [Thing.Kind: [Choice]] = [.car: [], .person: [], .object: []]
        for e in entries { out[e.kind]!.append(Choice(id: "gmod " + e.path, title: e.title, detail: packs[e.pack].title, model: e.path, episode: Thing.gmod, kind: e.kind)) }
        return out
    }

    /// Copies an addon, a folder or a single model with its files into MacIV's own folder. The original stays as it is.
    static func bring(_ u: URL, into store: URL = Gmod.store) throws -> String {
        let fm = FileManager.default, ext = u.pathExtension.lowercased(); var d: ObjCBool = false; guard fm.fileExists(atPath: u.path, isDirectory: &d) else { throw ViewerError("\(u.lastPathComponent) isn't there any more.") }
        var from = u, what = "", count = 0
        if d.boolValue { guard let p = GmodPack(folder: u) else { throw ViewerError("There are no GMod models in \(u.lastPathComponent).") }; count = p.files.keys.filter { $0.hasSuffix(".mdl") }.count; what = p.title }
        else if ext == "gma" { guard let p = GmodPack(gma: u) else { throw ViewerError("\(u.lastPathComponent) isn't a GMod addon MacIV can read.") }; count = p.files.keys.filter { $0.hasSuffix(".mdl") }.count; what = p.title }
        else if ext == "mdl" { // Take the whole addon around it, since the textures live elsewhere in it.
            var up = u.deletingLastPathComponent(); while up.path != "/", up.lastPathComponent.lowercased() != "models" { up.deleteLastPathComponent() }
            guard up.path != "/" else { throw ViewerError("Choose the addon's folder instead: this model isn't inside a folder called models, so MacIV can't find its textures.") }
            from = up.deletingLastPathComponent(); guard !steam.contains(where: { from.path.hasPrefix($0.path) }) else { throw ViewerError("That model is part of Garry's Mod on this Mac, so it's in the list already.") }
            guard let p = GmodPack(folder: from) else { throw ViewerError("That model can't be read.") }; count = p.files.keys.filter { $0.hasSuffix(".mdl") }.count; what = p.title }
        else { throw ViewerError(ext == "bin" ? "That's an addon still packed by Steam. Start Garry's Mod once and it unpacks it, then it shows up here by itself." : "MacIV can import GMod addons (.gma), models (.mdl) and unpacked addon folders.") }
        guard count > 0 else { throw ViewerError("There are no models in \(what).") }
        try fm.createDirectory(at: store, withIntermediateDirectories: true); let to = store.appendingPathComponent(Exporter.safe(from.lastPathComponent))
        guard !to.standardizedFileURL.path.hasPrefix(from.standardizedFileURL.path + "/") else { throw ViewerError("That's MacIV's own folder.") }
        if to.standardizedFileURL != from.standardizedFileURL {
            guard !fm.fileExists(atPath: to.path) else { throw ViewerError("\(what) is imported already.") }
            let half = store.appendingPathComponent(".half-" + UUID().uuidString); do { try fm.copyItem(at: from, to: half); try fm.moveItem(at: half, to: to) } catch { try? fm.removeItem(at: half); throw error } }
        return "imported \(what): \(count) model\(count == 1 ? "" : "s")"
    }
}
