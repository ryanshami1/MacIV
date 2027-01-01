import Foundation
import ImageIO

/// A website someone made for the game's internet cafés: a few pages, each a column of blocks.
struct MySite: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case heading, text, picture, beside, link, line, gap }
    struct Block: Codable, Identifiable, Equatable, Sendable {
        var id = UUID(), kind: Kind, text = "", link = "", picture = "", align = 0, size = 14, ink: UInt32? = nil, back: UInt32? = nil
        enum CodingKeys: String, CodingKey { case kind, text, link, picture, align, size, ink, back }
        init(_ k: Kind, _ t: String = "") { kind = k; text = t; size = k == .heading ? 26 : 14; align = k == .picture || k == .link ? 2 : 0 }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self); kind = try c.decode(Kind.self, forKey: .kind); text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""; link = try c.decodeIfPresent(String.self, forKey: .link) ?? ""; picture = try c.decodeIfPresent(String.self, forKey: .picture) ?? ""
            align = try c.decodeIfPresent(Int.self, forKey: .align) ?? 0; size = try c.decodeIfPresent(Int.self, forKey: .size) ?? 14; ink = try c.decodeIfPresent(UInt32.self, forKey: .ink); back = try c.decodeIfPresent(UInt32.self, forKey: .back)
        }
    }
    struct Page: Codable, Equatable, Sendable { var name: String, title: String, back: UInt32 = 0xFFFFFF, ink: UInt32 = 0x000000, links: UInt32 = 0x0033FF, blocks: [Block] = [] }
    var id = UUID(), address: String, author = "", pages: [Page]
    enum CodingKeys: String, CodingKey { case address, author, pages }

    /// Sizes the game's own pages use.
    static let sizes = [12, 13, 14, 16, 18, 26, 30]
    static func new(_ n: Int) -> MySite {
        var p = Page(name: "index", title: "My website"); p.blocks = [Block(.heading, "Welcome to my website"), Block(.text, "Write something here."), Block(.line)]; return MySite(address: "www.mywebsite\(n > 1 ? "\(n)" : "").com", pages: [p])
    }
    /// What is wrong with an address, or nil. Letters, digits, dashes and dots are all the game's address bar can take.
    static func wrong(_ a: String, _ lib: GameLibrary?, own: Bool = false) -> String? {
        let w = a.split(separator: ".", omittingEmptySubsequences: false)
        if w.count != 3 || w[0] != "www" && !a.hasSuffix(WebBuilder.under) { return "It has to look like www.name.com or name\(WebBuilder.under)" }
        if w.contains(where: { $0.isEmpty || $0.hasPrefix("-") || $0.hasSuffix("-") }) || !a.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-" || $0 == ".") }) { return "Only small letters, digits and dashes work" }
        if WebBuilder.owns(a) { return "That one belongs to the website builder" }
        if a.count > 40 { return "That's too long for the game's address bar" }
        if !own, let lib, Episode.allCases.contains(where: { (try? FileManager.default.contentsOfDirectory(atPath: lib.root.appendingPathComponent($0.rawValue + "pc/html/" + a).path))?.contains { $0.lowercased().hasSuffix(".whm") } == true }) { return "The game already has a website there" }
        return nil
    }
    /// Where a link goes: `page:news` is another page of this site, anything else an address in the game.
    func target(_ l: String) -> String { l.hasPrefix("page:") ? address + "/" + l.dropFirst(5) + ".html" : l }
    /// Makes sure that a site from someone else has nothing in it that a site made here couldn't have.
    func checked() throws -> MySite {
        func plain(_ s: String) -> Bool { !s.isEmpty && s.count <= 20 && s.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber) } }
        if let w = Self.wrong(address, nil) { throw ViewerError("Its address can't be used. \(w).") }
        guard pages.first?.name == "index", pages.count <= 20, Set(pages.map(\.name)).count == pages.count, pages.allSatisfy({ plain($0.name) && $0.title.count <= 200 && $0.blocks.count <= 200 }) else { throw ViewerError("Its pages can't be used.") }
        var s = self; s.author = String(author.prefix(60)); for p in s.pages.indices { for b in s.pages[p].blocks.indices { let x = s.pages[p].blocks[b]
            guard x.picture.isEmpty || plain(x.picture), x.text.count <= 10_000, x.link.count <= 100 else { throw ViewerError("Something on its page \(s.pages[p].name) can't be used.") }
            s.pages[p].blocks[b].align = max(0, min(2, x.align)); s.pages[p].blocks[b].size = Self.sizes.min { abs($0 - max(0, min(99, x.size))) < abs($1 - max(0, min(99, x.size))) }! } }
        return s
    }
    var pictures: Set<String> { Set(pages.flatMap(\.blocks).filter { $0.kind == .picture || $0.kind == .beside }.map(\.picture).filter { !$0.isEmpty }) }
}

