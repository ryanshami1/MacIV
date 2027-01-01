import Foundation

/// Changes a saved game of GTA IV: cash, islands, safehouses and how far the story is. Only the complete edition's story is known; anything else is refused.
///
/// The game's main script keeps its numbers in the save, and among them the plan of every character's story: a list of steps like "do mission 3", "open this safehouse",
/// "wait for that signal". MacIV doesn't open a safehouse itself. It puts the game's own step for it where the game will look next, and the game does the rest when the save is loaded.
/// A mission that counts as done has its step blanked out, and so do the calls and waits before it.
struct SaveEditor {
    struct Mission: Identifiable, Equatable, Sendable { let id: Int, title: String, script: String, strand: Int, index: Int; var passed: Bool }
    struct Change: Equatable, Sendable { var cash: Int?, islands: Set<Int> = [], houses: Set<Int> = [], story: Int?; var empty: Bool { self == Change() } }
    static let islandNames = [2: "Algonquin", 3: "Alderney"], houseNames = ["Hove Beach", "Bohan", "Algonquin", "Alderney", "Northwood"]

    private(set) var cash: Int?, islands: [Bool] = [], houses: [Bool] = [], missions: [Mission] = []
    private let data: Data, base: Int, first: [Int32], plan: Story
    private static let many = 65000, sum = 0x1E2E3A, stats = 0x1DA626, money = [0x1EA, 0x1F2], icons = 0x1D35DD, iconRoom = 149

    init(_ d: Data, _ lib: GameLibrary) throws {
        let d = Data(d), b = Blob(d), no = ViewerError("MacIV doesn't know this kind of save, so it leaves it alone.")
        guard d.count == 1977934, let i = d.range(of: Data("PD_CADDY\0".utf8))?.lowerBound, case let base = i - 4 * 2274, base > 0, base + 4 * Self.many < Self.stats else { throw no }
        guard b.u32(Self.sum) == Self.count(d), b.slice(Self.sum + 4, 4) == Data([69, 78, 68, 0]), b.u32(Self.end) == Self.guardian(d) else { throw ViewerError("This save is damaged, so MacIV leaves it alone.") }
        let g = (0..<Self.many).map { Int32(bitPattern: b.u32(base + 4 * $0)) }
        guard g[2273] == 100, g[26758] == 210, g[10981] == 28, g[13391] == 28, g[9932] == 4, g[9943] == 5, g[15605] == 48, g[15654] == 76, case let n = Int(g[32639]), (1...210).contains(n) else { throw no }
        data = d; self.base = base; first = g; plan = try Story(g, lib)
        let m = Self.money.map { b.int($0) }, c = b.f32(Self.stats + 4 * 108); if m[0] == m[1], m[0] < 1 << 31, abs(Double(c) - Double(m[0])) < max(1, Double(m[0]) / 1e6) { cash = m[0] }
        islands = (0..<4).map { g[9933 + $0] != 0 }; houses = (0..<5).map { g[9944 + 11 * $0] != 0 }
        missions = (0..<n).compactMap { k in let p = 26759 + 28 * k; guard g[p + 2] > 0, g[p + 3] != 5, g[p + 3] != 6 else { return nil }; let label = Story.text(g, p + 5, 4); return Mission(id: k, title: lib.words(label, .iv) ?? label, script: Story.text(g, p + 9, 6), strand: Int(g[p]), index: Int(g[p + 1]), passed: g[p + 27] & 8 != 0) }
    }
    /// All bytes before the number that guards the save, added up.
    private static func count(_ d: Data) -> UInt32 { var n: UInt32 = 0; d.withUnsafeBytes { for x in $0[0..<sum] { n &+= UInt32(x) } }; return n &- 12 }

    /// The second number that guards the save, right behind the first: a CRC-32 of everything but the first 16 bytes. The game refuses a save where it is wrong.
    private static let end = sum + 8, table = (0..<256).map { i -> UInt32 in var v = UInt32(i); for _ in 0..<8 { v = v & 1 != 0 ? v >> 1 ^ 0xEDB88320 : v >> 1 }; return v }
    private static func guardian(_ d: Data) -> UInt32 { var v: UInt32 = .max; let t = table; d.withUnsafeBytes { for x in $0[16..<end] { v = v >> 8 ^ t[Int(UInt8(truncatingIfNeeded: v) ^ x)] } }; return ~v }

