import CoreGraphics
import Foundation

enum SiteCheck {
    /// `--websites <folder>`: makes a website with every kind of block, writes it in the game's own format, reads it back, and installs it into a mods folder of its own.
    static func run(_ out: String) {
        guard let lib = CityCheck.game else { return }; var bad = 0; func say(_ ok: Bool, _ s: String) { print(ok ? "ok  " : "BAD ", s); if !ok { bad += 1 } }; let f = FileManager.default, dir = URL(fileURLWithPath: out).appendingPathComponent("websites-" + UUID().uuidString); defer { try? f.removeItem(at: dir) }
        do {
            let shelf = SiteShelf(dir: dir.appendingPathComponent("shelf")); var s = MySite.new(1); s.address = "www.macivtest.com"; s.author = "MacIV"
            for (a, ok) in [("www.mysite.com", true), ("www.my-site2.org", true), ("mysite.com", false), ("tony.websitebuilder.com", true), ("tony.mysite.com", false), ("www.websitebuilder.com", false), ("a.b.websitebuilder.com", false), (".websitebuilder.com", false), ("www.My.com", false), ("www.a b.com", false), ("www..com", false), ("www.craplist.net", false), ("www.../x.com", false), ("www." + String(repeating: "a", count: 40) + ".com", false)] where (MySite.wrong(a, lib) == nil) != ok { say(false, "address \(a)") }
            let c = CGContext(data: nil, width: 900, height: 450, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.setFillColor(CGColor(red: 0.9, green: 0.3, blue: 0.1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 900, height: 450)); c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); c.fillEllipse(in: CGRect(x: 300, y: 75, width: 300, height: 300))
            try f.createDirectory(at: dir, withIntermediateDirectories: true); let png = dir.appendingPathComponent("a.png"); c.makeImage()?.write(png); let n = try shelf.add(png, to: s); say(shelf.image(s, n)?.width == 616, "picture made to fit: \(shelf.image(s, n)?.width ?? 0) wide")
            var pic = MySite.Block(.picture); pic.picture = n; pic.link = "www.eyefind.info"; var side = MySite.Block(.beside, "Next to a picture.\nOn two lines."); side.picture = n; var go = MySite.Block(.link, "the news"); go.link = "page:news"; var red = MySite.Block(.heading, "Caf\u{E9} <b>\u{201C}Niko\u{201D}</b>"); red.back = 0xCC0000; red.ink = 0xFFFFFF; red.align = 2
            s.pages[0].blocks = [red, MySite.Block(.text, "Hello & welcome."), pic, side, go, MySite.Block(.line), MySite.Block(.gap)]; s.pages[0].back = 0xFFEECC; s.pages.append(.init(name: "news", title: "News", blocks: (0..<200).map { MySite.Block(.text, "Line \($0) " + String(repeating: "liberty city ", count: 40)) })); try shelf.save(s)
            say(shelf.list().first.map { $0.address == s.address && $0.pages.count == 2 && $0.pages[0].blocks.map(\.text) == s.pages[0].blocks.map(\.text) } == true, "kept and read again")
            let like = try SitePattern(lib), w = try shelf.writes(s, like), world = WebWorld(lib); say(w.map(\.name) == ["pc/html/www.macivtest.com/index.whm", "pc/html/www.macivtest.com/news.whm"], "files: \(w.map { "\($0.name) \($0.data!.count / 1024) KB" })")
            world.put(w); guard let p = world.page(s.address), let q = world.page(s.address + "/news.html") else { say(false, "reading it back"); exit(1) }
            say(p.title == "My website" && p.back.hasPrefix("rgba(255,238,204"), "title and colour: \(p.title), \(p.back)"); say(p.body.contains("Caf\u{E9} &lt;b&gt;&quot;Niko&quot;&lt;/b&gt;") && p.body.contains("Hello &amp; welcome.") && p.body.contains("two lines"), "words")
            say(p.links == ["www.eyefind.info", "www.macivtest.com/news.html"], "links: \(p.links)"); say(p.wanted == [n, n] && p.pictures[n].map { $0.width == 512 && $0.height == 256 } == true && world.png("p/www.macivtest.com/index/" + n) != nil, "picture: \(p.pictures.map { "\($0.key) \($0.value.width) x \($0.value.height)" })"); say(q.body.contains("Line 199 "), "a long page")
            for x in w { let r = Resource(x.data!)!; sound(r, x.name, say) }
            // The pattern against a page of the game: the same boxes, so the same marks and the same kind of values.
            let port = PortMods(dir.appendingPathComponent("mods")); try f.createDirectory(at: port.dir, withIntermediateDirectories: true); try port.install("Website " + s.address, w, lib, trash: false)
            let there = port.dir.appendingPathComponent(port.list().first?.name ?? "?").appendingPathComponent(w[0].name); say((try? Data(contentsOf: there)) == w[0].data, "installed as a mod: \(port.list().map(\.name))"); say(!f.fileExists(atPath: lib.root.appendingPathComponent("pc/html/" + s.address).path), "the game's folder is as it was")
            let z = dir.appendingPathComponent("a.zip"); try shelf.export(s, to: z); try shelf.export(s, to: z); let o = try shelf.open(z); say(o.id != s.id && o.pages.count == 2 && o.pages[0].blocks.map(\.text) == s.pages[0].blocks.map(\.text) && shelf.image(o, n)?.width == 616, "sent and opened again"); say(try shelf.writes(o, like).map(\.data) == w.map(\.data), "the opened one writes the same pages")
            // Files that try something: a page outside its folder, a link in place of the words, a strange size.
            for (what, change) in [("page name", { $0.pages[1].name = "../../x" }), ("picture name", { $0.pages[0].blocks[2].picture = "../x" }), ("address", { $0.address = "www.../../x.com" })] as [(String, (inout MySite) -> Void)] { var b = s; change(&b); say((try? b.checked()) == nil, "refused: \(what)") }
            var odd = s; odd.pages[0].blocks[0].size = -5; odd.pages[0].blocks[1].size = Int.max; odd.pages[0].blocks[1].align = 99; let fixed = try odd.checked(); say(fixed.pages[0].blocks[0].size == 12 && fixed.pages[0].blocks[1].size == 30 && fixed.pages[0].blocks[1].align == 2, "strange sizes are put right")
            let trick = dir.appendingPathComponent("trick"); try f.createDirectory(at: trick, withIntermediateDirectories: true); try f.createSymbolicLink(at: trick.appendingPathComponent("site.json"), withDestinationURL: shelf.folder(s).appendingPathComponent("site.json")); let p2 = Process(); p2.executableURL = URL(fileURLWithPath: "/usr/bin/zip"); p2.currentDirectoryURL = trick; p2.arguments = ["-q", "-y", "t.zip", "site.json"]; try p2.run(); p2.waitUntilExit(); say((try? shelf.open(trick.appendingPathComponent("t.zip"))) == nil, "refused: a link to a file on this Mac")
            // `--copy <game>` also puts it into the files of a copy of the game and takes it out again. Never give it the real one.
            if let i = CommandLine.arguments.firstIndex(of: "--copy"), i + 1 < CommandLine.arguments.count {
                let c = try GameLibrary(root: URL(fileURLWithPath: CommandLine.arguments[i + 1])), shop = try Workshop(c), there = c.root.appendingPathComponent("pc/html/" + s.address), t = "Website " + s.address; try shop.apply(t, w, mod: true)
                say((try? Data(contentsOf: there.appendingPathComponent("index.whm"))) == w[0].data && WebWorld(c).page(s.address)?.title == "My website", "in the files of a copy of the game"); say(MySite.wrong(s.address, c) != nil && MySite.wrong(s.address, c, own: true) == nil, "its address counts as its own"); try shop.apply(t, w, mod: true)
                for e in shop.edits where e.title == t { try shop.undo(e.id) }; say(!f.fileExists(atPath: there.appendingPathComponent("index.whm").path) && MySite.wrong(s.address, c) == nil, "taken out again")
            }
            if CommandLine.arguments.contains("--keep") { try? f.removeItem(at: URL(fileURLWithPath: out).appendingPathComponent("a.zip")); try f.copyItem(at: z, to: URL(fileURLWithPath: out).appendingPathComponent("a.zip")) }
            if CommandLine.arguments.contains("--keep") { for x in w { let u = URL(fileURLWithPath: out).appendingPathComponent(x.name); try f.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try x.data!.write(to: u) } }
        } catch { say(false, error.localizedDescription) }
        print(bad == 0 ? "all fine" : "\(bad) wrong"); exit(bad == 0 ? 0 : 1)
    }
    /// Every pointer lands in the file, nothing crosses a page border, and every box knows the one it is in.
    private static func sound(_ r: Resource, _ n: String, _ say: (Bool, String) -> Void) {
        var boxes = 0, wrong = 0; func walk(_ o: Int, _ up: Int?) { boxes += 1; if (r.ptr(o + 8) ?? -1) != (up ?? -1) { wrong += 1 }; if let a = r.ptr(o + 12) { for i in 0..<r.v.short(o + 16) { if let k = r.ptr(a + 4 * i) { walk(k, o) } else { wrong += 1 } } } }
        guard let root = r.ptr(0) else { say(false, n); return }; walk(root, nil); say(wrong == 0 && boxes > 10, "\(n): \(boxes) boxes, \(wrong) wrong")
    }
}
