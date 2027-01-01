import Foundation
import simd

enum Weather: Int, CaseIterable, Codable, Identifiable { case extraSunny, sunny, windy, cloudy, rain, drizzle, foggy, lightning
    var id: Int { rawValue }
    var title: String { ["clear", "sunny", "windy", "cloudy", "rain", "drizzle", "fog", "storm"][rawValue] }
    /// How much of the sky is cloud, and how far one can see; the game's scripts hold these rather than its tables.
    var cover: Float { [0.12, 0.3, 0.42, 0.72, 0.9, 0.8, 0.75, 0.95][rawValue] }
    var sight: Float { self == .foggy ? 420 : self == .rain || self == .lightning ? 1100 : 2600 }
}

/// The light at one moment, in the game's own units.
struct Light24 {
    var ambient0 = SIMD3<Float>(), ambient1 = SIMD3<Float>(), sun = SIMD3<Float>()
    var corona = SIMD3<Float>(), sky = SIMD3<Float>(), west = SIMD3<Float>(), east = SIMD3<Float>(), edge = SIMD3<Float>(), cloud = SIMD3<Float>()
    var water = SIMD4<Float>(), correct = SIMD3<Float>(repeating: 1)
    var sunSize: Float = 1, sunPower: Float = 0, skyPower: Float = 1, skyExposure: Float = 1, azimuthHeight: Float = 1, azimuthStrength: Float = 0, stars: Float = 0
    var fogStart: Float = 70, exposure: Float = 0.2, threshold: Float = 0, grey: Float = 0.6, bloom: Float = 2, lumMin: Float = 1.5, lumMax: Float = 256
    var near = SIMD3<Float>(1, 1, 1), far = SIMD3<Float>(1, 1, 1), depth = SIMD2<Float>(16, 128)     // saturation, contrast, gamma
}

/// Reads the game's own table of light by hour and weather (timecyc.dat).
struct TimeCycle: Sendable {
    private let rows: [[Float]]
    private static let hours: [Float] = [0, 5, 6, 7, 9, 12, 18, 19, 20, 21, 22, 24]
    init?(_ u: URL) {
        guard let t = try? String(contentsOf: u, encoding: .isoLatin1) else { return nil }; self.init(t)
    }
    init?(_ t: String) {
        rows = t.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("/") }.map { $0.split(whereSeparator: \.isWhitespace).compactMap { Float($0) } }.filter { $0.count >= 120 }
        if rows.count < Weather.allCases.count * 11 { return nil }
    }
    func at(_ hour: Float, _ w: Weather) -> Light24 {
        let h = hour - floor(hour / 24) * 24, k = max(0, (Self.hours.lastIndex { $0 <= h } ?? 0)), i = min(k, 10), a = rows[w.rawValue * 11 + i], b = rows[w.rawValue * 11 + (i + 1) % 11], f = (h - Self.hours[i]) / (Self.hours[i + 1] - Self.hours[i])
        func v(_ c: Int) -> Float { a[c] + (b[c] - a[c]) * f }
        func rgb(_ c: Int, _ s: Float = 1 / 255) -> SIMD3<Float> { .init(v(c), v(c + 1), v(c + 2)) * s }
        var o = Light24()
        o.ambient0 = rgb(0) * v(58); o.ambient1 = rgb(3) * v(59); o.sun = rgb(6) * v(57); o.corona = rgb(18); o.sunSize = v(21); o.sunPower = v(61)
        o.fogStart = v(24); o.water = .init(rgb(31), v(34) / 255); o.exposure = v(35); o.threshold = v(36); o.grey = v(37); o.bloom = v(38); o.correct = rgb(39) * 2
        o.near = .init(v(45), v(46), v(47)); o.far = .init(v(48), v(49), v(50)); o.depth = .init(v(51), max(v(52), v(51) + 1)); o.lumMin = v(53); o.lumMax = v(54)
        o.skyPower = v(60); o.skyExposure = v(63); o.sky = rgb(64, 1); o.west = rgb(67, 1); o.east = rgb(70, 1); o.edge = rgb(73, 1); o.azimuthHeight = v(77); o.azimuthStrength = v(78); o.cloud = rgb(81, 1); o.stars = v(115)
        return o
    }
    /// Which way the main light comes from: the sun from six to about eight in the evening, then the moon.
    static func sun(_ hour: Float) -> SIMD3<Float> {
        let h = hour - floor(hour / 24) * 24, day = h >= 5.5 && h < 20.5, p = day ? (h - 5.5) / 15 : (h < 5.5 ? h + 3.5 : h - 20.5) / 9, a = p * .pi
        return simd_normalize(.init(cos(a), -0.42, max(0.06, sin(a) * (day ? 1.05 : 0.9))))
    }
    /// 1 while street lamps and windows are lit.
    static func night(_ hour: Float) -> Float { let h = hour - floor(hour / 24) * 24; func s(_ a: Float, _ b: Float) -> Float { let t = max(0, min(1, (h - a) / (b - a))); return t * t * (3 - 2 * t) }; return h < 12 ? 1 - s(5.5, 6.6) : s(19, 20.3) }
}