    /// What has to be done for this mission to be done too, itself included. Nil if the story can't be moved there: after the choice near the end it depends on the player.
    func need(_ id: Int) -> [Int]? { guard let m = missions.first(where: { $0.id == id }), !m.passed else { return nil }; var s = plan; guard s.finish(m.strand, m.index) else { return nil }; return s.done }

    /// The save with the changes. The original stays as it is.
    func changed(_ c: Change) throws -> Data {
        var g = first, own: [(Int, UInt32)] = [], open = c.islands
        func count(_ stat: Int, _ add: Int) { let v = (own.last { $0.0 == Self.stats + 4 * stat }?.1).map { Int($0) } ?? Blob(data).int(Self.stats + 4 * stat); own.append((Self.stats + 4 * stat, UInt32(v + add))) }
        if let id = c.story {
            guard let m = missions.first(where: { $0.id == id }), !m.passed else { throw ViewerError("That mission is done already.") }
            var s = plan; guard s.finish(m.strand, m.index) else { throw ViewerError("The story can't be moved to that mission.") }; g = s.written(); open.formUnion(s.open)
            for k in s.done { let p = 26759 + 28 * k; g[p + 27] |= 8; let w = g[p + 26], a = 32872; g[a + 1] = min(g[a], g[a + 1] + w); let q = 13335 + 2 * Int(g[p]); g[q + 1] = min(g[q], g[q + 1] + w) }
            count(253, s.done.count); let whole = (0..<8).reduce(Float(0)) { n, k in let a = 32872 + 3 * k; return n + (g[a] > 0 ? Float(g[a + 1]) / Float(g[a]) * Float(bitPattern: UInt32(bitPattern: g[a + 2])) : 0) }; own.append((Self.stats, min(whole, 99.99).bitPattern))
            for (s, t) in [0: 3, 1: 4, 3: 7, 4: 8, 5: 9, 6: 10, 7: 13, 8: 16, 9: 17, 11: 18, 12: 19, 13: 22, 14: 23, 15: 24, 16: 25, 18: 26, 19: 27, 20: 29, 21: 28] where g[13336 + 2 * s] != first[13336 + 2 * s] { let a = 13335 + 2 * s; own.append((Self.stats + 4 * t, (g[a + 1] == g[a] ? 100 : Float(g[a + 1]) / Float(g[a]) * 100).bitPattern)) }
        }
        let steps = c.houses.sorted().filter { (0..<5).contains($0) && g[9944 + 11 * $0] == 0 }.map { (77, $0) }
        // An island is open at once: the script's own mark, and the number that the police and the bridges go by, which is the last island that is open. The same two that the game's own step for it sets.
        if let last = [2, 3].filter({ open.contains($0) && first[9933 + $0] == 0 }).map({ g[9933 + $0] = 1; return $0 }).last, Int32(bitPattern: Blob(data).u32(Self.stats + 4 * 363)) < last { own.append((Self.stats + 4 * 363, UInt32(last))) }
        if !steps.isEmpty { guard Story.insert(steps, &g) else { throw ViewerError("There is no room in this save's story for that right now. Play one mission further, save, and try again.") } }
        if let v = c.cash { guard cash != nil else { throw ViewerError("MacIV can't find the cash in this save.") }; guard (0...999_999_999).contains(v) else { throw ViewerError("Cash goes from $0 to $999,999,999.") }; for o in Self.money { own.append((o, UInt32(v))) }; own.append((Self.stats + 4 * 108, Float(v).bitPattern)) }
        var out = data; func put(_ o: Int, _ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { out.replaceSubrange(o..<o + 4, with: $0) } }
        for k in g.indices where g[k] != first[k] { put(base + 4 * k, UInt32(bitPattern: g[k])) }; for (o, v) in own { put(o, v) }; 
        // Icons on the map: 100 bytes each, the number the script knows it by at the end. An empty one is all in its usual state, like the last ones in the list.
        let blank = Blob(data).slice(Self.icons + 4 + 100 * (Self.iconRoom - 2), 100)
        for (was, now) in zip(Story.waiting(first), Story.waiting(g)) where was != 0 && now == 0 { for k in 1..<Self.iconRoom - 1 where Blob(data).u32(Self.icons + 100 * k) == UInt32(bitPattern: was) { let o = Self.icons + 100 * k - 96; out.replaceSubrange(o..<o + 100, with: blank) } }
        put(Self.sum, Self.count(out)); put(Self.end, Self.guardian(out)); return out
    }

