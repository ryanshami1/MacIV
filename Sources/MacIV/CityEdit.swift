import Foundation
import SwiftUI
import simd

/// Changes to the city itself: what stands in it moved or taken away, and more put in.
struct CityEdit: Codable, Equatable {
    struct Moved: Codable, Equatable { var object: String, at: [Float], turn: [Float], gone = false }
    struct New: Codable, Equatable, Identifiable { var id = UUID(), object: String, at: [Float], turn: [Float] }
    /// An object of the player's own: its model is kept in the editor's folder.
    struct Made: Codable, Equatable { var name: String, low: [Float], high: [Float], reach: Float }
    /// By the file a thing is listed in and its number there.
    var moved: [String: Moved] = [:], added: [New] = [], made: [Made] = []
    var count: Int { moved.count + added.count }
    static let title = "My city"
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/City")
    static func file(_ e: Episode) -> URL { folder.appendingPathComponent("changes" + (e == .iv ? "" : " " + e.title) + ".json") }
    static func load(_ e: Episode) -> CityEdit { (try? Data(contentsOf: file(e))).flatMap { try? JSONDecoder().decode(CityEdit.self, from: $0) } ?? CityEdit() }
    func save(_ e: Episode) throws { try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true); try JSONEncoder().encode(self).write(to: Self.file(e), options: .atomic) }
    static func turn(_ t: [Float]) -> simd_quatf { t.count == 4 ? simd_normalize(simd_quatf(ix: t[0], iy: t[1], iz: t[2], r: t[3])) : simd_quatf(angle: 0, axis: [0, 0, 1]) }
    static func list(_ q: simd_quatf) -> [Float] { [q.imag.x, q.imag.y, q.imag.z, q.real] }
    static func list(_ p: SIMD3<Float>) -> [Float] { [p.x, p.y, p.z] }
}

/// Something in the city that was picked: one the game put there, or an added one.
struct Brick: Equatable { enum Which: Equatable { case game(Int), added(UUID) }
    let which: Which, name: String; var at: SIMD3<Float>, turn: simd_quatf
    static func == (a: Brick, b: Brick) -> Bool { a.which == b.which && a.at == b.at && a.turn.vector == b.turn.vector } }

@MainActor extension SandboxStage {
    private var world: World { assets.world(episode) }
    /// Starts or ends changing the city. The changes stay visible only while it's on.
    func editCity(_ on: Bool) {
        guard on != (city != nil) else { return }; brick = nil; brush = nil; chosen = nil; cityPast = []
        if on { if film != nil { closeFilm() }; closeQuest(); walking = false; var e = CityEdit.load(episode); e.made.removeAll { !FileManager.default.fileExists(atPath: CityEdit.folder.appendingPathComponent($0.name + ".wdr").path) }; city = e } else { city = nil }
        showCity()
    }
    /// Draws the city again as the changes have it.
    func showCity() { world.show(city); reloadCity() }
    private func changeCity(_ go: (inout CityEdit) -> Void) {
        guard var e = city else { return }; cityPast.append(e); if cityPast.count > 200 { cityPast.removeFirst() }; go(&e); city = e; keepCity(); showCity()
    }
    func keepCity() { guard savesCity, let c = city else { return }; do { try c.save(episode) } catch { say("your city couldn't be saved: \(error.localizedDescription)") } }
    func undoCity() { guard let l = cityPast.popLast() else { say("nothing to undo"); return }; city = l; brick = nil; keepCity(); showCity() }
    func clearCity() { brick = nil; changeCity { $0.moved = [:]; $0.added = [] } }

