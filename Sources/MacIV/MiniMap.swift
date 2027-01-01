import SwiftUI
import simd

/// The game's own radar pictures: 12 by 12 squares of 500 metres.
@MainActor final class RadarMap: ObservableObject {
    static let side = 12, tile: Double = 500, sea = Color(red: 0.36, green: 0.48, blue: 0.56)
    private let files: [String: FileEntry]; private var tiles: [Int: CGImage?] = [:], asked = Set<Int>(); @Published private(set) var whole: CGImage?; private var drawing = false
    init(_ l: GameLibrary) { lib = l; files = l.archive("pc/models/cdimages/radar.img") }
    private let lib: GameLibrary; @Published private(set) var art = GuideArt(); private var known = false; @Published private(set) var police: PoliceArt?; private var asking = false
    func readPolice() { guard !asking else { return }; asking = true; let l = lib; Task { police = await Task.detached(priority: .userInitiated) { PoliceArt.read(l) }.value } }
    /// The pictures for the missions and places, for the companion.
    func readArt() { guard !known else { return }; known = true; let l = lib; Task { art = await Task.detached(priority: .userInitiated) { GuideArt.read(l) }.value } }
    nonisolated private static func picture(_ f: FileEntry?, _ size: Int) -> CGImage? { f.flatMap { Resource($0.load()) }.flatMap { Models.textures($0).values.first?.image(near: size) } }
    private func file(_ i: Int) -> FileEntry? { files[String(format: "radar%02d.wtd", i)] }
    /// A square of the map, or nil until it is read.
    func square(_ c: Int, _ r: Int) -> CGImage? {
        guard (0..<Self.side).contains(c), (0..<Self.side).contains(r) else { return nil }; let i = r * Self.side + c; if let t = tiles[i] { return t }
        if asked.insert(i).inserted { let f = file(i); Task { let p = await Task.detached(priority: .utility) { RadarMap.picture(f, 512) }.value; if self.tiles.count > 40 { self.tiles = [:]; self.asked = [i] }; self.tiles[i] = .some(p) } }; return nil
    }
    func readAll() {
        guard whole == nil, !drawing else { return }; drawing = true; let f = (0..<Self.side * Self.side).map(file)
        Task { whole = await Task.detached(priority: .userInitiated) { () -> CGImage? in let n = 256, s = RadarMap.side; guard let c = CGContext(data: nil, width: n * s, height: n * s, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
            for i in f.indices { autoreleasepool { if let p = RadarMap.picture(f[i], n) { c.draw(p, in: CGRect(x: i % s * n, y: (s - 1 - i / s) * n, width: n, height: n)) } } }; return c.makeImage() }.value; drawing = false }
    }
}
@MainActor private func blips(_ stage: SandboxStage) -> [(SIMD3<Float>, Color, Bool)] { stage.settledThings.map { ($0.at, $0.kind == .car ? Color.cyan : $0.kind == .person ? .green : .orange, $0.id == stage.chosen) } }
private let arrow: Path = Path { p in p.move(to: .init(x: 0, y: -8)); p.addLine(to: .init(x: 6, y: 7)); p.addLine(to: .init(x: 0, y: 3.5)); p.addLine(to: .init(x: -6, y: 7)); p.closeSubpath() }

/// The round map in the corner. It turns with the camera, as in the game.
struct MiniMap: View {
    let stage: SandboxStage; @ObservedObject var map: RadarMap; let open: () -> Void
    var body: some View {
        Button(action: open) { TimelineView(.animation(minimumInterval: 1.0 / 30)) { now in Canvas { [date = now.date] g, size in _ = date
            let e = stage.camera.eye, k = max(0.28, min(0.85, 0.85 - Double(e.z - 40) * 0.003)), mid = CGPoint(x: size.width / 2, y: size.height / 2), turn = Double(stage.camera.yaw), reach = size.width / 2 / k * 1.05
            g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RadarMap.sea)); var m = g; m.translateBy(x: mid.x, y: mid.y); m.rotate(by: .radians(turn)); m.scaleBy(x: k, y: k)
            let x = Double(e.x), y = Double(e.y); for c in Int(((x - reach + 3000) / 500).rounded(.down))...Int(((x + reach + 3000) / 500).rounded(.down)) { for r in Int(((3000 - y - reach) / 500).rounded(.down))...Int(((3000 - y + reach) / 500).rounded(.down)) { if let p = map.square(c, r) { m.draw(Image(decorative: p, scale: 1), in: CGRect(x: Double(c) * 500 - 3000 - x, y: Double(r) * 500 - 3000 + y, width: 500.5, height: 500.5)) } } }
            for (p, c, on) in blips(stage) { let d = SIMD2(Double(p.x) - x, y - Double(p.y)) * k; var q = CGPoint(x: d.x * cos(turn) - d.y * sin(turn), y: d.x * sin(turn) + d.y * cos(turn)); let l = hypot(q.x, q.y), far = size.width / 2 - 8; if l > far { if !on { continue }; q.x *= far / l; q.y *= far / l }
                let s: CGFloat = on ? 9 : 6, b = CGRect(x: mid.x + q.x - s / 2, y: mid.y + q.y - s / 2, width: s, height: s); g.fill(Path(ellipseIn: b), with: .color(on ? .yellow : c)); g.stroke(Path(ellipseIn: b), with: .color(.black), lineWidth: 1) }
            var a = g; a.translateBy(x: mid.x, y: mid.y); a.fill(arrow, with: .color(.white)); a.stroke(arrow, with: .color(.black), lineWidth: 1)
            let n = size.width / 2 - 10; g.draw(Text("N").font(.system(size: 12, weight: .bold)).foregroundStyle(.white), at: CGPoint(x: mid.x + sin(turn) * n, y: mid.y - cos(turn) * n))
        } } }.buttonStyle(.plain).frame(width: 168, height: 168).clipShape(Circle()).overlay(Circle().stroke(.black.opacity(0.75), lineWidth: 5)).overlay(Circle().stroke(.white.opacity(0.8), lineWidth: 1.5)).help("open the map").accessibilityLabel("map")
    }
}
/// The whole city. A click takes the camera there.
struct BigMap: View {
    let stage: SandboxStage; @ObservedObject var map: RadarMap; let done: () -> Void
    @State private var zoom = 0.0
    @State private var middle = CGPoint.zero
    @State private var from: CGPoint?
    @State private var grown: Double?
    var body: some View {
        GeometryReader { box in let fit = min(box.size.width, box.size.height) / 6000, k = zoom == 0 ? fit * 1.35 : zoom
            ZStack(alignment: .topTrailing) {
                TimelineView(.animation(minimumInterval: 0.2)) { now in Canvas { [date = now.date] g, size in _ = date
                    func at(_ x: Double, _ y: Double) -> CGPoint { .init(x: size.width / 2 + (x - middle.x) * k, y: size.height / 2 - (y - middle.y) * k) }; g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RadarMap.sea))
                    if let w = map.whole { let o = at(-3000, 3000); g.draw(Image(decorative: w, scale: 1), in: CGRect(x: o.x, y: o.y, width: 6000 * k, height: 6000 * k)) } else { g.draw(Text("reading the map").font(.light(20)).foregroundStyle(.white), at: .init(x: size.width / 2, y: size.height / 2)) }
                    if k > fit * 1.2 { var taken: [CGRect] = []; for s in stage.spots { let t = Text(s.title.lowercased()).font(.system(size: 11, weight: .medium)), p = at(Double(s.x), Double(s.y)), wide = CGFloat(s.title.count) * 6, spot = CGRect(x: p.x - wide / 2, y: p.y - 7, width: wide, height: 14); if taken.contains(where: { $0.intersects(spot) }) { continue }; taken.append(spot); g.draw(t.foregroundStyle(.black.opacity(0.8)), at: .init(x: p.x + 1, y: p.y + 1)); g.draw(t.foregroundStyle(.white), at: p) } }
                    for (p, c, on) in blips(stage) { let q = at(Double(p.x), Double(p.y)), s: CGFloat = on ? 10 : 7, b = CGRect(x: q.x - s / 2, y: q.y - s / 2, width: s, height: s); g.fill(Path(ellipseIn: b), with: .color(on ? .yellow : c)); g.stroke(Path(ellipseIn: b), with: .color(.black), lineWidth: 1) }
                    let e = stage.camera.eye, q = at(Double(e.x), Double(e.y)); var a = g; a.translateBy(x: q.x, y: q.y); a.rotate(by: .radians(-Double(stage.camera.yaw))); a.scaleBy(x: 1.3, y: 1.3); a.fill(arrow, with: .color(Metro.accent)); a.stroke(arrow, with: .color(.white), lineWidth: 1.5)
                } }.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { v in let f = from ?? middle; from = f; if hypot(v.translation.width, v.translation.height) > 4 { middle = .init(x: max(-3000, min(3000, f.x - v.translation.width / k)), y: max(-3000, min(3000, f.y + v.translation.height / k))) } }
                        .onEnded { v in from = nil; if hypot(v.translation.width, v.translation.height) <= 4 { stage.jump(Float(middle.x + (v.location.x - box.size.width / 2) / k), Float(middle.y - (v.location.y - box.size.height / 2) / k)); done() } })
                    .simultaneousGesture(MagnifyGesture().onChanged { v in let g = grown ?? k; grown = g; zoom = max(fit * 0.9, min(1, g * v.magnification)) }.onEnded { _ in grown = nil })
                HStack(spacing: 10) { Text("click to go there").font(.plain(12)).padding(8).background(Color.black.opacity(0.6)); Round(icon: "plus", help: "closer") { zoom = min(1, k * 1.5) }; Round(icon: "minus", help: "further") { zoom = max(fit * 0.9, k / 1.5) }; Round(icon: "xmark", help: "close the map", action: done) }.padding(.top, 38).padding(.trailing, 24)
            }
        }.onAppear { map.readAll(); middle = .init(x: Double(stage.camera.eye.x) * 0.5, y: Double(stage.camera.eye.y) * 0.5) }
    }
}