    /// The plan of the whole story, and where each character's part of it is. MacIV goes through it the way the game does, but without playing.
    struct Story {
        /// Where the list of each character's part stands among the script's numbers.
        private static let lists = [34285, 41566, 42287, 42608, 44209, 45410, 45811, 46852, 49013, 51654, 52935, 53176, 55257, 56058, 58219, 58940, 60701, 61262, 61423, 61984, 62545, 63346, 63747]
        private struct Step { let code: Int, arg: Int, mission: Int, label: String }
        private enum Part { case idle, on, over }
        private(set) var open: Set<Int>
        private var g: [Int32], steps: [[Step]] = [], part: [Part] = [], at: [Int] = [], from: [Int?] = [], ran: [Set<Int>] = [], flags: Set<Int>, signals: Set<Int>, level: Int, busy: Set<Int> = [], paused: [Int: (Int, Int)] = [:], tries = 0
        private(set) var done: [Int] = []

        static func text(_ g: [Int32], _ at: Int, _ words: Int) -> String { String(decoding: g[at..<at + words].flatMap { w in (0..<4).map { UInt8(truncatingIfNeeded: w >> (8 * $0)) } }.prefix { $0 != 0 }, as: UTF8.self) }
        private static func pos(_ s: Int) -> Int { 10982 + 84 * s }
        private static func slot(_ s: Int) -> Int { 13392 + 73 * s }

        /// Characters whose part has begun have their list in the save. The others' lists are only written when it begins, so the game's own script is asked for them.
        init(_ now: [Int32], _ lib: GameLibrary) throws {
            g = now; flags = Set((0..<76).filter { now[15655 + $0] != 0 }); signals = Set((0..<48).filter { now[15606 + $0] != 0 }); level = Int(now[34284]); open = Set((0..<4).filter { now[9933 + $0] != 0 })
            let no = ViewerError("MacIV can't find the story in your game's script."); guard let main = lib.archive("common/data/cdimages/script.img")["main.sco"], let s = Script(main.load(), lib.key), case let starts = s.plans(), starts.count == Self.lists.count else { throw no }
            for (k, t) in Self.lists.enumerated() {
                let p = Self.pos(k), on = now[p + 2] != 0, idle = !on && now[p + 4] < 0; part.append(on ? .on : idle ? .idle : .over); at.append(max(0, Int(now[p + 4]))); from.append(on ? Int(now[p + 4]) : nil); ran.append([]); let room = Int(now[t]); guard (1...400).contains(room) else { throw no }
                if idle { guard s.plan(starts[k], &g) else { throw no } }
                steps.append((0..<room).map { i in let w = t + 1 + 20 * i; return Step(code: Int(g[w]), arg: Int(g[w + 6]), mission: Int(g[w + 1]), label: Self.text(g, w + 11, 4)) })
                guard part[k] == .over || steps[k].contains(where: { $0.code == 146 }), !on || at[k] < room else { throw no }
            }
        }

