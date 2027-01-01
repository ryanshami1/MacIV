import Foundation
import ModelIO
import simd

/// A 3D model from outside the game, in the game's directions: X right, Y forward, Z up.
struct Shape: Sendable {
    struct Corner: Hashable, Sendable { var p: SIMD3<Float>, n: SIMD3<Float>, t: SIMD2<Float> }
    struct Group: Sendable { var name: String, material: String; var corners: [Corner] = [], faces: [Int] = [] }
    struct Look: Sendable { var color = SIMD3<Float>(repeating: 0.8), picture: URL? }
    var groups: [Group] = [], looks: [String: Look] = [:]
    var triangles: Int { groups.reduce(0) { $0 + $1.faces.count / 3 } }
    var bounds: (SIMD3<Float>, SIMD3<Float>) { var lo = SIMD3<Float>(repeating: .infinity), hi = -lo; for g in groups { for c in g.corners { lo = min(lo, c.p); hi = max(hi, c.p) } }; return (lo, hi) }
    static let kinds = ["obj", "usdz", "usd", "usda", "usdc", "stl", "ply", "abc"]

    static func read(_ u: URL, zUp: Bool = false) throws -> Shape {
        var s = u.pathExtension.lowercased() == "obj" ? try obj(u) : try other(u); s.groups.removeAll { $0.faces.count < 3 }
        guard !s.groups.isEmpty else { throw ViewerError("There's no surface in \(u.lastPathComponent).") }
        for g in s.groups.indices { for i in s.groups[g].corners.indices { var c = s.groups[g].corners[i]; if !zUp { c.p = .init(c.p.x, -c.p.z, c.p.y); c.n = .init(c.n.x, -c.n.z, c.n.y) }; guard c.p.x.isFinite, c.p.y.isFinite, c.p.z.isFinite else { throw ViewerError("\(u.lastPathComponent) has corners that aren't numbers.") }; s.groups[g].corners[i] = c }
            if s.groups[g].corners.contains(where: { simd_length_squared($0.n) < 0.01 }) { smooth(&s.groups[g]) } }
        return s
    }
    private static func smooth(_ g: inout Group) {
        var sum: [SIMD3<Float>: SIMD3<Float>] = [:]; for i in stride(from: 0, to: g.faces.count - 2, by: 3) { let q = (0..<3).map { g.corners[g.faces[i + $0]].p }, n = simd_cross(q[1] - q[0], q[2] - q[0]); for x in q { sum[x, default: .zero] += n } }
        for i in g.corners.indices where simd_length_squared(g.corners[i].n) < 0.01 { let n = sum[g.corners[i].p] ?? [0, 0, 1]; g.corners[i].n = simd_length(n) > 1e-12 ? simd_normalize(n) : [0, 0, 1] }
    }

