import Foundation
import CoreGraphics

/// `--mods <copy of the game> <scratch folder>`: tries every kind of change on a copy and compares the results byte by byte.
/// Refuses to run on the install MacIV normally opens.
enum ModCheck {
    static func run(_ game: URL, _ work: URL) {
        var bad = 0; func say(_ ok: Bool, _ s: String) { print(ok ? "ok  " : "BAD ", s); if !ok { bad += 1 } }
        func fails(_ s: String, _ f: () throws -> Void) { do { try f(); say(false, s + ": was allowed") } catch { say(true, s + ": " + error.localizedDescription) } }
        guard !GameLibrary.guesses().compactMap(GameLibrary.locate).contains(where: { $0.resolvingSymlinksInPath() == game.resolvingSymlinksInPath() }) else { print("That's the real install. Use a copy."); return }
        do {
            var lib = try GameLibrary(root: game), x = GameIndex(lib); let shop = try Workshop(lib), fm = FileManager.default; try shop.restoreAll()
            func table(_ a: String) throws -> [String: FileEntry] { let u = game.appendingPathComponent(a); return try a.lowercased().hasSuffix(".rpf") ? Archives.rpf(u, lib.key) : Archives.img(u, lib.key) }
            func sums(_ a: String) throws -> [String: String] { try table(a).mapValues { Workshop.hash($0.load()) } }
            func raw(_ a: String) throws -> String { Workshop.hash(try Data(contentsOf: game.appendingPathComponent(a), options: .mappedIfSafe)) }
            let veh = "pc/models/cdimages/vehicles.img", ped = "pc/models/cdimages/playerped.rpf", hand = "common/data/handling.dat"
            let vh = try raw(veh), ph = try raw(ped), hh = try raw(hand), vs = try sums(veh), ps = try sums(ped)

            // Replace, add and remove in one go; everything else must stay byte for byte the same.
            let big = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 7) }), other = try table(veh)["admiral.wtd"]!.load()
            try shop.apply("mixed", [.init(archive: veh, name: "infernus.wtd", data: other), .init(archive: veh, name: "brandnew.wtd", data: big), .init(archive: veh, name: "taxi.wft", data: nil), .init(archive: nil, name: hand, data: Data("test".utf8)), .init(archive: nil, name: "newplugin.asi", data: Data("x".utf8))])
            var want = vs; want["infernus.wtd"] = Workshop.hash(other); want["brandnew.wtd"] = Workshop.hash(big); want["taxi.wft"] = nil
            say(try sums(veh) == want, "replace, add and remove in \(vs.count) files"); say(try Data(contentsOf: game.appendingPathComponent(hand)) == Data("test".utf8), "loose file replaced")
            // Enough new files to push the table past its first block.
            try shop.apply("many", (0..<200).map { .init(archive: veh, name: "extra_\($0).wtd", data: Data(repeating: UInt8($0), count: 100 + $0 * 40)) })
            for i in 0..<200 { want["extra_\(i).wtd"] = Workshop.hash(Data(repeating: UInt8(i), count: 100 + i * 40)) }; say(try sums(veh) == want, "200 more files, longer table")
            let own = try table(ped)["feet_000_u.wdr"]!.load(), swap = try table(ped)["feet_001_u.wdr"]!.load(), grow = try table(ped)["feet_003_u.wdr"]!.load()
            try shop.apply("rpf", [.init(archive: ped, name: "feet_000_u.wdr", data: swap), .init(archive: ped, name: "feet_002_u.wdr", data: grow)]); var pw = ps; pw["feet_000_u.wdr"] = Workshop.hash(swap); pw["feet_002_u.wdr"] = Workshop.hash(grow)
            say(try sums(ped) == pw, "replace in an rpf of \(ps.count) files"); _ = own
            // The game takes each file's length from the table, so what is packed inside must end exactly there.
            func whole(_ d: Data) -> Bool { guard d.count > 18 else { return false }; let h = Blob(Data(d.prefix(12))).int(8), n = (h & 0x7FF) << (((h >> 11) & 0xF) + 8) + ((h >> 15) & 0x7FF) << (((h >> 26) & 0xF) + 8); guard let x = try? (d.dropFirst(14).dropLast(4) as NSData).decompressed(using: .zlib) else { return false }
                var a: UInt32 = 1, b: UInt32 = 0; for v in x as Data { a = (a + UInt32(v)) % 65521; b = (b + a) % 65521 }; return x.length == n && d.suffix(4).elementsEqual([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: (b << 16 | a) >> $0) }) }
            let cut = try table(ped).filter { Rewriter.isResource($0.value.load().prefix(16)) && !whole($0.value.load()) }.keys.sorted(); say(cut.isEmpty, "every packed file in it ends where the table says \(cut.prefix(5))")
            try shop.apply("later", [.init(archive: veh, name: "infernus.wtd", data: big)])
            // Any change can be switched, moved or taken out, whatever came after it.
            func at(_ s: Workshop, _ n: String) throws -> String? { try sums(veh)[n] }
            let first = shop.edits.last!, late = shop.edits.first!, H = Workshop.hash(big), O = Workshop.hash(other), V = vs["infernus.wtd"]!
            say(Edit.beaten(shop.edits.reversed())[first.id]?.map(\.place) == [veh + "/infernus.wtd"], "a conflict is told")
            try shop.set(late.id, on: false); let s1 = try at(shop, "infernus.wtd") == O; try shop.set(first.id, on: false); let s2 = try sums(veh)["infernus.wtd"] == V && raw(hand) == hh && sums(veh)["taxi.wft"] == vs["taxi.wft"]
            try shop.set(late.id, on: true); let s3 = try at(shop, "infernus.wtd") == H; try shop.set(first.id, on: true); let s4 = try at(shop, "infernus.wtd") == H && sums(veh)["taxi.wft"] == nil; say(s1 && s2 && s3 && s4, "switched off and on in any order \(s1) \(s2) \(s3) \(s4)")
            for _ in 0..<3 { try shop.move(first.id, by: 1) }; let m1 = try at(shop, "infernus.wtd") == O; try shop.setAll(on: false); let m2 = try sums(veh) == vs && sums(ped) == ps && raw(hand) == hh; try Workshop(lib).setAll(on: true); let again = try Workshop(lib); let m3 = try at(again, "infernus.wtd") == O && sums(ped) == pw
            say(m1 && m2 && m3, "another order, everything off, everything on \(m1) \(m2) \(m3)"); for _ in 0..<3 { try again.move(first.id, by: -1) }; let seen = try again.look(first.id, first.changes.first { $0.name == "infernus.wtd" }!); say(try at(again, "infernus.wtd") == H && seen.old.map(Workshop.hash) == V && seen.new.map(Workshop.hash) == O, "and back; what a change did can be seen \(try at(again, "infernus.wtd")?.prefix(4) ?? "-") \(seen.old.map(Workshop.hash)?.prefix(4) ?? "-") \(seen.new.map(Workshop.hash)?.prefix(4) ?? "-") of \(H.prefix(4)) \(V.prefix(4)) \(O.prefix(4)) \(again.edits.map(\.title))")
            // A crash in the middle: the list has to match whatever the game is like.
            do { let old = again.state, d = again.dir, k = work.appendingPathComponent("kept"); try? fm.removeItem(at: k); try fm.copyItem(at: d, to: k); try again.set(late.id, on: false); let new = again.state
                func unfinished(_ h: String) throws -> Bool { try JSONEncoder().encode(Workshop.Pending(old: old, marks: [.init(archive: veh, name: "infernus.wtd", hash: h)])).write(to: again.pendingFile); return try Workshop(lib).edits.first { $0.id == late.id }!.on }
                let k1 = try unfinished(O); for e in new.edits { let u = k.appendingPathComponent(e.id.uuidString), v = d.appendingPathComponent(e.id.uuidString); for n in (try? fm.contentsOfDirectory(atPath: u.path)) ?? [] where !fm.fileExists(atPath: v.appendingPathComponent(n).path) { try fm.createDirectory(at: v, withIntermediateDirectories: true); try fm.copyItem(at: u.appendingPathComponent(n), to: v.appendingPathComponent(n)) } }
                let k2 = try unfinished("x"); try table(veh)["infernus.wtd"].map { _ in try Rewriter.apply([.init(name: "infernus.wtd", data: big)], to: game.appendingPathComponent(veh), lib.key) }; let w = try Workshop(lib); try w.set(late.id, on: false); let k3 = try at(w, "infernus.wtd") == O; try w.set(late.id, on: true); say(try !k1 && k2 && k3 && at(w, "infernus.wtd") == H, "a crash in the middle is sorted out \(k1) \(k2) \(k3)") }
            // A whole archive and files in it.
            do { let z = work.appendingPathComponent("whole.img"); try? fm.removeItem(at: z); try fm.copyItem(at: game.appendingPathComponent(veh), to: z); let w = try Workshop(lib), was = try sums(veh); try w.apply("whole", [.init(archive: nil, name: veh, data: try Data(contentsOf: z, options: .mappedIfSafe))]); try w.apply("inside", [.init(archive: veh, name: "infernus.wtd", data: own0(ped))])
                func own0(_ a: String) throws -> Data { try table(a)["feet_000_u.wtd"]?.load() ?? table(a).first { $0.key.hasSuffix(".wtd") }!.value.load() }
                let id = w.edits[1].id; try w.set(id, on: false); let a = try sums(veh)["infernus.wtd"] != was["infernus.wtd"]; try w.setAll(on: false); let b = try sums(veh) == vs; try w.setAll(on: true); let c = try sums(veh)["infernus.wtd"] != was["infernus.wtd"]; try w.undo(id); try w.undo(w.edits[0].id); say(try a && b && c && sums(veh) == was, "a whole archive among them \(a) \(b) \(c)") }
            // Packed as a mod, installed on the clean game, and the same comes out.
            do { let w = try Workshop(lib), h0 = try Data(contentsOf: game.appendingPathComponent(hand)); _ = h0; let before = try sums(veh), pb = try sums(ped), o = work.appendingPathComponent("made.oiv"); var m = ModMaker(); m.name = "Made <here> & there"; m.about = "a ]]> b"; m.picture = nil
                let l = try w.writes(Set(w.edits.map(\.id))); _ = try m.pack(l, to: o, GameLibrary(root: game)); try w.setAll(on: false); let clean = try GameLibrary(root: game); var p = try ModPlan.read([o], clean, GameIndex(clean)); for i in p.items.indices { p.items[i].pick = [0] };  // the test's own files aren't real ones, which the page would point out
                try w.apply(p.title, p.writes(), mod: true); p.discard(); let ok = try sums(veh) == before && sums(ped) == pb; let t = p.title; try w.undo(w.edits[0].id); try w.setAll(on: true); say(ok && t == m.name && p.skipped.isEmpty, "\(l.count) files packed as a mod and installed again \(t) \(p.skipped)") }
            do { let d0 = try Data(contentsOf: lib.root.appendingPathComponent("common/data/WeaponInfo.xml")), t = String(data: d0, encoding: .isoLatin1)!; var l = t.components(separatedBy: "\r\n"); let i = l.firstIndex { a in !a.isEmpty && l.filter { $0 == a }.count == 1 }!; l[i] += " <!-- a & b -->"; l.insert("<!-- new -->", at: i); let d1 = l.joined(separator: "\r\n").data(using: .isoLatin1)!; say(ModMaker.steps(d0, d1)?.count == 1, "only the changed lines go into a package") }
            let live = try Workshop(lib); say(live.edits.count == shop.edits.count, "changes are remembered")
            for e in live.edits { try live.undo(e.id) }
            say(try sums(veh) == vs && sums(ped) == ps && raw(hand) == hh && !fm.fileExists(atPath: game.appendingPathComponent("newplugin.asi").path), "undo brings every file back")
            try live.apply("again", [.init(archive: veh, name: "infernus.wtd", data: other), .init(archive: ped, name: "feet_000_u.wdr", data: swap), .init(archive: nil, name: hand, data: Data("t".utf8)), .init(archive: nil, name: "n.asi", data: Data("t".utf8))]); try live.restoreAll()
            say(try raw(veh) == vh && raw(ped) == ph && raw(hand) == hh && !fm.fileExists(atPath: game.appendingPathComponent("n.asi").path), "restore everything is byte for byte the original")

            fails("outside path") { try live.apply("x", [.init(archive: nil, name: "../../evil.txt", data: big)]) }; fails("full path") { try live.apply("x", [.init(archive: nil, name: "/tmp/evil.txt", data: big)]) }
            fails("GTAIV.exe") { try live.apply("x", [.init(archive: nil, name: "GTAIV.exe", data: big)]) }
            fails("wrong type in rpf") { try live.apply("x", [.init(archive: ped, name: "feet_000_u.wdr", data: big)]) }; fails("broken archive") { try live.apply("x", [.init(archive: nil, name: veh, data: big)]) }
            // The second of two archives fails, so the first must stay as it was too.
            fails("half a mod") { try live.apply("x", [.init(archive: veh, name: "infernus.wtd", data: other), .init(archive: ped, name: "not here.wdr", data: own)]) }
            say(try raw(veh) == vh && raw(ped) == ph && live.edits.isEmpty, "failed changes leave the game alone"); say(try fm.contentsOfDirectory(atPath: game.path).allSatisfy { !$0.hasPrefix(".maciv") }, "nothing left behind")

            // Pictures: write a texture out, read it in again, compare.
            for (f, want) in [("infernus.wtd", 0), ("taxi.wtd", 0)] { _ = want
                let d = try table(veh)[f]!.load(), t = Models.textures(Resource(d)!).values.sorted { $0.name < $1.name }; var worst = 0.0, worstAlpha = 0.0
                for q in t { let u = work.appendingPathComponent("t.png"); try Exporter.png(q, to: u); let n = try Paint.replace(d, q, with: u), r = Models.textures(Resource(n)!)
                    guard let z = r.values.first(where: { $0.name == q.name }), let a = q.pixels(), let b = z.pixels() else { say(false, q.name); continue }
                    var e = 0.0, ea = 0.0; for i in a.bytes.indices { let v = Double(Int(a.bytes[i]) - Int(b.bytes[i])); if i % 4 == 3 { ea += v * v } else { e += v * v } }
                    worst = max(worst, (e / Double(a.bytes.count * 3 / 4)).squareRoot()); worstAlpha = max(worstAlpha, (ea / Double(a.bytes.count / 4)).squareRoot())
                    if r.values.contains(where: { o in o.name != q.name && t.first { $0.name == o.name }!.data != o.data }) { say(false, "\(q.name) changed another texture") } }
                say(worst < 6 && worstAlpha < 6, "\(f): \(t.count) textures \(Set(t.map(\.formatName)).sorted()) round trip, worst error \(String(format: "%.1f, alpha %.1f", worst, worstAlpha)) of 255")
            }

            // Adding to and taking out of RPF archives: by name, in a folder, and by number, until the table needs another block. The order has to stay the game's.
            func ordered(_ a: String) throws -> Bool { let f = try ReadFile(game.appendingPathComponent(a)), h = Blob(f.read(0, 20)), named = h.u32(0) == 0x32465052, r = f.read(0x800, h.int(4)), t = Blob(h.u32(16) != 0 ? lib.key.decrypt(r) : r), n = h.int(8); var seen = 1
                func key(_ i: Int) -> String { named ? t.cstr(n * 16 + t.int(i * 16)).lowercased() : String(format: "%08x", t.u32(i * 16)) }
                for i in 0..<n where t.u32(i * 16 + 8) >> 31 != 0 { let a = Int(t.u32(i * 16 + 8) & 0x7FFFFFFF), c = Int(t.u32(i * 16 + 12) & 0x0FFFFFFF); seen += c; guard a + c <= n else { return false }; let k = (a..<a + c).map(key); if k != k.sorted() || Set(k).count != k.count { return false } }; return seen == n && h.int(4) % 2048 == 0 }
            let gen = "pc/audio/sfx/general.rpf", sub = "pc/data/game.rpf"
            for (a, make) in [(ped, { "feet_\($0)_x.wdr" }), (sub, { "extra_\($0).txt" }), (gen, { "#\(joaat("new sound \($0)"))" })] as [(String, (Int) -> String)] {
                let was = try sums(a), hash = try raw(a), n = 300, gone = was.keys.sorted().first!; var w = was; let d = a == ped ? own : big.prefix(5000)
                try live.apply("add", (0..<n).map { .init(archive: a, name: make($0), data: d + (a == ped ? Data() : Data([UInt8($0 & 255)]))) }); for i in 0..<n { w[make(i).lowercased()] = Workshop.hash(d + (a == ped ? Data() : Data([UInt8(i & 255)]))) }; let added = try sums(a) == w && ordered(a)
                try live.apply("take", [.init(archive: a, name: gone, data: nil), .init(archive: a, name: make(7), data: nil)]); w[gone] = nil; w[make(7).lowercased()] = nil; let taken = try sums(a) == w && ordered(a)
                try live.undo(live.edits[0].id); try live.undo(live.edits[0].id); let back = try sums(a) == was && ordered(a); try live.restoreAll(); say(try added && taken && back && raw(a) == hash, "\((a as NSString).lastPathComponent): \(n) files added \(added), 2 taken out \(taken), undone \(back)")
            }

            // Mod packages. The app reads the game again after every change, and so does this.
            lib = try GameLibrary(root: game); x = GameIndex(lib)
            let m = work.appendingPathComponent("mod"); try? fm.removeItem(at: m)
            func file(_ p: String, _ d: Data) throws { let u = m.appendingPathComponent(p); try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try d.write(to: u) }
            try file("My Mod/pc/models/cdimages/vehicles.img/infernus.wtd", other); try file("My Mod/common/data/handling.dat", Data("h".utf8)); try file("My Mod/ScriptHook.asi", Data("a".utf8)); try file("My Mod/ScriptHook.ini", Data("a".utf8)); try file("My Mod/readme.txt", Data("a".utf8))
            try file("My Mod/taxi.wft", big); try file("My Mod/admiral.wtd", other); try file("My Mod/unknown.xyz", other)
            func zip(_ name: String, _ dir: URL) throws -> URL { let z = work.appendingPathComponent(name); try? fm.removeItem(at: z); let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = ["-c", "-k", dir.path, z.path]; try p.run(); p.waitUntilExit(); return z }
            let plan = try ModPlan.read([zip("mod.zip", m)], lib, x); for i in plan.items { print("     ", i.file, "->", i.pick.map { i.spots[$0].text }, i.note ?? "") }; print("      skipped", plan.skipped)
            say(plan.count == 5 && plan.items.contains { $0.file.hasSuffix("taxi.wft") && $0.pick.isEmpty } && plan.skipped.count >= 1, "zip read, \(plan.count) changes"); say(plan.plugins == ["My Mod/ScriptHook.asi"], "plugin pointed out")
            try live.apply(plan.title, plan.writes()); plan.discard(); say(try sums(veh)["infernus.wtd"] == Workshop.hash(other), "zip installed"); try live.undo(live.edits[0].id); say(try sums(veh) == vs && raw(hand) == hh, "zip undone")
            let o = work.appendingPathComponent("oiv"); try? fm.removeItem(at: o); try fm.createDirectory(at: o.appendingPathComponent("content"), withIntermediateDirectories: true); try other.write(to: o.appendingPathComponent("content/a.wtd"))
            func xml(_ t: String) throws -> URL { try "<package version=\"2.1\" target=\"\(t)\"><metadata><name>Nice Car</name></metadata><content><archive path=\"pc\\models\\cdimages\\vehicles.img\" type=\"IMG3\"><add source=\"a.wtd\">infernus.wtd</add><add source=\"..\\..\\mod.zip\">bad.wtd</add><delete>taxi.wft</delete></archive></content></package>".write(to: o.appendingPathComponent("assembly.xml"), atomically: true, encoding: .utf8); return try zip("p.oiv", o) }
            let pack = try ModPlan.read([xml("IV")], lib, x); say(pack.title == "Nice Car" && pack.count == 2 && pack.skipped.count == 1, "oiv read, \(pack.count) changes, skipped \(pack.skipped)"); try live.apply(pack.title, pack.writes()); pack.discard()
            let after = try sums(veh); say(after["infernus.wtd"] == Workshop.hash(other) && after["taxi.wft"] == nil, "oiv installed"); try live.restoreAll(); say(try raw(veh) == vh, "restored")
            // Steps that change part of a file, one after another and on a file the package brings itself.
            do {
                try "one\r\ntwo\r\nthree\r\n".data(using: .utf8)!.write(to: o.appendingPathComponent("content/new.txt"))
                try """
                <package version="2.2" target="IV"><metadata><name>Lines</name></metadata><content>
                <add source="new.txt">common\\data\\maciv_new.txt</add>
                <text path="common\\data\\maciv_new.txt" createIfNotExist="False"><insert where="Before" line="two" condition="Equal">1.5</insert><insert where="After" line="th" condition="StartWith">3.5</insert><replace line="*n?" condition="Mask">ONE</replace><delete condition="Equal">two</delete><add>last</add><delete condition="Equal">nothing like it</delete></text>
                <text path="common\\data\\handling.dat" createIfNotExist="False"><add>; added</add></text>
                <text path="common\\data\\maciv_made.txt" createIfNotExist="True"><add>hello</add></text>
                <xml path="common\\data\\WeaponInfo.xml"><add xpath="/*" append="First"><maciv a="1"/></add><add xpath="/*/maciv" append="After"><second/></add><replace xpath="/*/maciv"><third/></replace><remove xpath="/*/second"/><remove xpath="/*/nowhere"/></xml>
                <archive path="pc\\models\\cdimages\\playerped.rpf" type="RPF2" createIfNotExist="False"><add source="a.wtd">maciv_extra.wtd</add></archive>
                </content></package>
                """.replacingOccurrences(of: "\\\\", with: "\\").write(to: o.appendingPathComponent("assembly.xml"), atomically: true, encoding: .utf8)
                let p = try ModPlan.read([zip("lines.oiv", o)], lib, x); for i in p.items { print("     ", i.file, i.note ?? "") }; print("      skipped", p.skipped); let xml0 = try Data(contentsOf: game.appendingPathComponent("common/data/WeaponInfo.xml")), hand0 = try Data(contentsOf: game.appendingPathComponent(hand)); try live.apply(p.title, p.writes()); p.discard()
                func text(_ n: String) throws -> String { String(decoding: try Data(contentsOf: game.appendingPathComponent(n)), as: UTF8.self) }
                say(try text("common/data/maciv_new.txt") == "ONE\r\n1.5\r\nthree\r\n3.5\r\nlast\r\n", "lines inserted, replaced and deleted"); say(try text("common/data/maciv_made.txt") == "hello\r\n", "text file made")
                let hand1 = try Data(contentsOf: game.appendingPathComponent(hand)); say(hand1.count > hand0.count && hand1.starts(with: hand0.dropLast(2)) && hand1.count < hand0.count + 14, "a line added, the rest untouched")
                let n0 = try XMLDocument(data: xml0), n1 = try XMLDocument(data: Data(contentsOf: game.appendingPathComponent("common/data/WeaponInfo.xml"))); say(try n1.nodes(forXPath: "/*/third").count == 1 && n1.nodes(forXPath: "//maciv | //second").isEmpty && n1.nodes(forXPath: "//weapon").count == n0.nodes(forXPath: "//weapon").count && n0.nodes(forXPath: "//weapon").count > 10, "nodes added, replaced and removed")
                say(try sums(ped)["maciv_extra.wtd"] == Workshop.hash(other) && p.skipped.count == 2, "new file in an rpf, and what didn't fit is told"); try live.restoreAll(); say(try raw(ped) == ph && !fm.fileExists(atPath: game.appendingPathComponent("common/data/maciv_made.txt").path), "all of it undone")
            }
            // Packages that try to reach outside themselves, or to pass a program off as something else.
            let secret = work.appendingPathComponent("secret"); try? fm.removeItem(at: secret); try fm.createDirectory(at: secret, withIntermediateDirectories: true); try other.write(to: secret.appendingPathComponent("a.wtd"))
            func archive(_ name: String, _ dir: URL) throws -> URL { let z = work.appendingPathComponent(name); try? fm.removeItem(at: z); let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/tar"); p.arguments = ["--format", "zip", "-cf", z.path, "-C", dir.path, "."]; try p.run(); p.waitUntilExit(); return z }
            _ = try xml("IV"); let content = o.appendingPathComponent("content"); try fm.removeItem(at: content.appendingPathComponent("a.wtd")); try fm.createSymbolicLink(at: content.appendingPathComponent("a.wtd"), withDestinationURL: secret.appendingPathComponent("a.wtd"))
            let l1 = try ModPlan.read([archive("l1.oiv", o)], lib, x); say(!l1.items.contains { $0.source != nil }, "oiv with a linked file: \(l1.skipped)"); l1.discard()
            try fm.removeItem(at: content); try fm.createSymbolicLink(at: content, withDestinationURL: secret)
            let l2 = try ModPlan.read([archive("l2.oiv", o)], lib, x); say(!l2.items.contains { $0.source != nil }, "oiv with a linked folder: \(l2.skipped)"); l2.discard()
            try fm.removeItem(at: content); try fm.createDirectory(at: content, withIntermediateDirectories: true); try Data("MZ program".utf8).write(to: content.appendingPathComponent("notes.txt")); try Data("x".utf8).write(to: content.appendingPathComponent("b.txt"))
            try "<package target=\"IV\"><content><add source=\"notes.txt\">common/data/notes.txt</add><add source=\"b.txt\">evil.asi</add></content></package>".write(to: o.appendingPathComponent("assembly.xml"), atomically: true, encoding: .utf8)
            let l3 = try ModPlan.read([archive("l3.oiv", o)], lib, x); say(l3.plugins.sorted() == ["b.txt", "notes.txt"], "disguised programs pointed out"); l3.discard()
            // Liberty Pro Max's mods folder: the game itself must not change, and each file must be readable where that app looks.
            let before = try raw(veh) + raw(ped) + raw(hand), pd = work.appendingPathComponent("lpm mods"); try? fm.removeItem(at: pd); let port = PortMods(pd)
            try port.install("Nice/Car: é", [.init(archive: veh, name: "infernus.wtd", data: other), .init(archive: veh, name: "brandnew.wtd", data: big), .init(archive: ped, name: "feet_000_u.wdr", data: swap), .init(archive: nil, name: hand, data: Data("h".utf8)), .init(archive: nil, name: "x.asi", data: big), .init(archive: veh, name: "taxi.wft", data: nil), .init(archive: "TLAD/pc/models/cdimages/vehicles.img", name: "a.wtd", data: big)], lib, trash: false)
            let mod = port.list(); say(mod.count == 1 && mod[0].name == "Nice-Car" && mod[0].files == [hand, ped, veh].sorted(), "lpm: installed as \(mod.map(\.name)) with \(mod.first?.files ?? [])")
            let got = try Archives.img(pd.appendingPathComponent("Nice-Car/" + veh), lib.key), gotPed = try Archives.rpf(pd.appendingPathComponent("Nice-Car/" + ped), lib.key).mapValues { Workshop.hash($0.load()) }; var pw2 = ps; pw2["feet_000_u.wdr"] = Workshop.hash(swap)
            say(Set(got.keys) == ["infernus.wtd", "brandnew.wtd"] && got["infernus.wtd"]?.load() == other && got["brandnew.wtd"]?.load() == big, "lpm: small archive with only the new files"); say(gotPed == pw2, "lpm: whole rpf with one file changed")
            fails("lpm: the same file twice") { try port.install("Other", [.init(archive: "pc/models/cdimages/weapons.img", name: "infernus.wtd", data: big)], lib, trash: false) }; fails("lpm: only a program") { try port.install("P", [.init(archive: nil, name: "x.asi", data: big)], lib, trash: false) }; fails("lpm: outside path") { try port.install("P", [.init(archive: nil, name: "pc/../../evil.txt", data: big)], lib, trash: false) }
            try port.install("Nice-Car", [.init(archive: nil, name: hand, data: Data("2".utf8))], lib, trash: false); say(port.list().map(\.files) == [[hand]], "lpm: a newer version replaces the old")
            // Two mods with the same file: the order decides, and a mod that is off keeps out of the way.
            try port.install("Zed", [.init(archive: nil, name: hand, data: Data("3".utf8)), .init(archive: veh, name: "infernus.wtd", data: big)], lib, trash: false); let b1 = port.beaten(lib)["Nice-Car"]?.map(\.by) == ["Zed"]; try port.move(port.list()[1], by: -1); let o1 = port.list().map(\.name) == ["01 Zed", "02 Nice-Car"], b2 = port.beaten(lib)["01 Zed"]?.map(\.by) == ["Nice-Car"]
            try port.install("Nice-Car", [.init(archive: nil, name: hand, data: Data("4".utf8))], lib, trash: false); let o2 = port.list().map(\.name) == ["01 Zed", "02 Nice-Car"]; try port.set(port.list()[0], on: false, lib); let o3 = port.list().map(\.title) == ["Nice-Car"] && port.resting().map(\.title) == ["Zed"]
            let pw3 = try port.writes(port.resting()[0], lib, on: false); try port.setAll(on: false, lib); let o4 = port.list().isEmpty; try port.setAll(on: true, lib); let o5 = port.list().count == 2 && port.resting().isEmpty; say(b1 && b2 && o1 && o2 && o3 && o4 && o5 && Set(pw3.map(\.place)) == [hand, veh + "/infernus.wtd"], "lpm: order, on and off \(b1) \(b2) \(o1) \(o2) \(o3) \(o4) \(o5) \(pw3.map(\.place))")
            try port.remove(port.list()[0], trash: false); try port.move(port.list()[0], by: 1); try fm.moveItem(at: pd.appendingPathComponent(port.list()[0].name), to: pd.appendingPathComponent("Nice-Car"))
            // Looking at what changed, for every kind of file.
            do { let a = Assets(lib), dev = try [("infernus.wtd", Optional(veh)), ("taxi.wft", veh), (hand, nil), ("pc/text/american.gxt", nil), ("common/text/american.gxt", nil)].compactMap { n, ar -> (String, String?, Data)? in let w = Write(archive: ar, name: n, data: nil); return lib.now(w).map { (n, ar, $0) } }
                var told: [String] = []; for (n, ar, d) in dev { var q = d; if n.hasSuffix("gxt"), var g = WordFile(d) { g.tables[0].lines[0].text += "!"; q = try g.data() } else if n == hand { q += Data("; x\r\n".utf8) } else if n.hasSuffix("wtd") { q = other } else if n.hasSuffix("wft") { q = try table(veh)["admiral.wft"]!.load() }
                    let nn = q, r = try Difference.of(Pair(id: 0, archive: ar, name: n) { (d, nn) }, a), z = try Difference.of(Pair(id: 0, archive: ar, name: n) { (d, d) }, a); guard case .same = z else { told.append("\(n) differs from itself"); continue }
                    switch r { case .lines(_, let x, let y): told.append("lines \(x) \(y)"); case .pictures(let l, let s): told.append("pictures \(l.count) \(s)"); case .models(let x, let y, _, _): told.append("models \(x != nil && y != nil)"); default: told.append("?") } }
                say(told.first?.hasPrefix("pictures") == true && told.contains("models true") && told.filter { $0.hasPrefix("lines") }.count == dev.count - 2, "compared: \(told)") }
            let ph2 = work.appendingPathComponent("lpm play"); try? fm.removeItem(at: ph2); try fm.createDirectory(at: ph2.appendingPathComponent(Play.mine), withIntermediateDirectories: true); let names = { try fm.contentsOfDirectory(atPath: ph2.appendingPathComponent("gtaiv/drive_c/mods").path).sorted() }
            try Play.bring(port, on: true, in: ph2); say(try names() == ["Nice-Car", "~MacIV"], "lpm: mods are there in missions"); try Play.bring(port, on: false, in: ph2); say(try names() == ["~MacIV"] && port.list().count == 1, "lpm: and gone when switched off, without touching them")
            try port.remove(port.list()[0], trash: false); say(try port.list().isEmpty && fm.contentsOfDirectory(atPath: pd.path).isEmpty, "lpm: taken out, nothing left behind"); say(try raw(veh) + raw(ped) + raw(hand) == before, "lpm: the game is untouched")
            fails("oiv for another game") { _ = try ModPlan.read([xml("Five")], lib, x) }
        } catch { say(false, "stopped: \(error.localizedDescription)") }
        print(bad == 0 ? "all good" : "\(bad) PROBLEMS")
    }

    /// `--pink <folder>`: makes a mod that turns the player's tops, a car and the loading screens pink, installs it as for Liberty Pro Max, and writes a free-roaming start next to that car. Shows whether the real game takes all three kinds of file.
    static func pink(_ home: URL) {
        do {
            guard let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first else { return }; let lib = try GameLibrary(root: root), u = home.appendingPathComponent("pink.png"), port = PortMods(home.appendingPathComponent("their mods")), play = home.appendingPathComponent("data")
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true); let c = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.setFillColor(.init(srgbRed: 1, green: 0, blue: 0.7, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 64, height: 64)); Snapshot.save(c.makeImage()!, u)
            func paint(_ d: Data) throws -> Data { var d = d; for n in Models.textures(Resource(d)!).keys { if let t = Models.textures(Resource(d)!)[n], let new = try? Paint.replace(d, t, with: u) { d = new } }; return d }
            var w: [Write] = []; let ped = "pc/models/cdimages/playerped.rpf", veh = "pc/models/cdimages/vehicles.img"
            for (n, f) in lib.archive(ped) where n.hasPrefix("uppr_diff") && n.hasSuffix(".wtd") { w.append(.init(archive: ped, name: n, data: try paint(f.load()))) }; for n in ["admiral.wtd"] { w.append(.init(archive: veh, name: n, data: try paint(lib.archive(veh)[n]!.load()))) }
            let l = "pc/textures/loadingscreens.wtd"; if let d = try? Data(contentsOf: root.appendingPathComponent(l)) { w.append(.init(archive: nil, name: l, data: try paint(d))) }
            try port.install("pink", w, lib, trash: false); for m in port.list() { print(m.name, m.files) }
            let roads = Roads(lib.archive("pc/data/cdimages/paths.img")); guard let r = roads.lane([904, -510, 16], within: 60) else { print("no street"); return }; let k = roads.links[r.link], d = roads.along(r.link), o = roads.nodes[k.from].at + d * r.along + [0, 0, 0.2], side = Roads.right(d), a = o + side * 3, b = o + d * 8 + side * 1
            var q = Quest(); q.title = "Pink"; q.start = [a.x, a.y, a.z]; q.turn = atan2(-d.x, d.y); q.hour = 13; q.things = [Thing(kind: .car, model: "admiral", episode: "", x: b.x, y: b.y, z: b.z, turn: q.turn + 1.2)]
            try Play.prepare(sandbox: q, .iv, lib, in: play); try Play.bring(port, on: true, in: play); print(try FileManager.default.contentsOfDirectory(atPath: play.appendingPathComponent("gtaiv/drive_c/mods").path))
        } catch { print("FAIL", error.localizedDescription) }
    }
}
