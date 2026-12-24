import Foundation

/// `--mods <copy of the game> <scratch folder>`: tries every kind of change on a copy and compares the results byte by byte.
/// Refuses to run on the install MacIV normally opens.
enum ModCheck {
    static func run(_ game: URL, _ work: URL) {
        var bad = 0; func say(_ ok: Bool, _ s: String) { print(ok ? "ok  " : "BAD ", s); if !ok { bad += 1 } }
        func fails(_ s: String, _ f: () throws -> Void) { do { try f(); say(false, s + ": was allowed") } catch { say(true, s + ": " + error.localizedDescription) } }
        guard !GameLibrary.bundledGuess.compactMap(GameLibrary.locate).contains(where: { $0.resolvingSymlinksInPath() == game.resolvingSymlinksInPath() }) else { print("That's the real install. Use a copy."); return }
        do {
            let lib = try GameLibrary(root: game), shop = try Workshop(lib), x = GameIndex(lib), fm = FileManager.default; try shop.restoreAll()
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
            try shop.apply("later", [.init(archive: veh, name: "infernus.wtd", data: big)])
            fails("undo out of order") { try shop.undo(shop.edits.last!.id); }
            let live = try Workshop(lib); say(live.edits.count == shop.edits.count, "changes are remembered")
            for e in live.edits { try live.undo(e.id) }
            say(try sums(veh) == vs && sums(ped) == ps && raw(hand) == hh && !fm.fileExists(atPath: game.appendingPathComponent("newplugin.asi").path), "undo brings every file back")
            try live.apply("again", [.init(archive: veh, name: "infernus.wtd", data: other), .init(archive: ped, name: "feet_000_u.wdr", data: swap), .init(archive: nil, name: hand, data: Data("t".utf8)), .init(archive: nil, name: "n.asi", data: Data("t".utf8))]); try live.restoreAll()
            say(try raw(veh) == vh && raw(ped) == ph && raw(hand) == hh && !fm.fileExists(atPath: game.appendingPathComponent("n.asi").path), "restore everything is byte for byte the original")

            fails("outside path") { try live.apply("x", [.init(archive: nil, name: "../../evil.txt", data: big)]) }; fails("full path") { try live.apply("x", [.init(archive: nil, name: "/tmp/evil.txt", data: big)]) }
            fails("GTAIV.exe") { try live.apply("x", [.init(archive: nil, name: "GTAIV.exe", data: big)]) }; fails("rpf add") { try live.apply("x", [.init(archive: ped, name: "new.wdr", data: own)]) }
            fails("wrong type in rpf") { try live.apply("x", [.init(archive: ped, name: "feet_000_u.wdr", data: big)]) }; fails("broken archive") { try live.apply("x", [.init(archive: nil, name: veh, data: big)]) }
            // The second of two archives fails, so the first must stay as it was too.
            fails("half a mod") { try live.apply("x", [.init(archive: veh, name: "infernus.wtd", data: other), .init(archive: ped, name: "nothere.wdr", data: other)]) }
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

            // Mod packages.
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
            fails("oiv for another game") { _ = try ModPlan.read([xml("Five")], lib, x) }
        } catch { say(false, "stopped: \(error.localizedDescription)") }
        print(bad == 0 ? "all good" : "\(bad) PROBLEMS")
    }
}
