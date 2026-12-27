import Foundation

/// A whole number or a decimal number in one of the game's scripts, written the way sums usually are.
struct Whole: ExpressibleByIntegerLiteral { let put: (Assembler) -> Void
    init(_ p: @escaping (Assembler) -> Void) { put = p }; init(integerLiteral v: Int32) { put = { $0.int(v) } }; init(_ v: Int) { put = { $0.int(Int32(truncatingIfNeeded: v)) } }; init(hash v: UInt32) { put = { $0.int(Int32(bitPattern: v)) } }
    var real: Real { Real { put($0); $0.op(37) } }
}
struct Real: ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral { let put: (Assembler) -> Void
    init(_ p: @escaping (Assembler) -> Void) { put = p }; init(floatLiteral v: Float) { put = { $0.float(v) } }; init(integerLiteral v: Int32) { put = { $0.float(Float(v)) } }; init(_ v: Float) { put = { $0.float(v) } }
    var whole: Whole { Whole { put($0); $0.op(38) } }
}
private func two(_ a: @escaping (Assembler) -> Void, _ b: @escaping (Assembler) -> Void, _ o: UInt8) -> (Assembler) -> Void { { a($0); b($0); $0.op(o) } }
fileprivate func + (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 1)) }; fileprivate func - (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 2)) }; fileprivate func * (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 3)) }; fileprivate func / (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 4)) }; fileprivate func % (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 5)) }
fileprivate func == (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 8)) }; fileprivate func != (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 9)) }; fileprivate func > (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 10)) }; fileprivate func >= (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 11)) }; fileprivate func < (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 12)) }; fileprivate func <= (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 13)) }
fileprivate func && (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 31)) }; fileprivate func || (a: Whole, b: Whole) -> Whole { Whole(two(a.put, b.put, 32)) }; fileprivate prefix func ! (a: Whole) -> Whole { Whole { a.put($0); $0.op(6) } }
fileprivate func + (a: Real, b: Real) -> Real { Real(two(a.put, b.put, 14)) }; fileprivate func - (a: Real, b: Real) -> Real { Real(two(a.put, b.put, 15)) }; fileprivate func * (a: Real, b: Real) -> Real { Real(two(a.put, b.put, 16)) }; fileprivate func / (a: Real, b: Real) -> Real { Real(two(a.put, b.put, 17)) }; fileprivate prefix func - (a: Real) -> Real { Real { a.put($0); $0.op(19) } }
fileprivate func > (a: Real, b: Real) -> Whole { Whole(two(a.put, b.put, 22)) }; fileprivate func >= (a: Real, b: Real) -> Whole { Whole(two(a.put, b.put, 23)) }; fileprivate func < (a: Real, b: Real) -> Whole { Whole(two(a.put, b.put, 24)) }; fileprivate func <= (a: Real, b: Real) -> Whole { Whole(two(a.put, b.put, 25)) }

/// Something handed to one of the game's commands.
protocol Given { var put: (Assembler) -> Void { get } }
extension Whole: Given {}; extension Real: Given {}
struct Words: Given { let put: (Assembler) -> Void; init(_ s: String) { put = { $0.word(s) } } }
/// A place in the script's memory, and one that holds many values in a row.
struct Slot: Given { let n: Int; var put: (Assembler) -> Void { { [n] in $0.address(n) } }; var whole: Whole { Whole { [n] in $0.get(n) } }; var real: Real { Real { [n] in $0.get(n) } } }
struct SlotRow { let n: Int
    private func at(_ i: Whole) -> (Assembler) -> Void { { [n] a in a.address(n); i.put(a); a.int(4); a.op(3); a.op(1) } }
    func place(_ i: Whole) -> Whole { Whole(at(i)) }; func whole(_ i: Whole) -> Whole { Whole { a in at(i)(a); a.op(49) } }; func real(_ i: Whole) -> Real { Real { a in at(i)(a); a.op(49) } }
}

/// Writes a script for the game out of steps, conditions and sums.
final class ScriptKit {
    let a: Assembler; private(set) var used: Int; private(set) var values: [Int: Int32] = [:]
    init(_ a: Assembler, from: Int) { self.a = a; used = from }
    func slot(_ v: Int32 = 0) -> Slot { defer { used += 1 }; if v != 0 { values[used] = v }; return Slot(n: used) }
    func slots(_ n: Int) -> [Slot] { (0..<n).map { _ in slot() } }
    func row(_ v: [Int32]) -> SlotRow { defer { used += v.count }; for (i, x) in v.enumerated() where x != 0 { values[used + i] = x }; return SlotRow(n: used) }
    func row(_ n: Int) -> SlotRow { defer { used += n }; return SlotRow(n: used) }
    func set(_ s: Slot, _ v: Whole) { v.put(a); a.set(s.n) }; func set(_ s: Slot, _ v: Real) { v.put(a); a.set(s.n) }
    func set(_ r: SlotRow, _ i: Whole, _ v: Whole) { v.put(a); r.place(i).put(a); a.op(50) }; func set(_ r: SlotRow, _ i: Whole, _ v: Real) { v.put(a); r.place(i).put(a); a.op(50) }
    func ask(_ h: UInt32, _ g: Given...) -> Whole { Whole { [n = UInt8(g.count)] a in for x in g { x.put(a) }; a.call(h, n, 1) } }
    func askReal(_ h: UInt32, _ g: Given...) -> Real { Real { [n = UInt8(g.count)] a in for x in g { x.put(a) }; a.call(h, n, 1) } }
    func tell(_ h: UInt32, _ g: Given...) { for x in g { x.put(a) }; a.call(h, UInt8(g.count), 0) }
    /// For commands that answer when nobody wants to know.
    func drop(_ v: Whole) { v.put(a); a.op(44) }
    func when(_ c: Whole, _ yes: () -> Void, else no: (() -> Void)? = nil) { let other = a.label(), end = a.label(); c.put(a); a.unless(other); yes(); if no != nil { a.jump(end) }; a.mark(other); no?(); a.mark(end) }
    func loop(_ c: Whole, _ body: () -> Void) { let again = a.label(), end = a.label(); a.mark(again); c.put(a); a.unless(end); body(); a.jump(again); a.mark(end) }
    func count(_ s: Slot, _ to: Whole, _ body: () -> Void) { set(s, 0 as Whole); loop(s.whole < to) { body(); set(s, s.whole + 1) } }
    /// A part that can be run from several places.
    func part(_ body: () -> Void) -> Assembler.Label { let l = a.label(), over = a.label(); a.jump(over); a.mark(l); a.enter(); body(); a.leave(); a.mark(over); return l }
    func run(_ l: Assembler.Label) { a.sub(l) }
    func leave() { a.leave() }
    func wait(_ ms: Whole = 0) { tell(0x266716AC, ms) }
    func data(_ key: GameKey) -> Data { a.script(locals: used + 8, key, values) }
}