/// Where the websites someone makes are kept until they put them somewhere.
struct SiteShelf: Sendable {
    let dir: URL
    /// `--sites-folder <folder>` uses another one, for tests.
    static let usual = SiteShelf(dir: CommandLine.arguments.firstIndex(of: "--sites-folder").flatMap { $0 + 1 < CommandLine.arguments.count ? URL(fileURLWithPath: CommandLine.arguments[$0 + 1]) : nil } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/Websites"))
    func folder(_ s: MySite) -> URL { dir.appendingPathComponent(s.id.uuidString) }
    func list() -> [MySite] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).compactMap { u in
            guard let i = UUID(uuidString: u.lastPathComponent), let d = try? Data(contentsOf: u.appendingPathComponent("site.json")), var s = try? JSONDecoder().decode(MySite.self, from: d) else { return nil }; s.id = i; return s }.sorted { $0.address < $1.address }
    }
    static func json(_ s: MySite) throws -> Data { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; return try e.encode(s) }
    func save(_ s: MySite) throws { try FileManager.default.createDirectory(at: folder(s), withIntermediateDirectories: true); try Self.json(s).write(to: folder(s).appendingPathComponent("site.json"), options: .atomic) }
    func image(_ s: MySite, _ n: String) -> CGImage? { guard !n.contains("/"), let c = CGImageSourceCreateWithURL(folder(s).appendingPathComponent(n + ".png") as CFURL, nil) else { return nil }; return CGImageSourceCreateImageAtIndex(c, 0, nil) }
    /// Copies a picture in, no larger than a page can show.
    func add(_ u: URL, to s: MySite) throws -> String {
        guard let c = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(c, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 616, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { throw ViewerError("\(u.lastPathComponent) isn't a picture MacIV can read.") }
        try FileManager.default.createDirectory(at: folder(s), withIntermediateDirectories: true); var k = 1; while FileManager.default.fileExists(atPath: folder(s).appendingPathComponent("picture\(k).png").path) { k += 1 }
        guard let o = CGImageDestinationCreateWithURL(folder(s).appendingPathComponent("picture\(k).png") as CFURL, "public.png" as CFString, 1, nil) else { throw ViewerError("The picture couldn't be saved.") }
        CGImageDestinationAddImage(o, i, nil); guard CGImageDestinationFinalize(o) else { throw ViewerError("The picture couldn't be saved.") }; return "picture\(k)"
    }
    /// The files the game reads, one for each page.
    func writes(_ s: MySite, _ like: SitePattern) throws -> [Write] {
        try s.pages.map { p in Write(archive: nil, name: "pc/html/\(s.address)/\(p.name).whm", data: try like.page(p, of: s) { image(s, $0) }) }
    }
    /// The file to send to the tw@ website: the words as plain data and the pictures, no program code.
    func export(_ s: MySite, to out: URL) throws {
        let f = FileManager.default, tmp = f.temporaryDirectory.appendingPathComponent("MacIV-" + UUID().uuidString); try f.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? f.removeItem(at: tmp) }
        try Self.json(s.checked()).write(to: tmp.appendingPathComponent("site.json")); let p = s.pictures.sorted().map { $0 + ".png" }; for n in p { try f.copyItem(at: folder(s).appendingPathComponent(n), to: tmp.appendingPathComponent(n)) }
        _ = try Self.run("/usr/bin/zip", ["-q", "-X", "site.zip", "site.json"] + p, in: tmp); if f.fileExists(atPath: out.path) { _ = try f.replaceItemAt(out, withItemAt: tmp.appendingPathComponent("site.zip")) } else { try f.moveItem(at: tmp.appendingPathComponent("site.zip"), to: out) }
    }
    /// Opens a file like that, to look at someone else's website.
    func open(_ zip: URL) throws -> MySite {
        let f = FileManager.default, tmp = f.temporaryDirectory.appendingPathComponent("MacIV-" + UUID().uuidString); try f.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? f.removeItem(at: tmp) }
        let sums = try Self.run("/usr/bin/unzip", ["-Z", "-t", zip.path], in: tmp).split(separator: " ").compactMap { Int($0) }; guard sums.count >= 2, sums[0] <= 200, sums[1] < 100_000_000 else { throw ViewerError("That file is too big to be a website.") }
        _ = try Self.run("/usr/bin/unzip", ["-qq", "-j", "-o", zip.path, "-d", tmp.path], in: tmp)
        func real(_ n: String) -> URL? { let u = tmp.appendingPathComponent(n); return (try? f.attributesOfItem(atPath: u.path))?[.type] as? FileAttributeType == .typeRegular ? u : nil }
        guard let j = real("site.json"), let d = try? Data(contentsOf: j), var s = try? JSONDecoder().decode(MySite.self, from: d).checked() else { throw ViewerError("That isn't a website made with MacIV.") }
        s.id = UUID(); var names: [String: String] = [:]; do { for n in s.pictures.sorted() { guard let u = real(n + ".png") else { throw ViewerError("Its picture \(n) is missing.") }; names[n] = try add(u, to: s) } } catch { try? f.removeItem(at: folder(s)); throw error }
        for p in s.pages.indices { for b in s.pages[p].blocks.indices { let o = s.pages[p].blocks[b].picture; s.pages[p].blocks[b].picture = names[o] ?? "" } }; try save(s); return s
    }
    private static func run(_ tool: String, _ a: [String], in dir: URL) throws -> String {
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = a; p.currentDirectoryURL = dir; p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice; try p.run(); let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw ViewerError("The zip file couldn't be used.") }; return String(decoding: d, as: UTF8.self)
    }
}

