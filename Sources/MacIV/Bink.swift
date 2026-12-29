import CoreGraphics
import Foundation

/// The number tables of the video format. They are read from the video library that comes with the player's own game.
final class BinkTables: @unchecked Sendable {
    let codes: [[(sym: UInt8, len: UInt8)]], scan: [Int], patterns: [[Int]], intra: [Int32], inter: [Int32]
    init?(_ root: URL) {
        guard let d = try? Data(contentsOf: root.appendingPathComponent("binkw32.dll")), let r = d.range(of: Data([0, 1, 8, 9, 2, 3, 10, 11, 4, 5, 12, 13, 6, 7, 14, 15, 20, 21, 28, 29])), r.lowerBound >= 512, r.lowerBound + 64 + 1024 + 8192 <= d.count else { return nil }
        let b = [UInt8](d), at = r.lowerBound; scan = (0..<64).map { Int(b[at + $0]) }; patterns = (0..<16).map { p in (0..<64).map { Int(b[at + 64 + 64 * p + $0]) } }
        func quant(_ o: Int) -> [Int32] { (0..<1024).map { i in let p = o + 4 * i; return Int32(b[p]) | Int32(b[p + 1]) << 8 | Int32(b[p + 2]) << 16 | Int32(b[p + 3] & 127) << 24 } }
        intra = quant(at + 1088); inter = quant(at + 1088 + 4096); var all: [[(sym: UInt8, len: UInt8)]] = []
        for t in 0..<16 { var v = [(sym: UInt8, len: UInt8)](repeating: (0, 0), count: 128); for s in 0..<16 { let l = Int(b[at - 512 + 16 * t + s]), c = Int(b[at - 256 + 16 * t + s]); guard (1...7).contains(l), c < 1 << l else { return nil }; for i in stride(from: c, to: 128, by: 1 << l) { v[i] = (UInt8(s), UInt8(l)) } }; all.append(v) }
        codes = all; guard patterns.allSatisfy({ Set($0).count == 64 && $0.max() == 63 }), intra[0] == 0x10000, inter[0] == 0x10000 else { return nil }
    }
}

/// Reads bits from the lowest up. After the end come zeros.
private struct Bits {
    let p: UnsafePointer<UInt8>, end: Int; var at = 0
    init(_ p: UnsafePointer<UInt8>, _ bytes: Int) { self.p = p; end = bytes * 8 }
    var over: Bool { at >= end }
    @inline(__always) func peek() -> UInt32 { let i = at >> 3; if i + 8 <= end >> 3 { return UInt32(truncatingIfNeeded: UnsafeRawPointer(p + i).loadUnaligned(as: UInt64.self) >> UInt64(at & 7)) }; var v: UInt64 = 0; for k in 0..<8 where i + k < end >> 3 { v |= UInt64(p[i + k]) << UInt64(8 * k) }; return UInt32(truncatingIfNeeded: v >> UInt64(at & 7)) }
    @inline(__always) mutating func get(_ n: Int) -> Int { let v = Int(peek() & UInt32((UInt64(1) << UInt64(n)) - 1)); at += n; return v }
    @inline(__always) mutating func bit() -> Bool { get(1) != 0 }
    @inline(__always) mutating func signed(_ v: Int) -> Int { v != 0 && bit() ? -v : v }
    mutating func align() { at = (at + 31) & ~31 }
}

