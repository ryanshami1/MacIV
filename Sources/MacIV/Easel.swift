import MetalKit
import SwiftUI
import UniformTypeIdentifiers
import simd

/// One of a model's pictures while it is being painted on: blue, green, red and alpha, one after the other.
final class PaintSheet {
    let t: TextureData, first: [UInt8]; var now: [UInt8]; let w: Int, h: Int, picture: MTLTexture
    /// What was there before this stroke, how much of it is covered by now, and where.
    private var before: [UInt8] = [], cover: [Float] = []; private var area: (Int, Int, Int, Int)?, fresh: (Int, Int, Int, Int)?
    var changed: Bool { now != first }
    init?(_ t: TextureData) {
        guard let p = t.pixels(), p.width == t.width, p.height == t.height else { return nil }; self.t = t; first = p.bytes; now = p.bytes; w = p.width; h = p.height
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: true); d.usage = .shaderRead; d.storageMode = .shared
        guard let x = Renderer.shared.device.makeTexture(descriptor: d) else { return nil }; picture = x; fresh = (0, 0, w - 1, h - 1)
    }
    struct Patch { let x: Int, y: Int, w: Int, h: Int, bytes: [UInt8] }
    func begin() { if before.isEmpty { before = now; cover = .init(repeating: 0, count: w * h); area = nil } }
    /// What the stroke changed, to undo it.
    func end() -> Patch? {
        defer { before = []; cover = []; area = nil }; guard let a = area else { return nil }; let pw = a.2 - a.0 + 1, ph = a.3 - a.1 + 1; var b = [UInt8](); b.reserveCapacity(pw * ph * 4)
        for y in a.1...a.3 { let o = (y * w + a.0) * 4; b += before[o..<o + pw * 4] }; return Patch(x: a.0, y: a.1, w: pw, h: ph, bytes: b)
    }
    func put(_ p: Patch) { for y in 0..<p.h { let o = ((p.y + y) * w + p.x) * 4; now.replaceSubrange(o..<o + p.w * 4, with: p.bytes[y * p.w * 4..<(y + 1) * p.w * 4]) }; grow(&fresh, p.x, p.y); grow(&fresh, p.x + p.w - 1, p.y + p.h - 1) }
    private func grow(_ a: inout (Int, Int, Int, Int)?, _ x: Int, _ y: Int) { if let b = a { a = (min(b.0, x), min(b.1, y), max(b.2, x), max(b.3, y)) } else { a = (x, y, x, y) } }
    /// Covers one dot. Going over it again in the same stroke only counts if it is covered more. Without a colour, the original comes back.
    func dot(_ x: Int, _ y: Int, _ color: SIMD3<Float>?, _ much: Float) {
        let i = y * w + x, o = i * 4; guard much > cover[i] else { return }; cover[i] = much
        for k in 0..<3 { let a = Float(before[o + k]), b = color.map { $0[2 - k] * 255 } ?? Float(first[o + k]); now[o + k] = UInt8(max(0, min(255, (a + (b - a) * much).rounded()))) }
        grow(&area, x, y); grow(&fresh, x, y)
    }
    /// Sends what is new to the graphics card.
    func upload(_ cb: MTLCommandBuffer) {
        guard let a = fresh else { return }; fresh = nil
        now.withUnsafeBytes { picture.replace(region: MTLRegionMake2D(a.0, a.1, a.2 - a.0 + 1, a.3 - a.1 + 1), mipmapLevel: 0, withBytes: $0.baseAddress! + (a.1 * w + a.0) * 4, bytesPerRow: w * 4) }
        if picture.mipmapLevelCount > 1, let e = cb.makeBlitCommandEncoder() { e.generateMipmaps(for: picture); e.endEncoding() }
    }
    var saved: Data { Data(now) }
}

