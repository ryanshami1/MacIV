import Foundation
import simd

/// The solid surfaces around a point, sorted into squares, for finding what a click hits and where feet go.
final class Ground: @unchecked Sendable {
    static let reach: Float = 170
    private static let cell: Float = 4, side = 86
    let centre: SIMD3<Float>
    private var a: [SIMD3<Float>] = [], b: [SIMD3<Float>] = [], c: [SIMD3<Float>] = [], start: [Int32] = [], list: [Int32] = []
    private let corner: SIMD2<Float>
    var count: Int { a.count }

    init(_ batches: [StaticBatch], around eye: SIMD3<Float>) {
        centre = eye; let n = Self.side, s = Self.cell; corner = .init(eye.x, eye.y) - Float(n) * s / 2
        let low = corner, high = corner + Float(n) * s; var jobs: [(GPUMesh, simd_float4x4)] = []
        for m in batches where m.model.hours == 0xFFFFFF || m.model.hours & 0x1000 != 0 {
            let at = m.buffer.contents().assumingMemoryBound(to: simd_float4x4.self)
            for i in 0..<m.count { let q = m.bounds[i]; guard q.x + q.w > low.x, q.y + q.w > low.y, q.x - q.w < high.x, q.y - q.w < high.y else { continue }
                for g in m.model.meshes where !g.blended && !g.shader.contains("tree") { jobs.append((g, at[i])) } }
        }
        var parts = [[(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]](repeating: [], count: jobs.count); let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: jobs.count) { j in
            let (g, m) = jobs[j], v = g.vb.contents().assumingMemoryBound(to: Vertex.self), x = g.ib.contents().assumingMemoryBound(to: UInt16.self); var out: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
            let p = (0..<g.vertexCount).map { i -> SIMD3<Float> in let q = m * SIMD4<Float>(v[i].px, v[i].py, v[i].pz, 1); return .init(q.x, q.y, q.z) }
            for t in stride(from: 0, to: g.count - 2, by: 3) { let q = (p[Int(x[t])], p[Int(x[t + 1])], p[Int(x[t + 2])]), lo = simd_min(simd_min(q.0, q.1), q.2), hi = simd_max(simd_max(q.0, q.1), q.2)
                if hi.x > low.x, hi.y > low.y, lo.x < high.x, lo.y < high.y { out.append(q) } }
            lock.lock(); parts[j] = out; lock.unlock()
        }
        let all = parts.reduce(0) { $0 + $1.count }; a.reserveCapacity(all); b.reserveCapacity(all); c.reserveCapacity(all); for p in parts { for q in p { a.append(q.0); b.append(q.1); c.append(q.2) } }
        func span(_ i: Int) -> (Int, Int, Int, Int) { let lo = simd_min(simd_min(a[i], b[i]), c[i]), hi = simd_max(simd_max(a[i], b[i]), c[i]); func f(_ x: Float, _ o: Float) -> Int { max(0, min(n - 1, Int(((x - o) / s).rounded(.down)))) }; return (f(lo.x, low.x), f(hi.x, low.x), f(lo.y, low.y), f(hi.y, low.y)) }
        start = [Int32](repeating: 0, count: n * n + 1)
        for i in 0..<all { let q = span(i); for y in q.2...q.3 { for x in q.0...q.1 { start[y * n + x + 1] += 1 } } }
        for i in 0..<n * n { start[i + 1] += start[i] }
        var fill = start; list = [Int32](repeating: 0, count: Int(start[n * n]))
        for i in 0..<all { let q = span(i); for y in q.2...q.3 { for x in q.0...q.1 { let k = y * n + x; list[Int(fill[k])] = Int32(i); fill[k] += 1 } } }
    }

    /// The first surface along a line: how far, and which way it faces.
    func hit(_ from: SIMD3<Float>, _ dir: SIMD3<Float>, _ far: Float) -> (Float, SIMD3<Float>)? {
        let n = Self.side, s = Self.cell; var best = far, normal: SIMD3<Float>?
        var x = Int(((from.x - corner.x) / s).rounded(.down)), y = Int(((from.y - corner.y) / s).rounded(.down)); let sx = dir.x > 0 ? 1 : -1, sy = dir.y > 0 ? 1 : -1
        func edge(_ i: Int, _ step: Int, _ o: Float, _ p: Float, _ d: Float) -> Float { abs(d) < 1e-7 ? .infinity : (o + Float(i + (step > 0 ? 1 : 0)) * s - p) / d }
        var tx = edge(x, sx, corner.x, from.x, dir.x), ty = edge(y, sy, corner.y, from.y, dir.y); let dx = abs(dir.x) < 1e-7 ? Float.infinity : s / abs(dir.x), dy = abs(dir.y) < 1e-7 ? Float.infinity : s / abs(dir.y); var t: Float = 0
        while x >= 0, y >= 0, x < n, y < n, t < best {
            for k in start[y * n + x]..<start[y * n + x + 1] { let i = Int(list[Int(k)]), e1 = b[i] - a[i], e2 = c[i] - a[i], h = simd_cross(dir, e2), d = simd_dot(e1, h); if abs(d) < 1e-9 { continue }
                let o = from - a[i], u = simd_dot(o, h) / d; if u < 0 || u > 1 { continue }; let q = simd_cross(o, e1), w = simd_dot(dir, q) / d; if w < 0 || u + w > 1 { continue }
                let z = simd_dot(e2, q) / d; if z > 0.001, z < best { best = z; normal = simd_cross(e1, e2) } }
            if tx < ty { t = tx; tx += dx; x += sx } else { t = ty; ty += dy; y += sy }
        }
        return normal.map { let u = simd_normalize($0); return (best, simd_dot(u, dir) > 0 ? -u : u) }
    }
    func below(_ p: SIMD3<Float>, _ far: Float = 400) -> Float? { hit(p, [0, 0, -1], far).map { p.z - $0.0 } }
}
