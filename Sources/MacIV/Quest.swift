import Foundation
import simd

/// A mission made by the player. It only holds names, places and words, so it can be shared freely; everyone plays it with their own copy of the game.
struct Quest: Codable, Equatable, Identifiable {
    enum Goal: String, Codable, CaseIterable { case go, kill, enter, drive }
    struct Step: Codable, Equatable, Identifiable { var id = UUID(), goal: Goal, text: String, at: [Float]? = nil, who: UUID? = nil }
    /// What someone in the mission is like: an enemy attacks when the player gets near.
    struct Part: Codable, Equatable { var enemy = false, weapon = 0 }
    static let weapons: [(Int, String)] = [(0, "nothing"), (1, "bat"), (3, "knife"), (7, "pistol"), (10, "shotgun"), (13, "smg"), (14, "ak-47"), (15, "carbine")]
    static let ending = "macivmission"
    var id = UUID(), title = "untitled mission", start: [Float] = [], turn: Float = 0, hour = 12.0, weather = Weather.sunny, weapon = 7, money = 500
    var things: [Thing] = [], parts: [UUID: Part] = [:], steps: [Step] = []

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/Missions")
    var file: URL { Self.folder.appendingPathComponent(id.uuidString + "." + Self.ending) }
    static func read(_ u: URL) -> Quest? { (try? Data(contentsOf: u)).flatMap { $0.count < 4_000_000 ? try? JSONDecoder().decode(Quest.self, from: $0) : nil }.flatMap { $0.whole ? $0 : nil } }
    static func saved(_ folder: URL = Self.folder) -> [Quest] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == ending }.compactMap(read).sorted { $0.title.lowercased() < $1.title.lowercased() } }
    /// Guards against damaged files and ones made by others.
    var whole: Bool { func ok(_ p: [Float]) -> Bool { p.count == 3 && p.allSatisfy { $0.isFinite && abs($0) < 10_000 } }; return (start.isEmpty || ok(start)) && turn.isFinite && hour.isFinite && steps.count <= 100 && things.count <= 200 && steps.allSatisfy { $0.at.map(ok) ?? true } && things.allSatisfy { ok([$0.x, $0.y, $0.z]) && $0.turn.isFinite } }

    /// Why it can't be played yet, if so.
    func problem(_ known: (String) -> Bool) -> String? {
        if start.isEmpty { return "choose where the player starts" }; if steps.isEmpty { return "add at least one goal" }
        for (i, s) in steps.enumerated() { let t = things.first { $0.id == s.who }
            if s.goal != .go { guard let t, t.kind == (s.goal == .kill ? .person : .car) else { return "goal \(i + 1): whoever it was about is gone" }; if !usable(t, known) { return "goal \(i + 1): only people and cars from gta iv itself work in the game" } }
            if s.goal == .go || s.goal == .drive, s.at == nil { return "goal \(i + 1): choose a place" } }
        if Set(cast(known).map(\.model)).count > 14 { return "too many different people and cars: use at most 14 kinds" }; if cast(known).count > 40 { return "too many people and cars: 40 at most" }; return nil
    }
    func usable(_ t: Thing, _ known: (String) -> Bool) -> Bool { t.episode.isEmpty && t.kind != .object && t.model.lowercased() != "player" && known(t.model.lowercased()) }
    func cast(_ known: (String) -> Bool) -> [Thing] { things.filter { usable($0, known) } }

    // MARK: making the script

    /// Writes the mission in the game's own compiled form.
    func compile(_ key: GameKey, free: Bool = false, gmod: GmodList? = nil, show act: Int = 0, outfit: [Outfit.Piece] = [], drive: UUID? = nil, _ known: (String) -> Bool) -> Data {
        let c = Assembler(), cast = cast(known), slot = Dictionary(uniqueKeysWithValues: cast.enumerated().map { ($1.id, 40 + $0) }), awake = Dictionary(uniqueKeysWithValues: cast.enumerated().map { ($1.id, 100 + $0) }); let me = 1, index = 0, blip = 2, lost = 3
        func name(_ m: String) { c.int(Int32(bitPattern: joaat(m.lowercased()))) }; func place(_ p: [Float], _ up: Float = 0) { c.float(p[0]); c.float(p[1]); c.float(p[2] + up) }
        func show(_ t: String, _ ms: Int) { c.word("STRING"); c.word(Self.plain(t)); c.int(Int32(ms)); c.int(1); c.call(0x0CA539D6, 4, 0) }
        func wait(_ ms: Int = 0) { c.int(Int32(ms)); c.call(0x266716AC, 1, 0) }
        let watch = c.label(), failed = c.label(), wrecked = c.label(), rest = c.label()

        c.enter(); for v in [lost] + awake.values.sorted() { c.int(0); c.set(v) }; wait(); c.call(0x62E319C6, 0, 1); c.call(0x5996315E, 1, 1); c.set(index); c.get(index); c.address(me); c.call(0x511454A9, 2, 0)
        c.get(index); c.int(0); c.call(0x1A6203EA, 2, 0); c.int(Int32(max(0, min(23, Int(hour))))); c.int(Int32(max(0, min(59, Int(hour * 60) % 60)))); c.call(0x52100540, 2, 0); c.int(Int32(weather.rawValue)); c.call(0x63737D31, 1, 0)
        place(start); c.call(0x12ED0BC9, 3, 0); c.get(me); place(start); c.call(0x689D0F5F, 4, 0); c.get(me); c.float(turn * 180 / .pi); c.call(0x46B5523B, 2, 0); place(start); c.call(0x39F62BFB, 3, 0)
        if weapon > 0, !free { c.get(me); c.int(Int32(weapon)); c.int(weapon > 3 ? 500 : 1); c.int(0); c.call(0x03E90416, 4, 0) }
        let models = Set(cast.map { $0.model.lowercased() }).sorted(); for m in models { name(m); c.call(0x502B5185, 1, 0) }
        for m in models { let again = c.label(), have = c.label(); c.mark(again); name(m); c.call(0x4E61480A, 1, 1); c.not(); c.unless(have); wait(); c.jump(again); c.mark(have) }
        // The ground takes a moment to load: the player is held in place meanwhile, or they would fall through the city.
        for _ in 0..<40 { wait(50); c.get(me); place(start); c.call(0x689D0F5F, 4, 0) }
        for t in cast { let v = slot[t.id]!, deg = t.turn * 180 / .pi
            if t.kind == .car { name(t.model); place([t.x, t.y, t.z], 0.4); c.address(v); c.int(1); c.call(0x2F1D6843, 6, 0); c.get(v); c.float(deg); c.call(0x75E40528, 2, 0) }
            else { c.int(25); name(t.model); place([t.x, t.y, t.z]); c.address(v); c.int(1); c.call(0x4A673763, 7, 0); c.get(v); c.float(deg); c.call(0x46B5523B, 2, 0); c.get(v); c.call(0x4FB30DB6, 1, 0)
                if let w = parts[t.id]?.weapon, w > 0 { c.get(v); c.int(Int32(w)); c.int(w > 3 ? 30000 : 1); c.int(0); c.call(0x03E90416, 4, 0) } } }
        for m in models { name(m); c.call(0x00FA0E33, 1, 0) }
        c.int(0); c.call(0x4E68316C, 1, 0); c.call(0x1D8C324A, 0, 0) // takes the game's loading text away
        c.int(1000); c.call(0x04D72200, 1, 0); c.get(index); c.int(1); c.call(0x1A6203EA, 2, 0); show(title, 4000); if free { if let v = drive.flatMap({ slot[$0] }) { c.get(me); c.get(v); c.call(0x73D3504A, 2, 0); if act == 9 { wait(9000); c.get(me); c.call(0x1114089D, 1, 0) } }; let arm = c.label(), extra = gmod.map { GmodMode(c, me: me, index: index, arm: arm, list: $0, show: act) }; roam(c, me, index, cast.filter { $0.kind == .person }.map { slot[$0.id]! }, arm, extra.map { ($0.tick, $0.busy) }, outfit); return extra?.k.data(key) ?? c.script(locals: 100 + max(1, cast.count), key) }; wait(3500)

        for s in steps {
            let v = s.who.flatMap { slot[$0] }, loop = c.label(), done = c.label()
            func route(_ on: Bool) { c.get(blip); c.int(on ? 1 : 0); c.call(0x7B8D68E7, 2, 0) }; func off() { c.get(blip); c.call(0x7BBF3625, 1, 0) }
            func tick() { c.sub(watch); c.get(lost); c.not(); c.unless(failed) }; func near(_ r: Float) { c.get(me); place(s.at!); for _ in 0..<3 { c.float(r) }; c.int(1); c.call(0x0437222B, 8, 1) }
            /// The car this goal needs is wrecked.
            func whole(_ v: Int) { c.get(v); c.call(0x2AAB340A, 1, 1); c.not(); c.unless(wrecked) }
            show(s.text.isEmpty ? Self.usual(s.goal) : s.text, 7000)
            switch s.goal {
            case .go: guard s.at != nil else { continue }; place(s.at!); c.address(blip); c.call(0x3E7D3074, 4, 0); route(true); c.mark(loop); tick(); near(2.5); c.unless(loop); off()
            case .kill: guard let v else { continue }; c.get(v); c.address(blip); c.call(0x19A64C5D, 2, 0); c.mark(loop); tick(); c.get(v); c.call(0x6A6B4F18, 1, 1); c.unless(loop); off()
            case .enter: guard let v else { continue }; c.get(v); c.address(blip); c.call(0x6D21564D, 2, 0); c.mark(loop); tick(); whole(v); c.get(me); c.get(v); c.call(0x7D037B40, 2, 1); c.unless(loop); off()
            case .drive: guard let v, s.at != nil else { continue }; place(s.at!); c.address(blip); c.call(0x3E7D3074, 4, 0); route(true); c.mark(loop); tick(); whole(v); near(5); c.unless(loop); c.get(me); c.get(v); c.call(0x7D037B40, 2, 1); c.unless(loop); off()
            }
            c.mark(done)
        }
        c.int(1); c.call(0x4BAF0213, 1, 0); if money > 0 { c.get(index); c.int(Int32(min(1_000_000, money))); c.call(0x537379A8, 2, 0) }; show("mission passed", 8000); c.jump(rest)
        c.mark(wrecked); show("mission failed: the car was wrecked", 8000); c.jump(rest); c.mark(failed); show("mission failed: you died", 8000)
        // The game goes on: the player is free in the city afterwards.
        c.mark(rest); wait(100); c.jump(rest)

        // Called every moment: wakes enemies up when the player comes near, and notices when the player dies.
        c.mark(watch); c.enter(); wait(); c.get(me); c.call(0x6A6B4F18, 1, 1); let alive = c.label(); c.unless(alive); c.int(1); c.set(lost); c.mark(alive)
        for t in cast where t.kind == .person && parts[t.id]?.enemy == true { let next = c.label(); c.get(awake[t.id]!); c.not(); c.unless(next); c.get(slot[t.id]!); c.call(0x6A6B4F18, 1, 1); c.not(); c.unless(next)
            c.get(me); place([t.x, t.y, t.z]); for _ in 0..<3 { c.float(35) }; c.int(0); c.call(0x0437222B, 8, 1); c.unless(next); c.get(slot[t.id]!); c.get(me); c.call(0x1F157FD3, 2, 0); c.int(1); c.set(awake[t.id]!); c.mark(next) }
        c.leave()
        return c.script(locals: 100 + max(1, cast.count), key)
    }
    /// The sandbox in the game: no goals, every kind of weapon, and ammunition that never runs out. The rest (cars, god mode, weather and so on) is in Liberty Pro Max's own menu.
    private func roam(_ c: Assembler, _ me: Int, _ index: Int, _ people: [Int], _ arm: Assembler.Label, _ extra: (tick: Assembler.Label, busy: Int)?, _ outfit: [Outfit.Piece]) {
        let now = 4, clip = 5, loop = c.label(), alive = c.label(), begin = c.label(); func wait(_ ms: Int32) { c.int(ms); c.call(0x266716AC, 1, 0) }
        func give(_ w: Int32) { c.get(me); c.int(w); c.int(9999); c.int(0); c.call(0x03E90416, 4, 0) }; func mine() { c.get(index); c.address(me); c.call(0x511454A9, 2, 0) }
        for p in people { c.get(p); c.call(0x43F5151F, 1, 0) }; c.int(0); c.call(0x4FE923DC, 1, 0); c.get(index); c.int(1_000_000); c.call(0x537379A8, 2, 0); func dress() { for p in outfit { c.get(me); c.int(Int32(p.slot)); c.int(Int32(p.drawable)); c.int(Int32(p.texture)); c.call(0x71A52973, 4, 0) } }; c.sub(arm); if extra != nil { dress() }; c.jump(begin)
        c.mark(arm); c.enter(); for w: Int32 in [3, 4, 11, 13, 17, 18, 9, 15] { give(w) }; if extra == nil { dress() }; c.leave()
        c.mark(begin); wait(4000); c.word("STRING"); c.word(extra == nil ? "F4 opens the menu. K swaps your weapon." : "Q: spawn menu. T: physics gun, tool gun. Z: undo."); c.int(9000); c.int(1); c.call(0x0CA539D6, 4, 0)
        c.mark(loop); wait(0); if let extra { c.sub(extra.tick) }; mine(); c.get(me); c.call(0x6A6B4F18, 1, 1); c.unless(alive)
        // Back from the hospital: everything is handed out again.
        let still = c.label(), back = c.label(); c.mark(still); wait(200); c.get(index); c.call(0x08274BA4, 1, 1); c.unless(still); mine(); c.get(me); c.call(0x6A6B4F18, 1, 1); c.unless(back); c.jump(still); c.mark(back); wait(1500); mine(); c.sub(arm); c.jump(loop)
        c.mark(alive); if let extra { c.get(extra.busy); c.not(); c.unless(loop) } // the physics gun and tool gun stay without shots
        c.get(me); c.address(now); c.call(0x5AB8289F, 2, 1); c.unless(loop)
        let hands = c.label(); c.get(now); c.int(3); c.more(); c.unless(hands); c.int(19); c.get(now); c.more(); c.unless(hands); c.get(me); c.get(now); c.int(9999); c.call(0x437D247E, 3, 0)
        c.get(now); c.int(6); c.more(); c.unless(hands); c.get(me); c.get(now); c.address(clip); c.call(0x01794A3C, 3, 0); c.get(clip); c.int(1); c.more(); c.unless(hands); c.get(me); c.get(now); c.get(clip); c.call(0x6E1A0A84, 3, 1); c.unless(hands); c.mark(hands)
        c.int(37); c.call(0x540D127D, 1, 1); c.unless(loop)
        for (a, b): (Int32, Int32) in [(1, 3), (4, 5), (7, 9), (10, 11), (12, 13), (14, 15), (16, 17)] { for (x, y) in [(a, b), (b, a)] { let next = c.label(); c.get(now); c.int(x); c.same(); c.unless(next); give(y); c.get(me); c.int(y); c.int(1); c.call(0x6CF44DD6, 3, 0); c.jump(loop); c.mark(next) } }
        c.jump(loop)
    }
    static func usual(_ g: Goal) -> String { switch g { case .go: "Go to the marked place."; case .kill: "Take out the target."; case .enter: "Get in the car."; case .drive: "Drive the car to the marked place." } }
    /// The game's own letters only, and none of the signs it reads as commands.
    static func plain(_ s: String) -> String { String(String.UnicodeScalarView(s.folding(options: .diacriticInsensitive, locale: nil).unicodeScalars.map { $0 == "’" ? "'" : $0 }.filter { $0.value >= 32 && $0.value < 127 && $0 != "~" }).prefix(180)) }
}

