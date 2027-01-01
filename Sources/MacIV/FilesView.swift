import SwiftUI
import UniformTypeIdentifiers

struct FilesView: View {
    @EnvironmentObject var model: AppModel
    @State private var shown: [GameItem] = []; @State private var total = 0; @State private var all: [GameItem] = []
    private struct Query: Hashable { var kind: Kind?, archive: String?, text: String, version: Int }
    private var query: Query { .init(kind: model.kind, archive: model.archive, text: model.search, version: model.version) }
    static let limit = 2000
    var body: some View {
        HStack(spacing: 0) {
            ScrollView { LazyVStack(alignment: .leading, spacing: 0) {
                Row(title: "everything", detail: "\(model.index.items.count.formatted()) files", icon: "square.grid.2x2", on: model.archive == nil) { model.archive = nil }
                ForEach(model.index.archives) { a in Row(title: a.name, detail: "\(a.count.formatted())  \(a.folder)", on: model.archive == a.id) { model.archive = a.id } }
            } }.frame(width: 220).padding(.leading, 18).padding(.bottom, 14)
            VStack(alignment: .leading, spacing: 10) {
                Search(hint: "file name", text: $model.search)
                Flow(gap: 12) { ForEach([Kind?.none] + Kind.allCases.map { $0 }, id: \.self) { k in Button { model.kind = k } label: { Text(k?.title ?? "all").font(.plain(13)).foregroundStyle(model.kind == k ? .white : Metro.dim) }.buttonStyle(Press()) } }
                ScrollView { LazyVStack(spacing: 0) { ForEach(shown) { i in Row(title: i.name, detail: i.size.bytes + "  " + (i.archive.split(separator: "/").last.map(String.init) ?? ""), icon: Metro.icon(i.kind), color: Metro.color(i.kind), on: model.item == i) { model.item = i } } } }
                HStack { Text(total > shown.count ? "first \(shown.count.formatted()) of \(total.formatted()); search to narrow it" : "\(total.formatted()) files").font(.plain(11)).foregroundStyle(Metro.dim); Spacer()
                    if model.editing, let a = model.archive, a != GameIndex.loose { Button { model.addFiles(to: a) } label: { Text("add files").font(.plain(12)).foregroundStyle(.white) }.buttonStyle(Press()).disabled(model.busy) }
                    if total > 0, total < model.index.items.count { Button { let l = all, lib = model.lib!; model.export { "exported \(try Exporter.raw(l, to: $0, lib).formatted()) files" } } label: { Text("export these").font(.plain(12)).foregroundStyle(.white) }.buttonStyle(Press()) } }
            }.frame(width: 300).padding(.leading, 14).padding(.bottom, 14)
            if let i = model.item { Preview(item: i).id("\(model.version) \(i.id)") } else { Text("pick a file").font(.light(26)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: query) {
            let q = query, x = model.index; if !q.text.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }; if Task.isCancelled { return }
            let r = await Task.detached { let t = q.text.lowercased(); return x.items.filter { (q.kind == nil || $0.kind == q.kind) && (q.archive == nil || $0.archive == q.archive) && (t.isEmpty || $0.name.lowercased().contains(t)) } }.value
            if Task.isCancelled { return }; all = r; total = r.count; shown = Array(r.prefix(Self.limit))
        }
    }
}

struct Preview: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem
    enum Content { case loading, model(ModelBundle), textures([TextureData]), clips([AnimClip]), bank(SoundBank), stream(Sound), text(String), data(String), hex(String), words(WordFile), script(String), scene(Cutscene), effects(FxBook, FxLibrary), failed(String) }
    @State private var content = Content.loading
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) { Text((item.file as NSString).lastPathComponent).font(.light(28)).lineLimit(1).truncationMode(.middle); Spacer(); if model.editing { Group { Flat(title: "replace", icon: "arrow.left.arrow.right", color: Metro.orange) { model.replace(item) }; Flat(title: "remove", icon: "trash", color: Metro.faint) { model.remove(item) } }.disabled(model.busy) }; Flat(title: "export file", icon: "square.and.arrow.down") { let i = item, lib = model.lib!; model.export { _ = try Exporter.raw([i], to: $0, lib); return "saved \(i.file)" } } }
            Text(item.size.bytes + "  in  " + item.archive).font(.plain(12)).foregroundStyle(Metro.dim).lineLimit(1).truncationMode(.middle)
            Group { switch content {
                case .loading: Loading(text: "")
                case .model(let b): ModelPreview(item: item, bundle: b)
                case .textures(let t): TextureGrid(item: item, list: t)
                case .clips(let c): ClipPreview(item: item, clips: c)
                case .bank(let b): BankPreview(item: item, bank: b)
                case .stream(let s): StreamPreview(item: item, sound: s)
                case .text(let s): TextPreview(text: s)
                case .data(let s): TextEdit(item: item, text: s)
                case .words(let w): WordsPreview(item: item, file: w)
                case .script(let s): ScriptPreview(item: item, text: s)
                case .effects(let b, let l): EffectPreview(book: b, library: l)
                case .hex(let s): VStack(alignment: .leading, spacing: 8) { Text("No preview for this type. The start of the file:").foregroundStyle(Metro.dim); TextPreview(text: s) }
                case .scene(let c): VStack(alignment: .leading, spacing: 10) { Flat(title: "open cutscene", icon: "play.fill") { model.scene = c.id; model.page = .cutscenes }; TextPreview(text: Self.readable(item.load())) }
                case .failed(let s): Text(s).font(.light(20)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
            } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.foregroundStyle(.white).padding(.horizontal, 22).padding(.bottom, 16)
        .task { let i = item, a = model.assets!; content = await Task.detached(priority: .userInitiated) { Self.open(i, a) }.value }
    }
    nonisolated static func readable(_ d: Data) -> String { let cut = d.firstIndex { $0 == 0 || $0 == 0xCD } ?? d.endIndex; return String(decoding: d[d.startIndex..<cut].prefix(600_000), as: UTF8.self) }
    nonisolated static func open(_ i: GameItem, _ a: Assets) -> Content {
        switch i.kind {
        case .model:
            guard let b = a.bundle(i), b.parts.contains(where: { !$0.meshes.isEmpty }) else { return .failed("this model has nothing to show") }; return .model(b)
        case .texture: guard let r = Resource(i.load()) else { return .failed("this file couldn't be read") }; let t = Models.textures(r).values.sorted { $0.name < $1.name }; return t.isEmpty ? .failed("no textures inside") : .textures(t)
        case .effect: guard let b = FxBook(i.load()), !b.effects.isEmpty else { return .failed("MacIV can't show this older kind of effect file yet") }; return .effects(b, a.effects)
        case .animation: guard let r = Resource(i.load()) else { return .failed("this file couldn't be read") }; let c = r.dictionary.map { AnimClip(r, $0.1) }.sorted { $0.name < $1.name }; return c.isEmpty ? .failed("no animations inside") : .clips(c)
        case .audio:
            let d = i.load(); if let b = SoundBank(d) { return .bank(b) }
            guard let e = i.entry, let s = SoundTrack(e, name: i.name) else { return .failed("this sound couldn't be read") }
            return s.usable ? .stream(Sound(rate: s.rate, left: Array(s.left.prefix(s.frames)), right: Array(s.right.prefix(s.frames)))) : .failed("this track is in a format MacIV can't play yet")
        case .cutscene: if let c = a.lib.cutscenes.first(where: { $0.name == i.stem && $0.episode == i.episode }) { return .scene(c) }; return .text(readable(i.load()))
        case .text:
            if i.ext == "gxt", let g = WordFile(i.load()) { return .words(g) }
            let d = i.load(), s = String(data: d.prefix(600_000), encoding: .isoLatin1) ?? ""; return d.count <= 600_000 && !d.contains(0) ? .data(s) : .text(s)
        case .collision:
            guard let r = Resource(i.load()), let c = Collision(r, dictionary: i.ext == "wbd") else { return .failed("this file couldn't be read") }; let w = a.world(i.episode); return .model(c.bundle(Collision.materials(a.lib.root)) { w.name($0) ?? w.objectName($0) })
        case .script:
            guard let s = Script(i.load(), a.lib.key) else { return .failed("this script couldn't be read") }; let w = a.world(i.episode), l = a.lib, e = i.episode
            return .script(ScriptText.read(s, model: { w.objectName($0) ?? l.modelName($0, e) }, words: { l.words($0, e) }).text)
        case .other: return .hex(hex(i.load().prefix(4096))) }
    }
    nonisolated static func hex(_ d: Data) -> String { let b = [UInt8](d); return stride(from: 0, to: b.count, by: 16).map { o in let r = b[o..<min(o + 16, b.count)]
        return String(format: "%06x  ", o) + r.map { String(format: "%02x", $0) }.joined(separator: " ").padding(toLength: 49, withPad: " ", startingAt: 0) + String(r.map { $0 > 31 && $0 < 127 ? Character(UnicodeScalar($0)) : "." }) }.joined(separator: "\n") }
}

