import Foundation

/// A mod the user wants to install, worked out into single file changes they can look over first.
struct ModPlan: Identifiable {
    struct Spot: Hashable { let archive: String?, name: String, exists: Bool
        var place: String { (archive.map { $0 + "/" } ?? "") + name }
        var text: String { (archive.map { $0 + "  /  " } ?? "") + (name.hasPrefix("#") ? UInt32(name.dropFirst()).map { String(format: "sound %08x", $0) } ?? name : name) } }
    struct Item: Identifiable { let id: Int, file: String, source: URL?, spots: [Spot]; var pick: Set<Int>, note: String?; var blocked = false, program = false }
    let id = UUID(), title: String; var items: [Item], skipped: [String]; let temp: URL?
    var count: Int { items.reduce(0) { $0 + $1.pick.count } }
    /// Files that are, or would become, code the game runs: judged by content, by the name in the mod and by the name in the game.
    var plugins: [String] { items.filter { i in i.source != nil && !i.pick.isEmpty && (i.program || ([i.file] + i.pick.map { i.spots[$0].name }).contains { Self.code.contains(($0 as NSString).pathExtension.lowercased()) }) }.map(\.file) }
    private static let code: Set<String> = ["asi", "dll", "exe", "com", "scr", "bat", "cmd", "cs", "vb", "lua"]

    /// Why a change can't be made in the place chosen for mods, or nil.
    static func refusal(_ i: Item, _ k: Int, port: Bool) -> String? { port ? PortMods.refusal(i.spots[k].archive, i.spots[k].name, removing: i.source == nil, program: i.program) : nil }
    func count(port: Bool) -> Int { items.reduce(0) { n, i in n + i.pick.filter { Self.refusal(i, $0, port: port) == nil }.count } }
    func writes(port: Bool = false) throws -> [Write] { try items.flatMap { i in let d = try i.source.map { try Data(contentsOf: $0, options: .mappedIfSafe) }; return i.pick.sorted().filter { Self.refusal(i, $0, port: port) == nil }.map { Write(archive: i.spots[$0].archive, name: i.spots[$0].name, data: d) } } }
    func discard() { if let temp { try? FileManager.default.removeItem(at: temp) } }

    static let packs = ["zip", "oiv", "rar", "7z"]
    private static let resources: Set<String> = ["wtd", "wdr", "wdd", "wft", "wad", "wbn", "wbd", "wpfl"], ignored: Set<String> = ["ds_store", "url", "jpg", "jpeg", "png", "bmp", "gif", "pdf", "md", "html", "htm", "rtf", "doc", "docx", "psd", "db", "lnk", "bat"]

