import Foundation

/// Liberty Pro Max's own mods folder. Every folder in it is a mod, whose files are read in place of the game's, so the installed game stays as it is.
struct PortMods: Sendable {
    let dir: URL
    /// `--mods-folder <folder>` uses another one, for tests.
    static let usual: URL = { let a = CommandLine.arguments; if let i = a.firstIndex(of: "--mods-folder"), i + 1 < a.count { return URL(fileURLWithPath: a[i + 1]) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("gtaiv/drive_c/mods") }()
    init(_ d: URL = PortMods.usual) { dir = d }

    struct Mod: Identifiable { let name: String, files: [String], date: Date; var id: String { name } }
    /// Every mod there, whoever put it in. Folders that start with a dot aren't read by Liberty Pro Max either.
    func list() -> [Mod] {
        let f = FileManager.default
        return ((try? f.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted().compactMap { n in
            let u = dir.appendingPathComponent(n).resolvingSymlinksInPath(); var d: ObjCBool = false; guard f.fileExists(atPath: u.path, isDirectory: &d), d.boolValue else { return nil }
            let files = (f.enumerator(atPath: u.path)?.compactMap { $0 as? String } ?? []).filter { p in !p.split(separator: "/").contains { $0.hasPrefix(".") } && { var d: ObjCBool = false; return f.fileExists(atPath: u.appendingPathComponent(p).path, isDirectory: &d) && !d.boolValue }() }
            return Mod(name: n, files: files.sorted(), date: (try? f.attributesOfItem(atPath: u.path))?[.creationDate] as? Date ?? .distantPast)
        }
    }

    /// Why Liberty Pro Max can't use a change, or nil when it can.
    static func refusal(_ archive: String?, _ name: String, removing: Bool = false, program: Bool = false) -> String? {
        let place = (archive ?? name).lowercased().replacingOccurrences(of: "\\", with: "/"), ext = (name as NSString).pathExtension.lowercased()
        if removing { return "Liberty Pro Max can't leave out files the game has" }
        if program || ["asi", "dll", "exe", "com", "scr", "bat", "cmd", "cs", "vb", "lua"].contains(ext) { return "programs don't run in Liberty Pro Max" }
        let parts = place.split(separator: "/").map(String.init); guard let top = parts.first, parts.count > 1, ["common", "pc", "audio", "movies", "tlad", "tbogt"].contains(top) else { return "Liberty Pro Max has no use for this file" }
        let episode = top == "tlad" || top == "tbogt", inside = episode ? parts.dropFirst().joined(separator: "/") : place
        if episode, place.hasSuffix(".img") { return "Liberty Pro Max doesn't read changed .img archives of the episodes" }
        if inside.hasPrefix("common/shaders/") || ["common/data/frontend_menus.xml", "common/data/frontend_pc.dat", "pc/textures/stipple.wtd"].contains(inside) { return "Liberty Pro Max always uses its own" }
        return nil
    }

    /// The file's path as the game sees it: a mod may keep its files in folders of its own.
    private static func key(_ p: String) -> String {
        let c = p.lowercased().split(separator: "/").map(String.init), at = c.firstIndex { ["tlad", "tbogt"].contains($0) } ?? c.firstIndex { ["common", "pc", "audio", "movies"].contains($0) } ?? 0; return c[at...].joined(separator: "/")
    }
    /// What a mod changes: files by their path, and by name what its .img archives hold, because those are all looked up together.
    private func touches(_ m: Mod, _ key: GameKey) -> Set<String> {
        var out = Set<String>(); for p in m.files { if p.lowercased().hasSuffix(".img") { for n in ((try? Archives.img(dir.appendingPathComponent(m.name).appendingPathComponent(p), key)) ?? [:]).keys { out.insert("in archives: " + n) } } else { out.insert(Self.key(p)) } }; return out
    }
    private static func folder(_ title: String) -> String {
        let s = String(title.unicodeScalars.map { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || " -_()+.,'".unicodeScalars.contains($0)) ? Character($0) : "-" }.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: " .-")); return s.isEmpty ? "mod" : s
    }

    /// Puts a mod in as one new folder. It is made under a hidden name, read back, and only then shown to Liberty Pro Max. A mod of the same name is replaced.
    func install(_ title: String, _ writes: [Write], _ lib: GameLibrary, trash: Bool = true) throws {
        if Workshop.running() { throw ViewerError("The game is running. Quit it first, then try again.") }
        var seen = Set<String>(); let w = Array(writes.reversed().filter { seen.insert($0.place.lowercased()).inserted }.reversed()).filter { Self.refusal($0.archive, $0.name, removing: $0.data == nil) == nil }
        guard !w.isEmpty else { throw ViewerError("There's nothing in it that Liberty Pro Max can use.") }
        let f = FileManager.default, name = Self.folder(title), place = dir.appendingPathComponent(name), tmp = dir.appendingPathComponent(".maciv-" + UUID().uuidString)
        try f.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? f.removeItem(at: tmp) }
        func inside(_ p: String) throws -> URL { let c = p.split(whereSeparator: { $0 == "/" || $0 == "\\" }).map(String.init); guard !c.isEmpty, !c.contains(where: { $0.hasPrefix(".") || $0.contains(":") || $0.contains("\0") }) else { throw ViewerError("\(p) isn't a place in the game folder.") }
            let u = c.reduce(tmp) { $0.appendingPathComponent($1) }; try f.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); return u }
        for x in w where x.archive == nil { try x.data!.write(to: inside(x.name)) }
        for (a, g) in Dictionary(grouping: w.filter { $0.archive != nil }, by: { $0.archive! }) {
            let from = a.split(separator: "/").reduce(lib.root) { $0.appendingPathComponent(String($1)) }, to = try inside(a), ops = g.map { ArchiveOp(name: $0.name, data: $0.data) }; if f.fileExists(atPath: to.path) { throw ViewerError("\(a) is both replaced and edited by this mod. Do those one at a time.") }
            // Liberty Pro Max adds .img archives to the game's, so only the new files go in; an .rpf is read in place of the game's, so that one has to be whole.
            if a.lowercased().hasSuffix(".img") { try Rewriter.excerpt(ops, of: from, to: to, lib.key) } else { try f.copyItem(at: from, to: to); chmod(to.path, 0o644); try Rewriter.apply(ops, to: to, lib.key) }
            let back = a.lowercased().hasSuffix(".img") ? try Archives.img(to, lib.key) : try Archives.rpf(to, lib.key)
            for x in g { guard back[x.name.lowercased()]?.load() == x.data else { throw ViewerError("\(x.name) didn't come out right, so nothing was installed.") } }
        }
        let made = touches(Mod(name: tmp.lastPathComponent, files: f.enumerator(atPath: tmp.path)?.compactMap { $0 as? String }.filter { var d: ObjCBool = false; return f.fileExists(atPath: tmp.appendingPathComponent($0).path, isDirectory: &d) && !d.boolValue } ?? [], date: Date()), lib.key)
        for m in list() where m.name.lowercased() != name.lowercased() { if let c = touches(m, lib.key).intersection(made).sorted().first { throw ViewerError("“\(m.name)” already changes \((c.replacingOccurrences(of: "in archives: ", with: "") as NSString).lastPathComponent), and Liberty Pro Max can use only one of the two. Take “\(m.name)” out first.") } }
        if let old = list().first(where: { $0.name.lowercased() == name.lowercased() }) { try remove(old, trash: trash) }
        try f.moveItem(at: tmp, to: place)
    }
    /// Takes a mod out. It goes to the Trash, because the user may have put it there without MacIV.
    func remove(_ m: Mod, trash: Bool = true) throws {
        if Workshop.running() { throw ViewerError("The game is running. Quit it first, then try again.") }
        guard !m.name.isEmpty, !m.name.contains("/"), !m.name.hasPrefix(".") else { return }; let u = dir.appendingPathComponent(m.name); if trash { try FileManager.default.trashItem(at: u, resultingItemURL: nil) } else { try FileManager.default.removeItem(at: u) }
    }
}
