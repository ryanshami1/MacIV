import Foundation

enum Kind: String, CaseIterable, Identifiable { case model, texture, effect, animation, audio, cutscene, script, collision, text, other
    var id: String { rawValue }
    var title: String { switch self { case .model: "models"; case .texture: "textures"; case .effect: "effects"; case .animation: "animations"; case .audio: "audio"; case .cutscene: "scene files"; case .script: "scripts"; case .collision: "collision"; case .text: "text"; case .other: "other" } }
    static func of(_ name: String, sound: Bool) -> Kind {
        if sound { return .audio }
        switch (name as NSString).pathExtension {
        case "wdr", "wdd", "wft": return .model
        case "wtd": return .texture
        case "wpfl": return .effect
        case "wad": return .animation
        case "cut": return .cutscene
        case "sco": return .script
        case "wbn", "wbd": return .collision
        case "gxt", "txt", "dat", "ide", "ipl", "xml", "csv", "ini", "cfg", "fxl", "cmb", "sps", "meta", "srl", "ped": return .text
        default: return .other }
    }
}

/// One file somewhere in the install: inside an archive, or loose in the game folder.
struct GameItem: Identifiable, Hashable, @unchecked Sendable {
    let id: Int, name: String, file: String, raw: String, archive: String, size: Int, kind: Kind, episode: Episode, entry: FileEntry?, loose: URL?
    func load() -> Data { entry?.load() ?? loose.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) } ?? Data() }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
    var ext: String { (file as NSString).pathExtension }
    var stem: String { (file as NSString).deletingPathExtension }
}

struct GameArchive: Identifiable, Hashable { let id: String; let count: Int
    var name: String { id.split(separator: "/").last.map(String.init) ?? "game folder" }
    var folder: String { id.split(separator: "/").dropLast().joined(separator: " / ").lowercased() } }

/// The table of contents of every archive in the install.
struct GameIndex: @unchecked Sendable {
    var items: [GameItem] = [], archives: [GameArchive] = [], problems: [String] = []
    static let loose = "game folder"

    init() {}
    init(_ lib: GameLibrary) {
        let root = lib.root, fm = FileManager.default; var packed: [String] = [], plain: [(String, Int)] = []
        // The enumerator gives paths relative to the root and doesn't follow links out of it.
        for p in fm.enumerator(atPath: root.path)?.compactMap({ $0 as? String }) ?? [] {
            let l = p.lowercased(); if l.hasPrefix(".maciv-") { continue }
            if l.hasSuffix(".img") || l.hasSuffix(".rpf") { packed.append(p); continue }
            var st = stat(); guard lstat(root.path + "/" + p, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { continue }
            plain.append((p, Int(st.st_size)))
        }
        packed.sort(); var tables = [[String: FileEntry]](repeating: [:], count: packed.count); let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: packed.count) { i in let t = lib.table(packed[i]); lock.lock(); tables[i] = t; lock.unlock() }
        var names: [UInt32: String] = [:]; names = SoundNames.banks(root).mapValues { $0.lowercased() }; for c in lib.cutscenes { names[joaat(c.name)] = c.name }     // sound archives only store name hashes
        func episode(_ p: String) -> Episode { p.hasPrefix("TLAD/") ? .tlad : p.hasPrefix("TBoGT/") ? .tbogt : .iv }
        for (p, t) in zip(packed, tables) {
            if t.isEmpty { problems.append(p); continue }
            let sound = p.lowercased().hasSuffix(".rpf") && p.lowercased().contains("audio"), e = episode(p)
            archives.append(.init(id: p, count: t.count))
            for (n, f) in t.sorted(by: { $0.key < $1.key }) {
                let h = n.hasPrefix("#") ? UInt32(n.dropFirst()) : nil, shown = h.map { names[$0] ?? String(format: "%08x", $0) } ?? n
                items.append(GameItem(id: items.count, name: shown, file: h == nil ? n : shown, raw: n, archive: p, size: f.size, kind: .of(n, sound: sound), episode: e, entry: f, loose: nil))
            }
        }
        plain.sort { $0.0 < $1.0 }; archives.insert(.init(id: Self.loose, count: plain.count), at: 0)
        for (p, s) in plain {
            let n = (p as NSString).lastPathComponent.lowercased()
            items.append(GameItem(id: items.count, name: p, file: n, raw: p, archive: Self.loose, size: s, kind: .of(n, sound: false), episode: episode(p), entry: nil, loose: root.appendingPathComponent(p)))
        }
    }
}
