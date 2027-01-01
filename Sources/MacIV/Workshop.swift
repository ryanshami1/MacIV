import Foundation
import CryptoKit

/// A file to put into the game, or take out of it. `archive` is nil for loose files, whose `name` is then a path.
struct Write { let archive: String?, name: String, data: Data?
    var place: String { (archive.map { $0 + "/" } ?? "") + name } }

struct Change: Codable { let archive: String?, name: String; var before: String?, beforeHash: String?, afterHash: String?
    /// Kept only while the change is switched off; otherwise the game has it, or the next change on the same file.
    var after: String? = nil
    var place: String { (archive.map { $0 + "/" } ?? "") + name } }
/// `mod` marks one that came as a package or files from elsewhere, rather than a change made here.
struct Edit: Codable, Identifiable { let id: UUID, title: String, date: Date; var changes: [Change], finished = false, off: Bool? = nil, mod: Bool? = nil }

/// Everything that changes the game goes through here. Each archive is copied, the copy is changed and checked, and only then
/// swapped in. The state before MacIV's first change is kept, and so is what every single change replaced.
final class Workshop: @unchecked Sendable {
    let lib: GameLibrary, dir: URL
    struct State: Codable { var edits: [Edit] = [], added: [String] = [] }
    /// The list as it was before a rearrangement that hasn't finished, and what the game's files are to be after it.
    struct Pending: Codable { struct Mark: Codable { let archive: String?, name: String, hash: String? }; let old: State, marks: [Mark] }
    var state = State(); let lock = NSLock(); private let fm = FileManager.default
    var edits: [Edit] { lock.lock(); defer { lock.unlock() }; return state.edits.reversed() }
    private var originals: URL { dir.appendingPathComponent("originals") }
    private var stateFile: URL { dir.appendingPathComponent("changes.json") }
    var pendingFile: URL { dir.appendingPathComponent("unfinished.json") }