/// Puts together the game's script instructions.
final class Assembler {
    struct Label { fileprivate let n: Int }
    private(set) var code: [UInt8] = []; private var spots: [Int?] = [], uses: [(Int, Int)] = []
    private func four(_ v: UInt32) { for k in 0..<4 { code.append(UInt8(truncatingIfNeeded: v >> UInt32(8 * k))) } }
    func label() -> Label { spots.append(nil); return Label(n: spots.count - 1) }
    func mark(_ l: Label) { spots[l.n] = code.count }
    private func to(_ op: UInt8, _ l: Label) { code.append(op); uses.append((code.count, l.n)); four(0) }
    func jump(_ l: Label) { to(34, l) }; func unless(_ l: Label) { to(35, l) }; func sub(_ l: Label) { to(46, l) }
    func op(_ o: UInt8) { code.append(o) }
    func not() { code.append(6) }; func same() { code.append(8) }; func more() { code.append(10) }
    func int(_ v: Int32) { if v >= -16, v < 160 { code.append(UInt8(v + 96)) } else { code.append(41); four(UInt32(bitPattern: v)) } }
    func float(_ v: Float) { code.append(42); four(v.bitPattern) }
    func word(_ s: String) { let b = Array(s.utf8.prefix(250)) + [0]; code += [67, UInt8(b.count)] + b }
    func address(_ n: Int) { code += [40, UInt8(n & 255), UInt8(n >> 8), 63] }
    func get(_ n: Int) { address(n); code.append(49) }; func set(_ n: Int) { address(n); code.append(50) }
    func call(_ hash: UInt32, _ take: UInt8, _ give: UInt8) { code += [45, take, give]; four(hash) }
    func enter() { code += [47, 0, 2, 0] }; func leave() { code += [48, 0, 0] }
    func script(locals: Int, _ key: GameKey, _ values: [Int: Int32] = [:]) -> Data {
        for (at, l) in uses { let v = UInt32(spots[l]!); for k in 0..<4 { code[at + k] = UInt8(truncatingIfNeeded: v >> UInt32(8 * k)) } }
        var rest = Data(count: locals * 4); for (n, v) in values { for k in 0..<4 { rest[n * 4 + k] = UInt8(truncatingIfNeeded: v >> Int32(8 * k)) } }
        var d = Data(); for v in [UInt32(0x0E726373), UInt32(code.count), UInt32(locals), 0, 0, 0x7E204400] { for k in 0..<4 { d.append(UInt8(truncatingIfNeeded: v >> UInt32(8 * k))) } }; return d + key.encrypt(Data(code)) + key.encrypt(rest)
    }
}
