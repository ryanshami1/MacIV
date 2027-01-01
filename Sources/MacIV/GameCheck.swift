import CoreGraphics
import Foundation
import simd

/// Checks that need the real game. It runs without anyone at the keyboard: a script does what the player would and tells how it went by setting the game's clock, which Liberty Pro Max writes to its log.
enum GameCheck {
    /// Sets the clock, as a sign for the log.
    static func sign(_ c: Assembler, _ hour: Int, _ minute: Int = 0) { c.int(Int32(hour)); c.int(Int32(minute)); c.call(0x52100540, 2, 0) }
    static func wait(_ c: Assembler, _ ms: Int32) { c.int(ms); c.call(0x266716AC, 1, 0) }

    /// `--trial <folder>`: missions with every kind of goal for each of the games, played by the script, and some that have to go wrong. The clock then says 20 for passed, 21 for a wrecked car, and 22 for lost, with the reason in tens of minutes.
    static func missions(_ home: URL) {
        guard let lib = CityCheck.game else { return }; var bad = 0; let roads = Roads(lib.archive("pc/data/cdimages/paths.img")); guard let l = roads.lane([904, -510, 16], within: 60) else { print("FAIL no street"); exit(1) }
        let k = roads.links[l.link], d = roads.along(l.link), o = roads.nodes[k.from].at + d * l.along + [0, 0, 0.2], side = Roads.right(d), yaw = atan2(-d.x, d.y), a = o + side * 3, to = o + d * 45, me = 1, index = 0
        func near(_ x: Float, _ y: Float) -> [Float] { let p = a + d * x + side * y; return [p.x, p.y, p.z] }; func put(_ k: Thing.Kind, _ m: String, _ x: Float, _ y: Float, _ e: String = "") -> Thing { let p = near(x, y); return Thing(kind: k, model: m, episode: e, x: p[0], y: p[1], z: p[2], turn: yaw) }
        func go(_ c: Assembler, _ p: [Float]) { c.get(me); for v in p { c.float(v) }; c.call(0x689D0F5F, 4, 0) }; func die(_ c: Assembler, _ v: Int) { c.get(v); c.int(0); c.call(0x575E2880, 2, 0) }
        /// 22 comes with the reason, in tens of minutes.
        func tell(_ c: Assembler, _ n: Int) { if n == 22 { c.int(22); c.get(3); c.int(10); c.op(3); c.call(0x52100540, 2, 0) } else { sign(c, n) } }
        func write(_ name: String, _ q: Quest, _ act: @escaping Quest.Actor) {
            Quest.actor = act; defer { Quest.actor = nil }; let e = q.from, to = home.appendingPathComponent(name)
            do { try Play.prepare(q, lib, in: to); let used = lib.archive(e.rawValue + "common/data/cdimages/script.img").reduce(into: Set<[UInt32]>()) { if $1.key.hasSuffix(".sco"), let s = Script($1.value.load(), lib.key) { $0.formUnion(s.commands) } }
                guard let made = try Archives.img(to.appendingPathComponent((e == .iv ? Play.first + "/" : "game/" + e.rawValue) + "common/data/cdimages/script.img"), lib.key)["maciv.sco"]?.load(), let mine = Script(made, lib.key) else { throw ViewerError("not in the archive") }
                for c in mine.commands where !used.contains(c) && c[0] != 0x0CA539D6 { print("odd ", name, String(format: "%08X", c[0]), c[1], "in", c[2], "back; the game:", used.filter { $0[0] == c[0] }.map { "\($0[1]) in \($0[2]) back" }) }; print("written:", name) } catch { print("FAIL", name, error.localizedDescription); bad += 1 }
        }
        for e in Play.games(lib) {
            var f = Quest(); f.title = "Everything"; f.from = e; f.start = [a.x, a.y, a.z]; f.turn = yaw; f.hour = 0
            let pal = put(.person, "m_y_street_01", 3, 0), mob = [put(.person, "m_y_street_01", 60, 0), put(.person, "m_y_street_01", 62, 0)], man = put(.person, "m_y_street_01", 12, 1), crate = put(.object, "bm_drum_1", 2, 1.5), junk = put(.car, "admiral", 30, -1), own = e == .iv ? put(.car, "admiral", -7, -1) : put(.car, e == .tlad ? "hexer" : "bullet", -7, -1, e.rawValue)
            f.things = [pal, crate, own, junk, man] + mob; for m in mob { f.parts[m.id] = .init(enemy: true, weapon: 7) }; f.parts[pal.id] = .init(guarded: true)
            f.steps = [.init(goal: .go, text: "", at: near(6, 0)), .init(goal: .collect, text: "", who: crate.id, limit: 60), .init(goal: .bring, text: "", at: near(20, 0), who: pal.id), .init(goal: .survive, text: "", amount: 5), .init(goal: .kill, text: "", who: man.id), .init(goal: .lose, text: "", amount: 1), .init(goal: .clear, text: "", limit: 300), .init(goal: .wreck, text: "", who: junk.id), .init(goal: .enter, text: "", who: own.id), .init(goal: .drive, text: "", at: [to.x, to.y, to.z], who: own.id)]
            write("goals-\(e)", f) { c, n, s, slot, part in
                if part != 1 { tell(c, n) }; guard let s else { return }; let v = s.who.flatMap(slot)
                if part == 0 { wait(c, 5200) } // so that the log has every goal before it is reached
                switch (s.goal, part) {
                case (.go, 0): go(c, s.at!)
                case (.collect, 0): go(c, [crate.x, crate.y, crate.z])
                case (.bring, 0): go(c, near(4, 0))
                case (.bring, 1): wait(c, 1000); go(c, s.at!); c.get(v!); for x in near(21, 0) { c.float(x) }; c.call(0x689D0F5F, 4, 0)
                case (.kill, 0): die(c, v!)
                case (.lose, 1): wait(c, 1500); c.get(index); c.call(0x205622AC, 1, 0)
                case (.clear, 0): go(c, near(50, 1)); wait(c, 1500); for m in mob { die(c, slot(m.id)!); wait(c, 300) }
                case (.wreck, 0): c.get(v!); c.int(1); c.int(0); c.call(0x505518A2, 3, 0)
                case (.enter, 0): c.get(me); c.get(v!); c.call(0x73D3504A, 2, 0)
                case (.drive, 0): c.get(v!); c.float(to.x); c.float(to.y); c.float(to.z + 0.5); c.call(0x567B6C56, 4, 0)
                default: break }
            }
        }
        // These have to fail: time runs out, the one to protect dies, the player dies, and the car is wrecked.
        for (name, why) in [("late", 3), ("guard", 2), ("died", 1), ("wrecked", 0)] {
            var f = Quest(); f.title = "It goes wrong"; f.start = [a.x, a.y, a.z]; f.turn = yaw; f.hour = 0; let pal = put(.person, "m_y_street_01", 5, 0), car = put(.car, "admiral", 12, -1); f.things = [pal, car]; f.parts[pal.id] = .init(guarded: true); f.steps = [why == 0 ? .init(goal: .enter, text: "", who: car.id) : .init(goal: .go, text: "", at: near(60, 0), limit: why == 3 ? 6 : nil)]
            write("fail-" + name, f) { c, n, s, slot, part in
                if part == 2 { tell(c, n); return }; guard part == 0 else { return }; sign(c, n)
                switch why { case 2: die(c, slot(pal.id)!); case 1: die(c, me); case 0: c.get(slot(car.id)!); c.int(1); c.int(0); c.call(0x505518A2, 3, 0); default: break }
            }
        }
        exit(bad == 0 ? 0 : 1)
    }