struct TextPreview: NSViewRepresentable { let text: String; var edited: Binding<String>?
    final class Watch: NSObject, NSTextViewDelegate { var edited: Binding<String>?; func textDidChange(_ n: Notification) { if let t = n.object as? NSTextView { edited?.wrappedValue = t.string } } }
    func makeCoordinator() -> Watch { Watch() }
    func makeNSView(context: Context) -> NSScrollView { let s = NSTextView.scrollableTextView(), t = s.documentView as! NSTextView; t.isRichText = false; t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false; t.isAutomaticTextReplacementEnabled = false; t.isAutomaticSpellingCorrectionEnabled = false; t.isAutomaticLinkDetectionEnabled = false; t.allowsUndo = true; t.insertionPointColor = .white; t.delegate = context.coordinator; t.string = text; t.usesFindBar = true; t.font = .monospacedSystemFont(ofSize: 12, weight: .regular); t.textColor = .white; t.backgroundColor = NSColor(Metro.panel); t.textContainerInset = .init(width: 10, height: 10); s.drawsBackground = false; return s }
    func updateNSView(_ s: NSScrollView, context: Context) { let t = s.documentView as! NSTextView; context.coordinator.edited = edited; t.isEditable = edited != nil; if edited == nil, t.string != text { t.string = text } } }

