import Foundation
import Network
import os

/// The game's files as i4 has them. The folder looks like the installed game, but the big archives start out empty and fill up with the pieces that were needed, which come from MacIV on the Mac. Whatever has come once stays, so it also works away from the Mac.
final class Remote: @unchecked Sendable {
    static let shared = Remote()
    let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("i4"), root: URL
    private let lock = NSLock(); private var kept: [String: Kept] = [:], pool: [Line] = [], place: NWEndpoint?, secret: NWParameters?, quiet = Date.distantPast
    private let turns = DispatchSemaphore(value: 5)
    private(set) var listing: Wire.Listing?
    /// Off in offline mode: then nothing is asked of the Mac at all.
    private var allowed = true
    /// Told when the Mac answers or stops answering.
    var heard: (@Sendable (Bool) -> Void)?

    private init() {
        root = home.appendingPathComponent("GTAIV"); let f = FileManager.default; try? f.createDirectory(at: root, withIntermediateDirectories: true); var h = home, v = URLResourceValues(); v.isExcludedFromBackup = true; try? h.setResourceValues(v)
        var r = rlimit(); if getrlimit(RLIMIT_NOFILE, &r) == 0 { r.rlim_cur = min(r.rlim_max, 4096); setrlimit(RLIMIT_NOFILE, &r) }   // the game has more archives than an app may usually have open
        if let d = try? Data(contentsOf: home.appendingPathComponent("list.json")), let l = try? JSONDecoder().decode(Wire.Listing.self, from: d) { listing = l; for x in l.files { kept[x.path] = Kept(x, self) } }
        ReadFile.distant = { [weak self] u in self?.file(u) }; ReadFile.reachable = { [weak self] in guard let self else { return false }; lock.lock(); defer { lock.unlock() }; return allowed && place != nil }
    }
    private func file(_ u: URL) -> Kept? { let r = root.path + "/"; guard u.path.hasPrefix(r) else { return nil }; lock.lock(); defer { lock.unlock() }; return kept[String(u.path.dropFirst(r.count))] }
    var files: [Kept] { lock.lock(); defer { lock.unlock() }; return Array(kept.values) }
    /// Whether everything needed to open the game is here.
    var usable: Bool { listing != nil && files.allSatisfy { $0.packed || $0.whole } }

    func aim(_ e: NWEndpoint?, _ code: String) { let p = Wire.parameters(code); lock.lock(); place = e; secret = p; let l = pool; pool = []; quiet = .distantPast; lock.unlock(); for x in l { x.close() } }
    func allow(_ on: Bool) { lock.lock(); allowed = on; quiet = .distantPast; let l = on ? [] : pool; if !on { pool = [] }; lock.unlock(); for x in l { x.close() } }
    /// Tries again at once instead of waiting a little, after the user asked or the app came back.
    func wake() { lock.lock(); quiet = .distantPast; let l = pool; pool = []; lock.unlock(); for x in l { x.close() } }

