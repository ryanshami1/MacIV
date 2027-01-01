import Foundation
import simd

/// A mission made by the player. It only holds names, places and words, so it can be shared freely; everyone plays it with their own copy of the game.
struct Quest: Codable, Equatable, Identifiable {
    enum Goal: String, Codable, CaseIterable { case go, kill, clear, enter, drive, bring, collect, wreck, survive, lose
        /// What it is about, if anything, and whether it needs a place on the map.
        var about: Thing.Kind? { switch self { case .kill, .bring: .person; case .enter, .drive, .wreck: .car; case .collect: .object; default: nil } }
        var place: Bool { self == .go || self == .drive || self == .bring }
        var name: String { switch self { case .go: "go there"; case .kill: "take out"; case .clear: "take out every enemy"; case .enter: "get in"; case .drive: "drive there"; case .bring: "bring along"; case .collect: "pick up"; case .wreck: "wreck"; case .survive: "stay alive"; case .lose: "lose the police" } }
    }
    /// `limit` is the time there is for it in seconds, `amount` how long to stay alive or how many stars the police give.
    struct Step: Codable, Equatable, Identifiable { var id = UUID(), goal: Goal, text: String, at: [Float]? = nil, who: UUID? = nil, limit: Int? = nil, amount: Int? = nil }
    /// What someone in the mission is like: an enemy attacks when the player gets near.
    struct Part: Codable, Equatable { var enemy = false, weapon = 0
        /// The mission is lost when this person dies.
        var guarded: Bool? = nil }
    static let weapons: [(Int, String)] = [(0, "nothing"), (1, "bat"), (3, "knife"), (7, "pistol"), (10, "shotgun"), (13, "smg"), (14, "ak-47"), (15, "carbine")]
    static let ending = "macivmission"
    var id = UUID(), title = "untitled mission", start: [Float] = [], turn: Float = 0, hour = 12.0, weather = Weather.sunny, weapon = 7, money = 500
    var things: [Thing] = [], parts: [UUID: Part] = [:], steps: [Step] = []
    /// Which game it is played in; nothing means GTA IV itself.
    var episode: String? = nil
    var from: Episode { get { Episode(rawValue: episode ?? "") ?? .iv } set { episode = newValue == .iv ? nil : newValue.rawValue } }

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/Missions")
    var file: URL { Self.folder.appendingPathComponent(id.uuidString + "." + Self.ending) }
    static func read(_ u: URL) -> Quest? { (try? Data(contentsOf: u)).flatMap { $0.count < 4_000_000 ? try? JSONDecoder().decode(Quest.self, from: $0) : nil }.flatMap { $0.whole ? $0 : nil } }
    static func saved(_ folder: URL = Self.folder) -> [Quest] { ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == ending }.compactMap(read).sorted { $0.title.lowercased() < $1.title.lowercased() } }
    /// Guards against damaged files and ones made by others.
    var whole: Bool { func ok(_ p: [Float]) -> Bool { p.count == 3 && p.allSatisfy { $0.isFinite && abs($0) < 10_000 } }; return (start.isEmpty || ok(start)) && turn.isFinite && hour.isFinite && steps.count <= 100 && things.count <= 200 && steps.allSatisfy { ($0.at.map(ok) ?? true) && (0...3600).contains($0.limit ?? 0) && (0...3600).contains($0.amount ?? 0) } && things.allSatisfy { ok([$0.x, $0.y, $0.z]) && $0.turn.isFinite } }

    /// Why it can't be played yet, if so.
    func problem(_ known: (Thing) -> Bool) -> String? {
        if start.isEmpty { return "choose where the player starts" }; if steps.isEmpty { return "add at least one goal" }
        for (i, s) in steps.enumerated() { let t = things.first { $0.id == s.who }
            if let k = s.goal.about { guard let t, t.kind == k else { return "goal \(i + 1): whoever or whatever it was about is gone" }; if !usable(t, known) { return "goal \(i + 1): \(t.model) doesn't exist in \(from == .iv ? "gta iv" : from.title.lowercased())" } }
            if s.goal == .clear, !things.contains(where: { parts[$0.id]?.enemy == true && usable($0, known) }) { return "goal \(i + 1): there are no enemies" }
            if s.goal.place, s.at == nil { return "goal \(i + 1): choose a place" } }
        if Set(cast(known).map(\.model)).count > 14 { return "too many different people, cars and objects: use at most 14 kinds" }; if cast(known).count > 40 { return "too many people, cars and objects: 40 at most" }; return nil
    }
    func usable(_ t: Thing, _ known: (Thing) -> Bool) -> Bool { (t.episode.isEmpty || t.episode == from.rawValue) && t.kind != .effect && !t.isGmod && t.model.lowercased() != "player" && known(t) }
    func cast(_ known: (Thing) -> Bool) -> [Thing] { things.filter { usable($0, known) } }

    // MARK: making the script

    /// For a check in the real game: a script that does what the player would, told the goal's number, the goal, a way to look up who it is about, and how far along it is (1 is halfway, 2 is after the mission).
    typealias Actor = (_ c: Assembler, _ goal: Int, _ step: Step?, _ slot: (UUID) -> Int?, _ part: Int) -> Void
    static var actor: Actor?

    /// Writes the mission in the game's own compiled form.
    func compile(_ key: GameKey, free: Bool = false, gmod: GmodList? = nil, show act: Int = 0, outfit: [Outfit.Piece] = [], drive: UUID? = nil, _ known: (Thing) -> Bool) -> Data {
        let c = Assembler(); if from == .tbogt { c.other = [0x7BBF3625: 0x66385B6C, 0x4FB30DB6: 0] }; let cast = cast(known), slot = Dictionary(uniqueKeysWithValues: cast.enumerated().map { ($1.id, 40 + $0) }), awake = Dictionary(uniqueKeysWithValues: cast.enumerated().map { ($1.id, 100 + $0) }), marks = Dictionary(uniqueKeysWithValues: cast.enumerated().map { ($1.id, 150 + $0) }), total = 200
        // Slots of the script's own: the player, a mark on the map, what went wrong (1 died, 2 someone else did, 3 out of time), when time is up, and sizes.
        let me = 1, index = 0, blip = 2, lost = 3, now = 6, until = 7, team = 8, stars = 9, low = 10, high = 13, calm = 16
        func name(_ m: String) { c.int(Int32(bitPattern: joaat(m.lowercased()))) }; func place(_ p: [Float], _ up: Float = 0) { c.float(p[0]); c.float(p[1]); c.float(p[2] + up) }
        func show(_ t: String, _ ms: Int) { c.word("STRING"); c.word(Self.plain(t)); c.int(Int32(ms)); c.int(1); c.call(0x0CA539D6, 4, 0) }
        func wait(_ ms: Int = 0) { c.int(Int32(ms)); c.call(0x266716AC, 1, 0) }
        let watch = c.label(), failed = c.label(), wrecked = c.label(), rest = c.label()

        c.enter(); for v in [lost, until, calm] + awake.values.sorted() { c.int(0); c.set(v) }; wait(); c.call(0x62E319C6, 0, 1); c.call(0x5996315E, 1, 1); c.set(index); c.get(index); c.address(me); c.call(0x511454A9, 2, 0)
        c.get(index); c.int(0); c.call(0x1A6203EA, 2, 0); c.int(Int32(max(0, min(23, Int(hour))))); c.int(Int32(max(0, min(59, Int(hour * 60) % 60)))); c.call(0x52100540, 2, 0); c.int(Int32(weather.rawValue)); c.call(0x63737D31, 1, 0)
        place(start); c.call(0x12ED0BC9, 3, 0); c.get(me); place(start); c.call(0x689D0F5F, 4, 0); c.get(me); c.float(turn * 180 / .pi); c.call(0x46B5523B, 2, 0); place(start); c.call(0x39F62BFB, 3, 0)
        if weapon > 0, !free { c.get(me); c.int(Int32(weapon)); c.int(weapon > 3 ? 500 : 1); c.int(0); c.call(0x03E90416, 4, 0) }
        let models = Set(cast.map { $0.model.lowercased() }).sorted(); for m in models { name(m); c.call(0x502B5185, 1, 0) }
        for m in models { let again = c.label(), have = c.label(); c.mark(again); name(m); c.call(0x4E61480A, 1, 1); c.not(); c.unless(have); wait(); c.jump(again); c.mark(have) }
        // The ground takes a moment to load: the player is held in place meanwhile, or they would fall through the city.
        for _ in 0..<40 { wait(50); c.get(me); place(start); c.call(0x689D0F5F, 4, 0) }
        for t in cast { let v = slot[t.id]!, deg = t.turn * 180 / .pi
            if t.kind == .object { name(t.model); c.address(low); c.address(high); c.call(0x191B7021, 3, 0); name(t.model); c.float(t.x); c.float(t.y); c.float(t.z + 0.03); c.get(low + 2); c.op(15); c.address(v); c.int(1); c.call(0x4DE152A0, 6, 0); c.get(v); c.int(1); c.call(0x2C591CCD, 2, 0); c.get(v); c.float(deg); c.call(0x4F5D027C, 2, 0) }
            else if t.kind == .car { name(t.model); place([t.x, t.y, t.z], 0.4); c.address(v); c.int(1); c.call(0x2F1D6843, 6, 0); c.get(v); c.float(deg); c.call(0x75E40528, 2, 0) }
            else { c.int(25); name(t.model); place([t.x, t.y, t.z]); c.address(v); c.int(1); c.call(0x4A673763, 7, 0); c.get(v); c.float(deg); c.call(0x46B5523B, 2, 0); c.get(v); c.call(0x4FB30DB6, 1, 0)
                if let w = parts[t.id]?.weapon, w > 0 { c.get(v); c.int(Int32(w)); c.int(w > 3 ? 30000 : 1); c.int(0); c.call(0x03E90416, 4, 0) } } }
        for m in models { name(m); c.call(0x00FA0E33, 1, 0) }
        c.int(0); c.call(0x4E68316C, 1, 0); c.call(0x1D8C324A, 0, 0) // takes the game's loading text away
        if !free { for p in outfit { c.get(me); c.int(Int32(p.slot)); c.int(Int32(p.drawable)); c.int(Int32(p.texture)); c.call(0x71A52973, 4, 0) } }
        c.int(1000); c.call(0x04D72200, 1, 0); c.get(index); c.int(1); c.call(0x1A6203EA, 2, 0); show(title, 4000); if free { if let v = drive.flatMap({ slot[$0] }) { c.get(me); c.get(v); c.call(0x73D3504A, 2, 0); if act == 9 { wait(9000); c.get(me); c.call(0x1114089D, 1, 0) } }; let arm = c.label(), extra = gmod.map { GmodMode(c, me: me, index: index, arm: arm, list: $0, show: act) }; roam(c, me, index, cast.filter { $0.kind == .person }.map { slot[$0.id]! }, arm, extra.map { ($0.tick, $0.busy) }, outfit); return extra?.k.data(key) ?? c.script(locals: total, key) }; wait(3500)

        for (n, s) in steps.enumerated() {
            func act(_ part: Int) { Self.actor?(c, n + 1, s, { slot[$0] }, part) }
            let v = s.who.flatMap { slot[$0] }, loop = c.label(), done = c.label()
            func route(_ on: Bool) { c.get(blip); c.int(on ? 1 : 0); c.call(0x7B8D68E7, 2, 0) }; func off() { c.get(blip); c.call(0x7BBF3625, 1, 0) }
            func tick() { c.sub(watch); c.get(lost); c.not(); c.unless(failed) }; func near(_ r: Float) { c.get(me); place(s.at!); for _ in 0..<3 { c.float(r) }; c.int(1); c.call(0x0437222B, 8, 1) }
            /// The car this goal needs is wrecked.
            func whole(_ v: Int) { c.get(v); c.call(0x2AAB340A, 1, 1); c.not(); c.unless(wrecked) }
            func mark(_ p: [Float]) { place(p); c.address(blip); c.call(0x3E7D3074, 4, 0); route(true) }
            /// Someone is still alive: goes on to `l` when they aren't.
            func gone(_ v: Int, _ l: Assembler.Label) { c.get(v); c.call(0x6A6B4F18, 1, 1); c.unless(l) }
            func clock(_ seconds: Int) { c.address(now); c.call(0x022B2DA9, 1, 0); c.get(now); c.int(Int32(seconds * 1000)); c.op(1); c.set(until) }
            show(s.text.isEmpty ? Self.usual(s.goal) : s.text, 7000); if s.goal != .survive, let l = s.limit, l > 0 { clock(l) }; act(0)
            switch s.goal {
            case .go: guard s.at != nil else { continue }; place(s.at!); c.address(blip); c.call(0x3E7D3074, 4, 0); route(true); c.mark(loop); tick(); near(2.5); c.unless(loop); off()
            case .kill: guard let v else { continue }; c.get(v); c.address(blip); c.call(0x19A64C5D, 2, 0); c.mark(loop); tick(); c.get(v); c.call(0x6A6B4F18, 1, 1); c.unless(loop); off()
            case .enter: guard let v else { continue }; c.get(v); c.address(blip); c.call(0x6D21564D, 2, 0); c.mark(loop); tick(); whole(v); c.get(me); c.get(v); c.call(0x7D037B40, 2, 1); c.unless(loop); off()
            case .drive: guard let v, s.at != nil else { continue }; place(s.at!); c.address(blip); c.call(0x3E7D3074, 4, 0); route(true); c.mark(loop); tick(); whole(v); near(5); c.unless(loop); c.get(me); c.get(v); c.call(0x7D037B40, 2, 1); c.unless(loop); off()
            case .wreck: guard let v else { continue }; c.get(v); c.address(blip); c.call(0x6D21564D, 2, 0); c.mark(loop); tick(); c.get(v); c.call(0x2AAB340A, 1, 1); c.unless(loop); off()
            case .collect: guard let v, let t = cast.first(where: { $0.id == s.who }) else { continue }; mark([t.x, t.y, t.z]); c.mark(loop); tick(); c.get(me); place([t.x, t.y, t.z]); for r: Float in [1.8, 1.8, 2.5] { c.float(r) }; c.int(0); c.call(0x0437222B, 8, 1); c.unless(loop); off(); c.get(v); c.int(1); c.call(0x05C87C26, 2, 0); c.address(v); c.call(0x62FE6290, 1, 0)
            case .clear:
                // Every enemy gets a mark on the map, which goes when they do.
                let all = cast.filter { $0.kind == .person && parts[$0.id]?.enemy == true }.map { (slot[$0.id]!, marks[$0.id]!) }; guard !all.isEmpty else { continue }
                for (p, m) in all { let next = c.label(); c.int(0); c.set(m); c.get(p); c.call(0x6A6B4F18, 1, 1); c.not(); c.unless(next); c.get(p); c.address(m); c.call(0x19A64C5D, 2, 0); c.mark(next) }
                c.mark(loop); tick(); for (p, m) in all { let next = c.label(); c.get(m); c.unless(next); gone(p, next); c.get(m); c.call(0x7BBF3625, 1, 0); c.int(0); c.set(m); c.mark(next) }; for (p, _) in all { gone(p, loop) }
            case .survive: clock(max(1, s.amount ?? 60)); c.int(1); c.set(calm); c.mark(loop); tick(); c.address(now); c.call(0x022B2DA9, 1, 0); c.get(now); c.get(until); c.more(); c.unless(loop)
            case .lose: c.int(6); c.call(0x5D622498, 1, 0); c.get(index); c.int(Int32(max(1, min(6, s.amount ?? 2)))); c.call(0x60C80EC9, 2, 0); c.get(index); c.call(0x705A6ED9, 1, 0); for _ in 0..<20 { tick(); wait(100) }; act(1)
                c.mark(loop); tick(); c.get(index); c.address(stars); c.call(0x12AA6D71, 2, 0); c.get(stars); c.not(); c.unless(loop)
            case .bring: guard let v, s.at != nil else { continue }
                // First to the person, who then comes along as people do in the game's own missions; then both to the place.
                c.get(v); c.address(blip); c.call(0x19A64C5D, 2, 0); let met = c.label(), together = c.label(); c.mark(met); tick(); c.get(v); c.call(0x6A6B4F18, 1, 1); c.not(); c.unless(failed); c.get(me); c.get(v); c.float(5); c.float(5); c.int(0); c.call(0x18EA4926, 5, 1); c.unless(met); off()
                c.get(index); c.address(team); c.call(0x41AB3C30, 2, 0); c.get(team); c.get(v); c.call(0x5E0F611E, 2, 0); mark(s.at!); act(1); c.jump(loop)
                c.mark(together); off(); c.jump(done)
                c.mark(loop); tick(); c.get(v); c.call(0x6A6B4F18, 1, 1); let well = c.label(); c.unless(well); c.int(2); c.set(lost); c.jump(failed); c.mark(well); near(6); c.unless(loop); c.get(me); c.get(v); c.float(9); c.float(9); c.int(0); c.call(0x18EA4926, 5, 1); c.unless(loop)
                c.get(v); c.call(0x649316B7, 1, 0); c.jump(together)
            }
            c.mark(done); c.int(0); c.set(until); c.int(0); c.set(calm)
        }
        c.int(1); c.call(0x4BAF0213, 1, 0); if money > 0 { c.get(index); c.int(Int32(min(1_000_000, money))); c.call(0x537379A8, 2, 0) }; show("mission passed", 8000); Self.actor?(c, 20, nil, { slot[$0] }, 2); c.jump(rest)
        c.mark(wrecked); show("mission failed: the car was wrecked", 8000); Self.actor?(c, 21, nil, { slot[$0] }, 2); c.jump(rest); c.mark(failed); Self.actor?(c, 22, nil, { slot[$0] }, 2); let died = c.label(), late = c.label(); c.get(lost); c.int(3); c.same(); c.not(); c.unless(late); c.get(lost); c.int(1); c.same(); c.unless(died); show("mission failed: you died", 8000); c.jump(rest); c.mark(late); show("mission failed: time is up", 8000); c.jump(rest); c.mark(died); show("mission failed: someone who had to live is dead", 8000)
        // The game goes on: the player is free in the city afterwards.
        c.mark(rest); wait(100); c.jump(rest)

        // Called every moment: wakes enemies up when the player comes near, and notices when the player dies.
        c.mark(watch); c.enter(); wait(); c.get(me); c.call(0x6A6B4F18, 1, 1); let alive = c.label(); c.unless(alive); c.int(1); c.set(lost); c.mark(alive)
        for t in cast where t.kind == .person && parts[t.id]?.enemy == true { let next = c.label(); c.get(awake[t.id]!); c.not(); c.unless(next); c.get(slot[t.id]!); c.call(0x6A6B4F18, 1, 1); c.not(); c.unless(next)
            c.get(me); place([t.x, t.y, t.z]); for _ in 0..<3 { c.float(35) }; c.int(0); c.call(0x0437222B, 8, 1); c.unless(next); c.get(slot[t.id]!); c.get(me); c.call(0x1F157FD3, 2, 0); c.int(1); c.set(awake[t.id]!); c.mark(next) }
        for t in cast where t.kind == .person && parts[t.id]?.guarded == true { let next = c.label(); c.get(slot[t.id]!); c.call(0x6A6B4F18, 1, 1); c.unless(next); c.int(2); c.set(lost); c.mark(next) }
        // The time left, in the corner; nothing is lost when it was a matter of staying alive.
        let still = c.label(), over = c.label(); c.get(until); c.int(0); c.more(); c.unless(over); c.address(now); c.call(0x022B2DA9, 1, 0); c.get(until); c.get(now); c.more(); c.unless(still)
        c.int(0); c.call(0x75363BB5, 1, 0); c.float(0.35); c.float(0.6); c.call(0x02C069E5, 2, 0); for v: Int32 in [255, 255, 255, 255] { c.int(v) }; c.call(0x19C967B5, 4, 0); c.float(0.9); c.float(0.12); c.word("NUMBER"); c.get(until); c.get(now); c.op(2); c.int(1000); c.op(4); c.int(1); c.op(1); c.call(0x5A495ABE, 4, 0); c.jump(over)
        c.mark(still); c.get(calm); c.not(); c.unless(over); c.int(3); c.set(lost); c.mark(over); c.leave()
        return c.script(locals: total, key)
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
    static func usual(_ g: Goal) -> String { switch g { case .go: "Go to the marked place."; case .kill: "Take out the target."; case .enter: "Get in the car."; case .drive: "Drive the car to the marked place."; case .clear: "Take out everyone."; case .bring: "Pick them up and bring them to the marked place."; case .collect: "Pick it up."; case .wreck: "Wreck the car."; case .survive: "Stay alive."; case .lose: "Lose the police." } }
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
    /// The Ballad of Gay Tony knows a few commands by another number, or not at all (0): then what they were given is dropped.
    var other: [UInt32: UInt32] = [:]
    func call(_ hash: UInt32, _ take: UInt8, _ give: UInt8) { let hash = other[hash] ?? hash; if hash == 0 { for _ in 0..<take { code.append(44) }; return }; code += [45, take, give]; four(hash) }
    func enter() { code += [47, 0, 2, 0] }; func leave() { code += [48, 0, 0] }
    func script(locals: Int, _ key: GameKey, _ values: [Int: Int32] = [:]) -> Data {
        for (at, l) in uses { let v = UInt32(spots[l]!); for k in 0..<4 { code[at + k] = UInt8(truncatingIfNeeded: v >> UInt32(8 * k)) } }
        var rest = Data(count: locals * 4); for (n, v) in values { for k in 0..<4 { rest[n * 4 + k] = UInt8(truncatingIfNeeded: v >> Int32(8 * k)) } }
        var d = Data(); for v in [UInt32(0x0E726373), UInt32(code.count), UInt32(locals), 0, 0, 0x7E204400] { for k in 0..<4 { d.append(UInt8(truncatingIfNeeded: v >> UInt32(8 * k))) } }; return d + key.encrypt(Data(code)) + key.encrypt(rest)
    }
}