struct ModelPreview: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem, bundle: ModelBundle
    @StateObject private var stage = ModelStage(); @State private var pick = Set<Int>(); @State private var coming: URL?; @State private var painting = false
    private var tris: Int { bundle.parts.filter { pick.contains($0.id) }.reduce(0) { $0 + $1.meshes.reduce(0) { $0 + $1.indices.count / 3 } } }
    /// The piece an imported shape takes the place of.
    private var target: ModelBundle.Part? { bundle.parts.first { pick.contains($0.id) } ?? bundle.parts.first }
    var body: some View { if let u = coming, let t = target { ModelImport(item: item, old: bundle, part: t, url: u) { coming = nil } } else if painting { PaintView(item: item, bundle: bundle, pick: pick) { painting = false } } else { viewer } }
    private var viewer: some View {
        VStack(alignment: .leading, spacing: 10) {
            SceneView(source: stage, clear: (0.2, 0.22, 0.25))
            HStack { Text("\(tris.formatted()) triangles").foregroundStyle(Metro.dim); if let s = bundle.skeleton { Text("\(s.bones.count) bones").foregroundStyle(Metro.dim) }; Text("drag to turn, scroll to zoom").foregroundStyle(Metro.dim); Spacer()
                if model.editing, Rewriter.isResource(item.load().prefix(16)), item.kind == .model { Flat(title: pick.count > 1 ? "pick one piece to import" : "import model", icon: "cube.transparent", color: Metro.orange) { coming = model.pick("Choose a 3D model: obj, usdz, usd, stl, ply or abc", Shape.kinds.compactMap { UTType(filenameExtension: $0) }).first }.disabled(model.busy || pick.count > 1) }
                if item.kind == .model { Flat(title: "paint", icon: "paintbrush.pointed", color: Metro.magenta) { painting = true } }
                Flat(title: "export obj", icon: "cube", color: Metro.cyan) { let b = bundle, p = pick, n = item.stem, lib = model.lib!; model.export { try Exporter.obj(b, parts: p, name: n, to: $0, lib); return "saved \(n).obj with its textures" } } }.font(.plain(12))
            if bundle.parts.count > 1 { ScrollView { Flow { ForEach(bundle.parts) { p in Button { toggle(p.id) } label: { Text(p.name).font(.plain(12)).padding(.horizontal, 8).padding(.vertical, 5).background(pick.contains(p.id) ? Metro.accent : Metro.faint) }.buttonStyle(Press()) } } }.frame(maxHeight: 110) }
        }.onAppear {
            // A character file holds every outfit; start with the first piece of each.
            if bundle.isCharacter { pick = Set(Dictionary(grouping: bundle.parts) { String($0.name.prefix(4)) }.compactMap { $0.value.first?.id }) } else { pick = Set(bundle.parts.prefix(1).map(\.id)) }
        }.task(id: pick) { let a = model.assets!, b = bundle, p = pick; let g = await Task.detached { a.build(b, parts: p) }.value; if !Task.isCancelled { stage.show(g) } }
    }
    private func toggle(_ i: Int) {
        guard bundle.isCharacter else { pick = [i]; return }
        if pick.contains(i) { pick.remove(i); return }
        let s = bundle.parts.first { $0.id == i }!.name.prefix(4); pick.subtract(bundle.parts.filter { $0.name.hasPrefix(s) }.map(\.id)); pick.insert(i)
    }
}

