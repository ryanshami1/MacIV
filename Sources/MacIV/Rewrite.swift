import Foundation


/// Writes changes into an IMG or RPF archive. Only ever pointed at a temporary copy; `Workshop` swaps that copy in once it checks out.
enum Rewriter {
    static let block = 2048
    static func isResource(_ d: Data) -> Bool { d.count > 14 && d.prefix(4) == Data([0x52, 0x53, 0x43, 0x05]) }
    private static func u32(_ d: Data, _ o: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(d[d.startIndex + o + $1]) << UInt32(8 * $1) } }
    private static func put(_ v: UInt32, _ d: inout Data, _ o: Int) { for k in 0..<4 { d[d.startIndex + o + k] = UInt8(truncatingIfNeeded: v >> UInt32(8 * k)) } }

    private final class Out {
        let fd: Int32
        init(_ u: URL) throws { fd = open(u.path, O_RDWR); if fd < 0 { throw ViewerError("Can't write \(u.lastPathComponent).") } }
        deinit { close(fd) }
        func write(_ d: Data, at off: Int) throws {
            try d.withUnsafeBytes { p in var n = 0
                while n < d.count { let k = pwrite(fd, p.baseAddress! + n, d.count - n, off_t(off + n)); if k <= 0 { throw ViewerError("Writing failed: \(String(cString: strerror(errno)))") }; n += k } }
        }
        func finish(_ size: Int) throws { guard ftruncate(fd, off_t(size)) == 0, fsync(fd) == 0 else { throw ViewerError("Writing failed: \(String(cString: strerror(errno)))") } }
    }
    /// Places new data in the first gap that fits, or after everything else. Works in 2048-byte blocks.
    private struct Space {
        var used: [(Int, Int)]
        init(_ u: [(Int, Int)]) { used = u.filter { $0.1 > 0 }.sorted { $0.0 < $1.0 } }
        var end: Int { used.map { $0.0 + $0.1 }.max() ?? 0 }
        mutating func take(_ n: Int) -> Int {
            var at = 0, i = 0
            while i < used.count, used[i].0 - at < n { at = max(at, used[i].0 + used[i].1); i += 1 }
            used.insert((at, n), at: i); return at
        }
    }
    private static func padded(_ d: Data) -> Data { let r = d.count % block; return r == 0 ? d : d + Data(count: block - r) }

    static func apply(_ ops: [ArchiveOp], to u: URL, _ key: GameKey) throws {
        if u.pathExtension.lowercased() == "rpf" || ReadKind(u) == .rpf { try rpf(ops, u, key) } else { try img(ops, u, key) }
    }
    private enum Form { case img, rpf }
    private static func ReadKind(_ u: URL) -> Form { (try? ReadFile(u))?.read(0, 3) == Data("RPF".utf8) ? .rpf : .img }

    // MARK: IMG version 3

    private struct Rec { var name: Data, w0: UInt32, w1: UInt32, at: Int, blocks: Int, low: UInt16, fresh: Data? = nil
        var key: String { String(decoding: name, as: UTF8.self).lowercased() } }

    /// A new archive with nothing but these files, in the form of the one they belong to.
    static func excerpt(_ ops: [ArchiveOp], of u: URL, to: URL, _ key: GameKey) throws {
        guard FileManager.default.createFile(atPath: to.path, contents: nil) else { throw ViewerError("Can't write \(to.lastPathComponent).") }; try img(ops, u, key, alone: to)
    }
    private static func img(_ ops: [ArchiveOp], _ u: URL, _ key: GameKey, alone: URL? = nil) throws {
        let f = try ReadFile(u); var h = f.read(0, 20); guard h.count == 20 else { throw ViewerError("\(u.lastPathComponent) is empty, so MacIV can't edit it.") }
        let magic = Data([0x52, 0x2A, 0x4E, 0xA9]), enc = h.prefix(4) != magic; if enc { h = key.decrypt(h) }
        guard h.prefix(4) == magic, u32(h, 4) == 3 else { throw ViewerError("\(u.lastPathComponent) isn't an archive MacIV can edit.") }
        let n = Int(u32(h, 8)), size = Int(u32(h, 12)); var t = f.read(20, size); if enc { t = key.decrypt(t) }
        guard t.count == size, n * 16 <= size else { throw ViewerError("\(u.lastPathComponent) is damaged.") }
        var recs: [Rec] = [], s = n * 16
        for i in 0..<n {
            let e = t[s...].firstIndex(of: 0) ?? t.endIndex, w = u32(t, i * 16 + 12)
            recs.append(.init(name: t[s..<e], w0: u32(t, i * 16), w1: u32(t, i * 16 + 4), at: Int(u32(t, i * 16 + 8)), blocks: Int(w & 0xFFFF), low: UInt16(w >> 16))); s = min(e + 1, t.endIndex)
        }
        for op in ops {
            let k = op.name.lowercased(), i = recs.lastIndex { $0.key == k }
            guard let d = op.data else { if i == nil { throw ViewerError("\(op.name) isn't in \(u.lastPathComponent).") }; recs.removeAll { $0.key == k }; continue }
            let b = (d.count + block - 1) / block; guard b <= 0xFFFF else { throw ViewerError("\(op.name) is too big for an IMG archive (128 MB at most).") }
            guard !k.isEmpty, k.utf8.count < 64, k.utf8.allSatisfy({ $0 > 32 && $0 < 127 && $0 != 47 && $0 != 92 }) else { throw ViewerError("\(op.name) isn't a name the game can use.") }
            var r = i.map { recs[$0] } ?? Rec(name: Data(op.name.utf8), w0: 0, w1: 0, at: 0, blocks: 0, low: 0)
            let res = isResource(d), ext = (k as NSString).pathExtension
            if res { r.w0 = u32(d, 8); r.w1 = u32(d, 4) } else { r.w0 = UInt32(d.count); if i == nil || r.low & 0x2000 != 0 { r.w1 = recs.first { $0.low & 0x2000 == 0 && ($0.key as NSString).pathExtension == ext }?.w1 ?? 0 } }
            r.low = UInt16(b * block - d.count) | (res ? 0x2000 : 0); r.blocks = b; r.fresh = d
            if let i { recs[i] = r } else { recs.append(r) }
        }
        if alone != nil { recs.removeAll { $0.fresh == nil } }
        // A longer table can reach into the first files; those move out of the way.
        let names = recs.reduce(0) { $0 + $1.name.count + 1 }, table = recs.count * 16 + names, head = (20 + table + block - 1) / block
        for i in recs.indices where recs[i].fresh == nil && recs[i].blocks > 0 && recs[i].at < head { recs[i].fresh = f.read(recs[i].at * block, recs[i].blocks * block) }
        var space = Space([(0, head)] + recs.filter { $0.fresh == nil }.map { ($0.at, $0.blocks) }); let out = try Out(alone ?? u)
        for i in recs.indices { if let d = recs[i].fresh { recs[i].at = recs[i].blocks == 0 ? head : space.take(recs[i].blocks); if !d.isEmpty { try out.write(padded(d), at: recs[i].at * block) } } }
        var nt = Data(count: recs.count * 16)
        for (i, r) in recs.enumerated() { put(r.w0, &nt, i * 16); put(r.w1, &nt, i * 16 + 4); put(UInt32(r.at), &nt, i * 16 + 8); put(UInt32(r.blocks) | UInt32(r.low) << 16, &nt, i * 16 + 12) }
        for r in recs { nt += r.name; nt.append(0) }
        put(UInt32(recs.count), &h, 8); put(UInt32(nt.count), &h, 12)
        try out.write(padded((enc ? key.encrypt(h) : h) + (enc ? key.encrypt(nt) : nt)), at: 0); try out.finish(max(head, space.end) * block)
    }

    // MARK: RPF2 and RPF3

    /// One line of an RPF's table. A folder says where its files start and how many there are; the game expects them in order, by name or by number.
    private struct Line { var w: [UInt32]; var name = Data(), fresh: Data? = nil; let folder: Bool
        var first: Int { get { Int(w[2] & 0x7FFFFFFF) } set { w[2] = 0x80000000 | UInt32(newValue) } }
        var count: Int { get { Int(w[3] & 0x0FFFFFFF) } set { w[3] = w[3] & 0xF0000000 | UInt32(newValue) } }
        var text: String { String(decoding: name, as: UTF8.self).lowercased() } }

    /// The number a sound archive knows a file by: `#123`, eight hexadecimal digits, or the name itself.
    static func number(_ name: String) -> UInt32 {
        if name.hasPrefix("#"), let n = UInt32(name.dropFirst()) { return n }
        let s = ((name as NSString).lastPathComponent as NSString).deletingPathExtension; return s.count == 8 ? UInt32(s, radix: 16) ?? joaat(s) : joaat(s)
    }

    private static func rpf(_ ops: [ArchiveOp], _ u: URL, _ key: GameKey) throws {
        let f = try ReadFile(u); var h = f.read(0, 20); guard h.count == 20 else { throw ViewerError("\(u.lastPathComponent) is empty.") }
        let named = u32(h, 0) == 0x32465052, size = Int(u32(h, 4)), n = Int(u32(h, 8)), enc = u32(h, 16) != 0
        guard named || u32(h, 0) == 0x33465052 else { throw ViewerError("\(u.lastPathComponent) isn't an RPF archive.") }
        var t = f.read(0x800, size); if enc { t = key.decrypt(t) }; guard t.count == size, n * 16 <= size else { throw ViewerError("\(u.lastPathComponent) is damaged.") }
        let b = Blob(t); var used = 0
        var lines: [Line] = (0..<n).map { i in let w = (0..<4).map { b.u32(i * 16 + 4 * $0) }; var l = Line(w: w, folder: w[2] >> 31 != 0)
            if named { l.name = Data(b.cstr(n * 16 + Int(w[0])).utf8); used = max(used, Int(w[0]) + l.name.count + 1) }; return l }
        guard lines.allSatisfy({ !$0.folder || $0.first + $0.count <= n }) else { throw ViewerError("\(u.lastPathComponent) is damaged.") }
        func res(_ l: Line) -> Bool { named && l.w[3] & 0xC0000000 != 0 }
        for op in ops {
            let k = op.name.lowercased(), at = lines.firstIndex { !$0.folder && (named ? $0.text == k : $0.w[0] == number(k)) }
            guard let d = op.data else {
                guard let at else { throw ViewerError("\(op.name) isn't in \(u.lastPathComponent).") }; lines.remove(at: at)
                for i in lines.indices where lines[i].folder { if lines[i].first > at { lines[i].first -= 1 } else if at < lines[i].first + lines[i].count { lines[i].count -= 1 } }; continue
            }
            if let at { guard res(lines[at]) == (named && isResource(d)) else { throw ViewerError("\(op.name) isn't the same type as the one it replaces.") }; lines[at].fresh = d; continue }
            guard named ? !k.isEmpty && k.utf8.count < 128 && k.utf8.allSatisfy({ $0 > 32 && $0 < 127 && $0 != 47 && $0 != 92 }) : k.hasPrefix("#") else { throw ViewerError("\(op.name) isn't a name the game can use here.") }
            // New files go where the others are: into the folder that holds the most.
            func files(_ l: Line) -> Int { (l.first..<l.first + l.count).filter { !lines[$0].folder }.count }
            guard let dir = lines.indices.filter({ lines[$0].folder }).max(by: { files(lines[$0]) < files(lines[$1]) }) else { throw ViewerError("\(u.lastPathComponent) has no folder to put files in.") }
            var l = Line(w: [named ? UInt32(used) : number(k), 0, 0, 0], folder: false); if named { l.name = Data(op.name.utf8); used += l.name.count + 1; if isResource(d) { l.w[3] = 0x80000000 } }; l.fresh = d
            let a = lines[dir].first, all = lines[dir].count, to = (a..<a + all).first { named ? lines[$0].text > k : lines[$0].w[0] > l.w[0] } ?? a + all
            for i in lines.indices where lines[i].folder && i != dir && lines[i].first >= to { lines[i].first += 1 }
            if lines[dir].w[1] == UInt32(all) { lines[dir].w[1] += 1 }; lines[dir].count += 1; lines.insert(l, at: to)
        }
        // A longer table can reach into the first files; those move out of the way.
        let whole = max(size, (lines.count * 16 + used + block - 1) / block * block), head = (0x800 + whole + block - 1) / block
        func place(_ l: Line) -> Int { Int(res(l) ? l.w[2] & 0x7FFFFF00 : l.w[2]) }
        for i in lines.indices where !lines[i].folder && lines[i].fresh == nil && lines[i].w[1] > 0 && place(lines[i]) < head * block { lines[i].fresh = f.read(place(lines[i]), Int(lines[i].w[1])) }
        var space = Space([(0, head)] + lines.filter { !$0.folder && $0.fresh == nil }.map { (place($0) / block, (Int($0.w[1]) + block - 1) / block) }); let out = try Out(u)
        for i in lines.indices { guard let d = lines[i].fresh else { continue }
            let o = space.take((d.count + block - 1) / block) * block, r = res(lines[i]); guard o + d.count < 0x7FFFFFFF else { throw ViewerError("\(u.lastPathComponent) would get too big.") }
            lines[i].w[1] = UInt32(d.count); lines[i].w[2] = UInt32(o) | (r ? u32(d, 4) & 0xFF : 0); lines[i].w[3] = r ? u32(d, 8) : UInt32(d.count); if !d.isEmpty { try out.write(padded(d), at: o) }
        }
        var new = Data(count: whole); for (i, l) in lines.enumerated() { for k in 0..<4 { put(l.w[k], &new, i * 16 + 4 * k) }; if named { let at = lines.count * 16 + Int(l.w[0]); new.replaceSubrange(at..<at + l.name.count, with: l.name) } }
        if lines.count == n, whole == size { new.replaceSubrange((n * 16 + used)..., with: t[(t.startIndex + n * 16 + used)...]) }        // nothing added or removed: what follows the names stays too
        put(UInt32(whole), &h, 4); put(UInt32(lines.count), &h, 8); try out.write(h, at: 0); try out.write(enc ? key.encrypt(new) : new, at: 0x800); try out.finish(space.end * block)
    }
}