/// Paint for the brush: a colour, a picture, or nothing to bring the original back.
struct PaintBrush { var size: Float = 0.1, strength: Float = 1, soft: Float = 0.3, color = SIMD3<Float>(0.9, 0.1, 0.1), sticker: Sticker?, erase = false, turn: Float = 0 }
struct Sticker { let w: Int, h: Int, bytes: [UInt8]
    init?(_ u: URL) { guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1024, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }; self.init(i) }
    init?(_ i: CGImage) { w = i.width; h = i.height; var b = [UInt8](repeating: 0, count: i.width * i.height * 4)
        guard let c = CGContext(data: &b, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); bytes = b }
    /// Colour and cover at a place from 0 to 1, smooth between dots.
    func at(_ u: Float, _ v: Float) -> (SIMD3<Float>, Float) {
        let x = u * Float(w) - 0.5, y = v * Float(h) - 0.5, x0 = Int(x.rounded(.down)), y0 = Int(y.rounded(.down)), fx = x - Float(x0), fy = y - Float(y0); var s = SIMD4<Float>.zero
        for (dx, dy, f) in [(0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)), (0, 1, (1 - fx) * fy), (1, 1, fx * fy)] { let a = x0 + dx, b = y0 + dy; guard a >= 0, b >= 0, a < w, b < h else { continue }; let o = (b * w + a) * 4; s += SIMD4(Float(bytes[o]), Float(bytes[o + 1]), Float(bytes[o + 2]), Float(bytes[o + 3])) * f / 255 }
        return (s.w > 0.001 ? SIMD3(s.x, s.y, s.z) / s.w : .zero, s.w)
    }
}

/// A model that can be painted on. The paint goes to every dot of its pictures that lies near the brush in space, so it runs on across seams.
@MainActor final class Easel: ObservableObject, SceneSource {
    enum Tool: String, CaseIterable { case brush, sticker, eraser, dropper, turn
        var icon: String { switch self { case .brush: "paintbrush.pointed"; case .sticker: "photo"; case .eraser: "eraser"; case .dropper: "eyedropper"; case .turn: "rotate.3d" } } }
    struct Shape: @unchecked Sendable { let at: [SIMD3<Float>], uv: [SIMD2<Float>], faces: [UInt16], picture: String, own: [UInt32: TextureData], low: SIMD3<Float>, high: SIMD3<Float>, solid: Bool }
    struct Hit { let at: SIMD3<Float>, normal: SIMD3<Float>, shape: Int, uv: SIMD2<Float> }
    @Published var tool = Tool.brush; @Published var brush = PaintBrush(); @Published var mirror = false; @Published private(set) var dirty = false; @Published private(set) var canUndo = false; @Published var note: String?
    private(set) var shapes: [Shape] = [], sheets: [String: PaintSheet] = [:]
    private var orbit = OrbitCamera(), model: GPUModel?, bundle: ModelBundle?, shift = SIMD3<Float>(), steps: [[(PaintSheet, PaintSheet.Patch)]] = [], last: (Float, Float)?, spot: SIMD3<Float>?, aspect: Float = 1, none = Set<String>()
    var radius: Float { orbit.base }
    var livery: Livery?