        /// Goes on until this mission is done.
        mutating func finish(_ s: Int, _ mission: Int) -> Bool {
            guard steps.indices.contains(s), part[s] != .over, let i = steps[s].indices.first(where: { $0 >= at[s] && (1...5).contains(steps[s][$0].code) && steps[s][$0].mission == mission }) else { return false }
            if s == 0, let end = steps[0].firstIndex(where: { $0.label == "FIN_CHOICE" && $0.code == 133 }), i >= end { return false }; return reach(s, i + 1)
        }
        private mutating func reach(_ s: Int, _ stop: Int) -> Bool {
            if part[s] == .over || at[s] >= stop { return part[s] == .over || ran[s].contains(stop - 1) || from[s].map { stop <= $0 } ?? false }; guard !busy.contains(s) else { return false }
            if part[s] == .idle { guard any({ $0.code == 116 && $0.arg == s }), part[s] != .idle else { return false } }
            busy.insert(s); defer { busy.remove(s) }
            while at[s] < stop { let i = at[s], x = steps[s][i]; var next = i + 1; func label() -> Int? { steps[s].firstIndex { $0.code == 133 && $0.label == x.label } }
                switch x.code {
                case 1...5: guard let k = trigger(s, x.mission) else { return false }; if g[26759 + 28 * k + 27] & 8 == 0, !done.contains(k) { done.append(k) }
                case 75: if !open.contains(x.arg) { guard any({ $0.code == 74 && $0.arg == x.arg }) else { return false } }
                case 74: open.insert(x.arg)
                case 68, 69: paused[x.arg] = (s, i)
                case 70, 71: paused[100 + s] = (s, i)
                case 113: level = max(level, x.arg)
                case 114: if level < x.arg { guard any({ $0.code == 113 && $0.arg >= x.arg }) else { return false } }
                case 116: if part[x.arg] == .idle { part[x.arg] = .on; at[x.arg] = 0; from[x.arg] = 0 }
                case 118: if part[x.arg] != .over { guard let e = steps[x.arg].firstIndex(where: { $0.code == 143 }), reach(x.arg, e + 1) else { return false } }
                case 119: signals.insert(x.arg)
                case 120: if !signals.contains(x.arg) { guard any({ $0.code == 119 && $0.arg == x.arg }) else { return false } }; signals.remove(x.arg)
                case 128, 129: flags.insert(x.arg)
                case 130: flags.remove(x.arg)
                case 132: if !flags.contains(x.arg) { _ = any { ($0.code == 128 || $0.code == 129) && $0.arg == x.arg } }
                case 131: if !flags.contains(x.arg) { guard let l = label() else { return false }; next = l }
                case 134, 137: guard let l = label() else { return false }; next = l
                case 141: part[x.arg] = .over
                case 142, 146: return false
                case 143: part[s] = .over
                default: break }
                ran[s].insert(i); if part[s] == .over { return ran[s].contains(stop - 1) }; at[s] = next }
            return ran[s].contains(stop - 1)
        }
        /// Has another character's part go on to a step like this one: the one that needs the fewest missions.
        private mutating func any(_ fits: (Step) -> Bool) -> Bool {
            var best: Story?; for s in steps.indices where part[s] != .over && !busy.contains(s) { for i in steps[s].indices where i >= at[s] && fits(steps[s][i]) { tries += 1; guard tries < 4000 else { return false }; var t = self; if t.reach(s, i + 1), t.done.count < best?.done.count ?? .max { let n = max(tries, t.tries); best = t; best!.tries = n; tries = n }; break } }
            guard let best else { return false }; self = best; return true
        }
        private func trigger(_ s: Int, _ mission: Int) -> Int? { (0..<Int(g[32639])).first { g[26759 + 28 * $0] == s && g[26760 + 28 * $0] == mission } }