    private static func obj(_ u: URL) throws -> Shape {
        guard let d = try? Data(contentsOf: u) else { throw ViewerError("\(u.lastPathComponent) couldn't be read.") }
        var out = Shape(), v: [SIMD3<Float>] = [], t: [SIMD2<Float>] = [], n: [SIMD3<Float>] = [], name = "", mat = "", g: [String: Int] = [:], seen: [[SIMD3<Int32>: Int]] = []
        d.withUnsafeBytes { raw in let b = raw.bindMemory(to: UInt8.self); var i = 0; let e = b.count
            func word() -> Range<Int>? { while i < e, b[i] == 32 || b[i] == 9 || b[i] == 13 { i += 1 }; guard i < e, b[i] != 10 else { return nil }; let s = i; while i < e, b[i] > 32 { i += 1 }; return s..<i }
            func number() -> Float { word().flatMap { r in Float(String(decoding: b[r], as: UTF8.self)) } ?? 0 }
            func rest() -> String { while i < e, b[i] == 32 || b[i] == 9 { i += 1 }; let s = i; while i < e, b[i] != 10, b[i] != 13 { i += 1 }; return String(decoding: b[s..<i], as: UTF8.self).trimmingCharacters(in: .whitespaces) }
            while i < e {
                if let w = word() { switch String(decoding: b[w], as: UTF8.self) {
                    case "v": let x = number(), y = number(), z = number(); v.append(.init(x, y, z))
                    case "vt": let x = number(), y = number(); t.append(.init(x, 1 - y))
                    case "vn": let x = number(), y = number(), z = number(); n.append(.init(x, y, z))
                    case "g", "o": name = rest()
                    case "usemtl": mat = rest()
                    case "mtllib": for (k, x) in looks(u.deletingLastPathComponent().appendingPathComponent(rest())) { out.looks[k] = x }
                    case "f":
                        let key = name + "\n" + mat; let at = g[key] ?? { out.groups.append(Group(name: name, material: mat)); seen.append([:]); g[key] = out.groups.count - 1; return out.groups.count - 1 }(); var l: [Int] = []
                        while let r = word() { var q = SIMD3<Int32>(repeating: 0); for (k, x) in b[r].split(separator: 47, maxSplits: 2, omittingEmptySubsequences: false).enumerated() { let z = Int32(String(decoding: x, as: UTF8.self)) ?? 0; q[k] = z < 0 ? Int32([v.count, t.count, n.count][k]) + z + 1 : z }
                            guard q.x > 0, Int(q.x) <= v.count else { continue }
                            if let k = seen[at][q] { l.append(k) } else { let k = out.groups[at].corners.count; out.groups[at].corners.append(.init(p: v[Int(q.x) - 1], n: q.z > 0 && Int(q.z) <= n.count ? n[Int(q.z) - 1] : .zero, t: q.y > 0 && Int(q.y) <= t.count ? t[Int(q.y) - 1] : .zero)); seen[at][q] = k; l.append(k) } }
                        if l.count > 2 { for k in 1..<l.count - 1 { out.groups[at].faces += [l[0], l[k], l[k + 1]] } }
                    default: break } }
                while i < e, b[i] != 10 { i += 1 }; i += 1
            } }
        return out
    }
    private static func looks(_ u: URL) -> [String: Look] {
        var out: [String: Look] = [:], name = ""; for l in ((try? String(contentsOf: u, encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline) {
            let w = l.trimmingCharacters(in: .whitespaces).split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init); guard w.count == 2 else { continue }; let x = w[1].trimmingCharacters(in: .whitespaces)
            switch w[0].lowercased() { case "newmtl": name = x; out[x] = Look()
            case "kd": let c = x.split(separator: " ").compactMap { Float($0) }; if c.count > 2 { out[name]?.color = .init(c[0], c[1], c[2]) }
            case "map_kd":      // the name can follow options and can hold spaces
                let f = (x.hasPrefix("-") ? x.split(separator: " ").last.map(String.init) ?? x : x).replacingOccurrences(of: "\\", with: "/"), near = u.deletingLastPathComponent()
                out[name]?.picture = [near.appendingPathComponent(f), near.appendingPathComponent((f as NSString).lastPathComponent), URL(fileURLWithPath: f)].first { FileManager.default.fileExists(atPath: $0.path) }
            default: break } }
        return out
    }
    private static func other(_ u: URL) throws -> Shape {
        guard MDLAsset.canImportFileExtension(u.pathExtension) else { throw ViewerError("MacIV reads \(kinds.map { "." + $0 }.joined(separator: ", ")) models.") }
        let a = MDLAsset(url: u); a.loadTextures(); var out = Shape(); let up = a.upAxis.z > 0.5
        for case let m as MDLMesh in a.childObjects(of: MDLMesh.self) as? [MDLMesh] ?? [] {
            guard let p = m.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3) else { continue }; let n = m.vertexAttributeData(forAttributeNamed: MDLVertexAttributeNormal, as: .float3), t = m.vertexAttributeData(forAttributeNamed: MDLVertexAttributeTextureCoordinate, as: .float2), at = MDLTransform.globalTransform(with: m, atTime: 0)
            func f(_ d: MDLVertexAttributeData, _ i: Int, _ k: Int) -> Float { d.dataStart.loadUnaligned(fromByteOffset: i * d.stride + 4 * k, as: Float.self) }
            let c = (0..<m.vertexCount).map { i -> Corner in let q = at * SIMD4<Float>(f(p, i, 0), f(p, i, 1), f(p, i, 2), 1), z = n.map { at * SIMD4<Float>(f($0, i, 0), f($0, i, 1), f($0, i, 2), 0) } ?? .zero; func turn(_ x: SIMD4<Float>) -> SIMD3<Float> { up ? .init(x.x, x.z, -x.y) : .init(x.x, x.y, x.z) }; let nn = turn(z); return Corner(p: turn(q), n: simd_length(nn) > 1e-6 ? simd_normalize(nn) : .zero, t: t.map { .init(f($0, i, 0), 1 - f($0, i, 1)) } ?? .zero) }
            for case let s as MDLSubmesh in m.submeshes ?? [] {
                guard let s = s.geometryType == .triangles ? s : MDLSubmesh(mdlSubmesh: s, indexType: .uInt32, geometryType: .triangles) else { continue }; let b = s.indexBuffer(asIndexType: .uInt32).map(); var g = Group(name: m.name, material: s.material?.name ?? ""), map: [Int: Int] = [:]
                for i in 0..<s.indexCount { let k = Int(b.bytes.loadUnaligned(fromByteOffset: 4 * i, as: UInt32.self)); guard k < c.count else { continue }; if map[k] == nil { map[k] = g.corners.count; g.corners.append(c[k]) }; g.faces.append(map[k]!) }
                g.faces.removeLast(g.faces.count % 3); if let x = s.material { var l = Look(); if let q = x.property(with: .baseColor) { if q.type == .float3 { l.color = q.float3Value } else if q.type == .float4 { let v = q.float4Value; l.color = .init(v.x, v.y, v.z) } else if q.type == .URL { l.picture = q.urlValue } else if q.type == .texture, let i = q.textureSamplerValue?.texture?.imageFromTexture()?.takeUnretainedValue() { let f = FileManager.default.temporaryDirectory.appendingPathComponent("maciv-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); let w = f.appendingPathComponent(Exporter.safe(x.name.isEmpty ? "picture" : x.name) + ".png"); i.write(w); l.picture = w } else if q.type == .string, let v = q.stringValue { let w = u.deletingLastPathComponent().appendingPathComponent(v); if FileManager.default.fileExists(atPath: w.path) { l.picture = w } } }; out.looks[x.name] = l }
                out.groups.append(g) } }
        return out
    }

    mutating func change(_ f: (SIMD3<Float>) -> SIMD3<Float>, _ turn: (SIMD3<Float>) -> SIMD3<Float> = { $0 }) { for g in groups.indices { for i in groups[g].corners.indices { groups[g].corners[i].p = f(groups[g].corners[i].p); groups[g].corners[i].n = turn(groups[g].corners[i].n) } } }

    /// Fewer triangles for far away: corners that share a small cube become one.
    func simpler(_ share: Float) -> Shape {
        guard share < 0.95 else { return self }; let want = max(12, Int(Float(triangles) * share)), (lo, hi) = bounds, size = max(1e-4, simd_length(hi - lo)); var a: Float = 1e-4, b: Float = 0.5, best = clustered(size * b, lo, share > 0.15)
        for _ in 0..<9 { let m = (a * b).squareRoot(), s = clustered(size * m, lo, share > 0.15); if s.triangles > want { a = m } else { b = m; best = s } }; return best.triangles > 0 ? best : self
    }
    private func clustered(_ cell: Float, _ lo: SIMD3<Float>, _ sides: Bool) -> Shape {
        var out = self; out.groups = groups.compactMap { g in
            var at: [SIMD4<Int32>: Int] = [:], n = Group(name: g.name, material: g.material), sum: [Float] = [], map: [Int] = []
            for c in g.corners { let q = (c.p - lo) / cell, side = !sides ? 0 : Int32(abs(c.n.x) > 0.6 ? (c.n.x > 0 ? 1 : 2) : abs(c.n.y) > 0.6 ? (c.n.y > 0 ? 3 : 4) : c.n.z > 0 ? 5 : 6), k = SIMD4<Int32>(Int32(q.x), Int32(q.y), Int32(q.z), side)
                if let i = at[k] { n.corners[i].p += c.p; n.corners[i].n += c.n; sum[i] += 1; map.append(i) } else { at[k] = n.corners.count; map.append(n.corners.count); n.corners.append(c); sum.append(1) } }
            for i in n.corners.indices { n.corners[i].p /= sum[i]; let l = simd_length(n.corners[i].n); n.corners[i].n = l > 1e-6 ? n.corners[i].n / l : [0, 0, 1] }
            for i in stride(from: 0, to: g.faces.count - 2, by: 3) { let q = (0..<3).map { map[g.faces[i + $0]] }; if n.corners[q[0]].p != n.corners[q[1]].p, n.corners[q[1]].p != n.corners[q[2]].p, n.corners[q[0]].p != n.corners[q[2]].p { n.faces += q } }
            return n.faces.isEmpty ? nil : n }
        return out
    }
}