    init(_ l: GameLibrary) throws {
        lib = l; let h = String(format: "%08x", joaat(l.root.resolvingSymlinksInPath().path))
        dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/MacIV/Backups/\(h)")
        guard let d = try? Data(contentsOf: stateFile) else { return }
        do { state = try JSONDecoder().decode(State.self, from: d) } catch { throw ViewerError("MacIV's list of changes is damaged, so editing is off. It is in \(dir.path).") }
        try recover()
    }
    func save() throws { try fm.createDirectory(at: dir, withIntermediateDirectories: true); try JSONEncoder().encode(state).write(to: stateFile, options: .atomic) }
    static func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// A path inside the game folder in the spelling it has on disk. Refuses anything that could lead outside.
    func url(_ path: String) throws -> URL {
        let c = path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).map(String.init)
        guard !c.isEmpty, !path.hasPrefix("/"), !c.contains(where: { $0 == ".." || $0 == "." || $0.contains(":") || $0.contains("\0") }) else { throw ViewerError("\(path) isn't a place in the game folder.") }
        let u = c.reduce(lib.root) { $0.appendingPathComponent($1) }; var p = u; while !fm.fileExists(atPath: p.path) { p.deleteLastPathComponent() }
        guard lib.contains(p) else { throw ViewerError("\(path) leads out of the game folder.") }; return u
    }
    static func running() -> Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-if", #"(GTAIV|EFLC|LaunchEFLC)\.exe|Liberty Pro Max\.app/Contents/MacOS"#]; p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { return false }; p.waitUntilExit(); return p.terminationStatus == 0
    }

    func apply(_ title: String, _ writes: [Write], mod: Bool = false) throws {
        lock.lock(); defer { lock.unlock() }
        var seen = Set<String>(); let w = Array(writes.reversed().filter { seen.insert($0.place.lowercased()).inserted }.reversed()); guard !w.isEmpty else { throw ViewerError("There's nothing to change.") }
        try snapshot(w); let id = UUID(), keep = dir.appendingPathComponent(id.uuidString)
        do { try run(w, keep: keep) { state.edits.append(Edit(id: id, title: title, date: Date(), changes: $0, mod: mod ? true : nil)); try save() } }
        catch { state.edits.removeAll { $0.id == id }; try? save(); try? fm.removeItem(at: keep); throw error }
        state.edits[state.edits.count - 1].finished = true; try save()
    }

    /// Takes one change out, also when others came after it.
    func undo(_ id: UUID) throws { try arrange { $0.filter { $0.id != id }.map { ($0.id, $0.on) } } }

    /// Puts every touched file back to how it was before MacIV's first change.
    func restoreAll() throws {
        lock.lock(); defer { lock.unlock() }
        var w: [Write] = state.added.compactMap { p in (try? url(p)).flatMap { fm.fileExists(atPath: $0.path) ? Write(archive: nil, name: p, data: nil) : nil } }
        for p in fm.enumerator(atPath: originals.path)?.compactMap({ $0 as? String }) ?? [] { let u = originals.appendingPathComponent(p); var d: ObjCBool = false
            if fm.fileExists(atPath: u.path, isDirectory: &d), !d.boolValue { w.append(.init(archive: nil, name: p, data: try Data(contentsOf: u, options: .mappedIfSafe))) } }
        if !w.isEmpty { try run(w, keep: nil, from: originals) { _ in } }
        let old = state.edits; state = State(); try save(); for e in old { try? fm.removeItem(at: dir.appendingPathComponent(e.id.uuidString)) }; try? fm.removeItem(at: originals)
    }

    func contents(of archive: String) throws -> [String: FileEntry] { let u = try url(archive); return try u.pathExtension.lowercased() == "rpf" ? Archives.rpf(u, lib.key) : Archives.img(u, lib.key) }

    /// Prepares all new files first, then swaps them in; if a swap fails, the ones already done are swapped back.
    func run(_ writes: [Write], keep: URL?, from clones: URL? = nil, record: ([Change]) throws -> Void) throws {
        if Self.running() { throw ViewerError("The game is running. Quit it first, then try again.") }
        let tmp = lib.root.appendingPathComponent(".maciv-\(UUID().uuidString)"); try fm.createDirectory(at: tmp, withIntermediateDirectories: false); defer { try? fm.removeItem(at: tmp) }
        for n in (try? fm.contentsOfDirectory(atPath: lib.root.path)) ?? [] where n.hasPrefix(".maciv-") && n != tmp.lastPathComponent { try? fm.removeItem(at: lib.root.appendingPathComponent(n)) }      // left by a crash
        if let keep { try fm.createDirectory(at: keep, withIntermediateDirectories: true) }
        var swaps: [(fresh: URL?, place: URL)] = [], changes: [Change] = [], count = 0
        func note(_ w: Write, _ old: @autoclosure () throws -> Data?) throws {
            guard keep != nil else { return }; let old = try old()
            var f: String?; if let old, let keep { f = "\(count)"; count += 1; try old.write(to: keep.appendingPathComponent(f!)) }
            changes.append(.init(archive: w.archive, name: w.name, before: f, beforeHash: old.map(Self.hash), afterHash: w.data.map(Self.hash)))
        }
        func pristine(_ path: String, _ u: URL) throws {
            guard keep != nil, !state.added.contains(where: { $0.lowercased() == path.lowercased() }) else { return }
            guard fm.fileExists(atPath: u.path) else { state.added.append(path); try save(); return }
            let o = originals.appendingPathComponent(path); if fm.fileExists(atPath: o.path) { return }
            // copyItem makes a clone on APFS, which takes no extra space until the files differ. The rename makes it all or nothing.
            try fm.createDirectory(at: o.deletingLastPathComponent(), withIntermediateDirectories: true); let part = dir.appendingPathComponent("part-" + UUID().uuidString)
            try fm.copyItem(at: u, to: part); try fm.moveItem(at: part, to: o)
        }
        let groups = Dictionary(grouping: writes) { $0.archive?.lowercased() }
        for (n, w) in (groups[nil] ?? []).enumerated() {
            let low = w.name.lowercased(), u = try url(w.name); var isDir: ObjCBool = false; let there = fm.fileExists(atPath: u.path, isDirectory: &isDir)
            if there, isDir.boolValue { throw ViewerError("\(w.name) is a folder.") }
            if low == "gtaiv.exe" { throw ViewerError("MacIV doesn't replace GTAIV.exe, because it needs it to open the archives.") }
            if groups[low] != nil { throw ViewerError("\(w.name) is both replaced and edited here. Do those one at a time.") }
            if w.data == nil, !there { throw ViewerError("\(w.name) isn't there.") }; if w.data == nil, low == "pc/anim/cuts.img" { throw ViewerError("MacIV needs cuts.img to open the game.") }
            try pristine(w.name, u); try note(w, there ? Data(contentsOf: u, options: .mappedIfSafe) : nil)
            guard let d = w.data else { swaps.append((nil, u)); continue }
            let t = tmp.appendingPathComponent("l\(n)" + "." + u.pathExtension); if let clones { try fm.copyItem(at: clones.appendingPathComponent(w.name), to: t) } else { try d.write(to: t) }
            if clones == nil, low.hasSuffix(".img") || low.hasSuffix(".rpf"), let now = try? contents(of: w.name), !now.isEmpty {
                let new = (try? low.hasSuffix(".rpf") ? Archives.rpf(t, lib.key) : Archives.img(t, lib.key)) ?? [:]; if new.isEmpty { throw ViewerError("The new \(w.name) can't be read as an archive.") }
            }
            swaps.append((t, u))
        }
        for (n, g) in groups.filter({ $0.key != nil }).values.enumerated() {
            let path = g[0].archive!, u = try url(path), before = try contents(of: path); guard !before.isEmpty else { throw ViewerError("\(path) can't be edited, because it's empty or unreadable.") }
            try pristine(path, u); for w in g { try note(w, before[w.name.lowercased()]?.load()) }
            let t = tmp.appendingPathComponent("a\(n)." + u.pathExtension); try fm.copyItem(at: u, to: t); chmod(t.path, 0o644)
            try Rewriter.apply(g.map { .init(name: $0.name, data: $0.data) }, to: t, lib.key)
            // Read the result back before trusting it.
            let after = try u.pathExtension.lowercased() == "rpf" ? Archives.rpf(t, lib.key) : Archives.img(t, lib.key); var want = before.mapValues(\.size); for w in g { want[w.name.lowercased()] = w.data?.count }
            guard after.mapValues(\.size) == want else { throw ViewerError("\(path) didn't come out right, so nothing was changed.") }
            for w in g { if let d = w.data, after[w.name.lowercased()]?.load() != d { throw ViewerError("\(w.name) didn't come out right, so nothing was changed.") } }
            swaps.append((t, u))
        }
        try record(changes)
        var done: [() -> Void] = []
        do { for (i, s) in swaps.enumerated() { done.append(try swap(s.fresh, s.place, tmp.appendingPathComponent("old\(i)"))) } }
        catch { done.reversed().forEach { $0() }; throw ViewerError("The game files couldn't be changed, so everything was put back. \(error.localizedDescription)") }
    }
    /// Returns what undoes it.
    private func swap(_ fresh: URL?, _ place: URL, _ old: URL) throws -> () -> Void {
        let fm = self.fm; func why() -> ViewerError { ViewerError(String(cString: strerror(errno))) }
        guard fm.fileExists(atPath: place.path) else {
            guard let fresh else { return {} }
            try fm.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true); guard rename(fresh.path, place.path) == 0 else { throw why() }; return { unlink(place.path) }
        }
        guard let fresh else { guard rename(place.path, old.path) == 0 else { throw why() }; return { rename(old.path, place.path) } }
        if renamex_np(fresh.path, place.path, UInt32(RENAME_SWAP)) == 0 { return { renamex_np(fresh.path, place.path, UInt32(RENAME_SWAP)) } }
        guard rename(place.path, old.path) == 0 else { throw why() }                  // a disk without atomic swaps
        guard rename(fresh.path, place.path) == 0 else { let e = why(); rename(old.path, place.path); throw e }
        return { rename(old.path, place.path) }
    }
}
