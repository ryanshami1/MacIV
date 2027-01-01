import Foundation

enum WebCheck {
    /// `--web`: opens every page of the game's internet, runs the scripts that belong to them, looks for every picture and link, reads an inbox, and makes every sound.
    static func run() {
        guard let lib = CityCheck.game else { return }; var fails = 0; func say(_ ok: Bool, _ s: String) { print(ok ? "ok  " : "FAIL", s); if !ok { fails += 1 } }
        let w = WebWorld(lib), root = lib.root.appendingPathComponent("pc/html").resolvingSymlinksInPath().path; say((w.font?.count ?? 0) > 20_000, "font: \((w.font?.count ?? 0) / 1024) KB")
        let all = (FileManager.default.enumerator(atPath: root)?.compactMap { $0 as? String } ?? []).filter { $0.lowercased().hasSuffix(".whm") }.map { String($0.dropLast(4)) + ".html" }.sorted()
        var bad: [String] = [], lost = Set<String>(), dead = Set<String>(), links = 0, ran = 0, trouble: [String] = [], odd = Set<UInt32>(), empty: [String] = [], pictures = 0, places = 0, names = Set<String>()
        // The game now and then picks a ringtone theme with the number 0, which it has no picture for.
        func seen(_ html: String, _ from: String) {
            for m in html.components(separatedBy: WebWorld.scheme + "://game/").dropFirst() { let p = String(m.prefix { $0 != "\"" && $0 != "'" && $0 != ")" }); if names.insert(p).inserted { pictures += 1; if w.texture(p) == nil, p != "t/webthemesvip/webtheme_0" { lost.insert(p) } } }
            for m in html.components(separatedBy: "data-href=\"").dropFirst() { let a = String(m.prefix { $0 != "\"" }); links += 1; if !a.isEmpty, Int(a) == nil, a.uppercased() != "BACK", a != "#", WebPage.file(w.full(a, from: from), lib.root) == nil { dead.insert(a) } }
        }
        for a in all { autoreleasepool {
            guard let p = w.page(a) else { bad.append(a); return }; seen(p.body, a); let m = WebMemory(save: nil)
            guard let s = w.script(a, m, [1, 1, 1]) else { for (_, h) in w.common(p, m) { seen(w.dress(h, a), a) }; return }
            ran += 1; s.run(); s.run(); if let t = s.trouble { trouble.append("\(a): \(t)") }; odd.formUnion(s.unknown); let f = w.common(p, m).merging(s.filled) { $0.isEmpty || !$1.isEmpty ? $1 : $0 }
            for (_, h) in f { seen(w.dress(h, a), a) }; places += p.objects.count; for o in p.objects where (f[o] ?? "").isEmpty { empty.append("\(a) \(o)") }; s.leave()
        } }
        say(bad.isEmpty && all.count > 600, "pages: \(all.count - bad.count) of \(all.count) \(bad.prefix(5))"); say(lost.isEmpty, "pictures: \(pictures - lost.count) of \(pictures) \(lost.sorted().prefix(12))")
        print("    ", "links: \(links), \(dead.count) addresses lead nowhere \(dead.sorted().prefix(12))"); say(ran > 25 && trouble.isEmpty, "scripts: \(ran) pages have one \(trouble.prefix(8))"); say(odd.isEmpty, "commands not known: \(odd.map { String($0, radix: 16) })")
        print("    ", "places the scripts fill: \(places - empty.count) of \(places), empty: \(empty.prefix(24))")

        // The episodes: their own pages, and the shared ones that their scripts fill.
        for e in [Episode.tlad, .tbogt] {
            let w = WebWorld(lib, from: e.rawValue); func names(_ f: String) -> [String] { (FileManager.default.enumerator(atPath: lib.root.appendingPathComponent(f + "pc/html").resolvingSymlinksInPath().path)?.compactMap { $0 as? String } ?? []).filter { $0.lowercased().hasSuffix(".whm") }.map { String($0.dropLast(4)) + ".html" }.sorted() }
            let own = names(e.rawValue); var bad: [String] = [], lost = Set<String>(), trouble: [String] = [], odd = Set<UInt32>(), empty: [String] = [], ran = 0, pictures = 0
            for a in own + all.filter({ x in !own.contains { $0.lowercased() == x.lowercased() } && w.script(x, w.memory(nil), []) != nil }) { autoreleasepool {
                guard let p = w.page(a) else { bad.append(a); return }; let m = w.memory(nil), s = w.script(a, m, [2, 1, 1]); if let s { ran += 1; s.run(); s.run(); if let t = s.trouble { trouble.append("\(a): \(t)") }; odd.formUnion(s.unknown) }
                let f = w.common(p, m).merging(s?.filled ?? [:]) { $0.isEmpty || !$1.isEmpty ? $1 : $0 }; for h in [p.body] + f.values.map({ w.dress($0, a) }) { for m in h.components(separatedBy: WebWorld.scheme + "://game/").dropFirst() { let q = String(m.prefix { $0 != "\"" && $0 != "'" && $0 != ")" }); pictures += 1; if w.texture(q) == nil, q != "t/webthemesvip/webtheme_0" { lost.insert(q) } } }
                for o in p.objects where (f[o] ?? "").isEmpty { empty.append("\(a) \(o)") }; s?.leave()
            } }
            say(bad.isEmpty && own.count > 25, "\(e.title): \(own.count) pages of its own \(bad.prefix(5))"); say(lost.isEmpty, "\(e.title): \(pictures) pictures \(lost.sorted().prefix(8))"); say(ran > 25 && trouble.isEmpty && odd.isEmpty, "\(e.title): \(ran) pages have a script \(trouble.prefix(5)) \(odd.map { String($0, radix: 16) })"); print("    ", "empty: \(empty.prefix(16))")
        }

        // An inbox as a save would have it, with one email in it.
        var g = [Int32](repeating: 0, count: 6000); let from = 1000; g[from + 968] = 40; for k in 0..<40 { g[from + 969 + 10 * k] = 3; for j in 1...3 { g[from + 969 + 10 * k + j] = -1 } }
        let r = from + 969; g[r + 1] = Int32(6 | 16383 << 14); g[r + 2] = Int32(16383 | 20 << 14); g[r + 3] = 65535; g[r + 4] = 1; g[r + 9] = 1; g[r + 5] = 12
        let m = WebMemory(save: g.withUnsafeBytes { Data($0) }); say(m.saved && m.emails == 1, "inbox: \(m.emails) email")
        if let s = w.script(WebWorld.mail, m, []) {
            s.run(); let list = s.filled.values.map { w.dress($0, WebWorld.mail) }.joined(); let subject = lib.words("ES_20_6") ?? ""; say(!subject.isEmpty && list.contains(subject), "its subject is listed (\(subject.count) letters)")
            let n = list.components(separatedBy: "data-href=\"").dropFirst().compactMap { Int32($0.prefix { $0 != "\"" }) }; print("    ", "buttons:", n); var opened = false
            for k in n where !opened { s.run(click: k); s.run(); opened = (s.filled["emailTopInfo"] ?? "").contains("E_ADDRESS_20") && (s.filled["emailMainWindow"] ?? "").count > 200 }
            say(opened, "it opens"); say(s.trouble == nil, "email script \(s.trouble ?? "fine")")
        } else { say(false, "email script") }

        let s = WebSounds(lib); for n in [WebSounds.click, WebSounds.back, WebSounds.key] { let d = s.wav(n); say((d?.count ?? 0) > 500, "\(n): \(d?.count ?? 0) bytes") }
        var tones = 0, mute: [Int] = []; for n in 22...63 { if (s.wav(WebSounds.ring(n))?.count ?? 0) > 20_000 { tones += 1 } else { mute.append(n) } }; say(mute.isEmpty, "ringtones: \(tones) of 42 \(mute)")
        for c in Computer.Cafe.allCases { say(FileManager.default.fileExists(atPath: lib.root.appendingPathComponent("pc/audio/sfx/\(c.station).rpf").path), "café \(c.rawValue)") }
        print(fails == 0 ? "all fine" : "\(fails) wrong"); exit(fails == 0 ? 0 : 1)
    }
}
