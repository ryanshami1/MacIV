import SwiftUI
import UniformTypeIdentifiers
import simd

/// Turns changes to the city into the game's own files.
extension CityEdit {
    private struct Sheet { var d: Data; let archive: String?, name: String
        var count: Int { get { Int(d.u32(4)) } set { d.put(4, UInt32(newValue)) } } }
    func writes(_ w: World, _ lib: GameLibrary, _ e: Episode, models: URL = CityEdit.folder) throws -> [Write] {
        var sheets: [String: Sheet] = [:], cut: [String: Set<Int>] = [:], out: [Write] = []
        func open(_ f: String) throws { if sheets[f] != nil { return }; let p = f as NSString, a = p.deletingLastPathComponent, packed = a.lowercased().hasSuffix(".img"); let x = Write(archive: packed ? a : nil, name: packed ? p.lastPathComponent : f, data: nil)
            guard let d = lib.now(x), d.count > 0x44, d.u32(0) == 3 else { throw ViewerError("\(p.lastPathComponent) couldn't be read.") }; sheets[f] = Sheet(d: Data(d), archive: x.archive, name: x.name) }
        func put(_ f: String, _ o: Int, _ at: SIMD3<Float>, _ q: simd_quatf, _ room: Bool) { let r = room ? q : q.inverse; for (k, v) in [at.x, at.y, at.z, r.imag.x, r.imag.y, r.imag.z, r.real].enumerated() { sheets[f]!.d.put(o + 4 * k, v.bitPattern) } }
        for (n, p) in w.outcome(self) { guard let k = w.key(n), let h = k.lastIndex(of: "#"), let i = Int(k[k.index(after: h)...]) else { continue }; let f = String(k[..<h]), o = 0x44 + 48 * i; try open(f)
            guard i < sheets[f]!.count else { throw ViewerError("The city has changed since. Start over with these changes.") }
            if let p { put(f, o, p.position, p.rotation, w.isRoom(p.object)) }
            // Lists in archives are read piece by piece and nothing counts on their numbers. In the others, the detailed things name their stand-ins by number, so there it goes far below the sea instead.
            else if sheets[f]!.archive != nil { cut[f, default: []].insert(i) } else { sheets[f]!.d.put(o + 8, Float(-3000).bitPattern) } }
        var lines: [String: [Made]] = [:]
        for a in added { guard a.at.count == 3 else { continue }; let at = SIMD3(a.at[0], a.at[1], a.at[2]), own = made.first { $0.name == a.object }, h = joaat(a.object); guard own != nil || w.object(a.object) != nil else { throw ViewerError("The game has no object called \(a.object). Take it out of the changes first.") }
            // Listed where its neighbours are, so that it comes and goes with them.
            guard let near = w.neighbour(at) else { throw ViewerError("There's no part of the city near \(a.object) that could hold it.") }; let (f, i) = near; try open(f)
            var e = Data(count: 48); if own == nil, let (g, j) = w.example(h) { try open(g); let s = sheets[g]!.d; e = Data(s[(0x44 + 48 * j)..<(0x44 + 48 * j + 48)]) } else { let s = sheets[f]!.d; e = Data(s[(0x44 + 48 * i)..<(0x44 + 48 * i + 48)]); e.put(32, 384); e.put(44, Float(-1).bitPattern) }
            e.put(28, h); e.put(36, UInt32.max); e.put(40, UInt32.max); let n = sheets[f]!.count, o = 0x44 + 48 * n; sheets[f]!.d.insert(contentsOf: e, at: o); sheets[f]!.count = n + 1; put(f, o, at, Self.turn(a.turn), false)
            if let own { let img = (f as NSString).deletingLastPathComponent; if !lines.values.contains(where: { $0.contains(own) }) { lines[img, default: []].append(own); out.append(Write(archive: img, name: own.name + ".wdr", data: try Data(contentsOf: models.appendingPathComponent(own.name + ".wdr")))) } }
        }
        for (f, s) in cut { for i in s.sorted(by: >) { sheets[f]!.d.removeSubrange((0x44 + 48 * i)..<(0x44 + 48 * i + 48)); sheets[f]!.count -= 1 } }
        for (img, l) in lines { let ide = (img as NSString).deletingPathExtension + ".ide", real = lib.spelling(ide); guard let d = lib.now(Write(archive: nil, name: real, data: nil)), var t = String(data: d, encoding: .isoLatin1), let r = t.range(of: "objs", options: .caseInsensitive), t[..<r.lowerBound].allSatisfy({ $0.isWhitespace }) else { throw ViewerError("The list of objects for this part of the city couldn't be read.") }
            let end = t.contains("\r\n") ? "\r\n" : "\n", new = l.map { m -> String in let lo = SIMD3(m.low[0], m.low[1], m.low[2]), hi = SIMD3(m.high[0], m.high[1], m.high[2]), c = (lo + hi) / 2; return ([m.name, "null", "\(Int(m.reach))", "0", "0"] + [lo.x, lo.y, lo.z, hi.x, hi.y, hi.z, c.x, c.y, c.z, simd_length(hi - lo) / 2].map { String(format: "%g", $0) } + ["null"]).joined(separator: ", ") }
            t.insert(contentsOf: end + new.joined(separator: end), at: r.upperBound); out.append(Write(archive: nil, name: real, data: t.data(using: .isoLatin1)!)) }
        for s in sheets.values.sorted(by: { $0.name < $1.name }) { let was = lib.now(Write(archive: s.archive, name: s.name, data: nil)); if was != s.d { out.append(Write(archive: s.archive, name: s.name, data: s.d)) } }
        return out
    }
    /// Makes an object out of a 3D file, on the pattern of one of the game's plain objects.
    static func make(_ u: URL, _ name: String, _ w: World, like: Data?, into folder: URL = CityEdit.folder) throws -> Made {
        guard let k = ["cj_bin_1", "bm_nybin1", "gb_bin01"].first(where: { w.files[$0 + ".wdr"] != nil }) ?? w.files.keys.filter({ $0.hasSuffix(".wdr") && !$0.contains("lod") }).sorted().first(where: { k in guard let f = w.files[k], f.size < 60_000, let r = Resource(f.load()), r.type == 110 else { return false }; let m = Models.meshes(r, 0); return m.count == 1 && !m[0].skinned && Models.skeleton(r, 0) == nil }).map({ String($0.dropLast(4)) }), let f = w.files[k + ".wdr"] else { throw ViewerError("There's no object to go by.") }
        var s = try Shape.read(u, zUp: false); let (lo, hi) = s.bounds, c = (lo + hi) / 2; s.change { $0 - SIMD3(c.x, c.y, lo.z) }
        let r = try ModelMaker.replace(f.load(), with: s, like: like); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try r.data.write(to: folder.appendingPathComponent(name + ".wdr"), options: .atomic); let b = s.bounds
        return Made(name: name, low: list(b.0), high: list(b.1), reach: max(80, min(300, simd_length(b.1 - b.0) * 25)))
    }
}
private extension Data {
    func u32(_ o: Int) -> UInt32 { withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) } }
    mutating func put(_ o: Int, _ v: UInt32) { withUnsafeMutableBytes { $0.storeBytes(of: v, toByteOffset: o, as: UInt32.self) } }
}

