import Foundation
import simd

/// How a mouth moves through a recording. The game's files don't say which sound is spoken when, so it is worked out by listening:
/// how loud the voice is opens the mouth, and how bright or dark it sounds picks one of the game's own mouth shapes.
struct Mouth: Sendable {
    static let shapes = ["a", "e", "ouwq", "lth", "s", "fv", "mbp"], rate = 60.0
    /// How much of each shape there is, sixty times a second.
    let steps: [[Float]]
    init(_ s: Sound) {
        let hop = max(1, s.rate / Self.rate), n = Int(Double(s.left.count) / hop), x = s.left; guard n > 2, s.rate > 4000 else { steps = []; return }
        // Four bands: hum, open, front vowels, hiss.
        func pole(_ f: Double) -> Float { Float(1 - exp(-2 * .pi * min(f, s.rate * 0.45) / s.rate)) }
        let k = [pole(420), pole(1000), pole(2600)]; var l = SIMD3<Float>(), bands = [SIMD4<Float>](repeating: .zero, count: n)
        for i in 0..<n { let from = Int(Double(i) * hop), to = min(x.count, Int(Double(i + 1) * hop)); var e = SIMD4<Float>()
            for j in from..<to { let v = x[j]; l.x += (v - l.x) * k[0]; l.y += (v - l.y) * k[1]; l.z += (v - l.z) * k[2]; let b = SIMD4<Float>(l.x, l.y - l.x, l.z - l.y, v - l.z); e += b * b }
            bands[i] = SIMD4(sqrt(e.x), sqrt(e.y), sqrt(e.z), sqrt(e.w)) / sqrt(Float(max(1, to - from))) }
        let loud = bands.map { simd_length($0) }, top = loud.sorted()[min(n - 1, n * 95 / 100)]; guard top > 0.002 else { steps = []; return }
        // What this voice sounds like on average, so deep and high voices are read alike.
        let speech = bands.indices.filter { loud[$0] > top * 0.25 }; var mean = SIMD4<Float>(repeating: 1e-4); for i in speech { mean += bands[i] / loud[i] }; mean /= Float(max(1, speech.count))
        var want = [[Float]](repeating: [Float](repeating: 0, count: Self.shapes.count), count: n)
        for i in 0..<n { let v = min(1, loud[i] / top); if v < 0.09 {   // a short gap inside speech is a closed mouth: m, b or p
                let near = (max(0, i - 6)...min(n - 1, i + 6)); if near.contains(where: { $0 < i && loud[$0] > top * 0.3 }), near.contains(where: { $0 > i && loud[$0] > top * 0.3 }) { want[i][6] = 0.9 }; continue }
            let b = bands[i] / max(loud[i], 1e-6) / mean, open = pow(v, 0.6)
            if b.w > 1.75, b.w > b.y { want[i][b.z > 0.8 ? 4 : 5] = 0.55 + 0.35 * open; continue }
            let w = SIMD4<Float>(b.y * b.y, b.z * b.z, b.x * b.x * 0.9, 0.35), all = w.x + w.y + w.z + w.w; for q in 0..<4 { want[i][q] = w[q] / all * open } }
        // Lips take a moment to get anywhere, and set off a little before the sound.
        var now = [Float](repeating: 0, count: Self.shapes.count), out: [[Float]] = []; out.reserveCapacity(n)
        for i in 0..<n { let to = want[min(n - 1, i + 2)]; for q in now.indices { now[q] += (to[q] - now[q]) * (to[q] > now[q] ? 0.42 : 0.3) }; out.append(now) }; steps = out
    }
    func at(_ t: Double) -> [Float]? { let f = t * Self.rate; guard f >= 0, Int(f) < steps.count else { return nil }; let i = Int(f), a = steps[i], b = steps[min(i + 1, steps.count - 1)], u = Float(f - Double(i)); return zip(a, b).map { $0 + ($1 - $0) * u } }
}

extension SandboxStage {
    /// The clips that shape this person's face: their usual look, and what they are saying.
    func face(_ t: Thing, _ g: GPUModel, _ id: UUID, _ time: Double) -> [(AnimClip, Float, Float)] {
        guard !t.isGmod, let s = g.skeleton, s.borrowed == nil else { return [] }; let fine = s.fineFace, who = (Self.female(t.model) ? "f" : "m") + (fine ? "_hi" : "_lo"); var out: [(AnimClip, Float, Float)] = []
        func set(_ f: String, _ n: String) -> AnimClip? { clip(f + "@" + who, n) ?? (who == "f_hi" ? clip(f + "@m_hi", n) : nil) }
        if let m = set("facials", fine ? "plyr_mood_normal" : "mood_normal") { out.append((m, Float((time * 30 + Double(id.uuid.0) * 3).truncatingRemainder(dividingBy: Double(max(1, m.frames - 1)))), 1)) }
        if let w = ears.lips(id), let sum = Optional(w.reduce(0, +)), sum > 0.02 { let rest = max(0, 1 - sum); out = out.map { ($0.0, $0.1, rest) }; for (n, v) in zip(Mouth.shapes, w) where v > 0.01 { if let c = set("visemes", n) { out.append((c, 0, v)) } } }
        return out
    }
}