    /// `--trialmods <folder> [part ...]`: a changed city, imported models, an animation, sounds, paint, city life and a tuned car, put in as mods, and a mission whose script looks whether the game has them. Every hour on the clock is one question group; the minutes hold three answers: 7, 14 and 28 for yes.
    static func mods(_ home: URL, _ parts: Set<String>) {
        guard let lib = CityCheck.game else { return }; func on(_ p: String) -> Bool { parts.isEmpty || parts.contains(p) }
        do {
            let a = Assets(lib), x = GameIndex(lib), w = a.world(.iv), fm = FileManager.default, tmp = home.appendingPathComponent("made"); try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            let roads = Roads(lib.archive("pc/data/cdimages/paths.img")); guard let l = roads.lane([904, -510, 16], within: 60) else { throw ViewerError("no street") }
            let k = roads.links[l.link], d = roads.along(l.link), o = roads.nodes[k.from].at + d * l.along + [0, 0, 0.2], side = Roads.right(d), yaw = atan2(-d.x, d.y), at = o + side * 3; func near(_ x: Float, _ y: Float) -> SIMD3<Float> { at + d * x + side * y }
            func item(_ f: String) throws -> GameItem { guard let i = x.items.first(where: { $0.file == f && $0.episode == .iv }) else { throw ViewerError("no \(f)") }; return i }; func spot(_ i: World.Item) -> SIMD3<Float> { let c = i.transform.columns.3; return .init(c.x, c.y, c.z) }
            var writes: [(String, [Write])] = []; let like = try item("w_ak47.wtd").load()
            // The city: three small things on the street, one left alone, one moved and one taken away, and two new ones.
            let all = w.around([at], radius: 45, removing: []).filter { !$0.indoors && ($0.source ?? -1) >= 0 && $0.object.drawDistance < 200 && !$0.object.name.contains("lod") }
            let small = all.filter { i in let r = a.mapModel(i.object).radius; return r > 0.2 && r < 5 && simd_distance(spot(i), at) < 40 && !all.contains { $0.object.name == i.object.name && $0.source != i.source && simd_distance(spot($0), spot(i)) < 9 } }.sorted { simd_distance(spot($0), at) < simd_distance(spot($1), at) }; print(small.count, "small things:", small.map(\.object.name).prefix(12))
            guard small.count >= 3 else { throw ViewerError("too few things on the street") }; let same = small[0], move = small[1], gone = small[2], shift = SIMD3<Float>(d.x, d.y, 0) * 5 + [0, 0, 1], new = spot(move) + shift, bench = near(9, 1), mine = near(9, -1)
            if on("city") {
                var e = CityEdit(); e.moved[w.key(move.source!)!] = .init(object: move.object.name, at: CityEdit.list(new), turn: CityEdit.list(simd_quatf(move.transform))); e.moved[w.key(gone.source!)!] = .init(object: gone.object.name, at: CityEdit.list(spot(gone)), turn: CityEdit.list(simd_quatf(gone.transform)), gone: true)
                let obj = tmp.appendingPathComponent("pyramid.obj"); try "v -1 -1 0\nv 1 -1 0\nv 1 1 0\nv -1 1 0\nv 0 0 3\nvt 0 0\nvt 1 0\nvt 0.5 1\nf 1/1 2/2 5/3\nf 2/1 3/2 5/3\nf 3/1 4/2 5/3\nf 4/1 1/2 5/3\nf 3/1 2/2 1/3\nf 4/1 3/2 1/3\n".write(to: obj, atomically: true, encoding: .utf8)
                e.made = [try CityEdit.make(obj, "my_pyramid", w, like: like, into: tmp)]; if parts.contains("plain"), let f = w.files["bm_nybench1.wdr"] { try f.load().write(to: tmp.appendingPathComponent("my_pyramid.wdr")) }; e.added = [.init(object: "cj_gb_bench_1", at: CityEdit.list(bench), turn: [0, 0, 0, 1]), .init(object: "my_pyramid", at: CityEdit.list(mine), turn: [0, 0, 0, 1])]; writes.append((CityEdit.title, try e.writes(w, lib, .iv, models: tmp)))
            }
            if on("models") { var l: [Write] = []
                for f in ["w_ak47.wdr", "infernus.wft", "m_y_cop.wdd"] { let i = try item(f); guard let b = a.bundle(i), let part = b.parts.first(where: { !$0.meshes.isEmpty }) else { throw ViewerError("\(f) can't be read") }; let dir = tmp.appendingPathComponent(i.stem); try fm.createDirectory(at: dir, withIntermediateDirectories: true); try Exporter.obj(b, parts: [part.id], name: "m", to: dir, lib); l.append(i.write(try ModelMaker.replace(i.load(), at: part.at, with: Shape.read(dir.appendingPathComponent("m.obj")), like: like).data)) }
                writes.append(("models", l)) }
            if on("paint") { let i = try item("infernus.wtd"), r = i.load(), c = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 256, height: 256)); let u = tmp.appendingPathComponent("pink.png"); c.makeImage()!.write(u); guard let t = Models.textures(Resource(r)!).values.max(by: { $0.width < $1.width }) else { throw ViewerError("no texture") }; writes.append(("paint", [i.write(try Paint.replace(r, t, with: u))])) }
            let dict = "gestures@niko"; if on("anim") { let i = try item(dict + ".wad"), was = i.load(), r = Resource(was)!; guard let s = a.model("player", .iv).skeleton, let c = r.dictionary.map({ ($0.1, AnimClip(r, $0.1)) }).filter({ $0.1.frames > 10 }).max(by: { $0.1.frames < $1.1.frames }) else { throw ViewerError("no clip") }; let u = tmp.appendingPathComponent("m.bvh"); try Motion(c.1, s).bvh.write(to: u, atomically: true, encoding: .utf8); writes.append(("animation", [i.write(try AnimMaker.put(was, clip: c.0, Motion(bvh: u), s, name: "maciv_new", like: item("gestures@car.wad").load()))])) }
            if on("sound") { let n = 44100 * 4, u = tmp.appendingPathComponent("a.wav"), wave = (0..<n).map { Float(sin(2 * .pi * 440 * Double($0) / 44100)) * 0.4 }; try Sound(rate: 44100, left: wave, right: wave).wav.write(to: u); var l: [Write] = []
                if let i = x.items.first(where: { $0.kind == .audio && $0.name == "weapons" && $0.episode == .iv }), let b = SoundBank(i.load()) { let was = i.load(), now = try b.entries.prefix(6).reduce(was) { try SoundMaker.replace($0, $1.id, with: SoundMaker.read(u, rate: $1.rate)) }; l.append(i.write(now)); l += try SoundMaker.room(lib, for: i.name, was: was, now: now) }
                if let i = x.items.first(where: { $0.kind == .audio && $0.name == "id_01" }), let f = i.entry, let t = SoundTrack.info(f) { l.append(i.write(try SoundMaker.replace(track: i.load(), name: i.name, with: SoundMaker.read(u, rate: t.rate)))) }; writes.append(("sounds", l)) }
            if on("life") { var c = Climate.presets.first { $0.0 == "riot" }!.1; c[.cars] = 3; c[.sun] = 2; c[.haze] = 3; c[.warmth] = 1.4; c.always = 0; writes.append((Climate.title, c.files(lib.root).filter { !$0.key.hasPrefix("T") }.map { Write(archive: nil, name: $0.key, data: $0.value) })) }
            if on("car") { var h = HandlingTable(lib.root, .iv)!; h.apply(Tuning.presets.first { $0.0 == "rocket" }!.1, to: "admiral"); writes.append((Garage.title, [Write(archive: nil, name: HandlingTable.place(.iv), data: h.data)])) }
            var q = Quest(); q.title = "Mods"; q.start = [at.x, at.y, at.z]; q.turn = yaw; q.hour = 0; q.weapon = 14; func put(_ k: Thing.Kind, _ m: String, _ x: Float, _ y: Float) -> Thing { let p = near(x, y); return Thing(kind: k, model: m, episode: "", x: p.x, y: p.y, z: p.z, turn: yaw) }
            let fast = put(.car, "infernus", 14, -2), own = put(.car, "admiral", -7, -1), cop = put(.person, "m_y_cop", 3, 1), foe = put(.person, "m_y_street_01", 20, 0); q.things = [fast, own, cop, foe]; q.parts[foe.id] = .init(enemy: true, weapon: 14); q.steps = (0..<6).map { _ in .init(goal: .go, text: "", at: q.start) }
            Quest.actor = { c, n, s, slot, part in
                if part == 2 { return sign(c, n) }; guard part == 0 else { return }; let sum = 190, me = 1; c.int(0); c.set(sum)
                func ask(_ weight: Int32, _ no: Bool = false, _ go: () -> Void) { go(); if no { c.not() }; let l = c.label(); c.unless(l); c.get(sum); c.int(weight); c.op(1); c.set(sum); c.mark(l) }
                func there(_ n: String, _ p: SIMD3<Float>) -> () -> Void { { c.float(p.x); c.float(p.y); c.float(p.z); c.float(1.5); c.int(Int32(bitPattern: joaat(n))); c.call(0x1F881A88, 5, 1) } }
                func say() { c.int(Int32(n)); c.get(sum); c.call(0x52100540, 2, 0); wait(c, 5200) }
                switch n {
                case 1: c.get(me); c.int(1); c.call(0x2A58578B, 2, 0); ask(7, false, there(same.object.name, spot(same))); ask(14, false, there(move.object.name, new)); ask(28, true, there(move.object.name, spot(move))); say()
                case 2: ask(7, true, there(gone.object.name, spot(gone))); ask(14, false, there("cj_gb_bench_1", bench)) // The pyramid is fixed like a building, which that question never finds, so this asks whether the game has the model.
                    let own = Int32(bitPattern: joaat("my_pyramid")); c.int(own); c.call(0x502B5185, 1, 0); wait(c, 2000); ask(28) { c.int(own); c.call(0x4E61480A, 1, 1) }; say()
                case 3: ask(7, true) { c.get(slot(fast.id)!); c.call(0x2AAB340A, 1, 1) }; ask(14, true) { c.get(slot(cop.id)!); c.call(0x6A6B4F18, 1, 1) }; ask(28) { c.get(me); c.address(sum + 1); c.call(0x5AB8289F, 2, 1); c.op(44); c.get(sum + 1); c.int(14); c.same() }; say()
                case 4: c.word(dict); c.call(0x65F874DE, 1, 0); wait(c, 3000); ask(7) { c.word(dict); c.call(0x1D3F681D, 1, 1) }; c.get(me); c.word("maciv_new"); c.word(dict); c.float(1); for v: Int32 in [1, 0, 0, 0, 0] { c.int(v) }; c.call(0x482B2B74, 9, 0); wait(c, 600); ask(14) { c.get(me); c.word(dict); c.word("maciv_new"); c.call(0x673E4CD2, 3, 1) }; ask(28, true) { c.get(me); c.word(dict); c.word("maciv_none"); c.call(0x673E4CD2, 3, 1) }; say()
                case 5: wait(c, 4000); ask(7, true) { c.get(slot(own.id)!); c.call(0x2AAB340A, 1, 1) }; say()
                default: c.get(me); c.get(slot(own.id)!); c.call(0x73D3504A, 2, 0); wait(c, 8000); ask(7) { c.get(me); c.call(0x71184DA3, 1, 1) }; say(); c.get(me); c.call(0x1114089D, 1, 0); for v in q.start { _ = v }; wait(c, 1500); c.get(me); for v in q.start { c.float(v) }; c.call(0x689D0F5F, 4, 0) }
            }
            defer { Quest.actor = nil }; try Play.prepare(q, lib, in: home); let port = PortMods(home.appendingPathComponent("gtaiv/drive_c/mods")); for m in port.list() where !m.name.contains("!!MacIV") { try port.remove(m, trash: false) }
            // Before and after, side by side, to compare by hand.
            let pairs = tmp.appendingPathComponent("pairs"); try fm.createDirectory(at: pairs, withIntermediateDirectories: true)
            for l in writes { for f in l.1 { let n = (f.place as NSString).lastPathComponent; guard let d = f.data, Rewriter.isResource(d) else { continue }; try d.write(to: pairs.appendingPathComponent("new " + n)); if let i = x.items.first(where: { $0.file == n && $0.episode == .iv }) { try i.load().write(to: pairs.appendingPathComponent("old " + n)) } } }
            for (t, l) in writes { try port.install(t, l, lib, trash: false); print("in:", t, l.map { ($0.place as NSString).lastPathComponent + " \($0.data?.count ?? 0)" }.joined(separator: ", ")) }; print("left alone \(same.object.name), moved \(move.object.name), gone \(gone.object.name)")
        } catch { print("FAIL", error.localizedDescription); exit(1) }; exit(0)
    }

    /// `--trialstory <folder> <every how many> [first]`: some of the story missions of all three games, as MacIV starts them. Prints where each one's first scene is, to compare with where the player ends up.
    static func story(_ home: URL, _ every: Int, _ first: Int) {
        guard let lib = CityCheck.game else { return }; var bad = 0; let all = Missions.read(lib)
        for e in Play.games(lib) { let l = all.filter { $0.episode == e }; for i in stride(from: first, to: l.count, by: every) { let m = l[i], n = m.id.replacingOccurrences(of: "/", with: "-")
            do { try Play.prepare(m, lib, in: home.appendingPathComponent(n)); print(n, e == .iv ? 0 : e == .tlad ? 1 : 2, m.title.replacingOccurrences(of: " ", with: "_"), m.scenes.first.flatMap { id in lib.cutscenes.first { $0.id == id } }.map { let p = $0.file.sections[0].offset; return "\(Int(p.x)),\(Int(p.y)),\(Int(p.z))" } ?? "-") } catch { print("FAIL", n, error.localizedDescription); bad += 1 } } }
        exit(bad == 0 ? 0 : 1)
    }
}