    nonisolated static func shapes(_ b: ModelBundle, _ pick: Set<Int>, _ v: Livery? = nil) -> [Shape] {
        b.parts.filter { pick.contains($0.id) }.flatMap { p in p.meshes.compactMap { m -> Shape? in
            guard !m.vertices.isEmpty else { return nil }; let n = m.material.textures[Material.diffuse] ?? "", solid = n.isEmpty || (!b.hung.isEmpty && !Self.bodywork(n, m.material.shader, b, p.own, v)), t = m.skinned ? nil : b.skeleton.flatMap { m.bone < $0.bind.count ? $0.bind[m.bone] : nil }
            let q = m.vertices.map { v -> SIMD3<Float> in var x = SIMD4<Float>(v.px, v.py, v.pz, 1); if let t { x = t * x }; return SIMD3(x.x, x.y, x.z) }
            return Shape(at: q, uv: m.vertices.map { SIMD2($0.u, $0.v) }, faces: m.indices, picture: n, own: p.own, low: q.reduce(q[0]) { simd_min($0, $1) }, high: q.reduce(q[0]) { simd_max($0, $1) }, solid: solid) } }
    }
    /// `solid` pieces can't be painted, but the brush doesn't go through them either.
    /// On cars only the body and pictures of its own can be painted: glass, seats and trim are shared by all cars or made of single dots.
    nonisolated private static func bodywork(_ n: String, _ look: String, _ b: ModelBundle, _ own: [UInt32: TextureData], _ v: Livery?) -> Bool {
        if v?.own[n] != nil { return true }; if look.contains("glass") || look.contains("light") || look.contains("tire") || n.lowercased().contains("int") { return false }; guard let t = b.texture(n, own) else { return false }; return b.origin(t) == nil || b.homeNames.contains(t.name) ? t.width * t.height >= 128 * 128 : false
    }
    func show(_ b: ModelBundle, _ s: [Shape], _ g: GPUModel) {
        bundle = b; shapes = s; model = g; shift = .zero
        if let k = g.skeleton?.bind.first, !g.meshes.contains(where: \.skinned), g.wheelBones.isEmpty { shift = -SIMD3(k.columns.3.x, k.columns.3.y, k.columns.3.z) }
        orbit.frame(center: g.center + (shift == .zero ? .zero : shift), radius: g.radius); if brush.size == PaintBrush().size { brush.size = g.radius * 0.06 }; for (n, x) in sheets { wear(n, x) }
    }
    private func wear(_ n: String, _ s: PaintSheet) { for m in (model?.meshes ?? []) + (model?.wheel ?? []) where m.textureName == n { m.diffuse = s.picture; m.u.hasDiffuse = 1 } }
    private func sheet(_ s: Shape) -> PaintSheet? {
        if let x = sheets[s.picture] { return x }; if none.contains(s.picture) { return nil }
        guard let t = bundle?.texture(s.picture, s.own), let x = PaintSheet(t) else { none.insert(s.picture); note = "\(s.picture) can't be painted on"; return nil }; sheets[s.picture] = x; wear(s.picture, x); return x
    }

    // MARK: pointing

    func ray(_ x: Float, _ y: Float) -> (SIMD3<Float>, SIMD3<Float>) {
        // Straight from the camera's angle: turning its matrix around loses too much, and the brush would land beside the pointer.
        let c = orbit.view, h = tan(c.fov * .pi / 360); return (c.eye - shift, c.rotation.act(simd_normalize(SIMD3((x * 2 - 1) * h * aspect, 1, (1 - y * 2) * h))))
    }
    func hit(_ o: SIMD3<Float>, _ d: SIMD3<Float>) -> Hit? {
        var best: (Float, Hit)?
        for (k, s) in shapes.enumerated() {
            let a = (s.low - o) / d, b = (s.high - o) / d; if simd_reduce_max(simd_min(a, b)) > simd_reduce_min(simd_max(a, b)) + 0.001 { continue }
            for f in stride(from: 0, to: s.faces.count - 2, by: 3) {
                let i = Int(s.faces[f]), j = Int(s.faces[f + 1]), l = Int(s.faces[f + 2]), p = s.at[i], e = s.at[j] - p, g = s.at[l] - p, h = simd_cross(d, g), t = simd_dot(e, h); if abs(t) < 1e-12 { continue }
                let q = o - p, u = simd_dot(q, h) / t; if u < 0 || u > 1 { continue }; let r = simd_cross(q, e), v = simd_dot(d, r) / t; if v < 0 || u + v > 1 { continue }
                let z = simd_dot(g, r) / t; if z < 1e-4 || z >= best?.0 ?? .infinity { continue }; var n = simd_normalize(simd_cross(e, g)); if simd_dot(n, d) > 0 { n = -n }
                best = (z, Hit(at: o + d * z, normal: n, shape: k, uv: s.uv[i] * (1 - u - v) + s.uv[j] * u + s.uv[l] * v))
            }
        }
        return best.flatMap { shapes[$0.1.shape].solid ? nil : $0.1 }
    }

    // MARK: painting