    /// Accepts loose files, folders and packed mods (zip, oiv, and rar or 7z where macOS can open them).
    static func read(_ urls: [URL], _ lib: GameLibrary, _ index: GameIndex) throws -> ModPlan {
        let fm = FileManager.default, title = urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "\(urls.count) files"
        var files: [(URL, [String])] = [], skipped: [String] = [], temp: URL?, oiv: URL?
        func walk(_ u: URL, _ base: [String]) {
            guard let e = fm.enumerator(at: u, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return }; let skip = u.standardizedFileURL.pathComponents.count
            for case let f as URL in e where (try? f.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])).map({ $0.isRegularFile == true && $0.isSymbolicLink != true }) ?? false {
                let c = base + f.standardizedFileURL.pathComponents.dropFirst(skip); if !c.contains("__MACOSX"), !f.lastPathComponent.hasPrefix(".") { files.append((f, Array(c))) }
            }
        }
        do {
            for u in urls {
                var d: ObjCBool = false; guard fm.fileExists(atPath: u.path, isDirectory: &d) else { continue }
                if d.boolValue { walk(u, [u.lastPathComponent]) }
                else if packs.contains(u.pathExtension.lowercased()) {
                    let t = temp ?? fm.temporaryDirectory.appendingPathComponent("MacIV-" + UUID().uuidString); temp = t; let to = t.appendingPathComponent("\(files.count)-" + UUID().uuidString); try fm.createDirectory(at: to, withIntermediateDirectories: true)
                    // bsdtar refuses absolute paths, ".." and writing through links by default.
                    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/tar"); p.arguments = ["-xf", u.path, "-C", to.path]; p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice; try p.run(); p.waitUntilExit()
                    guard p.terminationStatus == 0 else { throw ViewerError("\(u.lastPathComponent) couldn't be unpacked. Unpack it yourself and choose the folder instead.") }
                    let x = to.appendingPathComponent("assembly.xml"); if fm.fileExists(atPath: x.path) { oiv = x } else { walk(to, []) }
                } else { files.append((u, [u.lastPathComponent])) }
            }
            if let oiv { if urls.count > 1 { throw ViewerError("Install OpenIV packages one at a time.") }; return try package(oiv, title, lib, index, temp) }
        } catch { if let temp { try? fm.removeItem(at: temp) }; throw error }

        let map = Map(lib, index), plugins = Set(files.filter { $0.1.last!.lowercased().hasSuffix(".asi") }.map { $0.1.dropLast().joined(separator: "/") })
        var items: [Item] = []
        for (u, c) in files.sorted(by: { $0.1.joined(separator: "/") < $1.1.joined(separator: "/") }) {
            let name = c.last!, ext = (name as NSString).pathExtension.lowercased(), shown = c.joined(separator: "/")
            var spots = map.path(c), pick = Set<Int>()
            if spots.count == 1 { pick = [0] }
            else if spots.isEmpty {
                if ["asi", "dll", "ini"].contains(ext), plugins.contains(c.dropLast().joined(separator: "/")) { spots = [.init(archive: nil, name: name, exists: map.loose[name.lowercased()] != nil)]; pick = [0] }
                else { spots = map.named(name); if spots.count == 1 { pick = [0] } }
            }
            if spots.isEmpty { if !ignored.contains(ext) { skipped.append(shown) }; continue }
            items.append(check(.init(id: items.count, file: shown, source: u, spots: spots, pick: pick, note: spots.count > 1 ? "in \(spots.count) places; choose which" : nil), ext))
        }
        return ModPlan(title: title, items: items, skipped: skipped, temp: temp)
    }
    private static func check(_ i: Item, _ ext: String) -> Item {
        var i = i; guard let s = i.source, let h = try? FileHandle(forReadingFrom: s), let d = try? h.read(upToCount: 16) else { return i }
        i.program = d.prefix(2) == Data("MZ".utf8)                                    // any Windows program, whatever it is called
        if resources.contains(ext), !Rewriter.isResource(d) { i.pick = []; i.blocked = true; i.note = "not a PC version GTA IV file" }
        return i
    }

    /// Finds where in the game a file from a mod belongs.
    private struct Map {
        var archives: [String: String] = [:], loose: [String: String] = [:], folders: [String: String] = [:], inside: [String: [(String, String)]] = [:], has = Set<String>()
        init(_ lib: GameLibrary, _ x: GameIndex) {
            for a in x.archives where a.id != GameIndex.loose { archives[a.id.lowercased()] = a.id; add(a.id) }
            for i in x.items { if i.loose != nil { loose[i.name.lowercased()] = i.name; add(i.name) } else { if i.kind != .audio { inside[i.file, default: []].append((i.archive, i.file)) }; has.insert(i.archive.lowercased() + "/" + (i.kind == .audio ? i.raw : i.file)) } }
        }
        private mutating func add(_ p: String) { var c = p.split(separator: "/").dropLast(); while !c.isEmpty { let f = c.joined(separator: "/"); folders[f.lowercased()] = f; c = c.dropLast() } }
        /// Sound archives know their files by number only.
        private func inner(_ a: String, _ n: String) -> ModPlan.Spot { let l = a.lowercased(), name = l.hasSuffix(".rpf") && l.contains("audio/") ? "#\(Rewriter.number(n))" : n; return .init(archive: a, name: name, exists: has.contains(l + "/" + name.lowercased())) }
        /// Uses the folders the mod came in: `.../pc/models/cdimages/vehicles.img/infernus.wft`, `.../common/data/handling.dat`.
        func path(_ c: [String]) -> [ModPlan.Spot] {
            for s in c.indices {
                let t = Array(c[s...]), low = t.map { $0.lowercased() }
                if t.count > 1, let a = archives[low.dropLast().joined(separator: "/")] { return [inner(a, t.last!)] }
                let whole = low.joined(separator: "/"); if let a = archives[whole] ?? loose[whole] { if t.count > 1 || whole != "readme.txt" { return [.init(archive: nil, name: a, exists: true)] } }
                if t.count > 2, let f = folders[low.dropLast().joined(separator: "/")], ["pc", "common", "tlad", "tbogt"].contains(low[0]) { return [.init(archive: nil, name: f + "/" + t.last!, exists: false)] }
            }
            // A folder named after an archive, without the path to it.
            guard c.count > 1, case let a = c[c.count - 2].lowercased(), a.hasSuffix(".img") || a.hasSuffix(".rpf") else { return [] }
            let n = c.last!; return archives.values.filter { $0.lowercased().hasSuffix("/" + a) }.sorted().map { inner($0, n) }
        }
        /// Every place that already has a file of this name.
        func named(_ n: String) -> [ModPlan.Spot] {
            let l = n.lowercased(); if ["readme.txt", "license.txt"].contains(l) { return [] }
            return (inside[l] ?? []).map { .init(archive: $0.0, name: $0.1, exists: true) } + (archives.values.sorted() + loose.values.sorted()).filter { $0.lowercased().hasSuffix("/" + l) }.map { .init(archive: nil, name: $0, exists: true) }
        }
        func spot(_ archive: String?, _ name: String) -> ModPlan.Spot? {
            let p = name.replacingOccurrences(of: "\\", with: "/")
            guard let archive else { return .init(archive: nil, name: loose[p.lowercased()] ?? archives[p.lowercased()] ?? p, exists: loose[p.lowercased()] != nil || archives[p.lowercased()] != nil) }
            guard let a = archives[archive.replacingOccurrences(of: "\\", with: "/").lowercased()] else { return nil }; return inner(a, p)
        }
    }

    /// OpenIV's package format: `assembly.xml` says what goes where, `content` has the files.
    private static func package(_ x: URL, _ title: String, _ lib: GameLibrary, _ index: GameIndex, _ temp: URL?) throws -> ModPlan {
        // Links could lead out of the package, so neither the list, the folder nor any file in it may go through one.
        func plain(_ u: URL, _ t: URLFileResourceType) -> Bool { (try? u.resourceValues(forKeys: [.fileResourceTypeKey]))?.fileResourceType == t }
        guard plain(x, .regular) else { throw ViewerError("This OpenIV package is damaged.") }
        let doc = try XMLDocument(contentsOf: x, options: [.nodeLoadExternalEntitiesNever]), map = Map(lib, index); guard let root = doc.rootElement() else { throw ViewerError("This OpenIV package is damaged.") }
        if let t = root.attribute(forName: "target")?.stringValue?.lowercased(), !["iv", "eflc", "gta4", "gtaiv", "episodesfromlibertycity"].contains(t) { throw ViewerError("This package is made for another game (\(t)).") }
        let top = x.deletingLastPathComponent().resolvingSymlinksInPath(), base = top.appendingPathComponent("content"), home = base.path + "/"; var items: [Item] = [], skipped: [String] = []
        /// What a file looks like so far: as an earlier step left it, or as it is in the game.
        func now(_ s: Spot) throws -> Data? {
            if let i = items.last(where: { $0.spots[0].archive?.lowercased() == s.archive?.lowercased() && $0.spots[0].name.lowercased() == s.name.lowercased() }) { return try i.source.map { try Data(contentsOf: $0) } }
            guard s.exists else { return nil }; if let a = s.archive { return lib.archive(a)[s.name.lowercased()]?.load() }; return try Data(contentsOf: lib.root.appendingPathComponent(s.name))
        }
        /// Runs the steps that change single lines or nodes, and puts the outcome in as a whole file.
        func edit(_ n: XMLElement, _ archive: String?, _ kind: String) {
            let path = n.attribute(forName: "path")?.stringValue ?? ""; guard !path.isEmpty, let s = map.spot(archive, path) else { skipped.append("\(path) (\(archive ?? "?") isn't in this game)"); return }
            do {
                let make = n.attribute(forName: "createIfNotExist")?.stringValue?.lowercased() == "true"; guard let old = try now(s) ?? (make && kind == "text" ? Data() : nil) else { skipped.append("\(path) (not in this game)"); return }
                // Lines are changed in text only, never in programs or the game's packed files.
                if old.starts(with: Data("MZ".utf8)) || old.starts(with: Data("RSC".utf8)) { skipped.append("\(path) (not a text file)"); return }
                var missed: [String] = []; let new = kind == "text" ? try PackSteps.text(old, n, &missed) : try PackSteps.xml(old, n, &missed); skipped += missed.map { "\(s.name): \($0)" }; guard new != old else { return }
                let u = top.appendingPathComponent("made-" + UUID().uuidString); try new.write(to: u); items.removeAll { $0.spots[0].archive?.lowercased() == s.archive?.lowercased() && $0.spots[0].name.lowercased() == s.name.lowercased() }
                let steps = n.children?.filter { $0.kind == .element }.count ?? 0; items.append(check(.init(id: (items.map(\.id).max() ?? -1) + 1, file: s.name, source: u, spots: [s], pick: [0], note: "\(steps) change\(steps == 1 ? "" : "s") inside the file"), (s.name as NSString).pathExtension.lowercased()))
            } catch { skipped.append("\(path) (\(error.localizedDescription))") }
        }
        func go(_ e: XMLElement, _ archive: String?) {
            for case let n as XMLElement in e.children ?? [] {
                let text = (n.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines), kind = n.name ?? ""
                switch kind {
                case "add", "file", "delete":
                    let src = n.attribute(forName: "source")?.stringValue?.replacingOccurrences(of: "\\", with: "/"), u = src.map { base.appendingPathComponent($0).resolvingSymlinksInPath() }
                    guard let s = map.spot(archive, text), !text.isEmpty else { skipped.append("\(text) (\(archive ?? "?") isn't in this game)"); continue }
                    if kind == "delete" { if s.exists { items.append(.init(id: (items.map(\.id).max() ?? -1) + 1, file: "remove " + s.name, source: nil, spots: [s], pick: [0], note: nil)) }; continue }
                    guard let u, u.path.hasPrefix(home), plain(u, .regular) else { skipped.append("\(text) (not in the package)"); continue }
                    items.append(check(.init(id: (items.map(\.id).max() ?? -1) + 1, file: src!, source: u, spots: [s], pick: [0], note: nil), (s.name as NSString).pathExtension.lowercased()))
                case "archive": if archive != nil { skipped.append("an archive inside an archive") } else { go(n, n.attribute(forName: "path")?.stringValue) }
                case "text", "xml": edit(n, archive, kind)
                case "defragmentation": continue                                                // MacIV leaves no holes that matter
                default: skipped.append("a “\(kind)” step, which MacIV doesn't support")
                }
            }
        }
        for c in root.elements(forName: "content") { go(c, nil) }
        let name = (try? doc.nodes(forXPath: "//metadata/name").first?.stringValue) ?? nil
        return ModPlan(title: name.flatMap { $0.isEmpty ? nil : $0 } ?? title, items: items, skipped: skipped, temp: temp)
    }
}