struct TextureGrid: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem, list: [TextureData]; @State private var big: Int?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("\(list.count) textures").font(.plain(12)).foregroundStyle(Metro.dim); Spacer(); if model.editing, item.ext == "wtd" { if let b = big { if list.count > 1 { Flat(title: "remove", icon: "trash", color: Metro.faint) { model.dropTexture(item, list[b]) }.disabled(model.busy) } } else { Flat(title: "add pictures", icon: "plus", color: Metro.orange) { model.addTextures(item) }.disabled(model.busy) } }; if model.editing, let b = big { Flat(title: "replace picture", icon: "paintbrush", color: Metro.orange) { model.repaint(item, list[b]) }.disabled(model.busy) }; if big != nil { Flat(title: "all textures", icon: "square.grid.2x2", color: Metro.faint) { big = nil } }
                Flat(title: big == nil ? "export all as png" : "export png", icon: "photo", color: Metro.magenta) { let l = big.map { [list[$0]] } ?? list, lib = model.lib!; model.export { "saved \(try Exporter.textures(l, to: $0, lib)) png" } } }
            if let b = big { let t = list[b]; VStack(spacing: 8) { Thumb(t: t, size: 2048).frame(maxWidth: .infinity, maxHeight: .infinity); Text("\(t.name)   \(t.width) × \(t.height)   \(t.formatName)   \(t.levels) levels").font(.plain(12)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity) } }
            else { ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], spacing: 8) { ForEach(list.indices, id: \.self) { i in Button { big = i } label: { VStack(alignment: .leading, spacing: 4) { Thumb(t: list[i], size: 256).frame(height: 130).frame(maxWidth: .infinity).clipped(); Text(list[i].name).font(.plain(11)).lineLimit(1).truncationMode(.middle); Text("\(list[i].width) × \(list[i].height)").font(.plain(10)).foregroundStyle(Metro.dim) }.padding(6).background(Metro.faint) }.buttonStyle(Press()) } } } }
        }
    }
}
struct Thumb: View { let t: TextureData; let size: Int; @State private var image: CGImage?
    var body: some View { ZStack { Metro.panel; if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() } }.task(id: t.name) { let t = t, s = size; image = await Task.detached { t.image(near: s) }.value } } }