    /// Colours everything within the brush around a place, on the side it was touched from.
    func dab(_ p: SIMD3<Float>, _ n: SIMD3<Float>) {
        let r = brush.size, b = brush, pic = tool == .sticker ? b.sticker : nil; if tool == .sticker, pic == nil { return }
        // A sticker stands upright, seen from outside.
        var side = simd_cross(SIMD3<Float>(0, 0, 1), n); if simd_length(side) < 0.2 { side = simd_cross(SIMD3<Float>(0, 1, 0), n) }; side = simd_normalize(side); let up = simd_cross(n, side), ca = cos(b.turn), sa = sin(b.turn), right = side * ca + up * sa, top = up * ca - side * sa
        let half = pic.map { SIMD2<Float>(Float($0.w), Float($0.h)) / Float(max($0.w, $0.h)) * r } ?? .init(r, r), reach = pic == nil ? r : simd_length(half)
        for s in shapes where !s.solid {
            if any(s.high .< p - reach) || any(s.low .> p + reach) { continue }; var sheet: PaintSheet?
            for f in stride(from: 0, to: s.faces.count - 2, by: 3) {
                let i = Int(s.faces[f]), j = Int(s.faces[f + 1]), l = Int(s.faces[f + 2]), a = s.at[i], b1 = s.at[j], c = s.at[l]; if any(simd_max(simd_max(a, b1), c) .< p - reach) || any(simd_min(simd_min(a, b1), c) .> p + reach) { continue }
                let e = b1 - a, g = c - a, m = simd_cross(e, g), area = simd_length(m); if area < 1e-12 { continue }
                let facing = simd_dot(m / area, n); if abs(facing) < 0.05 || (pic != nil && abs(facing) < 0.3) { continue }
                guard let x = sheet ?? self.sheet(s) else { break }; if sheet == nil { sheet = x; x.begin() }
                let W = Float(x.w), H = Float(x.h), size = SIMD2(W, H), ua = s.uv[i] * size - 0.5, ub = s.uv[j] * size - 0.5, uc = s.uv[l] * size - 0.5, du = ub - ua, dv = uc - ua, det = du.x * dv.y - du.y * dv.x; if abs(det) < 1e-6 || !det.isFinite { continue }
                // Only the part of the picture that the brush can reach on this triangle.
                let ee = simd_dot(e, e), eg = simd_dot(e, g), gg = simd_dot(g, g), k = ee * gg - eg * eg; if k <= 0 { continue }; let ge = (e * gg - g * eg) / k, gg2 = (g * ee - e * eg) / k
                let gx = ge * du.x + gg2 * dv.x, gy = ge * du.y + gg2 * dv.y, mid = ua + SIMD2(simd_dot(gx, p - a), simd_dot(gy, p - a)), ext = SIMD2(simd_length(gx), simd_length(gy)) * reach + 1
                let lo = simd_max(simd_min(simd_min(ua, ub), uc) - 1, mid - ext), hi = simd_min(simd_max(simd_max(ua, ub), uc) + 1, mid + ext); if lo.x > hi.x || lo.y > hi.y || !(hi.x - lo.x).isFinite || hi.x - lo.x > 8192 || hi.y - lo.y > 8192 || abs(lo.x) > 1e7 || abs(lo.y) > 1e7 { continue }
                // Edges are let out by one dot, so no line of the old picture shows between two pieces.
                let slack = (simd_length(du) + simd_length(dv) + simd_length(ub - uc)) / 2 / abs(det)
                for yy in Int(lo.y.rounded(.up))...max(Int(lo.y.rounded(.up)), Int(hi.y)) { for xx in Int(lo.x.rounded(.up))...max(Int(lo.x.rounded(.up)), Int(hi.x)) {
                    let q = SIMD2(Float(xx), Float(yy)) - ua, u = (q.x * dv.y - q.y * dv.x) / det, v = (du.x * q.y - du.y * q.x) / det; if u < -slack || v < -slack || u + v > 1 + slack { continue }
                    let w = a + e * u + g * v - p; var much: Float, color: SIMD3<Float>?
                    if let pic { if abs(simd_dot(w, n)) > r { continue }; let sx = simd_dot(w, right) / half.x, sy = simd_dot(w, top) / half.y; if abs(sx) > 1 || abs(sy) > 1 { continue }; let z = pic.at((sx + 1) / 2, (1 - sy) / 2); much = z.1 * b.strength; color = z.0 }
                    else { let z = simd_length(w) / r; if z >= 1 { continue }; much = b.strength * min(1, (1 - z) / max(0.02, b.soft)); color = tool == .eraser ? nil : b.color }
                    if much > 0 { x.dot(((xx % x.w) + x.w) % x.w, ((yy % x.h) + x.h) % x.h, color, much) }
                } }
            }
        }
    }
    private func dab(_ h: Hit) { dab(h.at, h.normal); if mirror { dab(h.at * [-1, 1, 1], h.normal * [-1, 1, 1]) } }
    func finish() {
        let s = sheets.values.compactMap { x in x.end().map { (x, $0) } }; last = nil; spot = nil; guard !s.isEmpty else { return }; steps.append(s); if steps.count > 60 { steps.removeFirst() }; canUndo = true; dirty = sheets.values.contains(where: \.changed)
    }
    func undoLast() { guard let s = steps.popLast() else { return }; for (x, p) in s { x.put(p) }; canUndo = !steps.isEmpty; dirty = sheets.values.contains(where: \.changed) }