/// Writes pages the way the game keeps its own: a tree of boxes that each carry their whole style. The marks for each kind of box come from a page in the player's own game.
struct SitePattern: Sendable {
    /// The game's page is 640 wide, but its scroll bar covers the right edge.
    static let width: Float = 624
    private let box: UInt32, text: UInt32, table: UInt32, cell: UInt32, marks: TextureShelf.Marks, top: UInt32

    init(_ lib: GameLibrary) throws {
        let dir = lib.root.appendingPathComponent("pc/html").resolvingSymlinksInPath(); var found: [UInt32: UInt32] = [:], m: TextureShelf.Marks?, high: UInt32 = 0
        let names = (FileManager.default.enumerator(atPath: dir.path)?.compactMap { $0 as? String } ?? []).filter { $0.lowercased().hasSuffix(".whm") }.sorted()
        for n in ["www.publiclibertyonline.com/index.whm"] + names {
            guard let d = try? Data(contentsOf: dir.appendingPathComponent(n)), let r = Resource(d), r.type == 1, let root = r.ptr(0) else { continue }
            var todo = [root]; while let o = todo.popLast() { found[r.v.u32(o + 4)] = r.v.u32(o); if let a = r.ptr(o + 12) { todo += (0..<r.v.short(o + 16)).compactMap { r.ptr(a + 4 * $0) } } }
            if m == nil, let t = r.ptr(12), let a = r.ptr(t + 24), let x = r.ptr(a) { m = .init(shelf: r.v.u32(t), texture: r.v.u32(x)) }; high = Blob(Data(d.prefix(12))).u32(8) & 0xC0000000
            if found.count == 4, m != nil { break }
        }
        guard let a = found[0], let b = found[1], let c = found[2], let d = found[3], let m else { throw ViewerError("MacIV couldn't read the game's own web pages, which it needs to make new ones.") }; (box, text, table, cell, marks, top) = (a, b, c, d, m, high)
    }