/// A lamp stored in a model.
struct Lamp { let at: SIMD3<Float>, aim: SIMD3<Float>, color: SIMD3<Float>, range: Float, power: Float, corona: Float, cone: Float, spot: Bool, signal: Bool }
extension Models {
    static func lamps(_ r: Resource, _ d: Int) -> [Lamp] {
        guard let p = r.ptr(d + 0x80) else { return [] }; return lamps(r, p, r.v.short(d + 0x84)).map(\.0)
    }
    /// Lamps on things that break: each belongs to a piece.
    static func pieceLamps(_ r: Resource, _ s: Skeleton?) -> [Lamp] {
        guard let p = r.ptr(0x210) else { return [] }
        return lamps(r, p, r.v.short(0x214)).map { l, id in
            guard let s, let b = s.bones.firstIndex(where: { $0.id == id }) else { return l }; let m = s.bind[b], q = m * SIMD4<Float>(l.at, 1), a = m * SIMD4<Float>(l.aim, 0)
            return Lamp(at: .init(q.x, q.y, q.z), aim: .init(a.x, a.y, a.z), color: l.color, range: l.range, power: l.power, corona: l.corona, cone: l.cone, spot: l.spot, signal: l.signal)
        }
    }
    private static func lamps(_ r: Resource, _ p: Int, _ n: Int) -> [(Lamp, Int)] {
        let v = r.v; guard n > 0, n < 256 else { return [] }
        return (0..<n).compactMap { i in
            let o = p + i * 0x6C, c = v.u32(o + 40), aim = v.vec3(o + 16), range = v.f32(o + 56), power = v.f32(o + 60)
            guard range > 0.1, range < 500, power > 0, power < 1000, simd_length(aim) > 0.1, simd_length(aim) < 2 else { return nil }
            return (Lamp(at: v.vec3(o + 4), aim: simd_normalize(aim), color: .init(Float(c & 255), Float(c >> 8 & 255), Float(c >> 16 & 255)) / 255, range: range, power: power, corona: v.f32(o + 64), cone: max(5, min(89, v.f32(o + 72))), spot: v.u32(o + 88)   >> 24 == 2, signal: v.u32(o + 88) & 255 == 7), v.short(o + 0x68))
        }
    }
}

/// The game's sheets of water (water.dat): four corners each.
enum Water {
    static func read(_ u: URL) -> [SIMD4<Float>] {
        guard let t = try? String(contentsOf: u, encoding: .isoLatin1) else { return [] }
        var out: [SIMD4<Float>] = [], lo = SIMD2<Float>(repeating: 1e9), hi = -lo
        func quad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>) { for q in [a, b, c, c, b, d] { out.append(.init(q, 1)) } }
        for l in t.split(whereSeparator: \.isNewline) {
            let n = l.split(whereSeparator: \.isWhitespace).compactMap { Float($0) }; guard n.count >= 28 else { continue }
            let c = (0..<4).map { SIMD3<Float>(n[$0 * 7], n[$0 * 7 + 1], n[$0 * 7 + 2]) }; if c[0] == c[3] { continue }
            quad(c[0], c[1], c[2], c[3]); if abs(c[0].z) < 0.5 { for q in c { lo = min(lo, .init(q.x, q.y)); hi = max(hi, .init(q.x, q.y)) } }
        }
        guard lo.x < hi.x else { return out }
        // The game's sea stops at the edge of the map; carry it on to the horizon.
        let e: Float = 9000
        func strip(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float) { quad(.init(x0, y0, 0), .init(x1, y0, 0), .init(x0, y1, 0), .init(x1, y1, 0)) }
        strip(-e, -e, e, lo.y); strip(-e, hi.y, e, e); strip(-e, lo.y, lo.x, hi.y); strip(hi.x, lo.y, e, hi.y)
        return out
    }
}