    enum Reply { case data(Data), refused, silent }
    /// Asks the Mac and waits for the answer.
    func ask(_ a: Wire.Ask) -> Reply {
        turns.wait(); defer { turns.signal() }
        for go in 0..<2 {
            lock.lock(); guard allowed, let place, let secret, Date() >= quiet else { lock.unlock(); return .silent }; let line = go == 0 ? pool.popLast() : nil; lock.unlock()
            guard let l = line ?? Line(place, secret) else { continue }; let r = l.ask(a)
            if case .silent = r { l.close(); continue }; lock.lock(); pool.append(l); lock.unlock(); heard?(true); return r
        }
        lock.lock(); quiet = Date() + 3; lock.unlock(); heard?(false); return .silent
    }
    /// Gets the listing and the small loose files. Files that changed on the Mac are thrown away here.
    func sync(_ told: @escaping @Sendable (Double) -> Void) throws {
        guard case .data(let d) = ask(.init()), let l = try? JSONDecoder().decode(Wire.Listing.self, from: d) else { throw ViewerError("MacIV doesn't answer. Check the code, that it is open with i4 turned on, and that both are on the same Wi-Fi.") }
        guard l.files.contains(where: { $0.path == "GTAIV.exe" }), !l.files.contains(where: { $0.path.hasPrefix("/") || $0.path.split(separator: "/").contains("..") }) else { throw ViewerError("MacIV sent a list that i4 can't use.") }
        let need = l.files.reduce(0) { $0 + ($1.path == "GTAIV.exe" ? $1.size : 0) }; guard need > 0 else { throw ViewerError("MacIV has no game to share.") }
        lock.lock(); let old = kept; lock.unlock(); var new: [String: Kept] = [:]; for f in l.files { if let k = old[f.path], k.info == f { new[f.path] = k } else { old[f.path]?.drop(); let k = Kept(f, self); if old[f.path] == nil { k.drop() }; new[f.path] = k } }
        for (p, k) in old where new[p] == nil { k.drop() }
        try JSONEncoder().encode(l).write(to: home.appendingPathComponent("list.json"), options: .atomic); lock.lock(); kept = new; listing = l; lock.unlock()
        for k in new.values where k.packed { try k.prepare() }
        let loose = new.values.filter { !$0.packed && !$0.whole }, total = max(1, loose.reduce(0) { $0 + $1.info.size }), done = OSAllocatedUnfairLock(initialState: (0, false))
        DispatchQueue.concurrentPerform(iterations: loose.count) { i in if done.withLock({ $0.1 }) { return }; let ok = loose[i].take(); let n = done.withLock { $0.0 += loose[i].info.size; if !ok { $0.1 = true }; return $0.0 }; told(Double(n) / Double(total)) }
        if done.withLock({ $0.1 }) { throw ViewerError("The connection to MacIV was lost. What has come so far is kept, so just try again.") }
    }
    /// Forgets the Mac and everything from it.
    func forget() { aim(nil, ""); lock.lock(); kept = [:]; listing = nil; lock.unlock(); try? FileManager.default.removeItem(at: home); try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true); var h = home, v = URLResourceValues(); v.isExcludedFromBackup = true; try? h.setResourceValues(v) }

    /// One connection. Used by one reader at a time.
    private final class Line: @unchecked Sendable {
        private let c: NWConnection, q = DispatchQueue(label: "i4 line", qos: .userInitiated)
        init?(_ e: NWEndpoint, _ p: NWParameters) {
            c = NWConnection(to: e, using: p); let up = DispatchSemaphore(value: 0), ok = OSAllocatedUnfairLock(initialState: false)
            c.stateUpdateHandler = { s in switch s { case .ready: ok.withLock { $0 = true }; up.signal(); case .failed, .cancelled: up.signal(); case .waiting(.tls): up.signal(); case .waiting(.posix(.ECONNREFUSED)): up.signal(); default: break } }; c.start(queue: q)
            if up.wait(timeout: .now() + 8) == .timedOut || !ok.withLock({ $0 }) { c.cancel(); return nil }
        }
        func close() { c.cancel() }
        func ask(_ a: Wire.Ask) -> Reply {
            guard let d = try? JSONEncoder().encode(a) else { return .silent }; let got = DispatchSemaphore(value: 0), box = OSAllocatedUnfairLock(initialState: Reply.silent)
            c.send(content: Wire.number(UInt32(d.count)) + d, completion: .contentProcessed { e in if e != nil { got.signal() } })
            c.receive(minimumIncompleteLength: 4, maximumLength: 4) { [c] d, _, _, e in guard let d, d.count == 4, e == nil else { got.signal(); return }; let n = Wire.number(d); if n == Wire.refused { box.withLock { $0 = .refused }; got.signal(); return }
                guard n > 0, n < 64 << 20 else { got.signal(); return }; c.receive(minimumIncompleteLength: Int(n), maximumLength: Int(n)) { d, _, _, e in if let d, d.count == Int(n) { box.withLock { $0 = .data(d) } }; got.signal() } }
            return got.wait(timeout: .now() + 20) == .timedOut ? .silent : box.withLock { $0 }
        }
    }
}