/// A video of the game's televisions. Frames build on the ones before them, so they are unpacked in order from the last whole picture.
final class BinkFile {
    let width: Int, height: Int, frames: Int, rate: Double, sound: (rate: Double, channels: Int, dct: Bool)?
    private let file: FileHandle, at: [UInt32], tracks: Int
    var seconds: Double { Double(frames) / rate }
    init?(_ u: URL) {
        guard let f = try? FileHandle(forReadingFrom: u), let h = try? f.read(upToCount: 44), h.count == 44, h.prefix(4) == Data("BIKi".utf8) else { return nil }; let b = Blob(h)
        file = f; frames = b.int(8); width = b.int(20); height = b.int(24); let q = b.int(32); tracks = b.int(40); guard (1...1_000_000).contains(frames), (8...4096).contains(width), (8...4096).contains(height), q > 0, tracks < 8, b.u32(36) & 0x120000 == 0 else { return nil }; rate = Double(b.int(28)) / Double(q); guard rate > 1, rate < 200 else { return nil }
        guard let t = try? f.read(upToCount: 12 * tracks + 4 * (frames + 1)), t.count == 12 * tracks + 4 * (frames + 1) else { return nil }; let c = Blob(t)
        if tracks > 0 { let r = c.u32(4 * tracks), s = r >> 16; sound = (Double(r & 0xFFFF), s & 0x2000 != 0 ? 2 : 1, s & 0x1000 != 0) } else { sound = nil }; let o = 12 * tracks; at = (0...frames).map { c.u32(o + 4 * $0) }
    }
    func whole(_ n: Int) -> Bool { at[n] & 1 != 0 }
    /// The last frame up to this one that doesn't need any other.
    func start(_ n: Int) -> Int { var i = max(0, min(frames - 1, n)); while i > 0, !whole(i) { i -= 1 }; return i }
    /// The packed sound and picture of one frame.
    func packet(_ n: Int) -> (sound: Data, picture: Data)? {
        guard n >= 0, n < frames, case let a = UInt64(at[n] & ~1), case let z = UInt64(at[n + 1] & ~1), z > a, z - a < 1 << 24, (try? file.seek(toOffset: a)) != nil, let d = try? file.read(upToCount: Int(z - a)), d.count == Int(z - a) else { return nil }
        let b = Blob(d); var o = 0, s = Data(); for t in 0..<tracks { guard o + 4 <= d.count else { return nil }; let k = b.int(o); guard k >= 0, o + 4 + k <= d.count else { return nil }; if t == 0 { s = d.subdata(in: d.startIndex + o + 4..<d.startIndex + o + 4 + k) }; o += 4 + k }; return (s, d.subdata(in: d.startIndex + o..<d.endIndex))
    }
}

