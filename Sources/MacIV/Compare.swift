import SwiftUI
import simd

/// One file as it was and as a mod makes it. The two are read when they are looked at.
struct Pair: Identifiable, @unchecked Sendable { let id: Int, archive: String?, name: String, read: () throws -> (old: Data?, new: Data?) }
struct Comparison: Identifiable { let id = UUID(), title: String, pairs: [Pair] }

/// What differs between two versions of a file, ready to show.
enum Difference: @unchecked Sendable {
    struct Line: Identifiable { let id: Int, mark: Int, text: String }                 // mark: -1 gone, 1 new, 0 around it
    struct Picture: Identifiable { let id: String, old: TextureData?, new: TextureData? }
    struct Noise: Identifiable { let id: Int, title: String, old: Sound?, new: Sound? }
    case lines([Line], Int, Int), pictures([Picture], Int), models(GPUModel?, GPUModel?, String, String), sounds([Noise], Int), facts([(String, String, String)]), same

    static func item(_ archive: String?, _ name: String, _ size: Int) -> GameItem {
        let f = (name as NSString).lastPathComponent.lowercased(), p = archive ?? name, e: Episode = p.hasPrefix("TLAD/") ? .tlad : p.hasPrefix("TBoGT/") ? .tbogt : .iv, sound = archive.map { $0.lowercased().hasSuffix(".rpf") && $0.lowercased().contains("audio") } ?? false
        return GameItem(id: -1, name: name, file: f, raw: name, archive: archive ?? GameIndex.loose, size: size, kind: .of(f, sound: sound), episode: e, entry: nil, loose: nil)
    }
    static func of(_ p: Pair, _ a: Assets) throws -> Difference {
        let (o, n) = try p.read(); if o == n { return .same }; let i = item(p.archive, p.name, (n ?? o)!.count)
        func facts() -> Difference {
            func size(_ d: Data?) -> String { d.map { $0.count.bytes } ?? "not there" }; var l = [("size", size(o), size(n))]
            if let o, let n { var k = 0, first: Int?; for j in 0..<min(o.count, n.count) where o[o.startIndex + j] != n[n.startIndex + j] { k += 1; if first == nil { first = j } }; l.append(("bytes that differ", "", "\((k + abs(o.count - n.count)).formatted())" + (first.map { ", from " + String(format: "%x", $0) } ?? ""))) }; return .facts(l) }
        func text(_ a: [String], _ b: [String]) -> Difference {
            let c = Lines.changes(a, b); if c.isEmpty { return facts() }; var l: [Line] = [], at = 0; func add(_ m: Int, _ t: String) { if l.count < 6000 { l.append(Line(id: l.count, mark: m, text: t)) } }
            for x in c { if x.old.lowerBound - 3 > at { add(0, "") }; for k in max(at, x.old.lowerBound - 3)..<x.old.lowerBound { add(0, a[k]) }; for k in x.old { add(-1, a[k]) }; for k in x.new { add(1, b[k]) }; let e = min(a.count, x.old.upperBound + 3, c.first { $0.old.lowerBound >= x.old.upperBound && $0 != x }?.old.lowerBound ?? a.count); for k in x.old.upperBound..<max(e, x.old.upperBound) { add(0, a[k]) }; at = max(e, x.old.upperBound) }
            return .lines(l, c.reduce(0) { $0 + $1.old.count }, c.reduce(0) { $0 + $1.new.count }) }
        func cut(_ d: Data?) -> [String] { d.map { (String(data: $0, encoding: .isoLatin1) ?? "").replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") } ?? [] }
        switch i.kind {
        case .texture:
            func all(_ d: Data?) -> [String: TextureData] { Dictionary((d.flatMap { Resource($0) }.map { Array(Models.textures($0).values) } ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a }) }
            let x = all(o), y = all(n), l = Set(x.keys).union(y.keys).sorted().filter { k in guard let p = x[k], let q = y[k] else { return true }; return p.data != q.data || p.width != q.width || p.height != q.height }; return l.isEmpty ? facts() : .pictures(l.map { Picture(id: $0, old: x[$0], new: y[$0]) }, Set(x.keys).union(y.keys).count - l.count)
        case .model, .collision:
            func shape(_ d: Data?) -> (GPUModel, String)? { guard let d else { return nil }; let b: ModelBundle?
                if i.kind == .collision { let w = a.world(i.episode); b = Resource(d).flatMap { Collision($0, dictionary: i.ext == "wbd") }.map { $0.bundle(Collision.materials(a.lib.root)) { w.name($0) ?? w.objectName($0) } } } else { b = a.bundle(i, data: d) }
                guard let b else { return nil }; let pick = b.isCharacter ? Set(Dictionary(grouping: b.parts) { String($0.name.prefix(4)) }.compactMap { $0.value.first?.id }) : i.kind == .collision ? Set(b.parts.map(\.id)) : Set(b.parts.prefix(1).map(\.id))
                return (a.build(b, parts: pick), "\(b.parts.filter { pick.contains($0.id) }.reduce(0) { $0 + $1.meshes.reduce(0) { $0 + $1.indices.count / 3 } }.formatted()) triangles, \((d.count).bytes)") }
            let x = shape(o), y = shape(n); return x == nil && y == nil ? facts() : .models(x?.0, y?.0, x?.1 ?? "not there", y?.1 ?? "not there")
        case .audio:
            if let x = (o ?? n).flatMap({ SoundBank($0) }) { let ob = o.flatMap { SoundBank($0) }, nb = n.flatMap { SoundBank($0) }; var l: [Noise] = [], same = 0; _ = x
                let oh = Dictionary((ob?.entries ?? []).map { ($0.hash, $0) }, uniquingKeysWith: { a, _ in a }), nh = Dictionary((nb?.entries ?? []).map { ($0.hash, $0) }, uniquingKeysWith: { a, _ in a })
                for h in Set(oh.keys).union(nh.keys).sorted() { let p = oh[h].flatMap { e in ob.map { $0.decode(e).sound } }, q = nh[h].flatMap { e in nb.map { $0.decode(e).sound } }; if let p, let q, p.left == q.left { same += 1 } else { l.append(Noise(id: l.count, title: String(format: "%08x", h), old: p, new: q)) } }; return .sounds(l, same) }
            func track(_ d: Data?) -> Sound? { guard let d else { return nil }; let u = FileManager.default.temporaryDirectory.appendingPathComponent("MacIV-" + UUID().uuidString); defer { try? FileManager.default.removeItem(at: u) }
                guard (try? d.write(to: u)) != nil, let f = try? ReadFile(u), let s = SoundTrack(FileEntry(archive: f, offset: 0, size: d.count), name: i.name), s.usable else { return nil }; return Sound(rate: s.rate, left: Array(s.left.prefix(s.frames)), right: Array(s.right.prefix(s.frames))) }
            let x = track(o), y = track(n); return x == nil && y == nil ? facts() : .sounds([Noise(id: 0, title: i.name, old: x, new: y)], 0)
        case .animation:
            func clips(_ d: Data?) -> [String: AnimClip] { guard let d, let r = Resource(d) else { return [:] }; return Dictionary(r.dictionary.map { AnimClip(r, $0.1) }.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a }) }
            let x = clips(o), y = clips(n); func tell(_ c: AnimClip?) -> String { c.map { "\($0.frames) frames, " + String(format: "%.2f s", $0.duration) } ?? "not there" }
            func differ(_ a: AnimClip, _ b: AnimClip) -> Bool { a.frames != b.frames || a.keys.count != b.keys.count || a.keys.contains { k in [0, a.frames / 2].contains { f in guard let p = a.at(f, k.track, k.id), let q = b.at(f, k.track, k.id) else { return false }; return simd_distance(p, q) > 1e-4 } } }
            let l = Set(x.keys).union(y.keys).sorted().filter { k in guard let p = x[k], let q = y[k] else { return true }; return differ(p, q) }; return l.isEmpty ? facts() : .facts(l.map { ($0, tell(x[$0]), tell(y[$0])) })
        case .script:
            let w = a.world(i.episode), l = a.lib, e = i.episode; func read(_ d: Data?) -> [String]? { guard let d else { return [] }; return Script(d, l.key).map { ScriptText.read($0, model: { w.objectName($0) ?? l.modelName($0, e) }, words: { l.words($0, e) }).text.components(separatedBy: "\n") } }
            guard let x = read(o), let y = read(n) else { return facts() }; return text(x, y)
        case .text:
            if i.ext == "gxt" { func read(_ d: Data?) -> [String] { d.flatMap { WordFile($0) }?.tables.flatMap { t in t.lines.sorted { $0.key < $1.key }.map { "\(t.name) " + String(format: "%08x", $0.key) + "  " + $0.text } } ?? [] }; return text(read(o), read(n)) }
            return (n ?? o)!.contains(0) ? facts() : text(cut(o), cut(n))
        default: return (n ?? o)!.prefix(4000).contains(0) ? facts() : text(cut(o), cut(n)) }
    }
}

/// What a mod changed: its files on the left, before and after next to each other.
struct CompareView: View {
    @EnvironmentObject var model: AppModel
    let what: Comparison; @State private var at = 0; @State private var shown: Difference?; @State private var wrong: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) { Text(what.title).font(.light(28)).lineLimit(1); Spacer(); Flat(title: "back", icon: "chevron.left", color: Metro.faint) { model.comparison = nil } }
            HStack(alignment: .top, spacing: 16) {
                ScrollView { LazyVStack(spacing: 0) { ForEach(what.pairs) { p in Row(title: (p.name as NSString).lastPathComponent, detail: p.archive ?? (p.name as NSString).deletingLastPathComponent, on: at == p.id) { at = p.id } } } }.frame(width: 260)
                Group { if let wrong { Text(wrong).font(.light(18)).foregroundStyle(Metro.dim) } else if let shown { DifferenceView(d: shown) } else { Loading(text: "") } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }.task(id: at) {
            shown = nil; wrong = nil; guard let p = what.pairs.first(where: { $0.id == at }) else { return }; let a = model.assets!
            let r = await Task.detached(priority: .userInitiated) { Result { try Difference.of(p, a) } }.value; guard !Task.isCancelled else { return }; switch r { case .success(let d): shown = d; case .failure(let e): wrong = e.localizedDescription }
        }
    }
}
private struct DifferenceView: View {
    let d: Difference; @StateObject private var left = ModelStage(); @StateObject private var right = ModelStage(); @StateObject private var ear = Listener()
    private var heads: some View { HStack { Text("before").frame(maxWidth: .infinity, alignment: .leading); Text("after").frame(maxWidth: .infinity, alignment: .leading) }.font(.light(20)) }
    private func note(_ s: String) -> some View { Text(s).font(.plain(12)).foregroundStyle(Metro.dim) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { switch d {
            case .same: Text("Nothing in this file is different.").font(.light(20)).foregroundStyle(Metro.dim)
            case .lines(let l, let gone, let came):
                note("\(gone.formatted()) line\(gone == 1 ? "" : "s") taken out, \(came.formatted()) put in" + (l.count >= 6000 ? "; only the first ones are shown" : ""))
                ScrollView([.vertical, .horizontal]) { LazyVStack(alignment: .leading, spacing: 0) { ForEach(l) { x in Text((x.mark < 0 ? "− " : x.mark > 0 ? "+ " : "   ") + x.text).font(.system(size: 12, design: .monospaced)).fixedSize().padding(.horizontal, 6).padding(.vertical, 1).frame(minWidth: 500, alignment: .leading).background(x.mark < 0 ? Color.red.opacity(0.35) : x.mark > 0 ? Metro.emerald.opacity(0.5) : .clear).foregroundStyle(x.mark == 0 ? Metro.dim : .white) } } }.textSelection(.enabled)
            case .pictures(let l, let same):
                heads; ScrollView { LazyVStack(alignment: .leading, spacing: 12) { ForEach(l) { p in VStack(alignment: .leading, spacing: 4) { HStack(alignment: .top) { side(p.old); side(p.new) }; Text(p.id).font(.plain(12)) } } } }; if same > 0 { note("\(same) more texture\(same == 1 ? " is" : "s are") the same") }
            case .models(let a, let b, let x, let y):
                heads; HStack { ZStack { if a != nil { SceneView(source: left, clear: (0.2, 0.22, 0.25)) } else { Metro.panel } }; ZStack { if b != nil { SceneView(source: right, clear: (0.2, 0.22, 0.25)) } else { Metro.panel } } }
                    .onAppear { left.twin = right; right.twin = left; if let b { right.show(b) }; if let a { left.show(a); if b != nil { left.follow(right) } } }
                HStack { note(x).frame(maxWidth: .infinity, alignment: .leading); note(y).frame(maxWidth: .infinity, alignment: .leading) }
            case .sounds(let l, let same):
                ScrollView { LazyVStack(spacing: 2) { ForEach(l) { n in HStack { Text(n.title).font(.plain(14)).lineLimit(1); Spacer(); play(n.old, n.id * 2, "before"); play(n.new, n.id * 2 + 1, "after") }.padding(8).background(Metro.panel) } } }; if same > 0 { note("\(same) more sound\(same == 1 ? " is" : "s are") the same") }
            case .facts(let l): HStack { Text("").frame(width: 170); heads }; ScrollView { ForEach(l.indices, id: \.self) { i in HStack { Text(l[i].0).lineLimit(1).truncationMode(.middle).frame(width: 170, alignment: .leading); Text(l[i].1).frame(maxWidth: .infinity, alignment: .leading); Text(l[i].2).frame(maxWidth: .infinity, alignment: .leading) }.font(.plain(13)).padding(.vertical, 3) } }
        } }.onDisappear { ear.stop() }
    }
    private func side(_ t: TextureData?) -> some View { VStack(alignment: .leading, spacing: 2) { if let t { Thumb(t: t, size: 512).frame(height: 180).frame(maxWidth: .infinity); note("\(t.width) × \(t.height)  \(t.formatName)") } else { Metro.panel.frame(height: 180).overlay(note("not there")) } }.frame(maxWidth: .infinity) }
    @ViewBuilder private func play(_ s: Sound?, _ id: Int, _ t: String) -> some View { if let s { Flat(title: t + String(format: "  %.1f s", s.duration), icon: ear.on == id ? "stop.fill" : "play.fill", color: Metro.emerald) { if ear.on == id { ear.stop() } else { ear.play(s, id: id) } } } else { note("not there").frame(width: 110) } }
}