    /// The nearest thing under a point on screen, and where the line meets it.
    func brick(under x: Float, _ y: Float) -> (Brick, Float)? {
        let d = ray(x, y), eye = camera.eye, w = world; var best: (World.Item, Float)?
        for i in w.around([eye], radius: Self.radius, far: 600, removing: []) where !i.indoors {
            guard let n = i.source, !i.object.name.hasPrefix("lod") else { continue }; _ = n; let g = assets.mapModel(i.object, episode), c = i.transform * SIMD4<Float>(g.center, 1), o = SIMD3(c.x, c.y, c.z) - eye, a = simd_dot(o, d)
            guard !g.meshes.isEmpty, a > -g.radius, a - g.radius < best?.1 ?? 400, simd_length(o - d * a) < g.radius else { continue }
            // The same line, seen from the model.
            let back = i.transform.inverse, p4 = back * SIMD4<Float>(eye, 1), d4 = back * SIMD4<Float>(d, 0), p = SIMD3(p4.x, p4.y, p4.z), q = SIMD3(d4.x, d4.y, d4.z)
            for m in g.meshes { let v = m.vb.contents().assumingMemoryBound(to: Vertex.self), x = m.ib.contents().assumingMemoryBound(to: UInt16.self); func at(_ k: Int) -> SIMD3<Float> { let u = v[Int(x[k])]; return .init(u.px, u.py, u.pz) }
                for t in stride(from: 0, to: m.count - 2, by: 3) { let a = at(t), e1 = at(t + 1) - a, e2 = at(t + 2) - a, h = simd_cross(q, e2), det = simd_dot(e1, h); if abs(det) < 1e-9 { continue }; let s = p - a, u = simd_dot(s, h) / det; if u < 0 || u > 1 { continue }; let r = simd_cross(s, e1), v = simd_dot(q, r) / det; if v < 0 || u + v > 1 { continue }
                    let z = simd_dot(e2, r) / det; if z > 0.01, z < best?.1 ?? .infinity { best = (i, z) } } }
        }
        guard let (i, z) = best, let n = i.source else { return nil }; let c = i.transform.columns.3, at = SIMD3(c.x, c.y, c.z), t = simd_normalize(simd_quatf(i.transform))
        return (Brick(which: n >= 0 ? .game(n) : .added(city!.added[-1 - n].id), name: i.object.name, at: at, turn: t), z)
    }
    func brickClick(_ x: Float, _ y: Float) {
        if let b = brush { guard let p = surface(x, y) else { say("point at the ground, a roof or the water"); return }; place(b.model, on: p); return }
        brick = brick(under: x, y)?.0; if let b = brick { say(b.name.replacingOccurrences(of: "_", with: " ")) }
    }
    func place(_ name: String, on p: SIMD3<Float>) {
        guard let o = world.object(name) else { say("the game has no \(name)"); return }; let g = assets.mapModel(o, episode), foot = Self.foot(g, .object), q = simd_quatf(angle: camera.yaw, axis: [0, 0, 1]), n = CityEdit.New(object: name, at: CityEdit.list(p + [0, 0, -foot]), turn: CityEdit.list(q))
        changeCity { $0.added.append(n) }; brick = Brick(which: .added(n.id), name: name, at: p + [0, 0, -foot], turn: q)
    }
    func brickGrab(_ x: Float, _ y: Float) -> Bool {
        guard brush == nil, let (b, z) = brick(under: x, y) else { return false }; if brick?.which != b.which { return false }          // only what was clicked before, so that looking around stays easy
        let p = camera.eye + ray(x, y) * z; held = (b.at - p, p.z); return true
    }
    func brickCarry(_ x: Float, _ y: Float) {
        guard let (off, z) = held, var b = brick else { return }; let d = ray(x, y); guard abs(d.z) > 0.02 else { return }; let t = (z - camera.eye.z) / d.z; guard t > 0, t < 400 else { return }
        b.at = camera.eye + d * t + off; brick = b
    }
    func brickLetGo() { guard held != nil else { return }; held = nil; settleBrick() }
    private func settleBrick() {
        guard let b = brick else { return }; let at = CityEdit.list(b.at), t = CityEdit.list(b.turn)
        switch b.which {
        case .added(let id): if city?.added.first(where: { $0.id == id }).map({ $0.at == at && $0.turn == t }) == true { return }; changeCity { if let i = $0.added.firstIndex(where: { $0.id == id }) { $0.added[i].at = at; $0.added[i].turn = t } }
        case .game(let n): guard let k = world.key(n) else { return }; if let was = world.original(n), city?.moved[k] == nil, simd_distance(was.position, b.at) < 0.001, abs(simd_dot(was.rotation.vector, b.turn.vector)) > 0.99999 { return }; changeCity { $0.moved[k] = .init(object: b.name, at: at, turn: t) } }
    }
    func nudge(_ d: SIMD3<Float>) { brick?.at += d; settleBrick() }
    func spin(_ a: Float, _ axis: SIMD3<Float> = [0, 0, 1]) { guard let b = brick else { return }; brick!.turn = simd_normalize(simd_quatf(angle: a, axis: axis) * b.turn); settleBrick() }
    func dropBrick() { guard let b = brick else { return }; let g = world.object(b.name).map { assets.mapModel($0, episode) }, low = g.map { Self.foot($0, .object) } ?? 0; guard let z = ground?.below(b.at + [0, 0, low - 0.05], 200) else { say("there's nothing below it"); return }; brick!.at.z = z - low; settleBrick() }
    func copyBrick() { guard let b = brick else { return }; let n = CityEdit.New(object: b.name, at: CityEdit.list(b.at + camera.rotation.act([1.5, 0, 0]) * [1, 1, 0]), turn: CityEdit.list(b.turn)); changeCity { $0.added.append(n) }; brick = Brick(which: .added(n.id), name: b.name, at: .init(n.at[0], n.at[1], n.at[2]), turn: b.turn) }
    func removeBrick() {
        guard let b = brick else { return }; brick = nil
        switch b.which { case .added(let id): changeCity { $0.added.removeAll { $0.id == id } }
        case .game(let n): guard let k = world.key(n) else { return }; changeCity { $0.moved[k] = .init(object: b.name, at: CityEdit.list(b.at), turn: CityEdit.list(b.turn), gone: true) } }
    }
    func putBack(_ k: String) { brick = nil; changeCity { $0.moved[k] = nil } }
    func dropAdded(_ id: UUID) { brick = nil; changeCity { $0.added.removeAll { $0.id == id } } }
    func see(_ at: [Float]) { guard at.count == 3 else { return }; look(from: [at[0], at[1] - 14, at[2] + 7], 0, -0.4); reloadCity() }
    func brickKey(_ k: UInt16, shift: Bool) -> Bool {
        let f = SIMD3<Float>(-sin(camera.yaw), cos(camera.yaw), 0), r = SIMD3<Float>(cos(camera.yaw), sin(camera.yaw), 0), s: Float = shift ? 1 : 0.1
        switch k { case 123: nudge(-r * s); case 124: nudge(r * s); case 125: nudge(-f * s); case 126: nudge(f * s); case 15: spin(shift ? -.pi / 12 : .pi / 12); case 51, 117: removeBrick()
        case 53: if brush != nil { brush = nil } else if brick != nil { brick = nil } else { editCity(false) }
        default: return false }; return true
    }
    /// The picked thing, drawn over the city.
    var brickItem: SceneItem? { guard let b = brick, let o = world.object(b.name) else { return nil }; let g = assets.mapModel(o, episode); return g.meshes.isEmpty ? nil : SceneItem(model: g, world: trs(b.at, b.turn), pose: nil, isWorld: true, chosen: true) }
}