/// The steps of an OpenIV package that change part of a file. The format doesn't say what happens when several lines fit: here an insertion goes to the first, a replacement and a removal to all.
enum PackSteps {
    static func fits(_ line: String, _ want: String, _ how: String) -> Bool {
        switch how.lowercased() {
        case "startwith": return line.hasPrefix(want)
        case "mask":
            // Only * and ? mean something; everything else stands for itself.
            let l = Array(line), m = Array(want); var i = 0, j = 0, star = -1, back = 0
            while i < l.count { if j < m.count, m[j] == "?" || (m[j] == l[i] && m[j] != "*") { i += 1; j += 1 } else if j < m.count, m[j] == "*" { star = j; back = i; j += 1 } else if star >= 0 { j = star + 1; back += 1; i = back } else { return false } }
            while j < m.count, m[j] == "*" { j += 1 }; return j == m.count
        default: return line == want }
    }
    static func text(_ old: Data, _ n: XMLElement, _ missed: inout [String]) throws -> Data {
        // Latin 1 gives every byte back as it was; only files that say so are read as UTF-8.
        let mark = Data([0xEF, 0xBB, 0xBF]), utf = old.starts(with: mark), code: String.Encoding = utf ? .utf8 : .isoLatin1; guard let whole = String(data: utf ? old.dropFirst(3) : old, encoding: code) else { throw ViewerError("can't be read as text") }
        let end = whole.contains("\r\n") || old.isEmpty ? "\r\n" : "\n"; var lines = whole.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n"); let closed = lines.last == ""; if closed { lines.removeLast() }
        for case let c as XMLElement in n.children ?? [] {
            let body = (c.stringValue ?? "").replacingOccurrences(of: "\r\n", with: "\n"), new = body.components(separatedBy: "\n"), want = c.attribute(forName: "line")?.stringValue ?? "", how = c.attribute(forName: "condition")?.stringValue ?? "Equal"
            switch c.name ?? "" {
            case "add": lines += new
            case "insert": if let i = lines.firstIndex(where: { fits($0, want, how) }) { lines.insert(contentsOf: new, at: c.attribute(forName: "where")?.stringValue?.lowercased() == "before" ? i : i + 1) } else { missed.append("no line like “\(want)”") }
            case "replace": if lines.contains(where: { fits($0, want, how) }) { lines = lines.flatMap { fits($0, want, how) ? new : [$0] } } else { missed.append("no line like “\(want)”") }
            case "delete": let k = lines.count; lines.removeAll { fits($0, body, how) }; if lines.count == k { missed.append("no line like “\(body)”") }
            default: missed.append("a “\(c.name ?? "")” step, which MacIV doesn't know") }
        }
        guard let d = (lines.joined(separator: end) + (closed || old.isEmpty ? end : "")).data(using: code) else { throw ViewerError("has a letter the game can't show") }; return (utf ? mark : Data()) + d
    }
    static func xml(_ old: Data, _ n: XMLElement, _ missed: inout [String]) throws -> Data {
        let doc = try XMLDocument(data: old, options: [.nodeLoadExternalEntitiesNever, .nodePreserveAll]); var did = false
        for case let c as XMLElement in n.children ?? [] {
            let path = c.attribute(forName: "xpath")?.stringValue ?? ""; guard !path.isEmpty, let at = try? doc.nodes(forXPath: path).first else { missed.append("nothing at \(path)"); continue }
            let new = (c.children ?? []).filter { $0.kind != .text || !($0.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.compactMap { $0.copy() as? XMLNode }, up = at.parent as? XMLElement
            switch c.name ?? "" {
            case "add":
                let how = c.attribute(forName: "append")?.stringValue?.lowercased() ?? "last"
                if how == "before" || how == "after" { guard let up else { missed.append("nothing can go beside \(path)"); continue }; for (k, x) in new.enumerated() { up.insertChild(x, at: at.index + (how == "after" ? 1 + k : 0)) } }
                else if let e = at as? XMLElement { for (k, x) in new.enumerated() { how == "first" ? e.insertChild(x, at: k) : e.addChild(x) } } else { missed.append("nothing can go into \(path)"); continue }
            case "replace": guard let up else { missed.append("\(path) can't be replaced"); continue }; if at.kind == .attribute { at.stringValue = c.stringValue } else { let k = at.index; up.removeChild(at: k); for (j, x) in new.enumerated() { up.insertChild(x, at: k + j) } }
            case "remove": if at.kind == .attribute, let name = at.name { up?.removeAttribute(forName: name) } else if up != nil { at.detach() } else { missed.append("\(path) can't be removed"); continue }
            default: missed.append("a “\(c.name ?? "")” step, which MacIV doesn't know"); continue }
            did = true
        }
        return did ? doc.xmlData(options: [.nodePreserveAll]) : old
    }
}
