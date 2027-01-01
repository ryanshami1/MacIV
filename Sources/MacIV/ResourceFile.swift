import CoreGraphics
import Foundation
import ImageIO
import simd

/// A game resource that can grow. The game loads one in pages whose sizes stand in its header, and nothing may cross the border of a page.
final class ResourceFile {
    private(set) var v: [UInt8], p: [UInt8]; let type: UInt32; private let top: UInt32; private var vs: Int, ps: Int
    /// Places in the second part that are no longer used.
    private var free: [Range<Int>] = []

    init(_ d: Data) throws {
        guard let r = Resource(d) else { throw ViewerError("That isn't a GTA IV model or texture file.") }; let f = Blob(Data(d.prefix(12))).u32(8)
        type = r.type; top = f & 0xC0000000; vs = Int(f >> 11 & 15); ps = Int(f >> 26 & 15); v = [UInt8](r.v.slice(0, r.v.count)); p = [UInt8](r.p.slice(0, r.p.count))
    }
    /// A new one with nothing in it yet.
    init(type t: UInt32, top u: UInt32) { type = t; top = u; vs = 0; ps = 0; v = []; p = [] }
    func u8(_ o: Int) -> Int { Int(v[o]) }
    func u16(_ o: Int) -> Int { Int(v[o]) | Int(v[o + 1]) << 8 }
    func u32(_ o: Int) -> UInt32 { v.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) } }
    func ptr(_ o: Int) -> Int? { let x = u32(o); return x >> 28 == 5 && Int(x & 0xFFFFFFF) < v.count ? Int(x & 0xFFFFFFF) : nil }
    func phys(_ o: Int) -> Int? { let x = u32(o); return x >> 28 == 6 && Int(x & 0xFFFFFFF) < p.count ? Int(x & 0xFFFFFFF) : nil }
    func list(_ o: Int) -> [Int] { ptr(o).map { a in (0..<u16(o + 4)).compactMap { ptr(a + 4 * $0) } } ?? [] }
    func str(_ o: Int) -> String { ptr(o).map { String(decoding: v[$0...].prefix { $0 != 0 }, as: UTF8.self) } ?? "" }
    func bytes(_ o: Int, _ n: Int) -> [UInt8] { Array(v[o..<min(v.count, o + n)]) }

    func set<T>(_ o: Int, _ x: T) { v.withUnsafeMutableBytes { $0.storeBytes(of: x, toByteOffset: o, as: T.self) } }
    func set(_ o: Int, to t: Int?) { set(o, t.map { UInt32($0) | 0x50000000 } ?? 0) }
    func set(_ o: Int, data t: Int?) { set(o, t.map { UInt32($0) | 0x60000000 } ?? 0) }
    func set(_ o: Int, _ a: SIMD3<Float>) { set(o, a.x); set(o + 4, a.y); set(o + 8, a.z) }

    private static func room(_ a: inout [UInt8], _ shift: inout Int, _ n: Int) -> Int {
        while 4096 << shift < n { shift += 1 }; let page = 4096 << shift; var at = (a.count + 15) & ~15; if at / page != (at + max(n, 1) - 1) / page { at = (at / page + 1) * page }
        a += [UInt8](repeating: 0, count: at + n - a.count); return at
    }
    /// Room for a structure.
    func new(_ b: [UInt8]) -> Int { let o = Self.room(&v, &vs, b.count); v.replaceSubrange(o..<o + b.count, with: b); return o }
    func new(_ s: String) -> Int { new(Array(s.utf8) + [0]) }
    func new(pointers l: [Int]) -> Int { new(l.flatMap { x in withUnsafeBytes(of: UInt32(x) | 0x50000000) { Array($0) } }) }
    func new<T>(numbers l: [T]) -> Int { new(l.withUnsafeBytes { Array($0) }) }
    /// Room for pictures, corners and faces.
    func new(data b: [UInt8]) -> Int {
        if let i = free.indices.filter({ free[$0].count >= b.count }).min(by: { free[$0].count < free[$1].count }) { let o = free[i].lowerBound; p.replaceSubrange(o..<o + b.count, with: b); let next = (o + b.count + 15) & ~15; if next < free[i].upperBound { free[i] = next..<free[i].upperBound } else { free.remove(at: i) }; return o }
        let o = Self.room(&p, &ps, b.count); p.replaceSubrange(o..<o + b.count, with: b); return o
    }
    /// Writes over data that is already there.
    func put(data o: Int, _ b: [UInt8]) { p.replaceSubrange(o..<o + b.count, with: b) }
    func drop(data o: Int, _ n: Int) { if o & 15 == 0, n > 63, !free.contains(where: { $0.overlaps(o..<o + n) }) { free.append(o..<o + n) } }

    private static func pages(_ a: inout [UInt8], _ shift: Int) throws -> UInt32 {
        guard !a.isEmpty else { return 0 }; var s = shift; while a.count / (4096 << s) > 125 { s += 1 }; guard s < 16 else { throw ViewerError("The file gets too big for the game.") }
        let page = 4096 << s, full = a.count / page, rest = a.count - full * page; var n = full << 4
        if rest > 0 { let k = (0...4).first { 256 << (s + $0) >= rest }!; n += 1 << k; a += [UInt8](repeating: 0, count: (256 << (s + k)) - rest) }
        return UInt32(n | s << 11)
    }
    func data() throws -> Data {
        var a = v, b = p; let f = try Self.pages(&a, vs) | Self.pages(&b, ps) << 15 | top
        return try Paint.pack(Data(a) + Data(b), header: Data([0x52, 0x53, 0x43, 0x05]) + withUnsafeBytes(of: type) { Data($0) } + withUnsafeBytes(of: f) { Data($0) })
    }
}