/// Unpacks the pictures: brightness in full size and two planes of colour in half size, in blocks of eight by eight.
final class BinkPicture {
    struct Plane { let w: Int, h: Int, stride: Int; var px: [UInt8] }
    private let t: BinkTables; private(set) var now: [Plane]; private var old: [Plane]; let width: Int, height: Int
    /// One kind of value for a whole row of blocks. They are packed kind by kind, some way ahead.
    private struct Bundle { var bits = 0, tree = 0, syms = [UInt8](repeating: 0, count: 16), data: [Int16] = [], put = 0, take = 0, done = false }
    private var b = [Bundle](repeating: .init(), count: 9), high = [(tree: Int, syms: [UInt8])](repeating: (0, []), count: 16), last = 0
    private var block = [Int32](repeating: 0, count: 64), small = [UInt8](repeating: 0, count: 64)
    init(_ f: BinkFile, _ t: BinkTables) {
        self.t = t; width = f.width; height = f.height; let w = f.width, h = f.height
        now = [0, 1, 1].map { c in let bw = c == 0 ? (w + 7) >> 3 : (w + 15) >> 4, bh = c == 0 ? (h + 7) >> 3 : (h + 15) >> 4; return Plane(w: c == 0 ? w : (w + 1) / 2, h: c == 0 ? h : (h + 1) / 2, stride: bw * 8 + 8, px: [UInt8](repeating: c == 0 ? 16 : 128, count: (bw * 8 + 8) * (bh * 8 + 8))) }; old = now
    }
    func read(_ d: Data) {
        guard d.count > 4 else { return }; swap(&now, &old)
        d.withUnsafeBytes { r in guard let p = r.bindMemory(to: UInt8.self).baseAddress else { return }; var g = Bits(p, d.count); g.at = 32
            for (n, k) in [0, 2, 1].enumerated() { if n > 0, g.over { now[k] = old[k]; continue }; plane(k, &g) } }
    }
    /// The picture as it is now, in the colours of old television.
    func image() -> CGImage? {
        var o = [UInt8](repeating: 255, count: width * height * 4); let l = now[0], u = now[1], v = now[2]
        o.withUnsafeMutableBufferPointer { o in l.px.withUnsafeBufferPointer { l0 in u.px.withUnsafeBufferPointer { u0 in v.px.withUnsafeBufferPointer { v0 in
            for y in 0..<height { let a = y * l.stride, c = (y >> 1) * u.stride
                for x in 0..<width { let light: Int32 = 298 * (Int32(l0[a + x]) - 16) + 128, r: Int32 = Int32(v0[c + (x >> 1)]) - 128, s: Int32 = Int32(u0[c + (x >> 1)]) - 128, p = (y * width + x) * 4
                    let red: Int32 = light + 409 * r, green: Int32 = light - 100 * s - 208 * r, blue: Int32 = light + 516 * s
                    o[p] = UInt8(clamping: red >> 8); o[p + 1] = UInt8(clamping: green >> 8); o[p + 2] = UInt8(clamping: blue >> 8) } }
        } } } }
        return CGDataProvider(data: Data(o) as CFData).flatMap { CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }
    }
    private static func log(_ v: Int) -> Int { Int.bitWidth - 1 - v.leadingZeroBitCount }
    private func tree(_ g: inout Bits) -> (Int, [UInt8]) {
        let n = g.get(4); var a = (0..<16).map { UInt8($0) }; if n == 0 { return (0, a) }
        if g.bit() { var l = g.get(3), used = Set<UInt8>(), s: [UInt8] = []; for _ in 0...l { let v = UInt8(g.get(4)); s.append(v); used.insert(v) }; for i in 0..<16 where l < 15 && !used.contains(UInt8(i)) { s.append(UInt8(i)); l += 1 }; while s.count < 16 { s.append(0) }; return (n, s) }
        for i in 0...g.get(2) { let z = 1 << i; var o: [UInt8] = []; for f in stride(from: 0, to: 16, by: 2 * z) { var x = f, y = f + z; repeat { if g.bit() { o.append(a[y]); y += 1 } else { o.append(a[x]); x += 1 } } while x < f + z && y < f + 2 * z; o += a[x..<f + z]; o += a[y..<f + 2 * z] }; a = o }
        return (n, a)
    }
    @inline(__always) private func sym(_ g: inout Bits, _ n: Int, _ s: [UInt8]) -> Int { let e = t.codes[n][Int(g.peek() & 127)]; g.at += Int(e.len); return Int(s[Int(e.sym)]) }
    /// How many values follow, or nothing if there are still some left or none come any more.
    private func count(_ i: Int, _ g: inout Bits) -> Int? { if b[i].done || b[i].put > b[i].take { return nil }; let n = g.get(b[i].bits); if n == 0 { b[i].done = true; return nil }; b[i].put = 0; b[i].take = 0; if b[i].data.count < n + 32 { b[i].data = [Int16](repeating: 0, count: n + 32) }; return n }
    private func fill(_ i: Int, _ v: Int, _ n: Int) { let e = min(b[i].put + n, b[i].data.count); for k in b[i].put..<e { b[i].data[k] = Int16(truncatingIfNeeded: v) }; b[i].put = e }
    @inline(__always) private func add(_ i: Int, _ v: Int) { b[i].data[b[i].put] = Int16(truncatingIfNeeded: v); b[i].put += 1 }
    @inline(__always) private func next(_ i: Int) -> Int { guard b[i].take < b[i].data.count else { return 0 }; let v = b[i].data[b[i].take]; b[i].take += 1; return Int(v) }

