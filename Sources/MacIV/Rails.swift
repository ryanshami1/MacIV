import Foundation
import simd

/// The trains' lines from the game's own files: points along the rails, and where the stations are. The subway goes round and round, the cable cars go there and back.
struct Rails: Sendable {
    struct Track: Sendable {
        let name: String, points: [SIMD3<Float>], far: [Float], stops: [Float], loop: Bool; var length: Float { far.last ?? 0 }
        init?(_ u: URL, loop: Bool) {
            guard let t = try? String(contentsOf: u, encoding: .isoLatin1) else { return nil }; name = u.deletingPathExtension().lastPathComponent; self.loop = loop; var p: [SIMD3<Float>] = [], f: [Float] = [], s: [Float] = []
            for l in t.split(whereSeparator: \.isNewline).dropFirst() { let w = l.split(whereSeparator: { $0 == " " || $0 == "\t" }); guard w.count >= 4, let x = Float(w[0]), let y = Float(w[1]), let z = Float(w[2]) else { continue }; let q = SIMD3<Float>(x, y, z), d = p.last.map { simd_distance($0, q) } ?? 0; if !p.isEmpty, d < 0.01 { continue }; f.append((f.last ?? 0) + d); p.append(q); if w[3] != "0" { s.append(f.last!) } }
            guard p.count > 3 else { return nil }; if loop, simd_distance(p[0], p[p.count - 1]) > 0.01 { f.append(f.last! + simd_distance(p[0], p[p.count - 1])); p.append(p[0]) }; points = p; far = f; stops = s
        }
        /// Brings a distance back onto the line.
        func wrap(_ s: Float) -> Float { guard loop else { return max(0, min(length, s)) }; let r = s.truncatingRemainder(dividingBy: length); return r < 0 ? r + length : r }
        func at(_ s: Float) -> SIMD3<Float> { let s = wrap(s); var a = 0, b = far.count - 1; while b - a > 1 { let m = (a + b) / 2; if far[m] <= s { a = m } else { b = m } }; return points[a] + (points[b] - points[a]) * ((s - far[a]) / max(0.001, far[b] - far[a])) }
        /// A car stands on two points of the rail, so it follows bends and slopes by itself.
        func car(_ s: Float, _ half: Float = 7.4) -> (at: SIMD3<Float>, yaw: Float, pitch: Float) { let a = at(s + half), b = at(s - half), d = a - b; return ((a + b) / 2, atan2(-d.x, d.y), atan2(d.z, max(0.01, simd_length(SIMD2(d.x, d.y))))) }
        func nearest(_ p: SIMD3<Float>) -> (s: Float, off: Float) { var best = (s: Float(0), off: Float.infinity); for i in 1..<points.count { let a = points[i - 1], d = points[i] - a, l = simd_length(d), t = max(0, min(1, simd_dot(p - a, d) / max(0.001, l * l))), o = simd_distance(p, a + d * t); if o < best.off { best = (far[i - 1] + l * t, o) } }; return best }
        /// How far it is to the next station from here, going forward.
        func ahead(_ s: Float) -> Float { stops.map { wrap($0 - s) }.filter { $0 > 0.05 }.min() ?? .infinity }
    }
    struct Train: Sendable { let track: Int, cars: Int; var s: Float, speed: Float = 14, wait: Float = 0, back = false, clear: Float = 0 }
    let tracks: [Track]; static let long: Float = 17.9

    init(_ root: URL) {
        let d = root.appendingPathComponent("common/data/paths")
        tracks = ["TracksBronx", "TracksBronx2", "TracksQueens", "TracksQueens2"].compactMap { Track(d.appendingPathComponent($0 + ".dat"), loop: true) } + ["CableCar_northern", "CableCar_southern"].compactMap { Track(d.appendingPathComponent($0 + ".dat"), loop: false) }
    }
    /// Trains spread evenly over the lines.
    func timetable() -> [Train] { tracks.indices.flatMap { i -> [Train] in let t = tracks[i]; if !t.loop { return [Train(track: i, cars: 1, s: i % 2 == 0 ? 0 : t.length, speed: 0, back: i % 2 == 1)] }; let n = max(2, Int(t.length / 1500)); return (0..<n).map { Train(track: i, cars: 4, s: t.length * (Float($0) + 0.35) / Float(n)) } } }
    func step(_ all: inout [Train], _ dt: Float) {
        for i in all.indices { let t = tracks[all[i].track]
            if !t.loop { if all[i].wait > 0 { all[i].wait -= dt; continue }; let left = all[i].back ? all[i].s : t.length - all[i].s; go(&all[i], left, 6, 0.8, dt); all[i].s += (all[i].back ? -1 : 1) * all[i].speed * dt; if left < 0.4 { all[i].speed = 0; all[i].wait = 14; all[i].back.toggle(); all[i].s = max(0, min(t.length, all[i].s)) }; continue }
            var room = Float.infinity; for j in all.indices where j != i && all[j].track == all[i].track { room = min(room, t.wrap(all[j].s - all[i].s) - Float(all[i].cars) * Self.long - 30) }
            Self.ride(&all[i], t, dt, room: room)
        }
    }
    /// Moves a train on, with a stop at every station.
    static func ride(_ r: inout Train, _ t: Track, _ dt: Float, room: Float = .infinity) {
        if r.wait > 0 { r.wait -= dt; r.speed = 0; return }; let stop = r.clear > 0 ? Float.infinity : t.ahead(r.s); r.clear = max(0, r.clear - r.speed * dt); let was = r.speed
        go(&r, max(0, min(stop, room)), 17, 1.2, dt); let by = r.speed * dt; if stop < max(0.5, by) { r.s = t.wrap(r.s + stop); r.speed = 0; r.wait = 11; r.clear = 30 } else { r.s = t.wrap(r.s + (was + r.speed) / 2 * dt) }
    }
    private func go(_ r: inout Train, _ left: Float, _ top: Float, _ pull: Float, _ dt: Float) { Self.go(&r, left, top, pull, dt) }
    private static func go(_ r: inout Train, _ left: Float, _ top: Float, _ pull: Float, _ dt: Float) { let want = min(top, left.isFinite ? sqrt(2 * pull * max(0, left)) + 0.2 : top); r.speed = max(0, r.speed + max(-pull * 1.6 * dt, min(pull * dt, want - r.speed))) }
}