    func grab(_ x: Float, _ y: Float) -> Bool {
        guard tool != .turn else { return false }; let r = ray(x, y); guard let h = hit(r.0, r.1) else { return false }
        if tool == .dropper { if let s = sheet(shapes[h.shape]) { let u = h.uv - floor(h.uv), i = (min(s.h - 1, Int(u.y * Float(s.h))) * s.w + min(s.w - 1, Int(u.x * Float(s.w)))) * 4; brush.color = SIMD3(Float(s.now[i + 2]), Float(s.now[i + 1]), Float(s.now[i])) / 255; tool = .brush }; return true }
        if tool == .sticker, brush.sticker == nil { note = "choose a picture for the sticker first"; return true }
        last = (x, y); spot = h.at; dab(h); return true
    }
    func carry(_ x: Float, _ y: Float) {
        guard let l = last, tool == .brush || tool == .eraser else { return }; let r = ray(x, y), h = hit(r.0, r.1); let far = h.flatMap { h in spot.map { simd_distance($0, h.at) } } ?? orbit.base * 0.2, n = max(1, min(40, Int(far / (brush.size * 0.3))))
        for i in 1...n { let f = Float(i) / Float(n), q = ray(l.0 + (x - l.0) * f, l.1 + (y - l.1) * f); if let h = hit(q.0, q.1) { spot = h.at; dab(h) } }; last = (x, y)
    }
    func letGo() { finish() }
    func drag(_ dx: Float, _ dy: Float, pan: Bool) { orbit.drag(dx, dy, pan: pan) }
    func scroll(_ d: Float) { orbit.zoom(d) }
    func key(_ c: UInt16, down: Bool, shift: Bool) -> Bool { if c == 33 || c == 30 { if down { brush.size = max(radius * 0.004, min(radius, brush.size * (c == 30 ? 1.15 : 1 / 1.15))) }; return true }; return false }
    func aim(yaw: Float, pitch: Float) { orbit.yaw = yaw; orbit.pitch = pitch }
    func render(aspect: Float, dt: Double) -> SceneFrame? {
        self.aspect = aspect; guard let model else { return nil }; if !sheets.isEmpty, let cb = Renderer.shared.queue.makeCommandBuffer() { for s in sheets.values { s.upload(cb) }; cb.commit() }
        let cam = orbit.view; var f = FrameU(); f.viewProj = cam.viewProj(aspect: aspect, near: max(0.005, orbit.distance * 0.01), far: orbit.distance * 60); f.eye = .init(cam.eye, 1)
        f.ambientTop = .init(0.75, 0.77, 0.8, 0); f.ambientBottom = .init(0.45, 0.43, 0.42, 0); f.keyDir = .init(cam.rotation.act(simd_normalize([0.5, -1, 0.7])), 0); var w = matrix_identity_float4x4; w.columns.3 = .init(shift, 1)
        return SceneFrame(frame: f, items: [SceneItem(model: model, world: w, pose: nil)])
    }

    // MARK: saving

