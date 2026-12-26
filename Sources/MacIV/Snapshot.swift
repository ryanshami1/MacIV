import Foundation
import Metal
import QuartzCore
import simd
import ImageIO
import UniformTypeIdentifiers

/// Draws off screen and writes a PNG; also used for the exporter's pictures and for checking the renderer.
enum Snapshot {
    static func image(width: Int, height: Int, clear: (Double, Double, Double), _ body: (MTLRenderCommandEncoder) -> Void) -> CGImage? {
        let r = Renderer.shared
        func target(_ f: MTLPixelFormat, ms: Bool) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: width, height: height, mipmapped: false)
            d.usage = .renderTarget; d.storageMode = ms ? .private : .shared; if ms { d.textureType = .type2DMultisample; d.sampleCount = Renderer.samples }; return r.device.makeTexture(descriptor: d)! }
        let out = target(Renderer.colorFormat, ms: false), p = MTLRenderPassDescriptor(), c = p.colorAttachments[0]!
        c.texture = target(Renderer.colorFormat, ms: true); c.resolveTexture = out; c.loadAction = .clear; c.storeAction = .multisampleResolve; c.clearColor = .init(red: clear.0, green: clear.1, blue: clear.2, alpha: 1)
        p.depthAttachment.texture = target(.depth32Float, ms: true); p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 0; p.depthAttachment.storeAction = .dontCare
        guard let cb = r.queue.makeCommandBuffer(), let e = cb.makeRenderCommandEncoder(descriptor: p) else { return nil }
        body(e); e.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        var px = [UInt8](repeating: 0, count: width * height * 4); out.getBytes(&px, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return CGContext(data: &px, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
    static func write(_ i: CGImage, _ u: URL) { if let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.png.identifier as CFString, 1, nil) { CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d) } }

    /// `--snapshot <cutscene> <folder> <seconds>...`
    static func run(_ a: [String]) {
        guard a.count > 2, let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root), let c = lib.cutscenes.first(where: { $0.id == a[0] }) else { print("usage: --snapshot <cutscene> <folder> <seconds>..."); return }
        let t0 = Date(), assets = Assets(lib); print(assets.world(c.episode).counts, -t0.timeIntervalSinceNow)
        let s = Stage(c, assets) { print($0, -t0.timeIntervalSinceNow) }
        print("ready", -t0.timeIntervalSinceNow, "places", s.placeCount, "missing", s.missing)
        for x in a.dropFirst(2) {
            let t = Double(x) ?? 0; guard let cam = s.camera(t) else { print("no camera"); continue }
            let w = 1280, h = 720, im = image(width: w, height: h, clear: Stage.clear) { e in
                Renderer.shared.draw(e, frame: s.frameUniforms(cam, aspect: Float(w) / Float(h)), lights: s.lights(t), items: s.actors(t), batches: s.batches(t)) }
            if let im { write(im, URL(fileURLWithPath: a[1]).appendingPathComponent("\(c.name)_\(x).png")) }
        }
    }

    /// `--strip <folder> <count> <cutscene>...`: evenly spaced small frames of whole scenes.
    static func strip(_ a: [String]) {
        let wide = Int(ProcessInfo.processInfo.environment["WIDE"] ?? "") ?? 640
        guard a.count > 2, let n = Int(a[1]), let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) else { return }
        let assets = Assets(lib)
        for id in a.dropFirst(2) { autoreleasepool {
            guard let c = lib.cutscenes.first(where: { $0.id == id }) else { return }
            let s = Stage(c, assets); if !s.missing.isEmpty { print(id, "missing", s.missing) }
            for i in 0..<n { let t = c.file.duration * (Double(i) + 0.5) / Double(n); guard let cam = s.camera(t) else { continue }
                if let im = ProcessInfo.processInfo.environment["HOUR"].flatMap({ h in s.city(t, cam, hour: Float(h) ?? 12, weather: .extraSunny) }).flatMap({ CityCheck.picture(SceneFrame(frame: FrameU(), items: s.actors(t), batches: s.batches(t), city: $0), wide, wide * 9 / 16) }) ?? image(width: wide, height: wide * 9 / 16, clear: Stage.clear, { e in Renderer.shared.draw(e, frame: s.frameUniforms(cam, aspect: 16 / 9), lights: s.lights(t), items: s.actors(t), batches: s.batches(t)) }) { write(im, URL(fileURLWithPath: a[0]).appendingPathComponent("\(id.replacingOccurrences(of: "/", with: "-"))_\(String(format: "%02d", i)).png")) } }
        } }
    }

    /// `--pick <cutscene> <fraction> <x> <y>...`: names the surfaces under points (0...1) of a frame, nearest first.
    static func pick(_ a: [String]) {
        guard a.count > 3, let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root), let c = lib.cutscenes.first(where: { $0.id == a[0] }) else { return }
        let s = Stage(c, Assets(lib)), t = c.file.duration * (Double(a[1]) ?? 0); guard let cam = s.camera(t) else { return }
        let inv = cam.viewProj(aspect: 16 / 9).inverse, n = a.dropFirst(2).compactMap { Float($0) }
        for k in stride(from: 0, to: n.count - 1, by: 2) {
            let clip = SIMD4<Float>(n[k] * 2 - 1, 1 - n[k + 1] * 2, 0.5, 1), far = inv * clip
            let at3 = SIMD3<Float>(far.x, far.y, far.z) / far.w, dir = simd_normalize(at3); var hits: [(Float, String)] = []
            func test(_ g: GPUMesh, _ name: String, _ at: (Int) -> simd_float4x4) {
                let v = g.vb.contents().assumingMemoryBound(to: Vertex.self), x = g.ib.contents().assumingMemoryBound(to: UInt16.self)
                func pos(_ i: Int) -> SIMD3<Float> { let q = at(i) * SIMD4<Float>(v[i].px, v[i].py, v[i].pz, 1); return .init(q.x, q.y, q.z) }
                for q in stride(from: 0, to: g.count - 2, by: 3) {
                    let i = Int(x[q]), p0 = pos(i), e1 = pos(Int(x[q + 1])) - p0, e2 = pos(Int(x[q + 2])) - p0, h = simd_cross(dir, e2), d = simd_dot(e1, h); if abs(d) < 1e-9 { continue }
                    let o = cam.eye - p0, u = simd_dot(o, h) / d, w = simd_cross(o, e1), y = simd_dot(dir, w) / d, z = simd_dot(e2, w) / d
                    if u >= 0, y >= 0, u + y <= 1, z > 0.05 { 
                        let alpha = (0..<3).map { b in Int(UnsafeRawPointer(v + Int(x[q + b])).load(fromByteOffset: 35, as: UInt8.self)) }
                        var line = String(format: "%7.2f ", z) + (d > 0 ? "front " : "back  "); line += name + " | " + g.shader + " | " + g.textureName
                        if let p = g.diffuse { line += " \(p.width)x\(p.height) fmt \(p.pixelFormat.rawValue)" } else { line += " NO TEXTURE" }
                        line += " mode \(g.u.mode) blend \(g.blended) alpha \(alpha) uv \((0..<3).map { b in let q = v[Int(x[q + b])]; return String(format: "%.2f,%.2f", q.u, q.v) })"; hits.append((z, line)) }
                }
            }
            for b in s.batches(t) { let m = b.buffer.contents().assumingMemoryBound(to: simd_float4x4.self); for i in 0..<b.count { for g in b.model.meshes { test(g, b.model.name) { _ in m[i] } } } }
            for it in s.actors(t) { for g in it.model.meshes {
                guard let sk = it.model.skeleton, let pose = it.pose else { test(g, it.model.name) { _ in it.world }; continue }
                let v = g.vb.contents().assumingMemoryBound(to: Vertex.self)
                test(g, it.model.name) { i in g.skinned ? it.world * pose[Int(v[i].bones.x)] * sk.inverseBind[Int(v[i].bones.x)] : it.world * pose[min(g.bone, pose.count - 1)] }
            } }
            if ProcessInfo.processInfo.environment["LIST"] != nil, k == 0 { print("eye", cam.eye); for b in s.batches(t) where b.model.name.contains("boat") || b.model.name.contains("ship") { print("drawn", b.model.name, b.count, b.model.meshes.count, b.buffer.contents().load(as: simd_float4x4.self).columns.3) } }
            print("-- \(a[0]) \(n[k]) \(n[k + 1])"); for h in hits.sorted(by: { $0.0 < $1.0 }).prefix(8) { print(h.1) }
        }
    }

    /// `--bone <cutscene> <model> <bone id> <first frame> <count>`: stored rotation next to the resting one.
    static func bone(_ a: [String]) {
        guard a.count > 4, let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root), let c = lib.cutscenes.first(where: { $0.id == a[0] }), let id = Int(a[2]), let f0 = Int(a[3]), let n = Int(a[4]) else { return }
        let assets = Assets(lib)
        for f in f0..<f0 + n { let t = Double(f) / 30, k = c.file.sections.lastIndex { $0.start <= t + 1e-6 } ?? 0, s = c.file.sections[k]
            guard let m = s.models.first(where: { $0.model.lowercased() == a[1].lowercased() }) else { continue }
            let clips = lib.clips(c, section: k), g = Int(((t - s.start) * 30).rounded()), rest = assets.model(m.model, c.episode).skeleton?.bones.first { $0.id == id }?.rot.vector
            print(f, "local", g, "body", clips[m.anim.lowercased()]?.at(g, Track.rotation, id) as Any, "face", m.faceAnim.flatMap { clips[$0.lowercased()]?.at(g, Track.rotation, id) } as Any, "mover", clips[m.anim.lowercased()]?.at(g, Track.moverPosition) as Any, "rest", rest as Any)
        }
    }

    /// `--check <cutscene> <map object> <folder>`: how far each character's face sits from rest, and the pictures an object uses.
    static func check(_ a: [String]) {
        guard a.count > 2, let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root), let c = lib.cutscenes.first(where: { $0.id == a[0] }) else { return }
        for (i, s) in c.file.sections.enumerated() { print("section", i, "at", s.offset, "start", s.start, "removes", s.removed.map { "\($0.1) \($0.0)" }) }
        print("flags", c.file.flags)
        for (i, s) in c.file.sections.enumerated() { print("section", i, s.models.map { "\($0.id) \($0.model)" }.joined(separator: ", ")) }
        let assets = Assets(lib), s = c.file.sections[0], clips = lib.clips(c, section: 0)
        for m in s.models { guard let sk = assets.model(m.model, c.episode).skeleton, let b = clips[m.anim.lowercased()] else { continue }
            let face = m.faceAnim.flatMap { clips[$0.lowercased()] }; var far: [(Float, String)] = [], n = 0
            for x in sk.bones { for k in [b, face].compactMap({ $0 }) { if let p = k.vector(100, Track.position, x.id) { n += 1; far.append((simd_distance(p, x.pos), x.name)) } } }
            far.sort { $0.0 > $1.0 }; print(m.model, "face anim", m.faceAnim ?? "-", face != nil, "bones", sk.bones.count, "moved", n, far.prefix(5).map { "\($0.1) \(String(format: "%.3f", $0.0))" })
        }
        let w = assets.world(c.episode); guard let o = w.object(a[1]) else { return }
        for g in assets.mapModel(o, c.episode).meshes { print("mesh", g.shader, g.textureName, g.diffuse != nil, "mode", g.u.mode, g.count / 3, "triangles") }
        var t: String? = o.txd; while let x = t { if let f = w.files[x + ".wtd"], let r = Resource(f.load()) { for k in Models.textures(r).values where k.name.contains("mural") || k.name.contains("mny") { print(x, k.name, k.width, k.height); if let i = k.image() { write(i, URL(fileURLWithPath: a[2]).appendingPathComponent(k.name + ".png")) } } }; t = w.parent(x) }
        if let f = w.files[o.name + ".wdr"], let r = Resource(f.load()) { for k in Models.embedded(r, 0).values { print("own", k.name); if let i = k.image() { write(i, URL(fileURLWithPath: a[2]).appendingPathComponent(k.name + ".png")) } } }
    }

    /// `--rest <cutscene> <model> <png>`: a character's head in its resting pose, front and side.
    static func rest(_ a: [String]) {
        guard a.count > 2, let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root), let c = lib.cutscenes.first(where: { $0.id == a[0] }) else { return }
        let q = c.file.sections.lazy.compactMap { s in s.models.first { $0.model.lowercased() == a[1].lowercased() }.map { s.variations[$0.id] ?? [] } }.first, g = Assets(lib).model(a[1], c.episode, variation: q ?? [])
        guard let sk = g.skeleton, let h = sk.bones.firstIndex(where: { $0.id == 1205 }) else { return }; let p = sk.bind[h].columns.3
        for (k, turn) in [Float(0), 1.2, .pi].enumerated() {
            let q = simd_quatf(angle: turn, axis: [0, 0, 1]), eye = SIMD3<Float>(p.x, p.y, p.z + 0.05) - q.act([0, 1, 0]) * 0.8
            var f = FrameU(); let cam = ViewCamera(eye: eye, rotation: q, fov: 35); f.viewProj = cam.viewProj(aspect: 1); f.eye = .init(eye, 1)
            if let i = image(width: 700, height: 700, clear: (0.5, 0.5, 0.5), { Renderer.shared.draw($0, frame: f, lights: [], items: [SceneItem(model: g, world: matrix_identity_float4x4, pose: nil)], batches: []) }) { write(i, URL(fileURLWithPath: a[2] + "\(k).png")) }
        }
    }

    /// `--view <cutscene> <seconds> <png> <x> <y> <z> <look x> <look y> <look z>`: the scene from anywhere.
    static func view(_ a: [String]) {
        let n = a.dropFirst(3).compactMap { Float($0) }
        guard n.count == 6, let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root), let c = lib.cutscenes.first(where: { $0.id == a[0] }) else { return }
        let s = Stage(c, Assets(lib)), t = Double(a[1]) ?? 0, eye = SIMD3(n[0], n[1], n[2]), d = simd_normalize(SIMD3(n[3], n[4], n[5]) - eye)
        let cam = ViewCamera(eye: eye, rotation: simd_quatf(angle: atan2(-d.x, d.y), axis: [0, 0, 1]) * simd_quatf(angle: asin(d.z), axis: [1, 0, 0]), fov: 55)
        if let i = image(width: 1280, height: 720, clear: Stage.clear, { Renderer.shared.draw($0, frame: s.frameUniforms(cam, aspect: 16 / 9), lights: s.lights(t), items: s.actors(t), batches: s.batches(t)) }) { write(i, URL(fileURLWithPath: a[2])) }
    }

    /// `--bench <cutscene>...`: time per frame at a full-screen size, split between the processor and the graphics chip.
    static func bench(_ a: [String]) {
        guard let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) else { return }
        let assets = Assets(lib), r = Renderer.shared, w = 2816, h = 1584
        func target(_ f: MTLPixelFormat, _ ms: Bool) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false); d.usage = .renderTarget; d.storageMode = ms ? .memoryless : .private; if ms { d.textureType = .type2DMultisample; d.sampleCount = Renderer.samples }; return r.device.makeTexture(descriptor: d)! }
        let out = target(Renderer.colorFormat, false), color = target(Renderer.colorFormat, true), depth = target(.depth32Float, true)
        for id in a { guard let c = lib.cutscenes.first(where: { $0.id == id }) else { continue }
            let t0 = Date(), s = Stage(c, assets), load = -t0.timeIntervalSinceNow; var pose = 0.0, enc = 0.0, gpu = 0.0, worst = 0.0, n = 0.0
            for i in 0..<40 { let t = c.file.duration * (Double(i) + 0.5) / 40; guard let cam = s.camera(t) else { continue }
                let p = MTLRenderPassDescriptor(), k = p.colorAttachments[0]!; k.texture = color; k.resolveTexture = out; k.loadAction = .clear; k.storeAction = .multisampleResolve
                p.depthAttachment.texture = depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 0; p.depthAttachment.storeAction = .dontCare
                let a0 = CACurrentMediaTime(), items = s.actors(t), lights = s.lights(t), a1 = CACurrentMediaTime()
                let cb = r.queue.makeCommandBuffer()!, e = cb.makeRenderCommandEncoder(descriptor: p)!; r.draw(e, frame: s.frameUniforms(cam, aspect: 16 / 9), lights: lights, items: items, batches: s.batches(t)); e.endEncoding(); let a2 = CACurrentMediaTime(); cb.commit(); cb.waitUntilCompleted()
                if i == 0 { continue }; let g = cb.gpuEndTime - cb.gpuStartTime; pose += a1 - a0; enc += a2 - a1; gpu += g; worst = max(worst, max(a2 - a0, g)); n += 1 }
            var city = 0.0, cityWorst = 0.0; for i in 0..<30 { let t = c.file.duration * (Double(i) + 0.5) / 30; guard let cam = s.camera(t), let cb = r.queue.makeCommandBuffer() else { continue }; let a0 = CACurrentMediaTime()
                SceneFrame(frame: FrameU(), items: s.actors(t), batches: s.batches(t), city: s.city(t, cam, hour: 12, weather: .extraSunny)).draw(cb, to: out, dt: 1 / 60); let a1 = CACurrentMediaTime(); cb.commit(); cb.waitUntilCompleted(); if i == 0 { continue }; let g = max(a1 - a0, cb.gpuEndTime - cb.gpuStartTime); city += g / 29; cityWorst = max(cityWorst, g) }
            print(id, String(format: "in the city's light %.1f ms, worst %.1f ms", city * 1000, cityWorst * 1000)); let b = s.batches(0), tri = b.reduce(0) { $0 + $1.count * $1.model.meshes.reduce(0) { $0 + $1.count / 3 } }
            print(id, String(format: "load %.1f s | pose %.1f ms, encode %.1f ms, gpu %.1f ms, worst %.1f ms", load, pose / n * 1000, enc / n * 1000, gpu / n * 1000, worst * 1000), "| map models", b.count, "meshes", b.reduce(0) { $0 + $1.model.meshes.count }, "triangles", tri)
        }
    }

    /// `--motion <cutscene>...`: looks for limbs that snap, freeze or lack animation.
    static func motion(_ a: [String]) {
        guard let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) else { return }
        let assets = Assets(lib)
        for id in a { guard let c = lib.cutscenes.first(where: { $0.id == id }) else { continue }
            let s = Stage(c, assets, surroundings: false), n = Int(c.file.duration * 30); var last: [Int: [simd_quatf]] = [:], lastCam: ViewCamera?, snaps: [String: [(Int, Float)]] = [:], moved: [String: Float] = [:]
            print("==", id, n, "frames", c.file.sections.count, "sections at", c.file.sections.map { Int($0.start * 30) })
            for f in 0..<n { let t = Double(f) / 30, cam = s.camera(t), items = s.actors(t), names = s.actorNames(t)
                let cut = lastCam.map { l in cam.map { simd_distance($0.eye, l.eye) > 0.35 || abs(simd_dot($0.rotation, l.rotation)) < 0.996 } ?? true } ?? true; lastCam = cam
                var now: [Int: [simd_quatf]] = [:]
                for (k, it) in items.enumerated() { guard let sk = it.model.skeleton, let p = it.pose else { continue }
                    let q = p.enumerated().map { i, m -> simd_quatf in let r = simd_quatf(simd_float3x3(simd_normalize(m.columns.0.xyz), simd_normalize(m.columns.1.xyz), simd_normalize(m.columns.2.xyz))); let b = sk.bones[i].parent
                        return b >= 0 ? simd_quatf(simd_float3x3(simd_normalize(p[b].columns.0.xyz), simd_normalize(p[b].columns.1.xyz), simd_normalize(p[b].columns.2.xyz))).inverse * r : r }
                    if let o = last[k], o.count == q.count { for i in q.indices { let d = 2 * acos(min(1, abs(simd_dot(o[i], q[i])))) * 180 / .pi, key = names[k] + " " + sk.bones[i].name + " \(sk.bones[i].id)"
                        moved[key, default: 0] += d; if d > 25 { snaps[key, default: []].append((f, cut ? -d : d)) } } }
                    now[k] = q }
                last = now }
            print("snaps inside a shot:"); for (k, v) in snaps.sorted(by: { $0.key < $1.key }) { let w = v.filter { $0.1 > 0 }; if !w.isEmpty { print("  ", k, w.count, w.prefix(8).map { "\($0.0):\(Int($0.1))" }) } }
            let still = moved.filter { $0.value < 0.5 }.map(\.key).sorted(); print("never move:", still.count, still.prefix(150).joined(separator: ", "))
        }
    }
}
private extension SIMD4<Float> { var xyz: SIMD3<Float> { .init(x, y, z) } }