/// Lines and dots over the 3D view: a car's path, where someone goes in a scene, and the joints while posing.
struct StageMarks: View {
    let stage: SandboxStage
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { now in Canvas { [date = now.date] g, size in _ = date
            @MainActor func at(_ p: SIMD3<Float>) -> CGPoint? { stage.project(p).map { .init(x: CGFloat($0.x) * size.width, y: CGFloat($0.y) * size.height) } }
            @MainActor func line(_ p: [SIMD3<Float>], _ c: Color) { var l = Path(), on = false; for i in p.indices { var a = [p[i]]; if i > 0 { let d = simd_distance(p[i - 1], p[i]), n = min(40, Int(d / 4)); if n > 1 { a = (1...n).map { p[i - 1] + (p[i] - p[i - 1]) * (Float($0) / Float(n)) } } }; for x in a { guard let q = at(x + [0, 0, 0.12]) else { on = false; continue }; if on { l.addLine(to: q) } else { l.move(to: q); on = true } } }; g.stroke(l, with: .color(.black.opacity(0.5)), lineWidth: 5); g.stroke(l, with: .color(c), lineWidth: 2.5) }
            @MainActor func dot(_ p: SIMD3<Float>, _ s: CGFloat, _ c: Color) { if let q = at(p) { let b = CGRect(x: q.x - s / 2, y: q.y - s / 2, width: s, height: s); g.fill(Path(ellipseIn: b), with: .color(c)); g.stroke(Path(ellipseIn: b), with: .color(.black.opacity(0.7)), lineWidth: 1.5) } }
            if let q = stage.quest { let e = stage.camera.eye; @MainActor func flag(_ p: [Float], _ t: String, _ c: Color) { guard p.count == 3, let a = at(.init(p[0], p[1], p[2])), let b = at(.init(p[0], p[1], p[2] + 2.4)), simd_distance(e, .init(p[0], p[1], p[2])) < 400 else { return }; var l = Path(); l.move(to: a); l.addLine(to: b); g.stroke(l, with: .color(c), lineWidth: 3); g.draw(Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(c), at: .init(x: b.x, y: b.y - 10)); dot(.init(p[0], p[1], p[2]), 9, c) }
                flag(q.start, "start", .green); for (i, s) in q.steps.enumerated() { if let p = s.at { flag(p, "\(i + 1)", .yellow) } else if let t = stage.things.first(where: { $0.id == s.who }) { flag([t.x, t.y, t.z + (t.kind == .car ? 0 : 0.1)], "\(i + 1)", s.goal == .kill ? .red : .cyan) } } }
            guard !stage.reel.playing, stage.reel.exporting == nil, let t = stage.picked else { return }
            if let f = stage.film { let k = f.keys[t.id] ?? []; if k.count > 1, !stage.posing { line(stride(from: k[0].time, through: k[k.count - 1].time, by: max(0.1, f.length / 200)).map { f.state(t, $0).at }, .orange); for x in k { dot(x.place + [0, 0, 0.12], abs(x.time - stage.reel.time) < Film.close ? 13 : 9, .orange) } } }
            else if t.kind == .car || Crowd.isJet(t.model), t.drive == "path" { line(stage.crowd.path(t), .cyan); for r in t.route ?? [] where r.count == 3 { dot(.init(r[0], r[1], r[2] + 0.12), 10, .cyan) } }
            for (j, p) in stage.dots() { dot(p, j.name == stage.joint?.name ? 14 : 10, j.name == stage.joint?.name ? .yellow : j.reach != nil ? .orange : .white) }
        } }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