extension AppModel {
    /// Puts the changed city into the game, or takes it out when nothing is left of the changes.
    func putCity(_ s: SandboxStage) {
        guard let c = s.city, let l = lib, !busy else { return }; let w = assets.world(s.episode), e = s.episode, t = CityEdit.title + (e == .iv ? "" : ", " + e.title)
        if toPort { if e != .iv { say("Liberty Pro Max doesn't read changed maps of the episodes. Switch the Mods page to “game folder” for that."); return }
            port("putting your city in the game") { m, l in if c.count == 0 { if let old = m.list().first(where: { $0.title == t }) { try m.remove(old) }; return "the city is the game's own again" }; try m.install(t, try c.writes(w, l, e), l); return "your city is in Liberty Pro Max. it stays here too, to go on with" }; return }
        guard c.count > 0 else { say("nothing is changed yet"); return }; guard editing || { setEditing(true); return editing }() else { return }
        s.city = CityEdit(made: c.made); s.keepCity(); closeSandbox(); page = .mods; change("putting your city in the game") { shop in
            do { try shop.apply(t, try c.writes(w, l, e)); return "your city is in the game" } catch { try? c.save(e); throw error } }
    }
    func ownObject(_ s: SandboxStage) {
        guard s.city != nil, !busy, let u = pick("Choose a 3D model: obj, usdz, usd, stl, ply or abc", Shape.kinds.compactMap { UTType(filenameExtension: $0) }).first else { return }
        let plain = u.deletingPathExtension().lastPathComponent.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" }.prefix(18), w = assets.world(s.episode); var n = "my_" + String(plain), k = 2; while w.object(n) != nil { n = "my_" + String(plain) + "\(k)"; k += 1 }
        busy = true; notice = "reading \(u.lastPathComponent)"; let name = n, like = index.items.first { $0.ext == "wtd" && $0.archive.hasSuffix("weapons.img") }?.load()
        Task { let r = await Task.detached { Result { try CityEdit.make(u, name, w, like: like) } }.value; busy = false; notice = nil
            switch r { case .success(let m): s.city?.made.append(m); s.keepCity(); s.showCity(); s.brush = Choice(id: "object " + name, title: name, detail: "", model: name, episode: "", kind: .object); s.say("click where to put it"); case .failure(let e): say(e.localizedDescription) } }
    }
}

