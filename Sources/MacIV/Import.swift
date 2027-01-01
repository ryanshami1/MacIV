import SwiftUI
import UniformTypeIdentifiers
import simd

extension AppModel {
    private static let sounds = SoundMaker.kinds.compactMap { UTType(filenameExtension: $0) }
    /// Puts one of the player's own sounds in place of one of the game's.
    func replaceSound(_ i: GameItem, _ e: SoundBank.Entry?) {
        guard let u = pick("Choose a sound: wav, mp3, m4a, aiff or flac", Self.sounds).first else { return }; let n = u.lastPathComponent
        change("putting \(n) in") { shop in
            let d = i.load(); let new: Data
            if let e { new = try SoundMaker.replace(d, e.id, with: SoundMaker.read(u, rate: e.rate)) } else { guard let f = i.entry, let k = SoundTrack.info(f) else { throw ViewerError("This sound couldn't be read.") }; new = try SoundMaker.replace(track: d, name: i.name, with: SoundMaker.read(u, rate: k.rate)) }
            try shop.apply("\(n) in \(i.name)", [i.write(new)] + (e == nil ? [] : SoundMaker.room(shop.lib, for: i.name, was: d, now: new))); return "\(n) is in \(i.name) now" }
    }
    func addTextures(_ i: GameItem) {
        let u = pick("Choose pictures to add. Each becomes a texture with the name of its file.", [.image], many: true); guard !u.isEmpty else { return }
        change("adding textures") { try $0.apply("added \(u.count) texture\(u.count == 1 ? "" : "s") to \(i.file)", [i.write(try TextureShelf.changed(i.load(), add: u.map(TextureShelf.read)))]); return "added \(u.count) texture\(u.count == 1 ? "" : "s")" }
    }
    func dropTexture(_ i: GameItem, _ t: TextureData) { guard Self.ask("Remove \(t.name)?", "It comes out of \(i.file). You can undo this on the Mods page.", "Remove") else { return }; change("removing \(t.name)") { try $0.apply("removed texture \(t.name)", [i.write(try TextureShelf.changed(i.load(), add: [], without: [t.name]))]); return "removed \(t.name)" } }
    /// Puts a movement in place of an animation, or next to it when it gets a name.
    func move(_ i: GameItem, _ c: AnimClip, _ u: URL, new: String?) {
        let a = assets!, x = index; change("reading \(u.lastPathComponent)") { shop in
            let d = i.load(); guard let s = a.model("player", i.episode).skeleton else { throw ViewerError("The player's body couldn't be read.") }; guard let r = Resource(d), let at = r.dictionary.first(where: { AnimClip(r, $0.1).name == c.name })?.1 else { throw ViewerError("This animation couldn't be read.") }
            let title = new == nil ? "\(u.deletingPathExtension().lastPathComponent) in place of \(c.name)" : "added \(new!) to \(i.file)"
            try shop.apply(title, [i.write(try AnimMaker.put(d, clip: at, Motion(bvh: u), s, name: new, like: x.items.first { $0.file == "gestures@car.wad" }?.load()))]); return title }
    }
}

extension AppModel {
    /// Saves what the chosen person does, for the animations on the files page.
    func keepMovement(_ s: SandboxStage) {
        guard let m = s.movement() else { say("Only the game's own people can be saved, not models from elsewhere."); return }; let n = s.film?.title ?? "my pose"
        do { let u = try m.save(n); say("Saved as “\(u.deletingPathExtension().lastPathComponent)”. Pick an animation on the files page to put it in the game.") } catch { say(error.localizedDescription) }
    }
}

/// Where a movement comes from: a file, or one saved in MacIV.
struct MoveMenu: View {
    @EnvironmentObject var model: AppModel
    let title: String, use: (URL) -> Void
    var body: some View {
        Menu { Button("choose a bvh file…") { if let u = model.pick("Choose a movement in the BVH format", [UTType(filenameExtension: "bvh") ?? .data]).first { use(u) } }
            let mine = Motion.saved(); if !mine.isEmpty { Divider(); ForEach(mine, id: \.self) { u in Button(u.deletingPathExtension().lastPathComponent) { use(u) } } } }
        label: { HStack(spacing: 8) { Image(systemName: "arrow.left.arrow.right"); Text(title) }.font(.plain(13)).padding(.horizontal, 14).frame(height: 32).foregroundStyle(.white).background(Metro.orange) }.menuStyle(.button).buttonStyle(.plain).fixedSize()
    }
}