/// Everything that can be put into the city from the menu, by page. Only names: the models come from the player's own game.
struct GmodList {
    enum Kind: Int { case car = 1, person, object, weapon, tool, extra }
    struct Item { let title: String, kind: Kind, value: Int32 }
    struct Tab { let title: String, items: [Item] }
    static let perPage = 50
    let tabs: [Tab]
    var pages: [(tab: Int, first: Int, items: [Item])] { var out: [(Int, Int, [Item])] = [], n = 0; for (i, t) in tabs.enumerated() { for k in stride(from: 0, to: t.items.count, by: Self.perPage) { let part = Array(t.items[k..<min(k + Self.perPage, t.items.count)]); out.append((i, n, part)); n += part.count } }; return out }
    static let tools = ["remove", "freeze", "attach", "paint", "repair", "blow up"]
    static let extras = ["unfreeze everything", "remove everything", "slow motion", "normal speed", "morning", "midday", "evening", "night", "sunny", "rain", "thunder", "lose the police", "never die on", "never die off", "be niko again"]

    /// `guests` are people from Garry's Mod, each with the name of whoever gives up a place for them.
    init(_ lib: GameLibrary, guests: [GmodGuest] = []) {
        let taken = Set(guests.map(\.place))
        func thing(_ t: String, _ k: Kind, _ m: String) -> Item { Item(title: Quest.plain(String(t.prefix(22))), kind: k, value: Int32(bitPattern: joaat(m.lowercased()))) }
        func lines(_ p: String) -> [[String]] { (try? String(contentsOf: lib.root.appendingPathComponent(p), encoding: .isoLatin1))?.split(whereSeparator: \.isNewline).map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } } ?? [] }
        let have = Set(lib.archive("pc/models/cdimages/vehicles.img").keys), cars = lines("common/data/vehicles.ide").filter { $0.count > 8 && have.contains($0[0].lowercased() + ".wft") }.map { thing(lib.words($0[5]) ?? lib.words($0[4]) ?? lib.words($0[3]) ?? $0[0], .car, $0[0]) }.sorted { $0.title.lowercased() < $1.title.lowercased() }
        let people = lib.archive("pc/models/cdimages/componentpeds.img").keys.filter { $0.hasSuffix(".wdd") && !$0.hasSuffix("_p.wdd") }.map { String($0.dropLast(4)) }.filter { !taken.contains($0) }.map { thing(SandboxStage.person($0), .person, $0) }.sorted { $0.title.lowercased() < $1.title.lowercased() }
        /// Things from the game's own lists of props: ones that move when pushed, neither tiny nor huge.
        func props(_ files: [String], _ most: Int) -> [Item] {
            var out: [Item] = [], seen = Set<String>()
            for f in files { let own = Set(lib.archive("pc/data/maps/props/" + f.dropLast(3) + "img").keys); var some = 0; for w in lines("pc/data/maps/props/" + f) where w.count > 14 && some < most { guard let flags = Int(w[3]), flags & 0x20000 != 0, let r = Float(w[14]), r > 0.22, r < 5 else { continue }; let m = w[0].lowercased(); guard !m.contains("lod"), !m.contains("proxy"), !m.contains("_d0"), own.contains(m + ".wdr") || own.contains(m + ".wft") || own.contains(w.last!.lowercased() + ".wdd"), seen.insert(m).inserted else { continue }
                var t = m.replacingOccurrences(of: "_", with: " "); for p in ["bmb ", "bm ", "cj ", "ec ", "gb ", "ab ", "ny ", "ld "] where t.hasPrefix(p) { t.removeFirst(p.count); break }; out.append(thing(t, .object, m)); some += 1 } }
            return out.sorted { $0.title < $1.title }
        }
        let guns = Quest.weapons.dropFirst().map { Item(title: $0.1, kind: .weapon, value: Int32($0.0)) } + [(4, "grenades"), (5, "molotovs"), (9, "combat pistol"), (11, "combat shotgun"), (12, "micro smg"), (16, "combat sniper"), (17, "sniper rifle"), (18, "rocket launcher")].map { Item(title: $0.1, kind: .weapon, value: $0.0) }
        tabs = [Tab(title: "cars", items: cars), Tab(title: "people", items: people), Tab(title: "crates", items: props(["industrial/drums.ide", "roadside/crates.ide", "industrial/skips.ide"], 40)), Tab(title: "street", items: props(["roadside/bins.ide", "roadside/works.ide", "roadside/st_vend.ide", "roadside/fences.ide", "roadside/sign.ide", "street/amenitie.ide", "roadside/lamppost.ide", "roadside/rubbish.ide"], 25)),
                Tab(title: "home", items: props(["residential/soft.ide", "residential/bedroom.ide", "residential/kitchen.ide", "residential/dining.ide", "residential/electrical.ide", "residential/bathroom.ide", "commercial/office.ide"], 28)), Tab(title: "weapons", items: guns), Tab(title: "tools", items: Self.tools.enumerated().map { Item(title: $1, kind: .tool, value: Int32($0)) }), Tab(title: "extras", items: Self.extras.enumerated().map { Item(title: $1, kind: .extra, value: Int32($0)) })].filter { !$0.items.isEmpty } + (guests.isEmpty ? [] : [Tab(title: "gmod", items: guests.map { thing($0.title, .person, $0.place) })])
    }
}

