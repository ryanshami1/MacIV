import Foundation

extension CityCheck {
    /// `--play <folder> [mission id]`: writes the game's changed script copy for every mission, and for a made-up one, and reads each back. Leaves the made-up one in the folder.
    static func play(_ home: URL) {
        guard let lib = game else { return }; var bad = 0; let all = Missions.read(lib), tmp = home.appendingPathComponent("each"), t0 = Date()
        func back(_ e: Episode, _ name: String) -> Data? { let u = tmp.appendingPathComponent((e == .iv ? Play.mine + "/" : "game/" + e.rawValue) + "common/data/cdimages/script.img"); return (try? Archives.img(u, lib.key))?[name]?.load() }
        func shut(_ m: Mission) -> Bool { ["main.sco", "elizabeta2.sco"].contains { n in guard let d = back(m.episode, n), let s = Script(d, lib.key) else { return n == "main.sco" }; return (n == "main.sco" && s.islands.count != 2) || s.islands.contains { $0.value != 3 } } }
        for m in all { do { try Play.prepare(m, lib, in: tmp); guard let d = back(m.episode, "main.sco"), let s = Script(d, lib.key) else { print("FAIL", m.title, "can't be read back"); bad += 1; continue }; if shut(m) { print("FAIL", m.title, "the bridges aren't open"); bad += 1 }; if m.number == 1 { continue }; let w = s.words().map(\.text).suffix(2); if w.count != 2 || w.first != Play.prefix(m.episode) + "\(m.number)" || m.id != m.episode.rawValue + w.last!.lowercased() { print("FAIL", m.title, w); bad += 1 } } catch { print("FAIL", m.title, error.localizedDescription); bad += 1 } }
        print(all.count, "missions,", bad, "bad", String(format: "%.0f s", -t0.timeIntervalSinceNow)); try? FileManager.default.removeItem(at: tmp)
        if let m = all.first(where: { $0.id.lowercased() == (CommandLine.arguments.count > 3 ? CommandLine.arguments[3].lowercased() : "tbogt/tony2") }) { do { try Play.prepare(m, lib, in: home.appendingPathComponent("episode")); print("episode mission written:", m.title) } catch { print("FAIL", error.localizedDescription); bad += 1 } }
        do { guard let c = lib.cutscenes.first(where: { $0.name.lowercased() == "rom3_a" && $0.episode == .iv }) else { throw ViewerError("no scene") }; try Play.prepare(c, lib, in: home.appendingPathComponent("scene")); print("scene written:", c.name, c.file.sections[0].offset) } catch { print("FAIL", error.localizedDescription); bad += 1 }
        // On a street in Hove Beach: the player on the pavement, someone and a car further along.
        let roads = Roads(lib.archive("pc/data/cdimages/paths.img")); guard let l = roads.lane([904, -510, 16], within: 60) else { print("FAIL no street"); exit(1) }
        let k = roads.links[l.link], d = roads.along(l.link), o = roads.nodes[k.from].at + d * l.along + [0, 0, 0.2], side = Roads.right(d), yaw = atan2(-d.x, d.y), a = o + side * 3, b = o + d * 9 + side * 3, c = o - d * 7 + side * 2, to = o + d * 45
        var q = Quest(); q.title = "The test"; q.start = [a.x, a.y, a.z]; q.turn = yaw; q.hour = 14; let foe = Thing(kind: .person, model: "m_y_street_01", episode: "", x: b.x, y: b.y, z: b.z), car = Thing(kind: .car, model: "admiral", episode: "", x: c.x, y: c.y, z: c.z, turn: yaw)
        q.things = [foe, car]; q.parts[foe.id] = .init(enemy: true, weapon: 1); q.steps = [.init(goal: .kill, text: "Take out the man with the bat."), .init(goal: .enter, text: "Get in the car."), .init(goal: .drive, text: "Drive it down the street.", at: [to.x, to.y, to.z])]; for i in 0..<3 { q.steps[i].who = i == 0 ? foe.id : car.id }
        // One that finishes by itself, as the player already stands where they should go.
        var easy = q; easy.title = "The easy one"; easy.steps = [.init(goal: .go, text: "Go where you are.", at: q.start), .init(goal: .go, text: "Stay there.", at: q.start)]
        do { try Play.prepare(easy, lib, in: home.appendingPathComponent("easy")) } catch { print("FAIL", error.localizedDescription); bad += 1 }
        // `--play <folder> <mission id> <x,y,z>` also writes one that starts on the road nearest to a place, for a look at a bridge.
        if CommandLine.arguments.count > 4 { let p = CommandLine.arguments[4].split(separator: ",").compactMap { Float($0) }; if p.count == 3, let l = roads.lane([p[0], p[1], p[2]], within: 90) { let k = roads.links[l.link], d = roads.along(l.link), at = roads.nodes[k.from].at + d * l.along + [0, 0, 0.3]; var r = Quest(); r.title = "The bridge"; r.start = [at.x, at.y, at.z]; r.turn = atan2(-(p[0] - at.x), p[1] - at.y); r.hour = 12; r.steps = [.init(goal: .go, text: "Look around.", at: [904, -510, 16])]; do { try Play.prepare(r, lib, in: home.appendingPathComponent("bridge")); print("bridge written, starting at", r.start) } catch { print("FAIL", error.localizedDescription); bad += 1 } } else { print("FAIL no road there"); bad += 1 } }
        do { try Play.prepare(sandbox: q, .iv, lib, in: home.appendingPathComponent("free")); print("sandbox written") } catch { print("FAIL", error.localizedDescription); bad += 1 }
        do { try Play.prepare(q, lib, in: home); print("made-up mission written, starting at", q.start) } catch { print("FAIL", error.localizedDescription); bad += 1 }; exit(bad == 0 ? 0 : 1)
    }
}