        /// The steps the game still has to do itself: phone book, map, places, clothes, what the police know. Everything else that was gone through is blank.
        private static let keep: Set<Int> = Set([6, 7, 8, 15, 17, 18, 19, 20, 21, 22, 23, 59, 60, 61, 62, 63, 64, 65, 66, 72, 73, 125, 126, 127, 133, 141, 143]).union(76...104).union([106, 107])
        func written() -> [Int32] {
            var o = g; let last = Set(paused.values.map { [$0.0, $0.1] })
            for s in steps.indices { guard let f = from[s], !ran[s].isEmpty || g[Self.pos(s) + 2] == 0 else { continue }; let end = part[s] == .over ? (ran[s].max() ?? 0) + 1 : at[s], t = Self.lists[s] + 1, p = Self.pos(s)
                for i in f..<max(f, end) where !(ran[s].contains(i) && (Self.keep.contains(steps[s][i].code) || last.contains([s, i]))) && steps[s][i].code != 133 { o[t + 20 * i] = 133; for w in 1..<20 { o[t + 20 * i + w] = 0 } }
                // A mission or call that was waiting right now is called off, the way the game calls it off itself. Its icon on the map goes too, see `waiting`.
                let q = Self.slot(s); if o[q] == 1 { o[q] = 0; o[q + 1] = -1; for w in 6...13 { o[q + w] = 0 }; o[q + 14] = 10; o[q + 15] = 0; o[q + 16] = 0; o[q + 17] = 50; o[q + 18] = 1; o[q + 19] = 0 }; o[15875 + 2 * s] = 21; o[15876 + 2 * s] = 0; o[p + 6] = -1
                if g[p + 2] == 0 { o[p] = 0; o[p + 2] = 1; o[p + 4] = 0; for w in 11...13 { o[p + w] = 50 }; for w in 15...17 { o[p + w] = -1 }; o[p + 18] = 1; o[p + 35] = 0 } }
            for k in 0..<76 { o[15655 + k] = flags.contains(k) ? 1 : 0 }; for k in 0..<48 { o[15606 + k] = signals.contains(k) ? 1 : 0 }; o[34284] = Int32(level); return o
        }
        /// The icon on the map of the mission each character has waiting, if any.
        static func waiting(_ g: [Int32]) -> [Int32] { lists.indices.map { g[slot($0)] == 1 ? g[slot($0) + 16] : 0 } }
        /// Puts steps in front of the one that a character who is in the story is at. The later ones move down; jumps look for their label by name, so they still fit.
        static func insert(_ new: [(Int, Int)], _ g: inout [Int32]) -> Bool {
            for (s, t) in lists.enumerated() { let p = pos(s), room = Int(g[t]), i = Int(g[p + 4]); guard g[p] == 0, g[p + 2] != 0, g[p + 1] == 0, g[p + 5] == -1, i >= 0, i < room, let used = (0..<room).first(where: { g[t + 1 + 20 * $0] == 146 }), i <= used, used + new.count < room else { continue }
                let a = t + 1 + 20 * i, e = t + 1 + 20 * (used + 1), old = Array(g[a..<e]), n = 20 * new.count; g.replaceSubrange(a + n..<e + n, with: old)
                for (k, x) in new.enumerated() { for w in 0..<20 { g[a + 20 * k + w] = 0 }; g[a + 20 * k] = Int32(x.0); g[a + 20 * k + 6] = Int32(x.1) }; return true }
            return false
        }
    }
}