    /// Which files the painted pictures live in, with their new contents.
    func files(_ item: GameItem, _ index: GameIndex) throws -> [(GameItem, [(TextureData, Data)])] {
        var out: [(GameItem, [(TextureData, Data)])] = []
        for s in sheets.values.filter({ $0.changed && livery?.own[$0.t.name] == nil }).sorted(by: { $0.t.name < $1.t.name }) {
            var home = item; if let f = bundle?.origin(s.t) { guard let i = index.items.first(where: { $0.entry?.offset == f.offset && $0.entry?.archive.url == f.archive.url }) else { throw ViewerError("The file with \(s.t.name) couldn't be found.") }; home = i }
            if let k = out.firstIndex(where: { $0.0 == home }) { out[k].1.append((s.t, s.saved)) } else { out.append((home, [(s.t, s.saved)])) }
        }
        return out
    }
    /// The car's own pictures, if any were painted, with the car that wears them.
    func dressed(_ item: GameItem, _ index: GameIndex) -> (Livery, GameItem, GameItem?, [TextureShelf.Picture])? {
        guard let v = livery else { return nil }; var l = sheets.values.filter { $0.changed && v.own[$0.t.name] != nil }.compactMap { s in TextureData(name: s.t.name, width: s.w, height: s.h, format: 21, levels: 1, data: s.saved).image().map { TextureShelf.Picture(name: s.t.name, image: $0) } }
        if l.isEmpty { return nil }; if let s = v.shine?.image() { l.append(.init(name: v.shine!.name, image: s)) }; return (v, item, index.items.first { $0.archive == item.archive && $0.file == item.stem + ".wtd" }, l)
    }
    nonisolated static func writes(_ l: [(GameItem, [(TextureData, Data)])], _ car: (Livery, GameItem, GameItem?, [TextureShelf.Picture])?) throws -> [Write] {
        var w = try writes(l); guard let (v, item, shelf, own) = car else { return w }; guard let shelf else { throw ViewerError("This car has no texture file to put your paint in.") }
        w.append(item.write(try v.model(Set(own.map(\.name))))); let k = w.firstIndex { $0.name == shelf.write(nil).name && $0.archive == shelf.write(nil).archive }, new = try TextureShelf.changed(k.flatMap { w[$0].data } ?? shelf.load(), add: own)
        if let k { w[k] = shelf.write(new) } else { w.append(shelf.write(new)) }; return w
    }
    nonisolated static func writes(_ l: [(GameItem, [(TextureData, Data)])]) throws -> [Write] { try l.map { i, p in var d = i.load(); for (t, b) in p { d = try Paint.replace(d, t, bytes: b) }; return i.write(d) } }
    /// Gives a car pictures of its own before it is painted.
    nonisolated static func dress(_ i: GameItem, _ b: ModelBundle, _ a: Assets) -> (Livery?, ModelBundle) { if let v = Livery(i, b), let d = try? v.model(), let n = a.bundle(i, data: d) { return (v, n.wearing(v.shine.map { s in v.own.merging([s.name: s]) { a, _ in a } } ?? v.own)) }; return (nil, b) }
    func clean() { sheets = [:]; none = []; steps = []; dirty = false; canUndo = false }
}