/// Name, picture and colour for a mod that is about to be packed.
struct PackView: View {
    @EnvironmentObject var model: AppModel
    let choices: [(id: String, title: String, files: Int)], writes: @Sendable (Set<String>, Workshop?, GameLibrary) throws -> [Write], close: () -> Void
    @State private var m = ModMaker(); @State private var pick = Set<String>(); @State private var shade = Color(red: 0, green: 0.31, blue: 0.94)
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("make a mod").font(.light(28)); Text("Puts the changes you pick into one .oiv file, which MacIV and OpenIV can install. Only share files you made yourself or may share.").font(.plain(12)).foregroundStyle(Metro.dim)
            HStack(alignment: .top, spacing: 24) {
                ScrollView { VStack(alignment: .leading, spacing: 2) { ForEach(choices, id: \.id) { c in Toggle(isOn: Binding { pick.contains(c.id) } set: { if $0 { pick.insert(c.id) } else { pick.remove(c.id) } }) { HStack { Text(c.title).lineLimit(1); Text("\(c.files) file\(c.files == 1 ? "" : "s")").foregroundStyle(Metro.dim) } }.toggleStyle(.checkbox).font(.plain(14)).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Metro.panel) } } }
                VStack(alignment: .leading, spacing: 10) { field("name", $m.name); HStack { field("version", $m.version); field("made by", $m.author) }; Text("what it does").font(.plain(12)).foregroundStyle(Metro.dim); TextEditor(text: $m.about).font(.plain(13)).scrollContentBackground(.hidden).padding(4).background(Metro.panel).frame(height: 110)
                    HStack { ColorPicker("colour", selection: $shade, supportsOpacity: false); Flat(title: m.picture?.lastPathComponent ?? "choose a picture", icon: "photo", color: Metro.faint) { m.picture = model.pick("Choose a picture for the mod", [.image]).first } }
                    Toggle("in text files, only the lines that changed, so it goes together with other mods", isOn: $m.lines).toggleStyle(.checkbox).font(.plain(12)) }.frame(width: 360)
            }
            HStack { Flat(title: "save the mod", icon: "shippingbox") { save() }.disabled(pick.isEmpty || m.name.isEmpty || model.busy).opacity(pick.isEmpty || m.name.isEmpty ? 0.4 : 1); Flat(title: "cancel", color: Metro.faint, action: close) }
        }.onAppear { pick = Set(choices.map(\.id)) }
    }
    private func field(_ t: String, _ v: Binding<String>) -> some View { VStack(alignment: .leading, spacing: 3) { Text(t).font(.plain(12)).foregroundStyle(Metro.dim); TextField("", text: v).textFieldStyle(.plain).font(.plain(14)).padding(6).background(Metro.panel).accessibilityLabel(t) } }
    private func save() {
        let p = NSSavePanel(); p.nameFieldStringValue = Exporter.safe(m.name) + ".oiv"; p.prompt = "Save"; guard p.runModal() == .OK, let u = p.url, let l = model.lib, !model.busy else { return }
        if let c = NSColor(shade).usingColorSpace(.sRGB) { m.colour = UInt32(c.redComponent * 255) << 16 | UInt32(c.greenComponent * 255) << 8 | UInt32(c.blueComponent * 255) }
        let maker = m, ids = pick, w = writes, s = model.shop; model.busy = true; model.notice = "packing \(m.name)"
        Task { let r = await Task.detached { () -> Result<[String], Error> in Result { try Exporter.check(u.deletingLastPathComponent(), l); return try maker.pack(w(ids, s, l), to: u, l) } }.value; model.busy = false
            switch r { case .success(let n): model.say((["saved \(u.lastPathComponent)"] + n).joined(separator: "; ")); close(); case .failure(let e): model.say(e.localizedDescription) } }
    }
}
