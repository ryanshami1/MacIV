import Foundation
import AppKit

/// Packs changes into one file in OpenIV's package format, which MacIV and OpenIV both install.
struct ModMaker: Sendable {
    var name = "", version = "1.0", author = "", about = "", colour: UInt32 = 0x004FF0, picture: URL?, lines = true

    func pack(_ w: [Write], to out: URL, _ lib: GameLibrary) throws -> [String] {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines); guard !title.isEmpty else { throw ViewerError("Give the mod a name first.") }; guard !w.isEmpty else { throw ViewerError("There's nothing to pack.") }
        let f = FileManager.default, tmp = f.temporaryDirectory.appendingPathComponent("MacIV-" + UUID().uuidString), content = tmp.appendingPathComponent("content"); try f.createDirectory(at: content, withIntermediateDirectories: true); defer { try? f.removeItem(at: tmp) }
        func e(_ n: String, _ t: String? = nil, _ a: [(String, String)] = [], _ c: [XMLNode] = []) -> XMLElement { let x = XMLElement(name: n, stringValue: t); for (k, v) in a { x.addAttribute(XMLNode.attribute(withName: k, stringValue: v) as! XMLNode) }; c.forEach(x.addChild); return x }
        func verbatim(_ n: String, _ t: String) -> XMLElement { let x = XMLElement(name: n), c = XMLNode(kind: .text, options: .nodeIsCDATA); c.stringValue = t; x.addChild(c); return x }
        var notes: [String] = [], used = Set<String>(), list: [XMLNode] = []
        func keep(_ x: Write) throws -> String { let base = ((x.name.replacingOccurrences(of: "\\", with: "/")) as NSString).lastPathComponent.replacingOccurrences(of: "#", with: "sound "); var n = base, k = 2; while !used.insert(n.lowercased()).inserted { n = "\(k)-" + base; k += 1 }; try x.data!.write(to: content.appendingPathComponent(n)); return n }
        func path(_ p: String) -> String { p.replacingOccurrences(of: "/", with: "\\") }
        func one(_ x: Write, _ inside: Bool) throws -> XMLNode? {
            guard let d = x.data else { return e("delete", inside ? x.name : path(x.name)) }
            if !inside, lines, let old = Self.original(x, lib) { if old == d { return nil }; if let s = Self.steps(old, d) { return e("text", nil, [("path", path(x.name)), ("createIfNotExist", "False")], s) } }
            return e("add", inside ? x.name : path(x.name), [("source", try keep(x))])
        }
        for x in w where x.archive == nil { if let n = try one(x, false) { list.append(n) } }
        for (a, g) in Dictionary(grouping: w.filter { $0.archive != nil }, by: { $0.archive! }).sorted(by: { $0.key < $1.key }) {
            let kind = a.lowercased().hasSuffix(".img") ? "IMG3" : { let m = (try? ReadFile(lib.root.appendingPathComponent(a)).read(0, 4)) ?? Data(); return m == Data("RPF3".utf8) ? "RPF3" : "RPF2" }()
            if g.contains(where: { $0.name.hasPrefix("#") }) { notes.append("the sounds in \((a as NSString).lastPathComponent) have numbers for names, which only MacIV understands") }
            list.append(e("archive", nil, [("path", path(a)), ("createIfNotExist", "False"), ("type", kind)], try g.compactMap { try one($0, true) }))
        }
        guard !list.isEmpty else { throw ViewerError("These files are the same as the game's, so there's nothing to pack.") }
        let v = version.split(separator: ".").map { $0.filter(\.isNumber) }, meta = e("metadata", nil, [], [e("name", title), e("version", nil, [], [e("major", v.first.flatMap { $0.isEmpty ? nil : $0 } ?? "1"), e("minor", v.dropFirst().first.flatMap { $0.isEmpty ? nil : $0 } ?? "0")]), e("author", nil, [], [e("displayName", author.isEmpty ? "unknown" : author)]), verbatim("description", about)])
        let light = Double(colour >> 16 & 255) * 0.3 + Double(colour >> 8 & 255) * 0.59 + Double(colour & 255) * 0.11 > 150, hex = String(format: "$FF%06X", colour & 0xFFFFFF)
        // The id says it's the same mod when a newer version comes, so it depends on the name and its maker.
        let h = Array(Workshop.hash(Data((title + "|" + author).lowercased().utf8)).uppercased()), g = [8, 4, 4, 4, 12].reduce(into: (0, [String]())) { r, n in r.1.append(String(h[r.0..<r.0 + n])); r.0 += n }.1.joined(separator: "-")
        let root = e("package", nil, [("version", "2.2"), ("id", "{\(g)}"), ("target", "IV")], [meta, e("colors", nil, [], [e("headerBackground", hex, [("useBlackTextColor", light ? "True" : "False")]), e("iconBackground", hex)]), e("content", nil, [], list)])
        let doc = XMLDocument(rootElement: root); doc.version = "1.0"; doc.characterEncoding = "utf-8"; try doc.xmlData(options: [.nodePrettyPrint]).write(to: tmp.appendingPathComponent("assembly.xml"))
        if let picture { guard let p = Self.icon(picture) else { throw ViewerError("The picture couldn't be read.") }; try p.write(to: tmp.appendingPathComponent("icon.png")) }
        let z = tmp.appendingPathComponent("out.zip"), p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); p.currentDirectoryURL = tmp; p.arguments = ["-q", "-r", "-X", z.path, "assembly.xml"] + (picture == nil ? [] : ["icon.png"]) + ["content"]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw ViewerError("The package couldn't be made.") }; if f.fileExists(atPath: out.path) { _ = try f.replaceItemAt(out, withItemAt: z) } else { try f.moveItem(at: z, to: out) }; return notes
    }
    /// The game's own version, also when it has been changed since.
    private static func original(_ w: Write, _ lib: GameLibrary) -> Data? { let k = (try? Workshop(lib))?.dir.appendingPathComponent("originals").appendingPathComponent(w.name); return k.flatMap { try? Data(contentsOf: $0) } ?? lib.now(w) }

    /// Only the lines that differ, so that a mod goes together with others that change the same file. Nil when that doesn't give the very same file.
    static func steps(_ old: Data, _ new: Data) -> [XMLNode]? {
        guard old.count < 4_000_000, !old.contains(0), !new.contains(0), let a = String(data: old, encoding: .isoLatin1), let b = String(data: new, encoding: .isoLatin1) else { return nil }
        func cut(_ s: String) -> [String] { var l = s.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n"); if l.last == "" { l.removeLast() }; return l }
        let x = cut(a), y = cut(b), h = Lines.changes(x, y); guard !h.isEmpty, h.count <= 400 else { return nil }; let count = Dictionary(x.map { ($0, 1) }, uniquingKeysWith: +); var out: [XMLNode] = []
        func node(_ n: String, _ text: String, _ a: [(String, String)]) -> XMLNode { let e = XMLElement(name: n, stringValue: text); for (k, v) in a { e.addAttribute(XMLNode.attribute(withName: k, stringValue: v) as! XMLNode) }; return e }
        for c in h { let gone = Array(x[c.old]), came = Array(y[c.new]); guard gone.allSatisfy({ count[$0] == 1 && !$0.isEmpty }) else { return nil }
            if let f = gone.first, !came.isEmpty { out.append(node("replace", came.joined(separator: "\n"), [("line", f), ("condition", "Equal")])); for g in gone.dropFirst() { out.append(node("delete", g, [("condition", "Equal")])) } }
            else if !gone.isEmpty { for g in gone { out.append(node("delete", g, [("condition", "Equal")])) } }
            else if c.old.lowerBound == x.count { out.append(node("add", came.joined(separator: "\n"), [])) }
            else { let next = x[c.old.lowerBound]; guard count[next] == 1, !next.isEmpty else { return nil }; out.append(node("insert", came.joined(separator: "\n"), [("where", "Before"), ("line", next), ("condition", "Equal")])) } }
        // Tried out the way it will be read: written as text and parsed again.
        let e = XMLElement(name: "text"); out.forEach { e.addChild($0.copy() as! XMLNode) }; guard let back = try? XMLDocument(data: XMLDocument(rootElement: e).xmlData(options: [.nodePrettyPrint])), let r = back.rootElement() else { return nil }; var missed: [String] = []
        return (try? PackSteps.text(old, r, &missed)) == new && missed.isEmpty ? out : nil
    }
    private static func icon(_ u: URL) -> Data? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil), let c = CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let k = 128 / Double(max(i.width, i.height)), w = Double(i.width) * k, h = Double(i.height) * k; c.interpolationQuality = .high; c.draw(i, in: CGRect(x: (128 - w) / 2, y: (128 - h) / 2, width: w, height: h)); return c.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
}