    private func types(_ i: Int, _ g: inout Bits) { guard let n = count(i, &g) else { return }; if g.bit() { fill(i, g.get(4), n); return }; let q = b[i].tree, s = b[i].syms; var l = 0; while b[i].put < n { let v = sym(&g, q, s); if v < 12 { l = v; add(i, v) } else { fill(i, l, min([4, 8, 12, 32][v - 12], n - b[i].put)) } } }
    private func plain(_ i: Int, _ g: inout Bits, sign: Bool) { guard let n = count(i, &g) else { return }; if g.bit() { let v = g.get(4); fill(i, sign ? g.signed(v) : v, n); return }; let q = b[i].tree, s = b[i].syms; for _ in 0..<n { let v = sym(&g, q, s); add(i, sign ? g.signed(v) : v) } }
    private func colours(_ g: inout Bits) {
        guard let n = count(2, &g) else { return }; let q = b[2].tree, s = b[2].syms; func one() -> Int { last = sym(&g, high[last].tree, high[last].syms); return last << 4 | sym(&g, q, s) }
        if g.bit() { fill(2, one(), n) } else { for _ in 0..<n { add(2, one()) } }
    }
    private func dcs(_ i: Int, _ g: inout Bits, sign: Bool) {
        guard var n = count(i, &g) else { return }; var v = g.get(sign ? 10 : 11); if sign { v = g.signed(v) }; add(i, v); n -= 1
        while n > 0 { let k = min(8, n), z = g.get(4); for _ in 0..<k { if z > 0 { v += g.signed(g.get(z)) }; add(i, v) }; n -= k }
    }
    private func plane(_ k: Int, _ g: inout Bits) {
        let w = max(8, k == 0 ? width : width >> 1), bw = k == 0 ? (width + 7) >> 3 : (width + 15) >> 4, bh = k == 0 ? (height + 7) >> 3 : (height + 15) >> 4, a = (w + 7) & ~7, stride = now[k].stride, size = now[k].px.count
        for (i, v) in [a >> 3, a >> 4, bw * 64, bw << 3, a >> 3, a >> 3, a >> 3, a >> 3, bw * 48].enumerated() { b[i].bits = Self.log(v + 511) + 1; b[i].put = 0; b[i].take = 0; b[i].done = false
            if i == 2 { for c in 0..<16 { high[c] = tree(&g) }; last = 0 }; if i != 6, i != 7 { (b[i].tree, b[i].syms) = tree(&g) } }
        now[k].px.withUnsafeMutableBufferPointer { cur in old[k].px.withUnsafeBufferPointer { prev in block.withUnsafeMutableBufferPointer { q in small.withUnsafeMutableBufferPointer { u in
            func copy(_ from: Int, _ to: Int) { guard from >= 0, from + 7 * stride + 8 <= size else { return }; for y in 0..<8 { memcpy(cur.baseAddress! + to + y * stride, prev.baseAddress! + from + y * stride, 8) } }
            func moved(_ o: Int) { let x = next(4), y = next(5); copy(o + x + y * stride, o) }
            /// Draws the kinds of blocks that need nothing else, eight wide, into `p`.
            func draw(_ kind: Int, _ p: UnsafeMutablePointer<UInt8>, _ s: Int) {
                switch kind {
                case 3: let way = t.patterns[g.get(4)]; var i = 0; repeat { let n = min(next(8) + 1, 64 - i); if g.bit() { let v = UInt8(truncatingIfNeeded: next(2)); for _ in 0..<n { let c = way[i]; p[(c >> 3) * s + (c & 7)] = v; i += 1 } } else { for _ in 0..<n { let c = way[i]; p[(c >> 3) * s + (c & 7)] = UInt8(truncatingIfNeeded: next(2)); i += 1 } } } while i < 63; if i == 63 { let c = way[63]; p[(c >> 3) * s + (c & 7)] = UInt8(truncatingIfNeeded: next(2)) }
                case 5: q.update(repeating: 0); q[0] = Int32(next(6)); waves(&g, q.baseAddress!, t.intra); turn(q.baseAddress!); for i in 0..<64 { p[(i >> 3) * s + (i & 7)] = UInt8(truncatingIfNeeded: q[i]) }
                case 8: let c = [UInt8(truncatingIfNeeded: next(2)), UInt8(truncatingIfNeeded: next(2))]; for y in 0..<8 { var v = next(3); for x in 0..<8 { p[y * s + x] = c[v & 1]; v >>= 1 } }
                case 9: for y in 0..<8 { for x in 0..<8 { p[y * s + x] = UInt8(truncatingIfNeeded: next(2)) } }
                default: break }
            }
            for by in 0..<bh {
                types(0, &g); types(1, &g); colours(&g); if let n = count(3, &g) { let z = b[3].tree, s = b[3].syms; for _ in 0..<n { let v = sym(&g, z, s); add(3, v | sym(&g, z, s) << 4) } }
                plain(4, &g, sign: true); plain(5, &g, sign: true); dcs(6, &g, sign: false); dcs(7, &g, sign: true); plain(8, &g, sign: false)
                if g.at > g.end + 64 { return }
                var bx = 0; while bx < bw { let o = by * 8 * stride + bx * 8, p = cur.baseAddress! + o, kind = next(0); defer { bx += 1 }
                    switch kind {
                    case 0: copy(o, o)
                    case 1:
                        // Twice as big. In every second row it was already drawn with the row above.
                        if by & 1 == 0 { let inner = next(1), room = by + 1 < bh ? 16 : 8, side = bx + 1 < bw ? 16 : 8
                            if inner == 6 { let v = Int32(next(2)); for y in 0..<room { memset(p + y * stride, v, side) } }
                            else { draw(inner, u.baseAddress!, 8); for y in 0..<room { for x in 0..<side { p[y * stride + x] = u[(y >> 1) * 8 + (x >> 1)] } } } }
                        bx += 1
                    case 2: moved(o)
                    case 4: moved(o); q.update(repeating: 0); rest(&g, q.baseAddress!, g.get(7)); for i in 0..<64 { let c = (i >> 3) * stride + (i & 7); p[c] = UInt8(truncatingIfNeeded: Int32(p[c]) + q[i]) }
                    case 6: let v = Int32(next(2)); for y in 0..<8 { memset(p + y * stride, v, 8) }
                    case 7: moved(o); q.update(repeating: 0); q[0] = Int32(next(7)); waves(&g, q.baseAddress!, t.inter); turn(q.baseAddress!); for i in 0..<64 { let c = (i >> 3) * stride + (i & 7); p[c] = UInt8(truncatingIfNeeded: Int32(p[c]) &+ q[i]) }
                    default: draw(kind, p, stride) }
                }
            }
        } } } }
        g.align()
    }
    /// The strengths of the waves a block is made of, the most important bits first.
    private func waves(_ g: inout Bits, _ q: UnsafeMutablePointer<Int32>, _ quant: [Int32]) {
        withUnsafeTemporaryAllocation(of: (Int, Int).self, capacity: 160) { l in var a = 64, z = 70; l[64] = (4, 0); l[65] = (24, 0); l[66] = (44, 0); l[67] = (1, 3); l[68] = (2, 3); l[69] = (3, 3); var bits = g.get(4) - 1
            func one(_ c: Int) { let v = bits == 0 ? 1 : g.get(bits) | 1 << bits; q[t.scan[c & 63]] = Int32(g.bit() ? -v : v) }
            while bits >= 0 { var i = a
                while i < z { var (c, m) = l[i]; if c | m == 0 || !g.bit() { i += 1; continue }
                    switch m {
                    case 1: l[i].1 = 2; for _ in 0..<3 { c += 4; if z < 160 { l[z] = (c, 2); z += 1 } }
                    case 3: one(c); l[i] = (0, 0); i += 1
                    default: if m == 0 { l[i] = (c + 4, 1) } else { l[i] = (0, 0); i += 1 }; for _ in 0..<4 { if g.bit() { if a > 0 { a -= 1; l[a] = (c, 3) } } else { one(c) }; c += 1 } }
                }; bits -= 1 } }
        let k = 64 * g.get(4); for i in 0..<64 where q[i] != 0 { q[i] = (q[i] &* quant[k + i]) >> 11 }
    }
    /// Small differences to the picture before, added up from powers of two.
    private func rest(_ g: inout Bits, _ q: UnsafeMutablePointer<Int32>, _ most: Int) {
        var left = most, set: [Int] = []; withUnsafeTemporaryAllocation(of: (Int, Int).self, capacity: 160) { l in var a = 64, z = 68; l[64] = (4, 0); l[65] = (24, 0); l[66] = (44, 0); l[67] = (0, 2); var mask = Int32(1) << Int32(g.get(3))
            func one(_ c: Int) -> Bool { let s = t.scan[c & 63]; set.append(s); q[s] = g.bit() ? -mask : mask; left -= 1; return left < 0 }
            while mask > 0 {
                for s in set where g.bit() { q[s] += q[s] < 0 ? -mask : mask; left -= 1; if left < 0 { return } }; var i = a
                while i < z { var (c, m) = l[i]; if c | m == 0 || !g.bit() { i += 1; continue }
                    switch m {
                    case 1: l[i].1 = 2; for _ in 0..<3 { c += 4; if z < 160 { l[z] = (c, 2); z += 1 } }
                    case 3: if one(c) { return }; l[i] = (0, 0); i += 1
                    default: if m == 0 { l[i] = (c + 4, 1) } else { l[i] = (0, 0); i += 1 }; for _ in 0..<4 { if g.bit() { if a > 0 { a -= 1; l[a] = (c, 3) } } else if one(c) { return }; c += 1 } }
                }; mask >>= 1 } }
    }
    /// From waves back to pixels, first down the columns and then along the rows.
    private func turn(_ q: UnsafeMutablePointer<Int32>) {
        @inline(__always) func mul(_ a: Int32, _ b: Int32) -> Int32 { (a &* b) >> 11 }
        @inline(__always) func pass(_ o: Int, _ s: Int, _ row: Bool) {
            let x0 = q[o], x1 = q[o + s], x2 = q[o + 2 * s], x3 = q[o + 3 * s], x4 = q[o + 4 * s], x5 = q[o + 5 * s], x6 = q[o + 6 * s], x7 = q[o + 7 * s]
            let a0 = x0 &+ x4, a1 = x0 &- x4, a2 = x2 &+ x6, a3 = mul(2896, x2 &- x6), a4 = x5 &+ x3, a5 = x5 &- x3, a6 = x1 &+ x7, a7 = x1 &- x7
            let b0 = a4 &+ a6, b1 = mul(3784, a5 &+ a7), b2 = mul(-5352, a5) &- b0 &+ b1, b3 = mul(2896, a6 &- a4) &- b2, b4 = mul(2217, a7) &+ b3 &- b1
            @inline(__always) func put(_ n: Int, _ v: Int32) { q[o + n * s] = row ? (v &+ 0x7F) >> 8 : v }
            put(0, a0 &+ a2 &+ b0); put(1, a1 &+ a3 &- a2 &+ b2); put(2, a1 &- a3 &+ a2 &+ b3); put(3, a0 &- a2 &- b4); put(4, a0 &- a2 &+ b4); put(5, a1 &- a3 &+ a2 &- b3); put(6, a1 &+ a3 &- a2 &- b2); put(7, a0 &+ a2 &- b0)
        }
        for i in 0..<8 { pass(i, 8, false) }; for i in 0..<8 { pass(8 * i, 1, true) }
    }
}