struct ClipPreview: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem, clips: [AnimClip]; @StateObject private var stage = ModelStage(); @State private var at = 0; @State private var search = ""
    private var bodyClip: Bool { clips[at].keys.contains { $0.track == Track.rotation && $0.id != 0 } }
    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 10) {
                SceneView(source: stage, clear: (0.2, 0.22, 0.25))
                HStack { Round(icon: stage.playing ? "pause.fill" : "play.fill", help: "play or pause") { stage.playing.toggle() }; Scrub(value: Double(stage.shown), total: Double(max(1, clips[at].frames - 1))) { stage.playing = false; stage.seek(Float($0)) } }
                Text("\(clips[at].frames) frames, \(String(format: "%.2f", clips[at].duration)) s" + (bodyClip ? ", shown on the player" : ", moves something other than a body, so nothing shows on the player")).font(.plain(12)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity, alignment: .leading)
                if bodyClip { HStack { Flat(title: "export movement", icon: "figure.walk.motion", color: Metro.cyan) { let c = clips[at], a = model.assets!, e = item.episode, lib = model.lib!; model.export { try Exporter.check($0, lib); guard let s = a.model("player", e).skeleton else { throw ViewerError("The player's body couldn't be read.") }; let n = Exporter.safe(c.name); try Motion(c, s).bvh.write(to: $0.appendingPathComponent(n + ".bvh"), atomically: true, encoding: .utf8); return "saved \(n).bvh" } }
                    if model.editing { MoveMenu(title: "replace movement") { model.move(item, clips[at], $0, new: nil) }; MoveMenu(title: "add movement") { u in model.move(item, clips[at], u, new: u.deletingPathExtension().lastPathComponent) } }; Spacer() }.disabled(model.busy) }
            }
            VStack { Search(hint: "animation", text: $search); ScrollView { LazyVStack(spacing: 0) { ForEach(clips.indices.filter { search.isEmpty || clips[$0].name.lowercased().contains(search.lowercased()) }, id: \.self) { i in Row(title: clips[i].name, detail: String(format: "%.2f s", clips[i].duration), on: at == i) { at = i; stage.play(clips[i]) } } } } }.frame(width: 200)
        }.task { let a = model.assets!, e = item.episode; let g = await Task.detached { a.model("player", e) }.value; stage.show(g); stage.play(clips[at]) }
    }
}

/// Plays one sound from a preview.
@MainActor final class Listener: ObservableObject { private let out = AudioOut(); @Published var on: Int?; @Published var time = 0.0; private var timer: Timer?, length = 0.0
    func play(_ s: Sound, id: Int, from t: Double = 0) { out.load(s); out.seek(t); out.set(playing: true); on = id; length = s.duration; time = t; timer?.invalidate()
        timer = .scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { guard let self else { return }; self.time = max(0, self.out.time); if self.time >= self.length { self.stop() } } } }
    func stop() { out.set(playing: false); timer?.invalidate(); timer = nil; on = nil } }