/// One of the game's files, with a note of which pieces have come.
final class Kept: Distant, @unchecked Sendable {
    static let piece = 64 << 10
    let info: Wire.File; private unowned let remote: Remote; private let url: URL, note: URL, lock = NSLock(); private var have: [UInt8], count = 0, dirty = 0
    var packed: Bool { let l = info.path.lowercased(); return l.hasSuffix(".img") || l.hasSuffix(".rpf") }
    private var pieces: Int { (info.size + Self.piece - 1) / Self.piece }
    init(_ f: Wire.File, _ r: Remote) {
        info = f; remote = r; url = r.root.appendingPathComponent(f.path); note = r.home.appendingPathComponent("have/" + f.path.replacingOccurrences(of: "/", with: "+")); let n = (f.size + Self.piece - 1) / Self.piece
        if let d = try? Data(contentsOf: note), d.count == (n + 7) / 8 { have = [UInt8](d); for i in 0..<n where have[i >> 3] >> (i & 7) & 1 == 1 { count += 1 } } else { have = [UInt8](repeating: 0, count: (n + 7) / 8) }
    }
    var whole: Bool { packed ? { lock.lock(); defer { lock.unlock() }; return count == pieces }() : ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) == info.size }
    /// How much of it is here.
    var bytes: Int { if !packed { return whole ? info.size : 0 }; lock.lock(); defer { lock.unlock() }; return min(info.size, count * Self.piece) }
    /// A file of the right size with nothing in it yet; it takes no room until pieces arrive.
    func prepare() throws {
        if (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int == info.size { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); lock.lock(); have = [UInt8](repeating: 0, count: (pieces + 7) / 8); count = 0; lock.unlock(); try? FileManager.default.removeItem(at: note)
        guard hollow() else { throw ViewerError("There is no room for the game's files.") }
    }
    /// Makes it one big hole. Only setting the length isn't enough: the disk would then fill the gaps between pieces with zeros, which takes many times the room.
    private func hollow() -> Bool {
        let fd = open(url.path, O_CREAT | O_RDWR, 0o644); guard fd >= 0 else { return false }; defer { close(fd) }; guard info.size > 0, ftruncate(fd, 0) == 0, ftruncate(fd, off_t(info.size)) == 0 else { return false }
        var none: UInt8 = 0; pwrite(fd, &none, 1, off_t(info.size - 1)); var h = fpunchhole_t(fp_flags: 0, reserved: 0, fp_offset: 0, fp_length: off_t(info.size / 4096 * 4096)); if h.fp_length > 0 { _ = fcntl(fd, F_PUNCHHOLE, &h) }; return true
    }
    /// Throws the pieces away.
    func drop() { try? FileManager.default.removeItem(at: note); try? FileManager.default.removeItem(at: url); lock.lock(); have = [UInt8](repeating: 0, count: (pieces + 7) / 8); count = 0; dirty = 0; lock.unlock() }
    /// Empties it without replacing it, as it may be open.
    func empty() { guard packed else { return }; try? FileManager.default.removeItem(at: note); lock.lock(); have = [UInt8](repeating: 0, count: (pieces + 7) / 8); count = 0; dirty = 0; lock.unlock(); _ = hollow() }

    func fetch(_ off: Int, _ n: Int) -> Bool {
        guard off >= 0, off < info.size else { return true }; let end = min(info.size, off + n); var i = off / Self.piece; let last = (end - 1) / Self.piece
        while i <= last {
            lock.lock(); while i <= last, has(i) { i += 1 }; var j = i; while j <= last, !has(j), (j + 1 - i) * Self.piece <= Wire.most { j += 1 }; lock.unlock(); if i > last { break }
            let at = i * Self.piece, size = min(info.size, j * Self.piece) - at; guard case .data(let d) = remote.ask(.init(path: info.path, at: at, size: size, stamp: info.stamp)), d.count == size, put(d, at) else { return false }
            lock.lock(); for k in i..<j where !has(k) { have[k >> 3] |= 1 << UInt8(k & 7); count += 1; dirty += 1 }; let save = dirty >= 64 || count == pieces; lock.unlock(); if save { remember() }; i = j
        }
        return true
    }
    private func has(_ i: Int) -> Bool { have[i >> 3] >> UInt8(i & 7) & 1 == 1 }
    private func put(_ d: Data, _ at: Int) -> Bool { let fd = open(url.path, O_WRONLY); guard fd >= 0 else { return false }; defer { close(fd) }; return d.withUnsafeBytes { pwrite(fd, $0.baseAddress!, d.count, off_t(at)) } == d.count }
    /// Writes down which pieces are here. A piece that isn't written down yet when the app is closed just comes again.
    func remember() { lock.lock(); let h = Data(have), any = dirty > 0; dirty = 0; lock.unlock(); guard any else { return }; try? FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true); try? h.write(to: note, options: .atomic) }
    /// Gets a loose file in one go.
    func take() -> Bool {
        var all = Data(capacity: info.size); while all.count < info.size { guard case .data(let d) = remote.ask(.init(path: info.path, at: all.count, size: min(Wire.most, info.size - all.count), stamp: info.stamp)), !d.isEmpty else { return false }; all.append(d) }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); return (try? all.write(to: url, options: .atomic)) != nil
    }
}