/// Unpacks the sound, block by block. Neighbouring blocks overlap a little and are faded into each other.
final class BinkSound {
    let rate: Double, channels: Int; private let size: Int, lap: Int, bands: [Int], loud: [Float], cosines: [Float]; private var before: [[Float]] = []
    init?(_ f: BinkFile) {
        guard let s = f.sound, s.dct, s.rate >= 4000 else { return nil }; rate = s.rate; channels = s.channels; size = s.rate < 22050 ? 512 : s.rate < 44100 ? 1024 : 2048; lap = size / 16; let half = (Int(s.rate) + 1) / 2, n = size
        let edges = [100, 200, 300, 400, 510, 630, 770, 920, 1080, 1270, 1480, 1720, 2000, 2320, 2700, 3150, 3700, 4400, 5300, 6400, 7700, 9500, 12000, 15500, 24500], k = edges.firstIndex { half <= $0 }.map { $0 + 1 } ?? 25
        bands = [2] + (1..<k).map { (edges[$0 - 1] * n / half) & ~1 } + [n]; loud = (0..<96).map { Float(exp(Double($0) * 0.15289164787221953823) / (sqrt(Double(n)) * 32768) * 2) }; cosines = (0..<4 * n).map { Float(cos(Double.pi * Double($0) / Double(2 * n))) }
    }
    func forget() { before = [] }
    /// The samples of each channel.
    func read(_ d: Data) -> [[Float]] {
        var out = [[Float]](repeating: [], count: channels); guard d.count > 4 else { return out }
        d.withUnsafeBytes { r in guard let p = r.bindMemory(to: UInt8.self).baseAddress else { return }; var g = Bits(p, d.count); g.at = 32
            while g.at + 64 < g.end { g.at += 2; var now: [[Float]] = []
                for _ in 0..<channels { now.append(back(coefficients(&g))) }
                if before.count == channels { let n = lap * channels; for c in 0..<channels { for i in 0..<lap { let j = c + i * channels; now[c][i] = (before[c][i] * Float(n - j) + now[c][i] * Float(j)) / Float(n) } } }
                for c in 0..<channels { out[c] += now[c][0..<size - lap] }; before = now.map { Array($0[(size - lap)...]) }; g.align() } }
        return out
    }
    private func coefficients(_ g: inout Bits) -> [Float] {
        let root = loud[0]; var q = [Float](repeating: 0, count: size); func number() -> Float { let e = g.get(5), v = Float(sign: .plus, exponent: e - 23, significand: Float(g.get(23))); return g.bit() ? -v : v }
        q[0] = number() * root; q[1] = number() * root; let l = (0..<bands.count - 1).map { _ in loud[min(95, g.get(8))] }; var i = 2, k = 0, now = l[0]
        while i < size { let end = min(size, g.bit() ? i + 8 * [2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 16, 32, 64][g.get(4)] : i + 8), w = g.get(4)
            if w == 0 { i = end; while k < l.count, bands[k] < i { now = l[k]; k += 1 } } else { while i < end { if k < l.count, bands[k] == i { now = l[k]; k += 1 }; let v = g.get(w); if v != 0 { q[i] = g.bit() ? -now * Float(v) : now * Float(v) }; i += 1 } } }
        return q
    }
    /// The inverse cosine transform, halved again and again.
    private func back(_ q: [Float]) -> [Float] {
        func go(_ x: [Float]) -> [Float] { let n = x.count; if n == 1 { return x }; let h = n / 2; var e = [Float](repeating: 0, count: h), o = e; for i in 0..<h { e[i] = x[2 * i]; o[i] = x[2 * i + 1] + (i > 0 ? x[2 * i - 1] : 0) }
            let a = go(e), b = go(o), step = size / n; var y = x; for i in 0..<h { let c = b[i] / (2 * cosines[(2 * i + 1) * step]); y[i] = a[i] + c; y[n - 1 - i] = a[i] - c }; return y }
        return go(q)
    }
}
