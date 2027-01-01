import Foundation
import Accelerate
import Compression
import ImageIO

/// Puts a picture into a texture file, keeping the texture's size, format and number of smaller copies.
enum Paint {
    static func replace(_ file: Data, _ t: TextureData, with picture: URL) throws -> Data {
        guard let r = Resource(file), t.at >= 0, t.at + t.data.count <= r.p.count else { throw ViewerError("This texture file couldn't be read.") }
        guard let s = CGImageSourceCreateWithURL(picture as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { throw ViewerError("\(picture.lastPathComponent) isn't a picture MacIV can read.") }
        guard Models.blockBytes(t.format) > 0 || [21, 22, 50].contains(t.format) else { throw ViewerError("\(t.name) is in a format MacIV can't write.") }
        let full = try pixels(i); defer { full.free() }; return try put(full, r, file, t)
    }
    /// The same with dots that are already the right size: blue, green, red and alpha.
    static func replace(_ file: Data, _ t: TextureData, bytes: Data) throws -> Data {
        guard let r = Resource(file), t.at >= 0, t.at + t.data.count <= r.p.count, bytes.count == t.width * t.height * 4 else { throw ViewerError("This file couldn't be read.") }
        guard Models.blockBytes(t.format) > 0 || [21, 22, 50].contains(t.format) else { throw ViewerError("\(t.name) is in a format MacIV can't write.") }
        var b = [UInt8](bytes); return try b.withUnsafeMutableBytes { try put(vImage_Buffer(data: $0.baseAddress!, height: vImagePixelCount(t.height), width: vImagePixelCount(t.width), rowBytes: t.width * 4), r, file, t) }
    }
    private static func put(_ full: vImage_Buffer, _ r: Resource, _ file: Data, _ t: TextureData) throws -> Data {
        var new = Data()
        for l in 0..<t.levels { let w = max(1, t.width >> l), h = max(1, t.height >> l); new += encode(try scale(full, w, h), w, h, t.format) }
        guard new.count == t.data.count else { throw ViewerError("The picture came out the wrong size.") }
        new.copyBytes(to: UnsafeMutableRawBufferPointer(start: r.p.p + t.at, count: new.count)); return try pack(r, header: file.prefix(12))
    }
    /// Header and sizes stay the same; the content is compressed again.
    static func pack(_ r: Resource, header: Data) throws -> Data {
        try pack(Data(bytes: r.v.p, count: r.v.count) + Data(bytes: r.p.p, count: r.p.count), header: header)
    }
    static func pack(_ all: Data, header: Data) throws -> Data {
        var out = Data(count: all.count + all.count / 100 + 4096)
        let n = out.withUnsafeMutableBytes { o in all.withUnsafeBytes { compression_encode_buffer(o.baseAddress!.assumingMemoryBound(to: UInt8.self), o.count, $0.baseAddress!.assumingMemoryBound(to: UInt8.self), all.count, nil, COMPRESSION_ZLIB) } }
        guard n > 0 else { throw ViewerError("The texture couldn't be packed.") }
        var a: UInt32 = 1, b: UInt32 = 0; all.withUnsafeBytes { p in var i = 0; while i < p.count { let e = min(i + 5552, p.count); while i < e { a &+= UInt32(p[i]); b &+= a; i += 1 }; a %= 65521; b %= 65521 } }
        let sum = b << 16 | a; return header + Data([0x78, 0xDA]) + out.prefix(n) + Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: sum >> $0) })
    }
    /// A picture in a texture's format, followed by its smaller copies.
    static func levels(_ i: CGImage, _ w: Int, _ h: Int, _ n: Int, _ f: UInt32) throws -> Data { let full = try pixels(i); defer { full.free() }; var o = Data(); for l in 0..<n { let a = max(1, w >> l), b = max(1, h >> l); o += encode(try scale(full, a, b), a, b, f) }; return o }
    static func hasHoles(_ i: CGImage) -> Bool { guard let b = try? pixels(i) else { return false }; defer { b.free() }; for y in stride(from: 0, to: Int(b.height), by: 2) { let r = b.data + y * b.rowBytes; for x in stride(from: 0, to: Int(b.width), by: 2) where r.load(fromByteOffset: 4 * x + 3, as: UInt8.self) < 250 { return true } }; return false }
    private static func pixels(_ i: CGImage) throws -> vImage_Buffer {
        var f = vImage_CGImageFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.first.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))!, b = vImage_Buffer()
        guard vImageBuffer_InitWithCGImage(&b, &f, nil, i, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { throw ViewerError("That picture couldn't be read.") }; return b
    }
    private static func scale(_ s: vImage_Buffer, _ w: Int, _ h: Int) throws -> [UInt8] {
        var s = s, out = [UInt8](repeating: 0, count: w * h * 4)
        if Int(s.width) == w, Int(s.height) == h { out.withUnsafeMutableBytes { o in for y in 0..<h { memcpy(o.baseAddress! + y * w * 4, s.data + y * s.rowBytes, w * 4) } }; return out }
        let e = out.withUnsafeMutableBytes { o -> vImage_Error in var d = vImage_Buffer(data: o.baseAddress!, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4); return vImageScale_ARGB8888(&s, &d, nil, vImage_Flags(kvImageHighQualityResampling | kvImageEdgeExtend)) }
        guard e == kvImageNoError else { throw ViewerError("That picture couldn't be resized.") }; return out
    }

    static func encode(_ q: [UInt8], _ w: Int, _ h: Int, _ f: UInt32) -> Data {
        let size = Models.blockBytes(f)
        if size == 0 { return f == 50 ? Data((0..<w * h).map { UInt8((Int(q[4 * $0]) * 29 + Int(q[4 * $0 + 1]) * 150 + Int(q[4 * $0 + 2]) * 77) >> 8) }) : Data(q) }
        let bw = (w + 3) / 4, bh = (h + 3) / 4; var out = [UInt8](repeating: 0, count: bw * bh * size)
        out.withUnsafeMutableBufferPointer { o in let o = UncheckedOut(p: o.baseAddress!)
            DispatchQueue.concurrentPerform(iterations: bh) { by in
                var px = [SIMD3<Float>](repeating: .zero, count: 16), al = [Int](repeating: 255, count: 16)
                for bx in 0..<bw {
                    for i in 0..<16 { let k = (min(by * 4 + i / 4, h - 1) * w + min(bx * 4 + i % 4, w - 1)) * 4; px[i] = .init(Float(q[k + 2]), Float(q[k + 1]), Float(q[k])); al[i] = Int(q[k + 3]) }
                    let d = o.p + (by * bw + bx) * size
                    if f == 0x33545844 { for i in 0..<8 { d[i] = UInt8((al[2 * i] * 15 + 127) / 255 | ((al[2 * i + 1] * 15 + 127) / 255) << 4) } }
                    if f == 0x35545844 { alpha(al, d) }
                    color(px, holes: size == 8 ? al.map { $0 < 128 } : nil, d + (size - 8))
                }
            }
        }
        return Data(out)
    }
    private struct UncheckedOut: @unchecked Sendable { let p: UnsafeMutablePointer<UInt8> }
    private static func alpha(_ a: [Int], _ d: UnsafeMutablePointer<UInt8>) {
        let hi = a.max()!, lo = a.min()!; d[0] = UInt8(hi); d[1] = UInt8(lo); var bits: UInt64 = 0
        if hi > lo { let t = [hi, lo] + (1..<7).map { ((7 - $0) * hi + $0 * lo) / 7 }; for i in 0..<16 { bits |= UInt64((0..<8).min { abs(t[$0] - a[i]) < abs(t[$1] - a[i]) }!) << UInt64(3 * i) } }
        for k in 0..<6 { d[2 + k] = UInt8(truncatingIfNeeded: bits >> UInt64(8 * k)) }
    }
    private static func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { (a * b).sum() }
    /// Fits a line through the block's colours, then adjusts its ends to the colours that chose them.
    private static func color(_ p: [SIMD3<Float>], holes: [Bool]?, _ d: UnsafeMutablePointer<UInt8>) {
        let cut = holes?.contains(true) ?? false, use = (0..<16).filter { !(cut && holes![$0]) }
        func pack(_ c: SIMD3<Float>) -> UInt16 { let v = c.clamped(lowerBound: .zero, upperBound: .init(repeating: 255)); return UInt16((v.x * 31 / 255).rounded()) << 11 | UInt16((v.y * 63 / 255).rounded()) << 5 | UInt16((v.z * 31 / 255).rounded()) }
        func open(_ c: UInt16) -> SIMD3<Float> { .init(Float(c >> 11) * 255 / 31, Float(c >> 5 & 63) * 255 / 63, Float(c & 31) * 255 / 31) }
        func store(_ a: UInt16, _ b: UInt16, _ s: [Int]) { d[0] = UInt8(a & 255); d[1] = UInt8(a >> 8); d[2] = UInt8(b & 255); d[3] = UInt8(b >> 8); for r in 0..<4 { d[4 + r] = (0..<4).reduce(UInt8(0)) { $0 | UInt8(s[r * 4 + $1]) << UInt8(2 * $1) } } }
        guard !use.isEmpty else { store(0, 0xFFFF, [Int](repeating: 3, count: 16)); return }
        let mean = use.reduce(SIMD3<Float>.zero) { $0 + p[$1] } / Float(use.count); var axis = SIMD3<Float>(1, 1, 1)
        for _ in 0..<6 { let n = use.reduce(SIMD3<Float>.zero) { let v = p[$1] - mean; return $0 + v * dot(v, axis) }, l = dot(n, n).squareRoot(); if l < 1e-3 { break }; axis = n / l }
        axis /= max(dot(axis, axis).squareRoot(), 1e-6)
        let along = use.map { dot(p[$0] - mean, axis) }; var a = mean + axis * along.max()!, b = mean + axis * along.min()!, best: (Float, UInt16, UInt16, [Int])?
        for _ in 0..<3 {
            var x = pack(a), y = pack(b); if cut ? x > y : x < y { swap(&x, &y) }
            let u = open(x), v = open(y), three = cut || x == y                // x > y means four colours, otherwise three and a hole
            let pal = three ? [u, v, (u + v) / 2] : [u, v, (2 * u + v) / 3, (u + 2 * v) / 3], part: [Float] = three ? [1, 0, 0.5] : [1, 0, 2 / 3, 1 / 3]
            var sel = [Int](repeating: 3, count: 16), err: Float = 0, uu: Float = 0, uv: Float = 0, vv: Float = 0, pu = SIMD3<Float>.zero, pv = SIMD3<Float>.zero
            for i in use { var k = 0, e = Float.infinity; for j in pal.indices { let z = p[i] - pal[j], w = dot(z, z); if w < e { e = w; k = j } }
                sel[i] = k; err += e; let s = part[k], t = 1 - s; uu += s * s; uv += s * t; vv += t * t; pu += p[i] * s; pv += p[i] * t }
            if best == nil || err < best!.0 { best = (err, x, y, sel) }
            let det = uu * vv - uv * uv; if abs(det) < 1e-4 { break }; a = (pu * vv - pv * uv) / det; b = (pv * uu - pu * uv) / det
        }
        store(best!.1, best!.2, best!.3)
    }
}
private extension vImage_Buffer { func free() { Darwin.free(data) } }
