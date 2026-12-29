import AVFoundation
import Foundation

extension CityCheck {
    /// `--radio`: reads every host clip, jingle, advert and bulletin as the radio does, and says which can't be opened or are silent.
    @MainActor static func radio() async {
        setvbuf(stdout, nil, _IOLBF, 0); guard let lib = game else { return }; let s = Station.all(lib); var bad = 0
        func look(_ what: String, _ l: [Station.Track]) {
            var shut: [String] = [], still: [String] = [], over: [String] = [], loud: [Float] = []; let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: l.count) { i in autoreleasepool { let t = l[i]; guard let e = lib.table(t.pack)[t.file], let r = TrackReader(e, name: t.name) else { lock.lock(); shut.append(t.name); lock.unlock(); return }; let b = r.read(0, min(r.frames, Int(r.rate) * 60)), p = max(b.left.map(abs).max() ?? 0, b.right.map(abs).max() ?? 0); lock.lock(); loud.append(p); if p < 0.02 { still.append(t.name) }; if p > 1.2 { over.append("\(t.name) \(p), \(SoundTrack.info(e)?.channels ?? 0) channels") }; lock.unlock() } }
            bad += shut.count + still.count; print("\(what): \(l.count), loudest \(loud.max() ?? 0), quietest \(loud.min() ?? 0), can't open \(shut.sorted()), silent \(still.sorted()), too loud \(over.sorted())") }
        for x in s { look(x.title + " talk", x.talk); print("     songs:", x.songs.map(\.name).joined(separator: " ")) }
        if let x = s.first(where: { !$0.news.isEmpty }) { look("adverts", x.adverts); look("news", x.news) }; for x in s where !x.adverts.isEmpty { print("     \(x.title): \(x.adverts.count) adverts") }
        // The real player, without sound: the host is picked from the list, and also comes by itself after a song.
        func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { bad += 1 } }
        let r = Radio(); r.volume = 0; r.read(lib); for _ in 0..<100 where r.stations.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        for title in ["vladivostok fm", "liberty rock radio"] { guard let x = r.stations.first(where: { $0.title == title }) else { check(false, "no \(title)"); continue }
            r.tune(x); try? await Task.sleep(for: .seconds(1)); print("    ", title, "then:", r.upcoming.map { Radio.called($0, x) }.joined(separator: " / ")); guard let h = r.upcoming.first(where: { x.talk.contains($0) }) else { check(false, "the host is not in the list"); continue }
            r.go(h); var top: Float = 0; for _ in 0..<8 { try? await Task.sleep(for: .milliseconds(250)); if r.now == h { top = max(top, r.peak) } }; check(r.now == h && top > 0.05, "\(title): \(Radio.called(h, x)) \(h.name) is on for \(String(format: "%.1f", h.length)) s, \(String(format: "%.2f", r.time)) s in, loudest \(top)")
            r.stop(); let o = Radio.order(x) { [x.adverts[0], x.news[0]] }; check(o.contains { x.talk.contains($0) } && o.contains { $0.kind == .advert }, "\(o.filter { x.talk.contains($0) }.count) words from the host among \(x.songs.count) songs") }
        // No way past a break.
        if let x = r.stations.first(where: { !$0.adverts.isEmpty }) { r.tune(x); for _ in 0..<12 where !r.held { r.skip(); try? await Task.sleep(for: .milliseconds(400)) }; let a = r.now; check(r.held, "\(x.title): a break comes, \(a?.name ?? "")"); r.skip(); r.back(); r.seek(60); if let n = r.upcoming.first { r.go(n) }; try? await Task.sleep(for: .milliseconds(500)); check(r.now == a && r.time < 5, "and can't be skipped"); r.stop() }
        let b = Radio.bulletin(r.stations.first { !$0.news.isEmpty }?.news ?? [], ["roman1", "roman2", "vlad4"], []); check(b?.kind == .news(9), "after vlad4 the news is \(b?.name ?? "none")")
        print(bad == 0 ? "all fine" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
    }
    /// `--guide`: checks that everybody on the companion's map and in the police computer has the words, pictures and sounds from the game.
    @MainActor static func guide() {
        setvbuf(stdout, nil, _IOLBF, 0); guard let lib = game else { return }; var bad = 0; func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { bad += 1 } }
        let g = GuideArt.read(lib), jobs = Contact.all.flatMap(\.jobs), p = PoliceArt.read(lib)
        check(Contact.all.allSatisfy { g.icons[$0.icon] != nil } && Contact.shops.keys.allSatisfy { g.icons[$0] != nil }, "pictures for everybody on the map; without one: \(Contact.icons.indices.filter { g.icons[$0] == nil }.map { Contact.icons[$0] })")
        check(Contact.all.allSatisfy { $0.face.isEmpty || g.faces[$0.id] != nil }, "faces: \(g.faces.count) of \(Contact.all.count), missing \(Contact.all.filter { !$0.face.isEmpty && g.faces[$0.id] == nil }.map(\.id))")
        let t = jobs.filter { g.titles[$0.number] == nil }.map(\.script); check(t.isEmpty && Set(jobs.map(\.script)).count == jobs.count, "\(jobs.count) missions, without a title: \(t)"); check(jobs.allSatisfy { $0.place.map { Contact.places[$0] != nil } ?? true }, "every place is known")
        let w = Suspect.all.flatMap { [$0.first, $0.last, $0.address, $0.crime] } + PoliceArt.labels; check(w.allSatisfy { !p.say($0).isEmpty }, "words of the police computer, missing: \(Set(w.filter { p.say($0).isEmpty }).sorted())")
        check(Suspect.all.allSatisfy { p.photos[$0.id] != nil }, "photos: \(p.photos.count) of \(Suspect.all.count), missing \(Suspect.all.filter { p.photos[$0.id] == nil }.map(\.photo))"); let q = ["mainmenu", "lcpdtitle", "badge", "starselect", "keybut", "keybut1", "enterbut0", "enterbut1", "spacebar0", "spacebar1", "measuring_board"]; check(q.allSatisfy { p.parts[$0] != nil }, "its pictures: \(p.parts.keys.sorted())")
        if let s = PoliceBeeps.loop(lib) { for k in PoliceBeeps.Kind.allCases { let m = PoliceBeeps.make(k, s), top = m.left.map(abs).max() ?? 0; check(top > 0.01 && top <= 1 && p.beeps[k].flatMap { try? AVAudioPlayer(data: $0) } != nil, "beep \(k): \(String(format: "%.2f", m.duration)) s, loudest \(String(format: "%.2f", top))") } } else { check(false, "the beep") }
        print(bad == 0 ? "all fine" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
    }
    /// `--extras <folder>`: checks car tuning, the wardrobe, the radio and the car tracker without changing the game or any mods folder; pictures of the clothes and the game copies go into the folder.
    @MainActor static func extras(_ dir: URL) async {
        setvbuf(stdout, nil, _IOLBF, 0); guard let lib = game else { return }; try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); var fails = 0; func check(_ ok: Bool, _ t: String) { print(ok ? "ok  " : "FAIL", t); if !ok { fails += 1 } }; let a = Assets(lib)
        // Cars
        for e in Episode.allCases { let raw = try? Data(contentsOf: lib.root.appendingPathComponent(HandlingTable.place(e))), t = HandlingTable(lib.root, e); check(t?.data == raw, "\(e.title): \(t?.names.count ?? 0) cars in the table, written back letter for letter") }
        let g = Garage(lib, SandboxStage.choices(lib, a)[.car] ?? []); check(g.cars.count > 150, "\(g.cars.count) cars with numbers of their own"); check(g.files([:]).isEmpty, "no change, no file")
        for c in g.cars { let t = g.tables[c.table]!; if ![1, 7, 9, 11, 12, 15, 16, 17, 21, 26].allSatisfy({ t.number(c.handling, $0) != nil }) { check(false, "\(c.choice.model) has gaps") }; if let v = t.number(c.handling, 11), !(10...700).contains(v) { print("     odd top speed", c.choice.model, v) } }
        if let c = g.cars.first(where: { $0.choice.model == "admiral" }) {
            let old = g.tables[.iv]!, f = g.files([c.key: Tuning(knobs: ["speed": 2, "grip": 0.5, "height": 0.1], drive: 1)]), new = HandlingTable(String(data: f[HandlingTable.place(.iv)] ?? Data(), encoding: .isoLatin1)!, .iv); func n(_ i: Int) -> Double { new.number(c.handling, i) ?? -1 }; func o(_ i: Int) -> Double { old.number(c.handling, i)! }
            check(f.count == 1 && n(11) == o(11) * 2 && abs(n(16) - o(16) / 2) < 1e-3 && abs(n(17) - o(17) / 2) < 1e-3 && abs(n(26) - o(26) - 0.1) < 1e-3 && n(7) == 1 && n(1) == o(1), "a tuned admiral: \(Int(o(11))) to \(Int(n(11))) km/h, the rest as it was")
            let x = String(data: old.data, encoding: .isoLatin1)!.components(separatedBy: "\n"), y = String(data: new.data, encoding: .isoLatin1)!.components(separatedBy: "\n"); check(x.count == y.count && zip(x, y).filter { $0 != $1 }.count == 1, "only its own line changes")
            let u = dir.appendingPathComponent("tuning.json"); Garage.save(["admiral": Tuning(knobs: ["speed": 2])], u); check(Garage.saved(u) == ["admiral": Tuning(knobs: ["speed": 2])], "tuning is kept"); var w = Tuning(); w[.speed] = 99; w[.grip] = .nan; check(w[.speed] == 3 && w[.grip] == 1, "nothing beyond the sliders")
            do { let port = PortMods(dir.appendingPathComponent("mods")); for m in port.list() { try port.remove(m, trash: false) }
                try port.install(Garage.title, f.map { Write(archive: nil, name: $0.key, data: $0.value) }, lib, trash: false); try port.install(Tracker.title, Tracker.writes(lib), lib, trash: false); check(port.list().map(\.name).sorted() == [Tracker.title, Garage.title].sorted(), "both fit in a mods folder together")
                let (q, id) = try Play.trial(c, lib); if CommandLine.arguments.contains("--unsaved") { Outfit.set([1: [6, 0], 2: [2, 0], 5: [1, 0]], .iv) }; try Play.prepare(sandbox: q, .iv, lib, show: 9, drive: id, files: f, in: dir.appendingPathComponent("trial"))
                let loud = PortMods(dir.appendingPathComponent("loud")); for m in loud.list() { try loud.remove(m, trash: false) }; try loud.install(Tracker.title, Tracker.writes(lib).map { $0.name == Tracker.name + ".sco" ? Write(archive: $0.archive, name: $0.name, data: Tracker.script(lib.key, loud: true)) : $0 }, lib, trash: false); check((try? Data(contentsOf: dir.appendingPathComponent("trial/" + Play.mine + "/" + HandlingTable.place(.iv)))) == f[HandlingTable.place(.iv)], "test drive written") } catch { check(false, error.localizedDescription) }
        }
        // The tracker, in all three stories. A command with the wrong number of values would stop the game.
        let used = Episode.allCases.flatMap { lib.archive($0.rawValue + Tracker.archive) }.reduce(into: Set<[UInt32]>()) { if $1.key.hasSuffix(".sco"), let s = Script($1.value.load(), lib.key) { $0.formUnion(s.commands) } }
        for e in Episode.allCases { let all = lib.archive(e.rawValue + Tracker.archive)
            guard var m = all["main.sco"].flatMap({ Script($0.load(), lib.key) }) else { check(false, "no main script"); continue }; let words = m.words().map(\.text), f = Tracker.files(&m, lib.key), t = f.first?.data.flatMap { Script($0, lib.key) }; let made = (t?.commands ?? []).union(Script(m.data(lib.key), lib.key)?.commands ?? []), odd = made.subtracting(used)
            check(f.count == 1 && m.words().map(\.text).filter { $0 == Tracker.name }.count >= 25 && Set(words).isSubset(of: m.words().map(\.text)), "\(e.title): started by the main script, which keeps all it had"); check(odd.isEmpty, "\(e.title): \(t?.commands.count ?? 0) commands, all given as the game does \(odd.map { String(format: "%08X", $0[0]) + " \($0[1]) \($0[2])" })") }
        // Clothes
        for e in Episode.allCases { let o = Outfit.options(lib, e); print("    ", e.title, o.sorted { $0.key < $1.key }.map { "\(Outfit.name($0.key, e)) \($0.value.count)/\($0.value.reduce(0) { $0 + $1.colours })" }.joined(separator: ", ")); let stage = ModelStage(), base = a.model("player", e).meshes.count; var n = 0, bare: [String] = []
            for (s, l) in o.sorted(by: { $0.key < $1.key }) { for x in l { let m = a.model("player", e, variation: [(s, x.piece, x.colours - 1)]); if m.meshes.isEmpty || m.meshes.count < base - 3 { bare.append("\(s):\(x.piece)") }; if e == .iv || x.piece > 0 { stage.show(m); if let c = Moves.idle(lib) { stage.move(c) }; if let fr = stage.render(aspect: 0.6, dt: 0), let i = Snapshot.image(width: 300, height: 500, clear: (0.2, 0.22, 0.25), { Renderer.shared.draw($0, frame: fr.frame, lights: fr.lights, items: fr.items, batches: fr.batches) }) { Snapshot.save(i, dir.appendingPathComponent(String(format: "%@-%02d-%02d.png", e == .iv ? "niko" : e == .tlad ? "johnny" : "luis", s, x.piece))); n += 1 } } } }
            check(n > 0 || e == .tlad, "\(n) pictures of \(e.title)'s clothes"); check(bare.isEmpty, "every piece shows \(bare)") }
        // Radio
        let t0 = Date(), s = Station.all(lib); check(s.count >= 18 && s.allSatisfy { !$0.songs.isEmpty }, "\(s.count) stations in \(String(format: "%.1f", -t0.timeIntervalSinceNow)) s"); for x in s { print("     \(x.title) (\(x.about)): \(x.songs.count) songs, \(x.talk.count) of talk, \(Int(x.songs.reduce(0) { $0 + $1.length } / 60)) min;", x.songs.prefix(2).map(\.title).joined(separator: " / ")) }
        var worst: Float = 0, looked = 0, dead: [String] = []
        for x in s { guard let t = x.songs.min(by: { $0.length < $1.length }), let e = lib.table(t.pack)[t.file], let r = TrackReader(e, name: t.name) else { dead.append(x.title); continue }; let b = r.read(r.frames / 2, Int(r.rate) * 4); if (b.left.map(abs).max() ?? 0) < 0.01 { dead.append(x.title + " silent") }
            if t.length < 400, let w = SoundTrack(e, name: t.name) { looked += 1; let k = w.frames / 2; for i in stride(from: 0, to: min(b.left.count, w.frames - k), by: 7) { worst = max(worst, abs(b.left[i] - w.left[k + i]), abs(b.right[i] - w.right[k + i])) } } }
        check(dead.isEmpty, "every station has sound \(dead)"); check(looked > 5 && worst < 1e-4, "reading in pieces gives the same sound as reading it whole (\(looked) compared, off by \(worst))")
        let r = Radio(); r.volume = 0; r.read(lib); for _ in 0..<100 where r.stations.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        if let x = r.stations.first(where: { $0.songs.count > 5 }) { r.tune(x); try? await Task.sleep(for: .seconds(3)); let one = r.now, t = r.time; check(one != nil && r.peak > 0.001 && !r.stuck, "\(x.title) plays \(one?.title ?? "nothing")"); try? await Task.sleep(for: .seconds(2)); check(r.now != one || abs(r.time - t - 2) < 0.6, "it moves on, \(String(format: "%.1f", r.time - t)) s in 2")
            r.skip(); try? await Task.sleep(for: .seconds(1.5)); check(r.now != nil && r.now != one, "skipping goes to \(r.now?.title ?? "nothing")"); r.pause(true); try? await Task.sleep(for: .milliseconds(400)); let p = r.time; try? await Task.sleep(for: .seconds(1)); check(r.time == p, "pause holds"); r.pause(false); try? await Task.sleep(for: .seconds(1.5)); check(r.time > p || r.now == nil, "and goes on"); r.stop(); check(r.on == nil && r.now == nil, "off is off") } else { check(false, "no station to play") }
        print(fails == 0 ? "all fine" : "\(fails) FAILED")
    }
}