/// The page of the panel for changing the city.
struct CityPanel: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var stage: SandboxStage; let find: String; @State private var brush: String?; @State private var sure = false
    var body: some View {
        if let c = stage.city {
            Text("Click a building or object to pick it, then drag it, turn it or take it away. Pick one from the list to put it down.").font(.plain(11)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            HStack { Flat(title: "put it in the game", icon: "checkmark") { model.putCity(stage) }.disabled(model.busy); Round(icon: "arrow.uturn.backward", size: 30, help: "undo") { stage.undoCity() }; Round(icon: "xmark", size: 30, help: "stop changing the city") { stage.editCity(false) } }
            ScrollView { LazyVStack(alignment: .leading, spacing: 0) {
                if c.count > 0, find.isEmpty { HStack { Heading("changed"); Spacer(); Button("start over") { sure = true }.buttonStyle(Press()).font(.plain(12)) }
                    ForEach(c.moved.keys.sorted().prefix(300), id: \.self) { k in let m = c.moved[k]!; line(m.object, m.gone ? "taken away" : "moved", m.at) { stage.putBack(k) } }
                    ForEach(c.added.prefix(300)) { a in line(a.object, "added", a.at) { stage.dropAdded(a.id) } } }
                HStack { Heading("your own"); Spacer(); Button { model.ownObject(stage) } label: { Image(systemName: "plus") }.buttonStyle(Press()).help("make an object out of a 3D model").accessibilityLabel("add your own model") }
                ForEach(c.made, id: \.name) { m in choice(m.name) }
                Heading("the game's"); ForEach((model.choices[.object] ?? []).filter { find.isEmpty || $0.title.lowercased().contains(find) }) { choice($0.model) }
            } }.onReceive(stage.$brush) { brush = $0?.model }.alert("Start over?", isPresented: $sure) { Button("Start Over", role: .destructive) { stage.clearCity() }; Button("Cancel", role: .cancel) {} } message: { Text("The city goes back to how the game has it. Undo brings your changes back while this is open.") }
        } else {
            Text("Move buildings and objects, take them away and put in new ones, also your own 3D models. The game only changes when you say so.").font(.plain(13)).fixedSize(horizontal: false, vertical: true)
            Text("What you bump into: objects bring that with them. The walls of moved buildings stay where they were, and your own models can be walked through.").font(.plain(11)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            Flat(title: "change the city", icon: "building.2") { stage.editCity(true) }.disabled(stage.status != nil); Spacer()
        }
    }
    private func choice(_ n: String) -> some View { Row(title: n.replacingOccurrences(of: "_", with: " "), detail: "", on: brush == n) { stage.brush = brush == n ? nil : Choice(id: "object " + n, title: n.replacingOccurrences(of: "_", with: " "), detail: "", model: n, episode: "", kind: .object) } }
    private func line(_ n: String, _ what: String, _ at: [Float], _ back: @escaping () -> Void) -> some View { HStack { Row(title: n.replacingOccurrences(of: "_", with: " "), detail: what, on: false) { stage.see(at) }; Button(action: back) { Image(systemName: "arrow.uturn.backward") }.buttonStyle(Press()).help("undo this one").accessibilityLabel("undo \(n)") } }
}