/// Which lines two texts don't share.
enum Lines {
    struct Piece: Equatable { let old: Range<Int>, new: Range<Int> }
    static func changes(_ a: [String], _ b: [String], limit: Int = 20_000) -> [Piece] {
        var lo = 0; while lo < min(a.count, b.count), a[lo] == b[lo] { lo += 1 }; var e = 0; while e < min(a.count, b.count) - lo, a[a.count - 1 - e] == b[b.count - 1 - e] { e += 1 }
        let ae = a.count - e, be = b.count - e; if lo == ae, lo == be { return [] }; if ae - lo > limit || be - lo > limit { return [Piece(old: lo..<ae, new: lo..<be)] }
        let d = Array(b[lo..<be]).difference(from: Array(a[lo..<ae])); var gone = Set<Int>(), came = Set<Int>(); for x in d { switch x { case .remove(let o, _, _): gone.insert(o + lo); case .insert(let o, _, _): came.insert(o + lo) } }
        var i = lo, j = lo, out: [Piece] = []; while i < ae || j < be { let i0 = i, j0 = j; while gone.contains(i) { i += 1 }; while came.contains(j) { j += 1 }; if i > i0 || j > j0 { out.append(Piece(old: i0..<i, new: j0..<j)) } else { i += 1; j += 1 } }; return out
    }
}
