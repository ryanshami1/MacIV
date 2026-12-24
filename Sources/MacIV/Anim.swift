import Foundation
import simd

enum Track { static let position = 0, rotation = 1, moverPosition = 5, moverRotation = 6, camPosition = 7, camRotation = 8
    static let fov = 136, focus = 137, lightColor = 139, lightIntensity = 140, lightFalloff = 141, lightCone = 142, lightDirection = 143 }

/// One animation. Values stay bit-packed and are read on demand, so scrubbing costs nothing extra.
final class AnimClip: @unchecked Sendable {
    private struct Channel { var kind: UInt8 = 0; var data = 0; var width = 0; var n = 0; var scale: Float = 0; var offset: Float = 0; var fixed = SIMD4<Float>() }
    struct Key: Hashable { let track: Int; let id: Int }
    let name: String, frames: Int, duration: Float
    private let per: Int, r: Resource
    private var blocks: [[Key: [Channel]]] = []
    var keys: [Key] { blocks.first.map { Array($0.keys) } ?? [] }

    init(_ r: Resource, _ a: Int) {
        self.r = r; let v = r.v
        frames = max(1, v.short(a + 8)); per = max(1, v.short(a + 10)); duration = v.f32(a + 12)
        name = (r.str(a + 28).split(separator: "/").last.map(String.init) ?? "").replacingOccurrences(of: ".anim", with: "")
        for b in r.list(a + 20) {
            var block: [Key: [Channel]] = [:]
            for c in r.list(b) {
                block[Key(track: Int(v.u8(c)), id: v.short(c + 2))] = (0..<4).compactMap { r.ptr(c + 4 + 4 * $0) }.map { x in
                    var ch = Channel(); ch.kind = v.u8(x + 5)
                    switch ch.kind {
                    case 4: ch.fixed.x = v.f32(x + 8)
                    case 9, 13: ch.fixed = v.vec4(r.ptr(x + 8) ?? -1)
                    case 1: ch.data = r.ptr(x + 8) ?? -1; ch.n = v.short(x + 12)
                    case 6: ch.data = r.ptr(x + 8) ?? -1; ch.width = v.int(x + 12); ch.n = v.int(x + 16)     // samples, not bytes
                            ch.scale = v.f32(x + 20); ch.offset = v.f32(x + 24)
                    default: break }
                    return ch
                }
            }
            blocks.append(block)
        }
    }

    private func value(_ c: Channel, _ i: Int) -> Float {
        switch c.kind {
        case 1: return c.n == 0 ? 0 : r.v.f32(c.data + 4 * min(i, c.n - 1))
        case 6: guard c.width > 0, c.n > 0 else { return c.offset }
            let bit = min(i, c.n - 1) * c.width, byte = c.data + bit >> 3
            var raw: UInt64 = 0; for k in 0..<5 { raw |= UInt64(r.v.u8(byte + k)) << UInt64(8 * k) }
            return Float((raw >> UInt64(bit & 7)) & ((1 << UInt64(c.width)) - 1)) * c.scale + c.offset
        default: return c.fixed.x }
    }

    func at(_ frame: Int, _ track: Int, _ id: Int = 0) -> SIMD4<Float>? {
        let f = min(max(0, frame), frames - 1), b = min(f / per, blocks.count - 1)
        guard b >= 0, let ch = blocks[b][Key(track: track, id: id)], let first = ch.first else { return nil }
        if first.kind == 9 || first.kind == 13 { return first.fixed }
        var o = SIMD4<Float>(); for (k, c) in ch.enumerated() { o[k] = value(c, f - b * per) }
        return o
    }
    func vector(_ t: Float, _ track: Int, _ id: Int = 0) -> SIMD3<Float>? {
        let i = Int(t.rounded(.down)), a = t - Float(i)
        guard let x = at(i, track, id) else { return nil }
        let y = a > 0 ? at(i + 1, track, id) ?? x : x, m = x + (y - x) * a
        return .init(m.x, m.y, m.z)
    }
    func rotation(_ t: Float, _ track: Int, _ id: Int = 0) -> simd_quatf? {
        let i = Int(t.rounded(.down)), a = t - Float(i)
        guard let x = at(i, track, id) else { return nil }
        var y = a > 0 ? at(i + 1, track, id) ?? x : x; if simd_dot(x, y) < 0 { y = -y }
        let m = x + (y - x) * a, l = simd_length(m)
        return l > 1e-4 ? simd_quatf(vector: m / l) : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    }
}
