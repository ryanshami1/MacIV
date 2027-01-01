import Foundation
import Metal
import simd

/// A model file taken apart into pieces, with its textures, for previewing and exporting.
struct ModelBundle: @unchecked Sendable {
    struct Part: Identifiable { let id: Int; let name: String; let meshes: [Mesh]; let own: [UInt32: TextureData]; var at = 0 }
    var parts: [Part] = [], skeleton: Skeleton?, isCharacter = false
    /// Extra pieces hung on bones (wheels).
    var hung: [(meshes: [Mesh], bones: [Int])] = []
    let texture: (String, [UInt32: TextureData]) -> TextureData?
    /// The file a picture came from, or nil if it is the model's own.
    var origin: (TextureData) -> FileEntry? = { _ in nil }
    var homeNames = Set<String>()
    var triangles: Int { parts.reduce(0) { $0 + $1.meshes.reduce(0) { $0 + $1.indices.count / 3 } } }
}

extension Assets {
    private func dict(_ f: FileEntry?) -> [UInt32: TextureData] { f.flatMap { Resource($0.load()) }.map { Models.textures($0) } ?? [:] }

    /// `data` stands in for the file's own contents, to look at a change before it's saved.
    func bundle(_ it: GameItem, data: Data? = nil) -> ModelBundle? {
        guard let r = Resource(data ?? it.load()) else { return nil }
        let home = it.archive == GameIndex.loose ? [:] : lib.archive(it.archive), stem = it.stem, e = it.episode, l = it.archive.lowercased()
        let vehicle = it.ext == "wft" && l.contains("vehicles"), map = l.contains("/maps/") || l.contains("cdimages/") && !vehicle && !l.contains("ped")
        final class Opened: @unchecked Sendable { var d: [Int: [UInt32: TextureData]] = [:], from: [(FileEntry, [UInt32: TextureData])] = []; let l = NSLock() }
        let opened = Opened()
        func dict(_ f: FileEntry?) -> [UInt32: TextureData] { let d = self.dict(f); if let f, !d.isEmpty { opened.from.append((f, d)) }; return d }
        // Where textures may live, nearest first; each place is opened only when needed.
        var places: [() -> [UInt32: TextureData]] = [{ dict(home[stem + ".wtd"]) }]
        if vehicle { var c = stem, n = 0; while let p = lib.txdParent(c), n < 6 { places.append { dict(self.lib.find(p + ".wtd", e)) }; c = p; n += 1 }
            for s in ["vehshare", "vehshare_truck"] { places.append { dict(self.lib.find(s + ".wtd", e)) } } }
        if map { places.append {
            let w = self.world(e); var all: [UInt32: TextureData] = [:], t = w.object(stem)?.txd, n = 0
            while let c = t, n < 8 { all.merge(dict(w.files[c + ".wtd"])) { a, _ in a }; t = w.parent(c); n += 1 }; return all } }
        let look: (String, [UInt32: TextureData]) -> TextureData? = { name, own in
            if name.isEmpty { return nil }; let h = joaat(name); if let t = own[h] { return t }
            opened.l.lock(); defer { opened.l.unlock() }
            for (i, p) in places.enumerated() { let d = opened.d[i] ?? p(); opened.d[i] = d; if let t = d[h] { return t } }
            return dict(home[name + ".wtd"]).first?.value          // the player's textures are one per file
        }
        var b = ModelBundle(texture: look); b.origin = { t in opened.l.lock(); defer { opened.l.unlock() }; return opened.from.first { $0.1.values.contains { $0.at == t.at && $0.name == t.name && $0.data == t.data } }?.0 }
        if vehicle { b.homeNames = Set(self.dict(home[stem + ".wtd"]).values.map(\.name)) }
        if it.ext == "wdd" {
            var names: [UInt32: String] = [:]
            for s in Self.slots { for n in 0..<40 { for k in ["u", "r", "m"] { let x = String(format: "%@_%03d_%@", s, n, k); names[joaat(x)] = x } } }
            let d = r.dictionary; b.isCharacter = d.contains { names[$0.0] != nil }
            if !b.isCharacter { for k in world(e).files.keys where k.hasSuffix(".wdr") || k.hasSuffix(".wdd") { let n = String(k.dropLast(4)); names[joaat(n)] = n } }
            for (h, o) in d { let n = names[h] ?? world(e).name(h) ?? String(format: "%08x", h); b.parts.append(.init(id: b.parts.count, name: n, meshes: Models.meshes(r, o), own: Models.embedded(r, o), at: o)) }
            b.parts.sort { $0.name < $1.name }
            if let w = home[stem + ".wft"] ?? lib.find("player.wft", e), b.isCharacter, let s = Resource(w.load()), let q = s.ptr(0xB4) { b.skeleton = Models.skeleton(s, q) }
        } else {
            let at = it.ext == "wft" ? r.ptr(0xB4) ?? 0 : 0
            b.skeleton = Models.skeleton(r, at); b.parts = [.init(id: 0, name: stem, meshes: Models.meshes(r, at), own: Models.embedded(r, at), at: at)]
            if it.ext == "wft", let kids = r.ptr(0xD4), let sk = b.skeleton {
                let mats = Models.materials(r, at); var wheel: [Mesh] = [], bones: [Int] = []
                for i in 0..<Int(r.v.u8(0x1F3)) {
                    guard let k = r.ptr(kids + 4 * i) else { continue }; let n = r.v.short(k + 14)
                    guard n < sk.bones.count, sk.bones[n].name.lowercased().hasPrefix("wheel") else { continue }
                    bones.append(n); if wheel.isEmpty, let q = r.ptr(k + 0x90) { wheel = Models.meshes(r, q, inherit: mats) }
                }
                if !wheel.isEmpty { b.hung = [(wheel, bones)] }
            }
        }
        return b
    }

    /// GPU version of chosen parts of a bundle (all when nil).
    func build(_ b: ModelBundle, parts: Set<Int>? = nil, car colour: SIMD3<Float> = [0.75, 0.12, 0.1]) -> GPUModel {
        let g = GPUModel(); g.skeleton = b.skeleton; var lo = SIMD3<Float>(repeating: 1e9), hi = -lo
        let car = !b.hung.isEmpty ? [colour, colour] : []
        for p in b.parts where parts?.contains(p.id) ?? true {
            var up: [String: MTLTexture] = [:]
            for m in p.meshes {
                let t = m.skinned ? nil : b.skeleton.flatMap { m.bone < $0.bind.count ? $0.bind[m.bone] : nil }
                for v in m.vertices { var q = SIMD4<Float>(v.px, v.py, v.pz, 1); if let t { q = t * q }; let x = SIMD3(q.x, q.y, q.z); lo = min(lo, x); hi = max(hi, x) }
                if let x = gpu.mesh(m, lookup: { n in if let t = up[n] { return t }; let t = Telly.shared.screen(n, on: p.name) ?? b.texture(n, p.own).flatMap { self.gpu.texture($0) }; up[n] = t; return t }, paint: car) { g.meshes.append(x) }
            }
        }
        for h in b.hung { g.wheelBones = h.bones; g.wheel = h.meshes.compactMap { gpu.mesh($0, lookup: { b.texture($0, [:]).flatMap { self.gpu.texture($0) } }, paint: car) } }
        if hi.x >= lo.x { g.center = (lo + hi) / 2; g.radius = max(0.02, simd_length(hi - lo) / 2) }
        return g
    }
}
extension World { func name(_ h: UInt32) -> String? { objectName(h) } }