struct PaintView: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem, bundle: ModelBundle, pick: Set<Int>, done: () -> Void
    @StateObject private var easel = Easel(); @State private var picture: String?
    private static let colors: [SIMD3<Float>] = [[0.05, 0.05, 0.06], [0.95, 0.95, 0.95], [0.85, 0.08, 0.08], [0.95, 0.5, 0.05], [0.98, 0.85, 0.1], [0.1, 0.6, 0.15], [0.05, 0.6, 0.85], [0.05, 0.2, 0.85], [0.5, 0.1, 0.8], [0.9, 0.1, 0.5]]
    private var color: Binding<Color> { Binding { Color(red: Double(easel.brush.color.x), green: Double(easel.brush.color.y), blue: Double(easel.brush.color.z)) } set: { if let c = NSColor($0).usingColorSpace(.sRGB) { easel.brush.color = .init(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent)) } } }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SceneView(source: easel, clear: (0.2, 0.22, 0.25))
            HStack(spacing: 8) { ForEach(Easel.Tool.allCases, id: \.self) { t in Flat(title: t.rawValue, icon: t.icon, color: easel.tool == t ? Metro.accent : Metro.faint) { easel.tool = t; if t == .sticker, easel.brush.sticker == nil { choose() } } }; Spacer()
                Flat(title: "undo", icon: "arrow.uturn.backward", color: Metro.faint) { easel.undoLast() }.keyboardShortcut("z").disabled(!easel.canUndo).opacity(easel.canUndo ? 1 : 0.4) }
            HStack(spacing: 6) {
                if easel.tool == .sticker { Flat(title: picture ?? "choose picture", icon: "photo", color: Metro.magenta) { choose() }; Text("turn").font(.plain(12)); Scrub(value: Double(easel.brush.turn) + .pi, total: 2 * .pi) { easel.brush.turn = Float($0 - .pi) }.frame(width: 110).accessibilityLabel("turn the sticker") }
                else if easel.tool != .turn, easel.tool != .eraser { ForEach(Self.colors, id: \.self) { c in Button { easel.brush.color = c; easel.tool = .brush } label: { Rectangle().fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))).frame(width: 22, height: 22).overlay(Rectangle().stroke(.white, lineWidth: easel.brush.color == c ? 2 : 0)) }.buttonStyle(Press()).accessibilityLabel("colour") }; ColorPicker("", selection: color, supportsOpacity: false).labelsHidden() }
                Text("size").font(.plain(12)).padding(.leading, 8); Scrub(value: Double(sqrt(easel.brush.size / max(0.001, easel.radius))), total: 1) { easel.brush.size = max(0.004, Float($0 * $0)) * easel.radius }.frame(width: 130).accessibilityLabel("size")
                Text("strength").font(.plain(12)); Scrub(value: Double(easel.brush.strength), total: 1) { easel.brush.strength = max(0.03, Float($0)) }.frame(width: 90).accessibilityLabel("strength")
                if easel.tool != .sticker { Text("soft").font(.plain(12)); Scrub(value: Double(easel.brush.soft), total: 1) { easel.brush.soft = Float($0) }.frame(width: 90).accessibilityLabel("softness") }
                Toggle("both sides", isOn: $easel.mirror).toggleStyle(.checkbox).font(.plain(12)); Spacer()
            }
            HStack(spacing: 8) { Text(easel.note ?? (item.archive.lowercased().contains("vehicles") ? "Drag beside the car to turn it. In the game, the car's own colour mixes with your paint, so it shows best on white cars." : "Drag on it to paint, beside it to turn. A picture used in several places changes in all of them.")).font(.plain(11)).foregroundStyle(Metro.dim).lineLimit(2); Spacer()
                Flat(title: easel.dirty ? "throw away" : "back", icon: "xmark", color: Metro.faint) { if !easel.dirty || AppModel.ask("Throw your paint away?", "What you painted on \(item.stem) isn't saved.", "Throw Away") { done() } }
                if model.editing { Flat(title: "put in the game", icon: "square.and.arrow.down", color: Metro.orange) { save(false) }.disabled(model.busy || !easel.dirty).opacity(easel.dirty ? 1 : 0.4) }
                Flat(title: "use in Liberty Pro Max", icon: "tray.and.arrow.down", color: Metro.emerald) { save(true) }.disabled(model.busy || !easel.dirty).opacity(easel.dirty ? 1 : 0.4) }
        }.task { let a = model.assets!, b = bundle, p = pick, i = item; let (v, w, s, g) = await Task.detached { let (v, w) = Easel.dress(i, b, a); return (v, w, Easel.shapes(w, p, v), a.build(w, parts: p, car: .one)) }.value; if !Task.isCancelled { easel.livery = v; easel.show(w, s, g) } }
    }
    private func choose() { if let u = model.pick("Choose a picture. See-through parts stay see-through.", [.image]).first { if let s = Sticker(u) { easel.brush.sticker = s; picture = u.lastPathComponent; easel.note = nil } else { easel.note = "that picture can't be read" } } }
    private func save(_ port: Bool) {
        do { let l = try easel.files(item, model.index), c = easel.dressed(item, model.index), t = "paint on \(item.stem)"
            if port { model.port("packing your paint") { m, lib in try m.install(t, Easel.writes(l, c), lib); return "your paint is on \(self.item.stem) in Liberty Pro Max" } } else { model.change("putting your paint in") { try $0.apply(t, Easel.writes(l, c)); return "your paint is on \(self.item.stem)" } }
        } catch { easel.note = error.localizedDescription }
    }
}