/// The part of a file that holds textures: a whole texture file, or the ones a model brings itself.
enum TextureShelf {
    struct Picture { let name: String, image: CGImage }
    /// The marks real textures and their shelf carry; they come from the player's own files.
    struct Marks { let shelf: UInt32, texture: UInt32
        init(shelf s: UInt32, texture t: UInt32) { shelf = s; texture = t }
        init?(_ d: Data) { guard let r = Resource(d), r.type == 8, let a = r.ptr(24), let t = r.ptr(a) else { return nil }; shelf = r.v.u32(0); texture = r.v.u32(t) } }

    static func size(_ n: Int) -> Int { var s = 4; while s < 2048, s * 3 / 2 <= n { s *= 2 }; return s }
    static func clear(_ i: CGImage) -> Bool { ![.none, .noneSkipFirst, .noneSkipLast].contains(i.alphaInfo) && Paint.hasHoles(i) }

    /// Adds pictures as textures, in place of any with the same name, and takes `without` out.
    static func add(_ l: [Picture], to f: ResourceFile, at o: Int, _ m: Marks, without: Set<String> = []) throws {
        var all: [UInt32: Int] = [:]; if let k = f.ptr(o + 16), let a = f.ptr(o + 24) { for i in 0..<f.u16(o + 20) { if let t = f.ptr(a + 4 * i) { all[f.u32(k + 4 * i)] = t } } }
        for n in without { all[joaat(n)] = nil }
        for x in l {
            let w = size(x.image.width), h = size(x.image.height), holes = clear(x.image), format: UInt32 = holes ? 0x35545844 : 0x31545844, n = max(1, Int(log2(Double(min(w, h)))) - 1), name = x.name.lowercased()
            var b = [UInt8](repeating: 0, count: 0x50); b.withUnsafeMutableBytes { b in b.storeBytes(of: m.texture, toByteOffset: 0, as: UInt32.self); b.storeBytes(of: 0x10000, toByteOffset: 8, as: UInt32.self)
                b.storeBytes(of: UInt16(w), toByteOffset: 0x1C, as: UInt16.self); b.storeBytes(of: UInt16(h), toByteOffset: 0x1E, as: UInt16.self); b.storeBytes(of: format, toByteOffset: 0x20, as: UInt32.self); b.storeBytes(of: UInt16(holes ? w : w / 2), toByteOffset: 0x24, as: UInt16.self); b[0x27] = UInt8(n)
                for k in 0..<3 { b.storeBytes(of: Float(1), toByteOffset: 0x28 + 4 * k, as: Float.self) } }
            let t = f.new(b), d = f.new(data: [UInt8](try Paint.levels(x.image, w, h, n, format))); f.set(t + 0x14, to: f.new("pack:/\(name).dds")); f.set(t + 0x48, data: d); all[joaat(name)] = t
        }
        let keys = all.keys.sorted(), n = UInt16(keys.count); guard !keys.isEmpty else { throw ViewerError("A texture file can't be empty.") }
        f.set(o + 16, to: f.new(numbers: keys)); f.set(o + 20, n); f.set(o + 22, n); f.set(o + 24, to: f.new(pointers: keys.map { all[$0]! })); f.set(o + 28, n); f.set(o + 30, n)
    }
    /// A new texture file, made on the pattern of one of the game's.
    static func file(_ l: [Picture], like d: Data) throws -> Data { let f = try ResourceFile(d); guard let m = Marks(d) else { throw ViewerError("That isn't a texture file.") }; let old = Models.textures(Resource(d)!); for t in old.values { f.drop(data: t.at, t.data.count) }; try add(l, to: f, at: 0, m, without: Set(old.values.map(\.name)).subtracting(l.map { $0.name.lowercased() })); return try f.data() }
    static func changed(_ d: Data, add l: [Picture], without: Set<String> = []) throws -> Data { let f = try ResourceFile(d); guard let m = Marks(d) else { throw ViewerError("That isn't a texture file.") }; try add(l, to: f, at: 0, m, without: without); return try f.data() }

    static func read(_ u: URL) throws -> Picture {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { throw ViewerError("\(u.lastPathComponent) isn't a picture MacIV can read.") }
        return Picture(name: u.deletingPathExtension().lastPathComponent.lowercased(), image: i)
    }
    static func plain(_ name: String, _ c: SIMD3<Float>) -> Picture { let k = c.clamped(lowerBound: .zero, upperBound: .one); let x = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; x.setFillColor(CGColor(srgbRed: CGFloat(k.x), green: CGFloat(k.y), blue: CGFloat(k.z), alpha: 1)); x.fill(CGRect(x: 0, y: 0, width: 8, height: 8)); return Picture(name: name, image: x.makeImage()!) }
}