extension Script {
    private static let long: [UInt8: Int] = [34: 4, 35: 4, 36: 4, 40: 2, 41: 4, 42: 4, 45: 6, 46: 4, 47: 3, 48: 2, 69: 1, 70: 1, 71: 1, 72: 1]
    /// Where the parts of the main script start that write down each character's story, in the characters' order.
    func plans() -> [Int] {
        let c = bytes; var i = 0, enter = 0, out: [Int] = []
        while i + 1 < c.count { let o = c[i]; if o == 47 { enter = i }; if o == 66 { i += 2 + 8 * Int(c[i + 1]) } else if o == 67 { let n = Int(c[i + 1]), e = min(c.count, i + 2 + n), w = String(decoding: c[(i + 2)..<e].prefix { $0 != 0 }, as: UTF8.self); if w.hasPrefix("START: "), w.contains("_SETUP_MISSION_FLOW") { out.append(enter) }; i += 2 + n } else { i += 1 + (o >= 80 ? 0 : Self.long[o] ?? 0) } }
        return out
    }
    /// Runs one of them on the script's numbers. They only write down a list, so a few commands are enough; at any other it stops and says no.
    func plan(_ start: Int, _ g: inout [Int32]) -> Bool {
        let c = bytes, G = 0x1000_0000, M = 0x3000_0000, T = 0x4000_0000; var m = [Int32](repeating: 0, count: 4000), sp = 0, fp = 0, i = start, frames: [Int] = [], ok = true
        func short(_ o: Int) -> Int { Int(c[o]) | Int(c[o + 1]) << 8 }; func long(_ o: Int) -> Int { short(o) | short(o + 2) << 16 }
        func push(_ v: Int) { guard sp < m.count else { ok = false; return }; m[sp] = Int32(truncatingIfNeeded: v); sp += 1 }; func pop() -> Int { guard sp > 0 else { ok = false; return 0 }; sp -= 1; return Int(m[sp]) }
        func read(_ a: Int) -> Int { if a >= M, (a - M) / 4 < m.count { return Int(m[(a - M) / 4]) }; if a >= G, (a - G) / 4 < g.count { return Int(g[(a - G) / 4]) }; ok = false; return 0 }
        func write(_ a: Int, _ v: Int) { if a >= M, (a - M) / 4 < m.count { m[(a - M) / 4] = Int32(truncatingIfNeeded: v) } else if a >= G, a < M, (a - G) / 4 < g.count { g[(a - G) / 4] = Int32(truncatingIfNeeded: v) } else { ok = false } }
        push(-1); var left = 300_000
        while ok, left > 0, i >= 0, i + 7 < c.count { left -= 1; let o = c[i], n = i + 1; i += 1 + (o >= 80 ? 0 : Self.long[o] ?? 0)
            switch o {
            case 80...: push(Int(o) - 96)
            case 1: let b = pop(); push(pop() + b)
            case 3: let b = pop(); push(pop() * b)
            case 11: let b = pop(); push(pop() >= b ? 1 : 0)
            case 34: i = long(n)
            case 35: if pop() == 0 { i = long(n) }
            case 40: push(Int(Int16(truncatingIfNeeded: short(n))))
            case 41: push(Int(Int32(truncatingIfNeeded: long(n))))
            case 45: let take = Int(c[n]), give = Int(c[n + 1]), a = (0..<take).map { _ in pop() }.reversed() as [Int]
                switch long(n + 2) { case 0x616F492C, 0x20421014, 0x4013147B: break // what it prints for its makers
                case 0x39551B76: guard a.count == 2, (0..<32).contains(a[1]) else { return false }; write(a[0], read(a[0]) | 1 << a[1])
                case 0x4FE23F25: guard a.count == 2, let w = [1: "w_bat", 7: "w_glock"][a[0]] else { return false }; write(a[1], Int(Int32(bitPattern: joaat(w))))
                default: return false }; for _ in 0..<give { push(0) }
            case 46: push(i); i = long(n)
            case 47: let args = Int(c[n]); frames.append(fp); fp = sp - args - 1; for _ in 0..<short(n + 1) { push(0) }
            case 48: let args = Int(c[n]), give = Int(c[n + 1]), r = (0..<give).map { _ in pop() }.reversed() as [Int]; guard fp >= 0, fp + args < m.count, let f = frames.popLast() else { return false }; let back = Int(m[fp + args]); sp = fp; fp = f; r.forEach(push); if back == -1 { return ok }; i = back
            case 49: push(read(pop()))
            case 50: let a = pop(); write(a, pop())
            case 54...61: push(M + 4 * (fp + Int(o) - 54))
            case 62: push(M + 4 * (fp + pop()))
            case 64: push(G + 4 * pop())
            case 65: let a = pop(), z = pop(), j = pop(); push(a + 4 + 4 * j * z)
            case 67: push(T + n - 1); i = n + 1 + Int(c[n])
            case 69: let to = pop(), a = pop(), most = Int(c[n]); var w: [UInt8] = []; if a >= T { let e = a - T + 2; w = c[e..<min(c.count, e + Int(c[e - 1]))].prefix { $0 != 0 } } else { var k = a; while ok, w.count < 64 { let v = read(k), four = (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) }; w += four.prefix { $0 != 0 }; if four.contains(0) { break }; k += 4 } }
                w = Array(w.prefix(most - 1)) + [0]; for k in stride(from: 0, to: w.count, by: 4) { var v = read(to + k); for j in 0..<4 where k + j < w.count { v = v & ~(255 << (8 * j)) | Int(w[k + j]) << (8 * j) }; write(to + k, v) }
            default: return false }
        }
        return false
    }
}