    /// One box before it is written.
    private final class Node {
        let tag: Int; var kids: [Node] = [], own = "", ink: UInt32, size: Int, align: UInt32 = .max, back: UInt32?, wide: Float = -1, high: Float = -1, pad: Float = 0, line = false, over: UInt32 = 0xFF0000FF, up: UInt32 = 4, edge: UInt32?
        init(_ t: Int, _ i: UInt32, _ s: Int, _ k: [Node] = []) { tag = t; ink = i; size = s; kids = k }
    }
    private static func latin(_ s: String) -> [UInt8] {
        let plain = s.replacingOccurrences(of: "\u{2018}", with: "'").replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{201C}", with: "\"").replacingOccurrences(of: "\u{201D}", with: "\"").replacingOccurrences(of: "\u{2014}", with: "-").replacingOccurrences(of: "\u{2013}", with: "-").replacingOccurrences(of: "\u{2026}", with: "...")
        return [UInt8](plain.data(using: .windowsCP1252, allowLossyConversion: true) ?? Data()).filter { $0 >= 32 }
    }

    func page(_ p: MySite.Page, of s: MySite, picture: (String) -> CGImage?) throws -> Data {
        var pics: [String: CGImage] = [:]; for b in p.blocks where !b.picture.isEmpty && (b.kind == .picture || b.kind == .beside) { pics[b.picture] = picture(b.picture) }
        let ink = 0xFF000000 | p.ink, f = ResourceFile(type: 1, top: top); let doc = f.new([UInt8](repeating: 0, count: 0x30)); precondition(doc == 0)
        func words(_ t: String, _ i: UInt32, _ size: Int, link: Bool = false) -> [Node] {
            var out: [Node] = []; for (k, l) in t.components(separatedBy: "\n").enumerated() { if k > 0 { out.append(Node(5, i, size)) }; if !l.isEmpty { let n = Node(-1, i, size); n.own = l; n.line = link; out.append(n) } }; return out
        }
        func linked(_ k: [Node], _ b: MySite.Block, _ i: UInt32) -> [Node] { let t = s.target(b.link.trimmingCharacters(in: .whitespaces)); guard !t.isEmpty else { return k }; let a = Node(2, i, b.size, k); a.own = t; a.line = true; a.over = i; return [a] }
        func image(_ b: MySite.Block, _ most: Int) -> Node? { guard let i = pics[b.picture] else { return nil }; let k = min(1, Double(most) / Double(i.width)), n = Node(0x15, ink, b.size); n.own = b.picture; n.wide = Float((Double(i.width) * k).rounded()); n.high = Float((Double(i.height) * k).rounded()); return n }
        func boxed(_ cells: [Node]) -> Node { let r = Node(0x22, ink, 14, cells), t = Node(0x21, ink, 14, [r]); t.wide = Self.width; return t }
        func td(_ k: [Node], _ b: MySite.Block, _ w: Float, pad: Float = 12) -> Node { let c = Node(0x24, b.ink.map { 0xFF000000 | $0 } ?? ink, b.size, k); c.wide = w; c.pad = pad; c.align = UInt32(max(0, min(2, b.align))); c.back = b.back; return c }
        var rows: [Node] = []
        for b in p.blocks {
            let i = b.ink.map { 0xFF000000 | $0 } ?? (b.kind == .link ? 0xFF000000 | p.links : ink)
            switch b.kind {
            case .heading, .text: rows.append(boxed([td(words(b.text, i, b.size), b, Self.width)]))
            case .link: rows.append(boxed([td(linked(words(b.text.isEmpty ? s.target(b.link) : b.text, i, b.size, link: true), b, i), b, Self.width)]))
            case .picture: if let n = image(b, 600) { rows.append(boxed([td(linked([n], b, i), b, Self.width)])) }
            case .beside: let n = image(b, 240), w = Float(n?.wide ?? 0) + 24; var c: [Node] = []; if let n { c.append(td(linked([n], b, i), b, w)) }; var t = b; t.align = 0; c.append(td(words(b.text, i, b.size), t, n == nil ? Self.width : Self.width - w)); if b.align == 1 { c.reverse() }; rows.append(boxed(c))
            case .line: let c = td([], b, Self.width, pad: 0); c.high = 2; c.back = b.ink ?? p.ink; rows.append(boxed([c]))
            case .gap: let c = td([], b, Self.width, pad: 0); c.high = 20; rows.append(boxed([c])) }
        }
        let title = Node(-1, ink, 14); title.own = p.title.isEmpty ? s.address : p.title; let body = Node(3, ink, 14, rows); body.back = p.back
        let root = Node(0, 0xFF000000, 12, [Node(14, 0xFF000000, 12, [Node(1, 0xFF000000, 12, [title]), Node(32, 0xFF000000, 12)]), body]); var bodyAt = 0

        func string(_ s: String) -> (Int, UInt32) { let b = Self.latin(s), room = max(16, (b.count + 16) & ~15); return (f.new(b + [UInt8](repeating: 0, count: room - b.count)), UInt32(b.count) | UInt32(room) << 16) }
        func write(_ n: Node, _ up: Int?) throws -> Int {
            let plain = n.tag < 0, isTable = n.tag == 0x21, inTable = isTable || n.tag == 0x22 || n.tag == 0x24, o = f.new([UInt8](repeating: 0, count: isTable ? 0x110 : plain ? 0xE0 : 0xF0))
            f.set(o, plain ? text : isTable ? table : inTable ? cell : box); f.set(o + 4, UInt32(plain ? 1 : isTable ? 2 : inTable ? 3 : 0)); f.set(o + 8, to: up)
            f.set(o + 0x14, UInt32([0: 0xF, 3: 0xF, 0x21: 0xF, 0x22: 0x10, 0x24: 0x11][n.tag] ?? 0x12)); f.set(o + 0x18, n.wide); f.set(o + 0x1C, n.high); f.set(o + 0x20, Float(-1)); f.set(o + 0x24, Float(-1))
            if n.tag == 0x15 { f.set(o + 0x20, n.wide); f.set(o + 0x24, n.high) }
            f.set(o + 0x34, 0xFF000000 | (n.back ?? 0xFFFFFF)); f.set(o + 0x44, UInt32(0x19)); f.set(o + 0x48, n.ink); f.set(o + 0x4C, n.align); f.set(o + 0x50, n.tag == 0x24 ? n.up : .max); f.set(o + 0x54, UInt32(n.line ? 0x15 : 0x13)); f.set(o + 0x5C, UInt32(n.size)); f.set(o + 0x68, Float(1.1))
            for k in 0..<4 { let dark = isTable == (k % 2 == 0); f.set(o + 0x6C + 12 * k, UInt32(!inTable || n.tag == 0x22 ? 0xFF000000 : dark ? 0xFF666666 : 0xFFCCCCCC)); f.set(o + 0x70 + 12 * k, UInt32(n.tag == 0x24 ? 0x14 : 0x13)) }
            // Places the game leaves as they are; they are filled the way its own pages have them.
            f.set(o + 0x28, UInt32(0xCDCDCDCD)); for q in plain ? [0xDC] : isTable ? [0x104, 0x108, 0x10C] : inTable ? [] : [0xE8, 0xEC] { f.set(o + q, UInt32(0xCDCDCDCD)) }
            f.set(o + 0xBC, inTable ? n.pad : 1); f.set(o + 0xC0, Float(inTable ? 0 : 1)); f.set(o + 0xC4, UInt32(1)); f.set(o + 0xC8, UInt32(1)); f.set(o + 0xCC, UInt32(n.back == nil ? 0xCDCD0000 : 0xCDCD0001)); f.set(o + 0xD0, n.over); f.set(o + 0xD4, UInt32(0x13))
            if plain { f.set(o + 0xD8, to: string(n.own).0); return o }
            f.set(o + 0xD8, UInt32(n.tag)); if n.tag == 0x22 || n.tag == 0x24 { f.set(o + 0xE8, UInt32.max); f.set(o + 0xEC, UInt32.max) }
            if !n.own.isEmpty { let (a, c) = string(n.own); f.set(o + 0xE0, to: a); f.set(o + 0xE4, c) }
            if n === body { bodyAt = o }
            if !n.kids.isEmpty { guard n.kids.count < 1000 else { throw ViewerError("There's too much on this page.") }; let l = try n.kids.map { try write($0, o) }; f.set(o + 12, to: f.new(pointers: l)); f.set(o + 16, UInt16(l.count)); f.set(o + 18, UInt16(l.count)) }
            return o
        }
        f.set(0, to: try write(root, nil)); f.set(4, to: bodyAt); f.set(8, to: string(title.own).0)
        if !pics.isEmpty { var h = [UInt8](repeating: 0, count: 0x20); h[12] = 1; let t = f.new(h); f.set(t, marks.shelf); try TextureShelf.add(pics.sorted { $0.key < $1.key }.map { .init(name: $0.key, image: $0.value) }, to: f, at: t, marks); f.set(12, to: t) }
        // An empty table of named styles: these pages carry their styles themselves.
        f.set(0x20, to: f.new([UInt8](repeating: 0, count: 4 * 29))); f.set(0x24, UInt16(29)); f.set(0x28, UInt32(0x01000000)); return try f.data()
    }
}