struct StreamPreview: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem, sound: Sound; @StateObject private var ear = Listener(); @State private var bars: [Float] = []; @State private var at = 0.0
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Canvas { c, z in for (i, b) in bars.enumerated() { let w = z.width / CGFloat(bars.count), h = max(2, CGFloat(b) * z.height); c.fill(Path(CGRect(x: CGFloat(i) * w, y: (z.height - h) / 2, width: max(1, w - 1), height: h)), with: .color(Double(i) / Double(bars.count) < (ear.on == nil ? at : ear.time) / sound.duration ? .white : Metro.emerald)) } }.frame(height: 170)
            HStack { Round(icon: ear.on == nil ? "play.fill" : "pause.fill", size: 42, help: "play or pause") { if ear.on == nil { ear.play(sound, id: 0, from: at >= sound.duration - 0.1 ? 0 : at) } else { at = ear.time; ear.stop() } }
                Text((ear.on == nil ? at : ear.time).clock).monospacedDigit(); Scrub(value: ear.on == nil ? at : ear.time, total: sound.duration) { at = $0; if ear.on != nil { ear.play(sound, id: 0, from: $0) } }; Text(sound.duration.clock).monospacedDigit() }
            HStack { Text("\(Int(sound.rate)) Hz stereo").foregroundStyle(Metro.dim).font(.plain(12)); Spacer(); if model.editing { Flat(title: "replace sound", icon: "arrow.left.arrow.right", color: Metro.orange) { model.replaceSound(item, nil) }.disabled(model.busy) }; Flat(title: "export wav", icon: "waveform", color: Metro.emerald) { let s = sound, n = Exporter.safe(item.stem), lib = model.lib!; model.export { try Exporter.check($0, lib); try s.wav.write(to: $0.appendingPathComponent(n + ".wav")); return "saved \(n).wav" } } }
        }.task { let s = sound; bars = await Task.detached { let n = 180, k = max(1, s.left.count / n); return (0..<n).map { i in stride(from: i * k, to: min((i + 1) * k, s.left.count), by: max(1, k / 400)).reduce(Float(0)) { max($0, abs(s.left[$1])) } } }.value }.onDisappear { ear.stop() }
    }
}
struct BankPreview: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem, bank: SoundBank; @StateObject private var ear = Listener(); @State private var pick: Int?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text("\(bank.entries.count) sounds").font(.plain(12)).foregroundStyle(Metro.dim); Spacer()
                if model.editing { Flat(title: pick == nil ? "click a sound to replace it" : "replace this sound", icon: "arrow.left.arrow.right", color: Metro.orange) { if let p = bank.entries.first(where: { $0.id == pick }) { model.replaceSound(item, p) } }.disabled(model.busy || pick == nil) }
                Flat(title: "export all as wav", icon: "waveform", color: Metro.emerald) { let b = bank, n = Exporter.safe(item.stem), lib = model.lib!; model.export { d in try Exporter.check(d, lib); for e in b.entries { try b.decode(e).sound.wav.write(to: d.appendingPathComponent(String(format: "%@_%08x.wav", n, e.hash))) }; return "saved \(b.entries.count) wav files" } } }
            ScrollView { LazyVStack(spacing: 0) { ForEach(bank.entries) { e in Row(title: model.shelf?.names.words[e.hash].map(Shelf.plain) ?? String(format: "%08x", e.hash), detail: String(format: "%.2f s   %d Hz", e.duration, Int(e.rate)), icon: ear.on == e.id ? "stop.fill" : "play.fill", color: Metro.emerald, on: ear.on == e.id || model.editing && pick == e.id) { pick = e.id; if ear.on == e.id { ear.stop() } else { ear.play(bank.decode(e).sound, id: e.id) } } } } }
        }.onAppear { model.readShelf() }.onDisappear { ear.stop() }
    }
}

/// A mission script as text, with a way to save it.
struct ScriptPreview: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem, text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextPreview(text: text)
            HStack { Text("Worked out from the compiled script, to read, not to change. ⌘F searches.").font(.plain(12)).foregroundStyle(Metro.dim); Spacer()
                Flat(title: "export text", icon: "doc.text", color: Metro.cyan) { let t = text, n = Exporter.safe(item.stem), lib = model.lib!; model.export { try Exporter.check($0, lib); try t.write(to: $0.appendingPathComponent(n + ".txt"), atomically: true, encoding: .utf8); return "saved \(n).txt" } } }
        }
    }
}