/// The optional extra for the sandbox in the game, after Garry's Mod: a menu that puts things into the city, a physics gun and a tool gun.
struct GmodMode {
    let k: ScriptKit, tick: Assembler.Label, busy: Int
    /// `show` acts everything out by itself, for looking at it without touching the keyboard.
    init(_ c: Assembler, me meAt: Int, index indexAt: Int, arm: Assembler.Label, list: GmodList, show: Int = 0) {
        let k = ScriptKit(c, from: 200), me = Slot(n: meAt), index = Slot(n: indexAt), most = 60; self.k = k
        let pages = list.pages, items = pages.flatMap(\.items), kinds = k.row(items.map { Int32($0.kind.rawValue) }), values = k.row(items.map(\.value)), starts = k.row(pages.map { Int32($0.first) }), counts = k.row(pages.map { Int32($0.items.count) }), tabOf = k.row(pages.map { Int32($0.tab) }), firstOf = k.row(list.tabs.indices.map { t in Int32(pages.firstIndex { $0.tab == t } ?? 0) })
        let open = k.slot(), page = k.slot(), x = k.slot(), y = k.slot(), mode = k.slot(), tool = k.slot(), i = k.slot(), j = k.slot(), n = k.slot()
        let keyQ = k.slot(), keyT = k.slot(), keyZ = k.slot(), keyR = k.slot(), keyE = k.slot(), left = k.slot(), right = k.slot(), wasL = k.slot(), wasR = k.slot(), click = k.slot(), alt = k.slot(), wheel = k.slot(), rolled = k.slot(), stepped = k.slot(), roll = k.slot(), keyX = k.slot(), dx = k.slot(), dy = k.slot()
        // What has been put down: kind, handle, whether it is frozen, how wide it is and how high its middle is.
        let kind = k.row(most + 1), thing = k.row(most + 1), still = k.row(most + 1), wide = k.row(most + 1), high = k.row(most + 1)
        let ak = k.slot(), ah = k.slot(), p = k.slots(3), v = k.slots(3), eye = k.slots(3), turn = k.slots(3), f = k.slots(3), d = k.slots(3), lo = k.slots(3), hi = k.slots(3), q = k.slots(3)
        let there = k.slot(), along = k.slot(), off = k.slot(), best = k.slot(), pk = k.slot(), ph = k.slot(), pi = k.slot(), size = k.slot(), lift = k.slot(), far = k.slot(), cam = k.slot(), reach = k.slot(), other = k.slot(), a = k.slot(), b = k.slot(), g = k.slot()
        let hold = k.slot(), hh = k.slot(), distance = k.slot(), wantK = k.slot(), wantM = k.slot(), wantT = k.slot(), now = k.slot(), colour = k.slot(), firstK = k.slot(), firstH = k.slot(), gun = k.slot(), gunMode = k.slot(), sel = k.slot(), old = k.slot(), begun = k.slot(), step = k.slot(), look = k.slot(), was = k.slot()
        let yes = 1 as Whole, no = 0 as Whole, dead = 0x6A6B4F18 as UInt32

        func say(_ t: String, _ ms: Int = 3000) { k.tell(0x0CA539D6, Words("STRING"), Words(t), Whole(ms), yes) }
        func rect(_ x: Real, _ y: Real, _ w: Real, _ h: Real, _ r: Int, _ g: Int, _ b: Int, _ a: Int) { k.tell(0x3B2526E3, x, y, w, h, Whole(r), Whole(g), Whole(b), Whole(a)) }
        let style = k.part { k.tell(0x75363BB5, no); k.tell(0x02C069E5, 0.235 as Real, 0.38 as Real); k.tell(0x19C967B5, 255 as Whole, 255 as Whole, 255 as Whole, 255 as Whole); k.tell(0x15585A65, yes); k.tell(0x58F5023F, no, no, no, no, 255 as Whole) }
        func text(_ x: Float, _ y: Float, _ t: String) { k.run(style); k.tell(0x661B239A, Real(x), Real(y), Words("STRING"), Words(t)) }
        func number(_ x: Float, _ y: Float, _ v: Whole) { k.run(style); k.tell(0x5A495ABE, Real(x), Real(y), Words("NUMBER"), v) }
        func by(_ s: Slot, _ car: @escaping () -> Void, _ person: @escaping () -> Void, _ object: @escaping () -> Void) { k.when(s.whole == 1, car, else: { k.when(s.whole == 2, person, else: object) }) }

        // Is the thing in `ak`, `ah` still there, and where?
        let find = k.part {
            k.set(there, no); by(ak, { k.set(there, k.ask(0x67A42263, ah.whole)) }, { k.set(there, k.ask(0x46531797, ah.whole)) }, { k.when(ah.whole != 0) { k.set(there, k.ask(0x6DAB78CD, ah.whole)) } })
            k.when(there.whole) { by(ak, { k.tell(0x2D432EAB, ah.whole, p[0], p[1], p[2]) }, { k.tell(0x2B5C06E6, ah.whole, p[0], p[1], p[2]) }, { k.tell(0x49DA4F9E, ah.whole, p[0], p[1], p[2]) }) }
        }
        // Where in the list `ak`, `ah` is, or -1.
        let seek = k.part { k.set(pi, -1 as Whole); k.count(i, n.whole) { k.when(kind.whole(i.whole) == ak.whole && thing.whole(i.whole) == ah.whole) { k.set(pi, i.whole) } } }
        // Forgets number `pi`, and moves the later ones up.
        let forget = k.part { k.set(j, pi.whole); k.loop(j.whole < n.whole - 1) { for r in [kind, thing, still] { k.set(r, j.whole, r.whole(j.whole + 1)) }; for r in [wide, high] { k.set(r, j.whole, r.real(j.whole + 1)) }; k.set(j, j.whole + 1) }; k.set(n, n.whole - 1) }
        let delete = k.part {
            k.run(find); k.run(seek); k.when(pi.whole >= 0) { k.run(forget) }; k.when(hh.whole == ah.whole) { k.set(hold, no) }; k.when(firstH.whole == ah.whole) { k.set(firstK, no) }
            k.when(there.whole) { by(ak, { k.when(pi.whole < 0) { k.tell(0x210A33B2, ah.whole) }; k.tell(0x7F71342D, ah) }, { k.when(pi.whole < 0) { k.tell(0x60EC0540, ah.whole) }; k.tell(0x0E3B49BF, ah) }, { k.tell(0x05C87C26, ah.whole, yes); k.tell(0x62FE6290, ah) }) }
        }
        // Puts `ak`, `ah` on the list, taking the oldest thing away when there is no room left.
        let keep = k.part {
            k.run(seek); k.when(pi.whole < 0) {
                k.when(n.whole >= Whole(most)) { k.set(a, ak.whole); k.set(b, ah.whole); k.set(ak, kind.whole(0)); k.set(ah, thing.whole(0)); k.run(delete); k.set(ak, a.whole); k.set(ah, b.whole) }
                k.set(kind, n.whole, ak.whole); k.set(thing, n.whole, ah.whole); k.set(still, n.whole, no); k.set(wide, n.whole, size.real); k.set(high, n.whole, lift.real); k.set(pi, n.whole); k.set(n, n.whole + 1)
            }
        }
        // Compares `ak`, `ah` with what the crosshair points at: the nearest thing the line of sight goes through wins.
        let weigh = k.part {
            k.when(ak.whole == 2 && ah.whole == me.whole) { k.leave() }; k.run(find); k.when(!there.whole) { k.leave() }
            for m in 0..<3 { k.set(d[m], (m == 2 ? p[2].real + lift.real : p[m].real) - eye[m].real) }
            k.set(along, d[0].real * f[0].real + d[1].real * f[1].real + d[2].real * f[2].real); k.when(along.real < 1.2 || along.real > 90) { k.leave() }
            k.set(off, d[0].real * d[0].real + d[1].real * d[1].real + d[2].real * d[2].real - along.real * along.real)
            k.when(off.real < size.real * size.real && along.real < best.real) { k.set(best, along.real); k.set(pk, ak.whole); k.set(ph, ah.whole) }
        }
        let pick = k.part {
            k.set(best, 1000 as Real); k.set(pk, no); k.set(ph, no)
            k.count(j, n.whole) { k.set(ak, kind.whole(j.whole)); k.set(ah, thing.whole(j.whole)); k.set(size, wide.real(j.whole)); k.set(lift, high.real(j.whole)); k.run(weigh) }
            // Cars and people that were in the city already.
            for (at, r) in [(4, 4), (9, 6), (18, 8), (34, 12)] as [(Float, Float)] {
                for m in 0..<3 { k.set(q[m], eye[m].real + f[m].real * Real(at)) }
                k.set(other, no); k.set(ak, 1 as Whole); k.set(size, 1.7 as Real); k.set(lift, 0.2 as Real); k.when(k.ask(0x2CB303F8, q[0].real, q[1].real, q[2].real, Real(r), no, 70 as Whole) != 0) { k.set(ah, k.ask(0x2CB303F8, q[0].real, q[1].real, q[2].real, Real(r), no, 70 as Whole)); k.run(weigh) }
                k.set(ak, 2 as Whole); k.set(size, 0.7 as Real); k.set(lift, 0 as Real); k.when(k.ask(0x0F4B0239, q[0].real, q[1].real, q[2].real, Real(r), yes, no, other)) { k.set(ah, other.whole); k.run(weigh) }
            }
        }
        // Changes how fast `ak`, `ah` goes by `d`.
        let push = k.part { func go(_ h: UInt32) { k.tell(h, ah.whole, 1 as Whole, d[0].real, d[1].real, d[2].real, 0 as Real, 0 as Real, 0 as Real, no, no, yes, yes) }; by(ak, { go(0x434611A3) }, { go(0x7305301D) }, { go(0x438F6ECB) }) }
        let freeze = k.part { by(ak, { k.tell(0x295C4C52, ah.whole, there.whole) }, { k.tell(0x20266A86, ah.whole, there.whole) }, { k.tell(0x7CA8382B, ah.whole, there.whole) }); k.when(!there.whole) { k.set(d[0], 0 as Real); k.set(d[1], 0 as Real); k.set(d[2], -0.3 as Real); k.run(push) } } // `there`: on or off; what is let go is asleep until it gets a nudge
        let speed = k.part { by(ak, { k.tell(0x112E7FB1, ah.whole, v[0], no) }, { k.tell(0x3B977FD4, ah.whole, v[0], v[1], v[2]) }, { k.tell(0x06D651A7, ah.whole, v[0], v[1], v[2]) }) }
        let limp = k.part { k.when(k.ask(dead, ah.whole) == 0) { k.drop(k.ask(0x1A0F56C5, ah.whole, 3000 as Whole, 3000 as Whole, no, yes, yes, no)) } }
        let grab = k.part {
            k.run(pick); k.when(pk.whole == 0) { k.leave() }; k.set(ak, pk.whole); k.set(ah, ph.whole); k.run(seek)
            k.when(pi.whole < 0, { by(ak, { k.tell(0x210A33B2, ah.whole) }, { k.tell(0x60EC0540, ah.whole) }, {}) }, else: { k.set(still, pi.whole, no) })
            k.set(there, no); k.run(freeze); k.when(ak.whole == 2) { k.run(limp) }; k.set(hold, ak.whole); k.set(hh, ah.whole); k.set(distance, best.real); k.set(was, yes)
        }
        let release = k.part {
            // Someone else's car or a passer-by goes back to its own life.
            k.set(ak, hold.whole); k.set(ah, hh.whole); k.set(hold, no); k.run(find); k.run(seek); k.when(there.whole && pi.whole < 0) { by(ak, { k.tell(0x20C76FD1, ah) }, { k.tell(0x0B774604, ah) }, {}) }
        }
        let unfreezeAll = k.part { k.count(j, n.whole) { k.when(still.whole(j.whole)) { k.set(ak, kind.whole(j.whole)); k.set(ah, thing.whole(j.whole)); k.run(find); k.when(there.whole) { k.set(there, no); k.run(freeze) }; k.set(still, j.whole, no) } } }
        let carry = k.part {
            k.set(ak, hold.whole); k.set(ah, hh.whole); k.run(find); k.when(!there.whole) { k.set(hold, no); k.leave() }
            k.when(wheel.whole > 0) { k.set(distance, distance.real + 0.5) }; k.when(wheel.whole < 0) { k.set(distance, distance.real - 0.5) }; k.when(distance.real < 3) { k.set(distance, 3 as Real) }; k.when(distance.real > 60) { k.set(distance, 60 as Real) }
            k.when(right.whole) { // stays where it is
                k.run(keep); k.set(still, pi.whole, yes); k.set(there, yes); k.run(freeze); k.set(hold, no); k.leave() }
            k.when(!left.whole) { k.run(release); k.leave() }
            k.when(ak.whole == 2) { k.run(limp) }; k.run(speed)
            for m in 0..<3 { k.set(d[m], (eye[m].real + f[m].real * distance.real - p[m].real) * 7); k.when(d[m].real > 45) { k.set(d[m], 45 as Real) }; k.when(d[m].real < -45) { k.set(d[m], -45 as Real) }; k.set(d[m], d[m].real - v[m].real) }
            k.run(push)
            k.when(keyE.whole) { by(ak, { k.tell(0x46803CFA, ah.whole, g); k.tell(0x75E40528, ah.whole, g.real + 3) }, { k.tell(0x057A3AC7, ah.whole, g); k.tell(0x46B5523B, ah.whole, g.real + 3) }, { k.tell(0x791D1778, ah.whole, g); k.tell(0x4F5D027C, ah.whole, g.real + 3) }) }
            k.tell(0x30D27EB1, p[0].real, p[1].real, p[2].real + 0.6, 60 as Whole, 170 as Whole, 255 as Whole, 6 as Real, 3 as Real)
        }
        let join = k.part { // the first thing chosen sticks to the second
            k.when(ak.whole == 2) { say("People can't be attached."); k.leave() }
            k.when(firstK.whole == 0) { k.set(firstK, ak.whole); k.set(firstH, ah.whole); say("Now what it should stick to."); k.leave() }
            k.when(firstH.whole == ah.whole) { k.set(firstK, no); say("That is the same thing."); k.leave() }
            func heading() { by(ak, { k.tell(0x46803CFA, ah.whole, g) }, {}, { k.tell(0x791D1778, ah.whole, g) }) }
            k.run(find); for m in 0..<3 { k.set(q[m], p[m].real) }; heading(); k.set(off, g.real); k.set(a, ak.whole); k.set(b, ah.whole); k.set(ak, firstK.whole); k.set(ah, firstH.whole); k.set(firstK, no); k.run(find); k.when(!there.whole) { k.leave() }; heading()
            k.run(seek); k.when(pi.whole >= 0) { k.set(still, pi.whole, no) }; k.set(there, no); k.run(freeze)
            for m in 0..<3 { k.set(d[m], p[m].real - q[m].real) }; k.set(size, k.askReal(0x061D4B5F, off.real)); k.set(lift, k.askReal(0x1EC10CE1, off.real))
            func stick(_ h: UInt32) { k.tell(h, ah.whole, b.whole, no, d[0].real * size.real + d[1].real * lift.real, d[1].real * size.real - d[0].real * lift.real, d[2].real, 0 as Real, 0 as Real, g.real - off.real) }
            k.when(ak.whole == 1, { k.when(a.whole == 1, { stick(0x64146142) }, else: { stick(0x61C81E88) }) }, else: { k.when(a.whole == 1, { stick(0x7E81412A) }, else: { stick(0x089E42C1) }) }); say("Attached.")
        }
        let use = k.part {
            k.run(pick); k.when(pk.whole == 0) { say("Nothing there that can be changed."); k.leave() }; k.set(ak, pk.whole); k.set(ah, ph.whole)
            func does(_ t: String, _ body: @escaping () -> Void) { k.when(tool.whole == Whole(GmodList.tools.firstIndex(of: t)!), body) }
            does("remove") { k.run(delete); k.leave() }
            does("freeze") { k.run(find); k.when(ak.whole == 1) { k.set(size, 1.7 as Real); k.set(lift, 0.2 as Real) }; k.when(ak.whole == 2) { k.set(size, 0.7 as Real); k.set(lift, 0 as Real) }; by(ak, { k.tell(0x210A33B2, ah.whole) }, { k.tell(0x60EC0540, ah.whole) }, {}); k.run(keep); k.set(still, pi.whole, !still.whole(pi.whole)); k.set(there, still.whole(pi.whole)); k.run(freeze); k.leave() }
            does("attach") { k.run(join); k.leave() }
            does("paint") { k.when(ak.whole == 1, { k.set(colour, (colour.whole + 17) % 130); k.tell(0x06441EAF, ah.whole, colour.whole, colour.whole) }, else: { say("Only cars can be painted.") }); k.leave() }
            does("repair") { k.when(ak.whole == 1, { k.tell(0x3D562F78, ah.whole) }, else: { say("Only cars can be repaired.") }); k.leave() }
            does("blow up") { k.run(find); k.tell(0x32DA5E3A, p[0].real, p[1].real, p[2].real, no, 1 as Real, yes, no, 0.6 as Real); k.leave() }
        }
        // Puts what was chosen in front of the player as soon as the game has loaded it.
        let make = k.part {
            k.tell(0x502B5185, wantM.whole); k.when(k.ask(0x4E61480A, wantM.whole) == 0) { k.when(now.whole - wantT.whole > 8000) { k.set(wantK, no); say("The game couldn't load that.") }; k.leave() }
            k.when(wantK.whole == 4) { k.set(wantK, no); k.when(k.ask(0x71184DA3, me.whole) == 0) { k.tell(0x232F1A85, index.whole, wantM.whole); k.tell(0x511454A9, index.whole, me); k.tell(0x4FB30DB6, me.whole); k.run(arm); k.set(gunMode, no); k.set(gun, no) }; k.leave() }
            k.tell(0x191B7021, wantM.whole, lo[0], hi[0]); k.tell(0x2B5C06E6, me.whole, p[0], p[1], p[2])
            k.set(size, (hi[1].real - lo[1].real) * 0.5); k.when((hi[0].real - lo[0].real) * 0.5 > size.real) { k.set(size, (hi[0].real - lo[0].real) * 0.5) }; k.set(reach, 3.5 + size.real); k.when((hi[2].real - lo[2].real) * 0.5 > size.real) { k.set(size, (hi[2].real - lo[2].real) * 0.5) }; k.when(size.real < 0.35) { k.set(size, 0.35 as Real) }; k.when(size.real > 2.5) { k.set(size, 2.5 as Real) }
            k.set(lift, (hi[2].real + lo[2].real) * 0.5); k.set(a, k.askReal(0x1EC10CE1, turn[2].real)); k.set(b, k.askReal(0x061D4B5F, turn[2].real))
            k.set(q[0], p[0].real - a.real * reach.real); k.set(q[1], p[1].real + b.real * reach.real); k.set(q[2], p[2].real); k.set(g, 0 as Real); k.when(k.ask(0x6D902EE3, q[0].real, q[1].real, q[2].real + 2.5, g)) { k.when(g.real > p[2].real - 6) { k.set(q[2], g.real) } }
            k.set(ah, no); k.when(wantK.whole == 1) { k.tell(0x2F1D6843, wantM.whole, q[0].real, q[1].real, q[2].real - lo[2].real + 0.3, ah, yes); k.tell(0x75E40528, ah.whole, turn[2].real + 90) }
            k.when(wantK.whole == 2) { k.tell(0x4A673763, 25 as Whole, wantM.whole, q[0].real, q[1].real, q[2].real, ah, yes); k.tell(0x46B5523B, ah.whole, turn[2].real + 180); k.tell(0x4FB30DB6, ah.whole); k.set(lift, 0 as Real); k.set(size, 0.8 as Real) }
            k.when(wantK.whole == 3) { k.tell(0x4DE152A0, wantM.whole, q[0].real, q[1].real, q[2].real - lo[2].real + 0.05, ah, yes); k.tell(0x2C591CCD, ah.whole, yes); k.tell(0x4F5D027C, ah.whole, turn[2].real + 180) }
            k.set(ak, wantK.whole); k.set(wantK, no); k.tell(0x00FA0E33, wantM.whole); k.run(find); k.when(there.whole, { k.run(keep) }, else: { say("The game couldn't make that.") })
        }
        func want(_ kind: Whole, _ model: Whole) { k.set(wantK, kind); k.set(wantM, model); k.set(wantT, now.whole) }
        let undo = k.part { k.when(n.whole > 0) { k.set(ak, kind.whole(n.whole - 1)); k.set(ah, thing.whole(n.whole - 1)); k.run(delete) } }
        let close = k.part { k.set(open, no); k.tell(0x1A6203EA, index.whole, yes); k.tell(0x52632919, yes); k.tell(0x17920FA7, yes) }
        // What the entries under "extras" do.
        let extra = k.part {
            func on(_ t: String, _ body: @escaping () -> Void) { k.when(b.whole == Whole(GmodList.extras.firstIndex(of: t)!), body) }
            on("unfreeze everything") { k.run(unfreezeAll) }; on("remove everything") { k.loop(n.whole > 0) { k.run(undo) } }; on("slow motion") { k.tell(0x24D467CC, 0.3 as Real) }; on("normal speed") { k.tell(0x24D467CC, 1 as Real) }
            for (t, h) in [("morning", 7), ("midday", 13), ("evening", 19), ("night", 1)] { on(t) { k.tell(0x52100540, Whole(h), no) } }; for (t, w) in [("sunny", Weather.sunny), ("rain", Weather.rain), ("thunder", Weather.lightning)] as [(String, Weather)] { on(t) { k.tell(0x63737D31, Whole(w.rawValue)) } }
            on("lose the police") { k.tell(0x205622AC, index.whole) }; on("never die on") { k.tell(0x7E9E02E1, index.whole, yes) }; on("never die off") { k.tell(0x7E9E02E1, index.whole, no) }; on("be niko again") { want(4, Whole(hash: joaat("player"))) }
        }
        let menu = k.part {
            k.set(x, x.real + dx.whole.real * 0.0012); k.set(y, y.real + dy.whole.real * 0.0016)
            func key(_ c: Int, _ body: @escaping () -> Void) { k.when(k.ask(0x540D127D, Whole(c)), body) }
            key(205) { k.set(x, x.real + 0.16) }; key(203) { k.set(x, x.real - 0.16) }; key(208) { k.set(y, y.real + 0.06) }; key(200) { k.set(y, y.real - 0.06) }; key(28) { k.set(click, yes) }; key(209) { k.set(wheel, -1 as Whole) }; key(201) { k.set(wheel, 1 as Whole) }
            k.when(x.real < 0.105) { k.set(x, 0.105 as Real) }; k.when(x.real > 0.895) { k.set(x, 0.895 as Real) }; k.when(y.real < 0.145) { k.set(y, 0.145 as Real) }; k.when(y.real > 0.855) { k.set(y, 0.855 as Real) }
            k.when(roll.whole < 0) { k.set(page, (page.whole + 1) % Whole(pages.count)) }; k.when(roll.whole > 0) { k.set(page, (page.whole + Whole(pages.count - 1)) % Whole(pages.count)) }
            k.set(sel, -1 as Whole); k.set(a, ((x.real - 0.1) / 0.16).whole); k.set(b, ((y.real - 0.2) / 0.06).whole); k.when(y.real > 0.2 && b.whole < 10 && b.whole * 5 + a.whole < counts.whole(page.whole)) { k.set(sel, b.whole * 5 + a.whole) }
            rect(0.5, 0.5, 0.82, 0.78, 0, 0, 0, 205); let wide = 0.8 / Float(list.tabs.count)
            rect(0.1 + (tabOf.whole(page.whole).real + 0.5) * Real(wide), 0.165, Real(wide), 0.05, 27, 161, 226, 255); k.when(sel.whole >= 0) { rect(0.18 + a.whole.real * 0.16, 0.23 + b.whole.real * 0.06, 0.156, 0.054, 27, 161, 226, 150) }
            for (t, tab) in list.tabs.enumerated() { text(0.108 + Float(t) * wide, 0.152, tab.title) }
            for (i, pg) in pages.enumerated() { k.when(page.whole == Whole(i)) { for (m, it) in pg.items.enumerated() { text(0.108 + Float(m % 5) * 0.16, 0.217 + Float(m / 5) * 0.06, it.title) }; text(0.108, 0.822, ["people", "gmod"].contains(list.tabs[pg.tab].title) ? "click: put down    X: play as    scroll: next page" : "click: choose    scroll: next page    Q: close"); text(0.8, 0.822, "\(i - (pages.firstIndex { $0.tab == pg.tab } ?? 0) + 1) of \(pages.filter { $0.tab == pg.tab }.count)") } }
            rect(x.real, y.real, 0.006, 0.009, 255, 255, 255, 255)
            k.when(!click.whole && !alt.whole) { k.leave() }
            k.when(y.real < 0.195) { k.set(page, firstOf.whole(((x.real - 0.1) / Real(wide)).whole)); k.leave() }; k.when(sel.whole < 0) { k.leave() }
            k.set(a, starts.whole(page.whole) + sel.whole); k.set(b, values.whole(a.whole)); k.set(a, kinds.whole(a.whole))
            k.when(a.whole <= 3) { k.when(alt.whole && a.whole == 2, { want(4, b.whole) }, else: { want(a.whole, b.whole) }); k.leave() }
            k.when(a.whole == 4) { k.tell(0x03E90416, me.whole, b.whole, 500 as Whole, no); k.set(mode, no); k.set(old, b.whole); k.run(close); k.tell(0x6CF44DD6, me.whole, b.whole, yes); k.leave() }
            k.when(a.whole == 5) { k.set(tool, b.whole); k.set(mode, 2 as Whole); k.set(firstK, no); k.run(close); k.leave() }
            k.run(extra)
        }
        // The gun in the hand is one of the game's own without a single shot in it, so a click neither fires nor throws a punch.
        let hand = k.part {
            k.when(mode.whole != 0) { k.when(gunMode.whole == 0) { k.drop(k.ask(0x5AB8289F, me.whole, old)) }
                k.when(gunMode.whole != mode.whole) { k.tell(0x315238D5, me.whole, no); k.set(gun, 11 - mode.whole); k.tell(0x03E90416, me.whole, gun.whole, yes, no); k.tell(0x6CF44DD6, me.whole, gun.whole, yes); k.tell(0x315238D5, me.whole, yes); k.set(gunMode, mode.whole) }
                k.tell(0x437D247E, me.whole, gun.whole, no); k.leave() }
            k.when(gunMode.whole != 0) { k.set(gunMode, no); k.tell(0x315238D5, me.whole, no); k.run(arm); k.when(old.whole > 0) { k.tell(0x03E90416, me.whole, old.whole, 9999 as Whole, no) }; k.tell(0x6CF44DD6, me.whole, old.whole, yes) }
        }
        let see = k.part {
            k.tell(0x0B2A2801, cam); k.tell(0x60C22E93, cam.whole, eye[0], eye[1], eye[2]); k.tell(0x51A06698, cam.whole, turn[0], turn[1], turn[2])
            k.set(g, k.askReal(0x061D4B5F, turn[0].real)); k.set(f[2], k.askReal(0x1EC10CE1, turn[0].real)); k.set(f[0], -(k.askReal(0x1EC10CE1, turn[2].real) * g.real)); k.set(f[1], k.askReal(0x061D4B5F, turn[2].real) * g.real)
        }
        let help = k.part {
            // The beam: from the gun to the crosshair, a little alive.
            k.when(hold.whole) { k.count(i, 26) { k.set(a, i.whole.real / 26); k.set(b, k.askReal(0x1EC10CE1, (now.whole % 3600).real * 0.7 + i.whole.real * 34) * 0.006 * a.real * (1 - a.real) * 4); rect(0.5 + a.real * 0.045, 0.5 + a.real * 0.16 + b.real, 0.004 + a.real * 0.003, 0.006 + a.real * 0.004, 90, 190, 255, 210) } }
            k.when(hold.whole, { rect(0.5, 0.5, 0.008, 0.012, 90, 190, 255, 255) }, else: { rect(0.5, 0.5, 0.0035, 0.005, 255, 255, 255, 255) })
            rect(0.12, 0.066, 0.2, 0.074, 0, 0, 0, 150); k.when(mode.whole == 1, { text(0.03, 0.036, "physics gun"); text(0.03, 0.066, "hold click to carry, X freezes") }, else: { for (m, t) in GmodList.tools.enumerated() { k.when(tool.whole == Whole(m)) { text(0.03, 0.036, "tool gun: " + t) } }; text(0.03, 0.066, "click to use, X next tool") })
        }
        busy = mode.n; tick = k.part {
            k.tell(0x022B2DA9, now)
            func key(_ s: Slot, _ c: Int, held: Bool = false) { k.set(s, k.ask(held ? 0x5FA96262 : 0x540D127D, Whole(c))) }
            key(keyQ, 16); key(keyT, 20); key(keyZ, 44); key(keyR, 19); key(keyE, 18, held: true); k.set(wasL, left.whole); k.set(wasR, right.whole); k.set(left, k.ask(0x39E600D0, 1 as Whole)); key(keyX, 45, held: true); k.set(right, k.ask(0x39E600D0, 2 as Whole)); k.when(keyX.whole) { k.set(right, yes) }; // X stands in for the right button, which some mice can't hold together with the left
            k.tell(0x51870C68, wheel); k.tell(0x447B154B, dx, dy)
            k.run(see); if show > 0 { Self.act(k, part: show, last: pages.count - 1, now: now, begun: begun, step: step, look: look, keys: (keyQ, keyT, keyZ, keyR), left: left, right: right, wheel: wheel, spot: (x, y), page: page, things: (n, kind, thing, high), eye: eye, f: f, find: { h, t in k.set(ak, h); k.set(ah, t); k.run(find) }, p: p) }
            // A swipe on a touch mouse goes on for a while: it counts as one step, and as another only if it lasts.
            k.set(roll, no); k.when(wheel.whole != 0) { k.when(now.whole - rolled.whole > 150) { k.set(roll, wheel.whole) }; k.when(now.whole - stepped.whole > 600) { k.set(roll, wheel.whole) }; k.when(roll.whole != 0) { k.set(stepped, now.whole) }; k.set(rolled, now.whole) }
            k.set(click, left.whole && !wasL.whole); k.set(alt, right.whole && !wasR.whole)
            k.when(begun.whole == 0) { k.set(begun, now.whole); k.set(x, 0.5 as Real); k.set(y, 0.4 as Real); k.tell(0x4AC023C4, index.whole, no) }
            k.when(k.ask(dead, me.whole)) { k.set(hold, no); k.set(mode, no); k.set(gunMode, no); k.set(gun, no); k.when(open.whole) { k.run(close) }; k.leave() }
            k.when(wantK.whole != 0) { k.run(make) }
            k.when(keyQ.whole) { k.when(open.whole, { k.run(close); k.leave() }, else: { k.when(hold.whole) { k.run(release) }; k.set(open, yes); k.tell(0x3C714F12, yes); k.tell(0x1A6203EA, index.whole, no); k.tell(0x52632919, no); k.tell(0x17920FA7, no) }) }
            k.when(open.whole) { k.run(menu); k.leave() }
            k.when(keyZ.whole) { k.run(undo) }; k.when(keyT.whole) { k.when(hold.whole) { k.run(release) }; k.set(mode, (mode.whole + 1) % 3) }
            k.when(k.ask(0x71184DA3, me.whole)) { k.set(mode, no); k.when(hold.whole) { k.run(release) } }; k.run(hand); k.when(mode.whole == 0) { k.leave() }
            k.when(mode.whole == 1, { k.when(hold.whole, { k.run(carry) }, else: { k.when(click.whole) { k.run(grab) }; k.when(keyR.whole) { k.run(unfreezeAll) } }) }, else: { k.when(alt.whole) { k.set(roll, -1 as Whole) }; k.when(roll.whole != 0) { k.set(tool, (tool.whole + (roll.whole > 0) * 2 + Whole(GmodList.tools.count - 1)) % Whole(GmodList.tools.count)); k.set(firstK, no) }; k.when(click.whole) { k.run(use) } })
            k.run(help)
        }
    }