/// What can be done with the picked part of the city.
struct BrickBar: View {
    @ObservedObject var stage: SandboxStage; let b: Brick
    var body: some View {
        VStack(spacing: 8) { Text(b.name.replacingOccurrences(of: "_", with: " ")).font(.plain(13)); HStack(spacing: 10) {
            Round(icon: "rotate.left", help: "turn left (R)") { stage.spin(.pi / 12) }; Round(icon: "rotate.right", help: "turn right (shift R)") { stage.spin(-.pi / 12) }
            Round(icon: "arrow.up", help: "raise") { stage.nudge([0, 0, 0.1]) }; Round(icon: "arrow.down", help: "lower") { stage.nudge([0, 0, -0.1]) }; Round(icon: "arrow.down.to.line", help: "down to the ground") { stage.dropBrick() }
            Round(icon: "angle", help: "tilt") { stage.spin(.pi / 24, simd_normalize(stage.camera.rotation.act([1, 0, 0]) * [1, 1, 0])) }
            Round(icon: "plus.square.on.square", help: "copy") { stage.copyBrick() }; Round(icon: "trash", help: "remove (delete)") { stage.removeBrick() }; Round(icon: "xmark", help: "done (esc)") { stage.brick = nil }
        } }.padding(12).background(Color.black.opacity(0.7))
    }
}