/// Shows an imported model before it goes into the game.
struct ModelImport: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem, old: ModelBundle, part: ModelBundle.Part, url: URL, close: () -> Void
    @StateObject private var stage = ModelStage(); @State private var zUp = false; @State private var fit: Bool?; @State private var ready: Ready?; @State private var wrong: String?; @State private var working = true
    struct Ready: @unchecked Sendable { let data: Data, notes: [String], triangles: Int, model: GPUModel, odd: Bool }
    private struct Options: Hashable { let z: Bool, f: Bool? }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(url.lastPathComponent) in place of \(part.name)").font(.light(20)).lineLimit(1).truncationMode(.middle)
            ZStack { SceneView(source: stage, clear: (0.2, 0.22, 0.25)); if let wrong { Text(wrong).font(.light(18)).padding(20).background(Metro.panel) } else if working { Loading(text: "") } }
            HStack(spacing: 14) { Toggle("Z is up in this file", isOn: $zUp); Toggle("make it as big as the old one", isOn: Binding { fit ?? ready?.odd ?? false } set: { fit = $0 }); Spacer(); if let r = ready { Text("\(r.triangles.formatted()) triangles, was \(part.meshes.reduce(0) { $0 + $1.indices.count / 3 }.formatted())").foregroundStyle(Metro.dim) } }.font(.plain(13)).toggleStyle(.checkbox)
            if let n = ready?.notes, !n.isEmpty { Text(n.prefix(6).joined(separator: ", ")).font(.plain(12)).foregroundStyle(Metro.dim).lineLimit(2) }
            Text("Pieces keep the old material when their material has the name of the old texture, the way MacIV exports them. Others bring their own picture. What the game bumps into stays as it was.").font(.plain(12)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            HStack { Flat(title: "put it in the game", icon: "checkmark") { if let r = ready { model.write("\(url.lastPathComponent) in \(item.file)", [item.write(r.data)]) } }.disabled(ready == nil || model.busy).opacity(ready == nil ? 0.4 : 1); Flat(title: "cancel", color: Metro.faint, action: close) }
        }.task(id: Options(z: zUp, f: fit)) {
            let i = item, p = part, u = url, z = zUp, f = fit, a = model.assets!, x = model.index, o = old; working = true; wrong = nil
            let r = await Task.detached(priority: .userInitiated) { Result { try Self.make(i, p, o, u, z, f, a, x) } }.value; guard !Task.isCancelled else { return }; working = false
            switch r { case .success(let r): ready = r; stage.show(r.model); case .failure(let e): ready = nil; wrong = e.localizedDescription }
        }
    }
    nonisolated static func make(_ i: GameItem, _ p: ModelBundle.Part, _ old: ModelBundle, _ u: URL, _ z: Bool, _ fit: Bool?, _ a: Assets, _ x: GameIndex) throws -> Ready {
        var s = try Shape.read(u, zUp: z); let (lo, hi) = s.bounds; var a0 = SIMD3<Float>(repeating: .infinity), b0 = -a0
        for m in p.meshes { let t = m.skinned ? nil : old.skeleton?.rest(m.bone); for v in m.vertices { let q = (t ?? matrix_identity_float4x4) * SIMD4<Float>(v.px, v.py, v.pz, 1); a0 = min(a0, .init(q.x, q.y, q.z)); b0 = max(b0, .init(q.x, q.y, q.z)) } }
        let k = simd_length(b0 - a0) / max(1e-6, simd_length(hi - lo)), odd = k > 4 || k < 0.25; if fit ?? odd { let c = (lo + hi) / 2, d = (a0 + b0) / 2; s.change { ($0 - c) * k + d } }
        let like = x.items.first { $0.ext == "wtd" && $0.archive.hasSuffix("weapons.img") }?.load(), r = try ModelMaker.replace(i.load(), at: p.at, with: s, like: like) { old.texture($0, p.own) != nil }
        guard let b = a.bundle(i, data: r.data), let q = b.parts.first(where: { $0.at == p.at }) ?? b.parts.first(where: { $0.name == p.name }) else { throw ViewerError("The new model couldn't be read again.") }
        return Ready(data: r.data, notes: r.notes, triangles: q.meshes.reduce(0) { $0 + $1.indices.count / 3 }, model: a.build(b, parts: [q.id]), odd: odd)
    }
}