    /// Acts out a round through the menu, the physics gun and the tools, so the whole of it can be looked at in pictures.
    private static func act(_ k: ScriptKit, part: Int, last: Int, now: Slot, begun: Slot, step: Slot, look: Slot, keys: (Slot, Slot, Slot, Slot), left: Slot, right: Slot, wheel: Slot, spot: (Slot, Slot), page: Slot, things: (Slot, SlotRow, SlotRow, SlotRow), eye: [Slot], f: [Slot], find: (Whole, Whole) -> Void, p: [Slot]) {
        let l = k.slot(), r = k.slot(), which = k.slot(), size = k.slot(), keep = k.slots(3); k.set(left, l.whole); k.set(right, r.whole)
        var steps: [(Int, () -> Void)] = []; func at(_ ms: Int, _ body: @escaping () -> Void) { steps.append((ms, body)) }; func point(_ c: Int, _ row: Int) { k.set(spot.0, Real(0.18 + Float(c) * 0.16)); k.set(spot.1, Real(0.23 + Float(row) * 0.06)) }
        func tap(_ ms: Int) { at(ms) { k.set(l, 1 as Whole) }; at(ms + 250) { k.set(l, 0 as Whole) } }
        func turn(_ ms: Int, _ to: Int) { at(ms) { k.set(page, Whole(to)) } }
        let Q = keys.0, T = keys.1, Z = keys.2, R = keys.3; func key(_ ms: Int, _ s: Slot) { at(ms) { k.set(s, 1 as Whole) } }; func roll(_ ms: Int) { at(ms) { k.set(wheel, 1 as Whole) } }; func aim(_ ms: Int, _ how: Int, _ at: Int? = nil) { steps.append((ms, { k.set(look, Whole(how)); if let at { k.set(which, Whole(at)) } })) }
        if part == 1 {
            key(1000, Q); at(1500) { point(1, 2) }; tap(4000); key(6000, Q) // a car
            key(7000, T); aim(8000, 1, 0); at(9500) { k.set(l, 1 as Whole) }; aim(10200, 2); at(14000) { k.set(r, 1 as Whole) }; at(14300) { k.set(r, 0 as Whole); k.set(l, 0 as Whole) }; key(18000, R) // picked up, frozen in the air, let go
            aim(22000, 0); key(22100, Q); turn(22500, 3); at(22600) { point(2, 1) }; tap(25000); turn(27000, 10); at(27100) { point(1, 7) }; tap(28500); key(31000, Q) // someone and something
            aim(32000, 1, 1); at(33000) { k.set(l, 1 as Whole) }; aim(33600, 2); aim(37000, 1); at(37400) { k.set(l, 0 as Whole) }; aim(38000, 1, 0); at(39000) { k.set(l, 1 as Whole) }; aim(39600, 2)
        } else if part == 3 { // the people from Garry's Mod, one after another, then as one of them
            key(1000, Q); turn(1200, last); for m in 0..<4 { at(1300 + 2000 * m) { point(m * 2 % 5, m * 2 / 5); k.set(l, 0 as Whole) }; at(1800 + 2000 * m) { k.set(l, 1 as Whole) } }; at(9500) { k.set(l, 0 as Whole) }
            at(10000) { point(0, 0) }; at(10300) { k.set(r, 1 as Whole) }; at(10600) { k.set(r, 0 as Whole) }; key(13000, Q); key(14000, T); aim(14500, 1, 0); aim(18000, 1, 1); aim(21000, 1, 2); aim(24000, 1, 3)
        } else {
            key(1000, Q); at(1500) { point(1, 2) }; tap(2500); turn(4500, 10); at(4600) { point(1, 7) }; tap(5500); key(8000, Q); key(9000, T); key(9500, T); roll(10000); roll(10300) // a car and a drum, and the tool gun
            aim(11000, 1, 0); tap(12000); aim(13500, 1, 1); tap(14500); roll(17000); roll(17300); roll(17600); roll(17900); key(18500, T); key(19000, T); at(20000) { k.set(l, 1 as Whole) }; aim(20600, 2) // attached, and the car carried with what sticks to it
            at(25000) { k.set(l, 0 as Whole) }; key(28000, T); aim(28500, 1, 1); tap(30000); roll(33000); roll(33300); roll(33600); roll(33900); roll(34200); aim(34400, 0); key(39000, Z); key(41000, Z); key(43000, T)
        }
        for (i, s) in steps.enumerated() { k.when(step.whole == Whole(i) && now.whole - begun.whole > Whole(s.0) && begun.whole != 0) { s.1(); k.set(step, Whole(i + 1)) } }
        k.when(look.whole == 1 && things.0.whole > which.whole) {
            let i = things.0.whole - 1 - which.whole; find(things.1.whole(i), things.2.whole(i)); k.set(p[2], p[2].real + things.3.real(i)); k.set(size, k.askReal(0x405B02B7, p[0].real - eye[0].real, p[1].real - eye[1].real, p[2].real - eye[2].real)); for m in 0..<3 { k.set(f[m], (p[m].real - eye[m].real) / size.real); k.set(keep[m], f[m].real) } }
        k.when(look.whole == 2) { for m in 0..<2 { k.set(f[m], keep[m].real * 0.95) }; k.set(f[2], keep[2].real + 0.28) }
    }
}
/// Someone from Garry's Mod, ready to stand in for one of the game's own people.
struct GmodGuest: Sendable { let path: String, title: String, place: String, wdd: Data, wtd: Data, about: String; var files: [ArchiveOp] { [ArchiveOp(name: place + ".wdd", data: wdd), ArchiveOp(name: place + ".wtd", data: wtd)] } }
