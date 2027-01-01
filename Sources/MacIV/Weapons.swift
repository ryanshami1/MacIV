import SwiftUI

/// What a gun does, as factors of the game's own numbers.
struct Arming: Codable, Equatable {
    enum Knob: String, Codable, CaseIterable, Identifiable { case damage, range, rate, clip, ammo, reload, accuracy, push
        var id: String { rawValue }
        /// The part of the table it stands in, its names there, and whether the game wants whole numbers.
        var spots: [(tag: String, names: [String])] { switch self { case .damage: [("damage", ["base"])]; case .range: [("data", ["weaponrange", "targetrange"])]; case .rate: [("data", ["timebetweenshots"])]; case .clip: [("data", ["clipsize"])]; case .ammo: [("data", ["ammomax"])]; case .reload: [("reload", ["time", "fasttime", "crouchtime"])]; case .accuracy: [("aiming", ["accuracy"])]; case .push: [("physics", ["force"])] } }
        var whole: Bool { switch self { case .range, .accuracy, .push: false; default: true } }
        var title: String { switch self { case .damage: "damage"; case .range: "range"; case .rate: "shots a second"; case .clip: "magazine"; case .ammo: "most you can carry"; case .reload: "reloading"; case .accuracy: "accuracy"; case .push: "push" } }
        var hint: String { switch self { case .damage: "How much health a hit takes."; case .range: "How far it reaches."; case .rate: "How quickly it fires."; case .clip: "Shots before reloading."; case .ammo: "Ammunition in your pockets."; case .reload: "How long it takes."; case .accuracy: "How close shots land to where you aim."; case .push: "How hard a hit shoves things." } }
        /// More shots a second means less time between them.
        var turned: Bool { self == .rate }
        var range: ClosedRange<Double> { switch self { case .accuracy: 0.2...4; case .range: 0.2...6; case .rate, .reload: 0.1...10; default: 0.1...20 } }
        func words(_ v: Double, _ own: Double) -> String { switch self { case .damage: Int((v * own).rounded()).formatted(); case .range: "\(Int((v * own).rounded())) m"; case .rate: String(format: "%.1f", own > 0 ? 1000 / (own / v) : 0); case .clip, .ammo: max(1, Int((v * own).rounded())).formatted(); case .reload: String(format: "%.1f s", v * own / 1000); default: "\(Int((v * 100).rounded())) %" } }
    }
    var knobs: [String: Double] = [:]
    subscript(_ k: Knob) -> Double { get { knobs[k.rawValue] ?? 1 } set { let v = newValue.isFinite ? min(k.range.upperBound, max(k.range.lowerBound, newValue)) : 1; knobs[k.rawValue] = abs(v - 1) < 0.004 ? nil : v } }
    var isEmpty: Bool { knobs.isEmpty }
    static let presets: [(String, Arming)] = [("deadly", .init(knobs: ["damage": 4, "accuracy": 1.8])), ("fast", .init(knobs: ["rate": 3, "reload": 0.3, "clip": 3])), ("sharpshooter", .init(knobs: ["range": 5, "accuracy": 4, "damage": 1.5])), ("toy", .init(knobs: ["damage": 0.1, "push": 0.1]))]
}

/// One weapon table of the game. Only the numbers that are changed are written again; everything else stays letter for letter.
struct WeaponTable {
    static func place(_ e: Episode) -> String { e.rawValue + "common/data/WeaponInfo.xml" }
    struct Weapon { let type: String, model: String; fileprivate var numbers: [String: String] = [:] }
    let episode: Episode; private var text: String; private(set) var weapons: [Weapon] = []
    init?(_ root: URL, _ e: Episode) { guard let d = try? Data(contentsOf: root.appendingPathComponent(Self.place(e))), let s = String(data: d, encoding: .isoLatin1) else { return nil }; self.init(s, e) }
    init(_ s: String, _ e: Episode) {
        episode = e; text = s; for (t, r) in Self.blocks(s) { var w = Weapon(type: t, model: Self.find("assets", "model", s, r).map { String(s[$0]) } ?? "")
            for k in Arming.Knob.allCases { for p in k.spots { for n in p.names { if let v = Self.find(p.tag, n, s, r) { w.numbers[p.tag + "." + n] = String(s[v]) } } } }; weapons.append(w) }
    }
    /// Where each weapon starts and ends, leaving out what is commented away.
    private static func blocks(_ s: String) -> [(String, Range<String.Index>)] {
        let off = comments(s); var out: [(String, Range<String.Index>)] = [], from = s.startIndex
        while let a = s.range(of: "<weapon type=\"", range: from..<s.endIndex), let q = s[a.upperBound...].firstIndex(of: "\""), let g = s[q...].firstIndex(of: ">") {
            if s[s.index(before: g)] == "/" { from = g; continue } // named, but with nothing in it
            guard let z = s.range(of: "</weapon>", range: g..<s.endIndex) else { break }; if !off.contains(where: { $0.contains(a.lowerBound) }) { out.append((String(s[a.upperBound..<q]), a.lowerBound..<z.upperBound)) }; from = z.upperBound }
        return out
    }
    private static func comments(_ s: String) -> [Range<String.Index>] { var out: [Range<String.Index>] = [], from = s.startIndex; while let a = s.range(of: "<!--", range: from..<s.endIndex) { let z = s.range(of: "-->", range: a.upperBound..<s.endIndex)?.upperBound ?? s.endIndex; out.append(a.lowerBound..<z); from = z }; return out }
    /// The value of one attribute in the first such tag of a weapon.
    private static func find(_ tag: String, _ name: String, _ s: String, _ r: Range<String.Index>) -> Range<String.Index>? {
        let off = comments(String(s[r])).isEmpty ? [] : comments(s); var from = r.lowerBound
        while let a = s.range(of: "<" + tag, range: from..<r.upperBound) { from = a.upperBound; guard from < r.upperBound, s[from].isWhitespace, !off.contains(where: { $0.contains(a.lowerBound) }), let e = s[from..<r.upperBound].firstIndex(of: ">") else { continue }
            var at = from; while let n = s.range(of: name + "=\"", range: at..<e) { if s[s.index(before: n.lowerBound)].isWhitespace, let q = s[n.upperBound..<e].firstIndex(of: "\"") { return n.upperBound..<q }; at = n.upperBound }; return nil }
        return nil
    }
    private func weapon(_ t: String) -> Weapon? { weapons.first { $0.type == t } }
    /// The game's own number, or nil if this weapon has none.
    func number(_ t: String, _ k: Arming.Knob) -> Double? { guard let w = weapon(t), let p = k.spots.first, let v = p.names.compactMap({ w.numbers[p.tag + "." + $0] }).compactMap(Double.init).first, v > 0 else { return nil }; return v }
    mutating func apply(_ a: Arming, to type: String) {
        guard let r = Self.blocks(text).first(where: { $0.0 == type })?.1 else { return }; var new: [(Range<String.Index>, String)] = []
        for k in Arming.Knob.allCases where a[k] != 1 { for p in k.spots { for n in p.names { guard let at = Self.find(p.tag, n, text, r), let v = Double(text[at]), v > 0 else { continue }; let x = k.turned ? v / a[k] : v * a[k]
            new.append((at, k.whole ? String(max(1, Int(x.rounded()))) : String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), x))) } } }
        for (at, v) in new.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) { text.replaceSubrange(at, with: v) }
    }
    var data: Data { text.data(using: .isoLatin1)! }
}

struct Armory {
    static let title = "MacIV weapons", file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/weapons.json")
    struct Gun: Identifiable, Hashable { let type: String, model: String, episode: Episode, title: String; var id: String { episode.rawValue + type }; var from: String { episode == .iv ? "gta iv" : episode.title.lowercased() } }
    let tables: [Episode: WeaponTable], guns: [Gun]
    private static let names = ["w_bat": "baseball bat", "w_cue": "pool cue", "w_knife": "knife", "w_glock": "pistol", "w_eagle": "combat pistol", "w_pumpshot": "pump shotgun", "w_shotgun": "combat shotgun", "w_uzi": "micro smg", "w_mp5": "smg", "w_ak47": "assault rifle", "w_m4": "carbine rifle", "w_psg1": "combat sniper", "w_rifle": "sniper rifle", "w_rpg": "rocket launcher", "w_grenade": "grenade", "w_molotov": "molotov", "w_e1_cuehalf": "broken pool cue", "w_e1_cz75": "automatic 9mm", "w_e1_glauncher": "grenade launcher", "w_e1_pipebomb": "pipe bomb", "w_e1_sawnoff": "sawn-off shotgun", "w_e1_sweeper": "assault shotgun", "w_e2_44amag": "pistol .44", "w_e2_aa12": "automatic shotgun", "w_e2_aa12_exp": "explosive shotgun", "w_e2_dsr1": "advanced sniper", "w_e2_eagle": "combat pistol", "w_e2_glauncher": "grenade launcher", "w_e2_m249": "advanced mg", "w_e2_p90": "assault smg", "w_e2_stickybomb": "sticky bomb", "w_e2_uzi": "golden uzi", "w_e1_grenade": "launched grenade", "w_e2_grenade": "launched grenade"]
    init(_ root: URL) {
        let t = Dictionary(uniqueKeysWithValues: Episode.allCases.compactMap { e in WeaponTable(root, e).map { (e, $0) } }); tables = t
        guns = Episode.allCases.flatMap { e in (t[e]?.weapons ?? []).compactMap { w in guard !["OBJECT", "UNARMED", "CAMERA", "ROCKET"].contains(w.type), !w.model.isEmpty, Arming.Knob.allCases.filter({ t[e]!.number(w.type, $0) != nil }).count > 1 else { return nil }
            return Gun(type: w.type, model: w.model, episode: e, title: names(w.model, w.type)) } }
        func names(_ m: String, _ t: String) -> String { Self.names[m.lowercased()] ?? (t.hasPrefix("EPISODIC") ? m.lowercased().replacingOccurrences(of: "w_e1_", with: "").replacingOccurrences(of: "w_e2_", with: "").replacingOccurrences(of: "_", with: " ") : ["RLAUNCHER": "rocket launcher", "FTHROWER": "flamethrower"][t] ?? t.lowercased().replacingOccurrences(of: "_", with: " ")) }
    }
    static func saved(_ u: URL = file) -> [String: Arming] { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode([String: Arming].self, from: $0) } ?? [:] }
    static func save(_ t: [String: Arming], _ u: URL = file) { try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? JSONEncoder().encode(t).write(to: u, options: .atomic) }
    func files(_ arms: [String: Arming]) -> [String: Data] { var out: [String: Data] = [:]; for (e, t) in tables { var t = t, any = false; for g in guns where g.episode == e { if let a = arms[g.id], !a.isEmpty { t.apply(a, to: g.type); any = true } }; if any { out[WeaponTable.place(e)] = t.data } }; return out }
}

extension AppModel {
    func readArmory() { guard armory == nil, let l = lib else { return }; if arms.isEmpty, !CommandLine.arguments.contains("--unsaved") { arms = Armory.saved() }; let r = l.root; Task { let a = await Task.detached(priority: .userInitiated) { Armory(r) }.value; if lib === l { armory = a } } }
    func arm(_ g: Armory.Gun, _ change: (inout Arming) -> Void) { var a = arms[g.id] ?? Arming(); change(&a); arms[g.id] = a.isEmpty ? nil : a; let all = arms; arming?.cancel(); if CommandLine.arguments.contains("--unsaved") { return }; arming = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { Armory.save(all) } } }
    func tryGuns() { guard let a = armory else { return }; let f = a.files(arms).filter { $0.key == WeaponTable.place(.iv) }; opening("your weapons", .iv) { try await Play.open(armed: f, $0) } }
    func installGuns() {
        guard let a = armory else { return }; let f = a.files(arms), n = arms.count
        port("putting your weapons in the game") { m, l in if f.isEmpty { if let old = m.list().first(where: { $0.title == Armory.title }) { try m.remove(old) }; return "every weapon is as it used to be" }; try m.install(Armory.title, f.map { Write(archive: nil, name: $0.key, data: $0.value) }, l); return n == 1 ? "1 changed weapon is in Liberty Pro Max" : "\(n) changed weapons are in Liberty Pro Max" }
    }
}

struct WeaponsView: View {
    @EnvironmentObject var model: AppModel; @State private var pick: String?; @State private var modded = false
    var body: some View {
        if let a = model.armory { HStack(spacing: 0) {
            ScrollView { LazyVStack(spacing: 0) { ForEach(a.guns) { g in Row(title: g.title, detail: g.from + (model.arms[g.id] != nil ? "  changed" : ""), on: pick == g.id) { pick = g.id } } } }.frame(width: 300).padding(.leading, 28).padding(.bottom, 14)
            if let g = a.guns.first(where: { $0.id == pick }), let t = a.tables[g.episode] { GunPage(gun: g, table: t, modded: modded).id(g.id).arrive(50) } else { Text("pick a weapon").font(.light(26)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }.task(id: model.version) { modded = await Task.detached { PortMods().list().contains { $0.title == Armory.title } }.value }.onAppear { if pick == nil, let i = CommandLine.arguments.firstIndex(of: "--weapon"), i + 1 < CommandLine.arguments.count { pick = CommandLine.arguments[i + 1] } } }
        else { Loading(text: "opening the gun shop").onAppear { model.readArmory() } }
    }
}
struct GunPage: View {
    @EnvironmentObject var model: AppModel; let gun: Armory.Gun, table: WeaponTable, modded: Bool; @StateObject private var stage = ModelStage()
    private var arm: Arming { model.arms[gun.id] ?? Arming() }
    private var none: Bool { model.arms.isEmpty }
    /// Bats and bottles stand upright and need more room than guns, which lie along the picture.
    static func close(_ m: GPUModel) -> Float { m.size.z > max(m.size.x, m.size.y) ? 1.15 : 0.8 }
    private static func spot(_ k: Arming.Knob, _ v: Double) -> Double { let r = k.range; return log(v / r.lowerBound) / log(r.upperBound / r.lowerBound) }
    private static func value(_ k: Arming.Knob, _ s: Double) -> Double { let r = k.range; return r.lowerBound * pow(r.upperBound / r.lowerBound, s) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(gun.title).font(.system(size: 44, weight: .thin)).lineLimit(1); SceneView(source: stage, clear: (0.2, 0.22, 0.25)).frame(minHeight: 150)
            ScrollView { VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) { ForEach(Arming.presets, id: \.0) { n, a in Flat(title: n, color: arm == a ? Metro.accent : Metro.faint) { model.arm(gun) { $0 = a } } }; Flat(title: "back to normal", icon: "arrow.uturn.backward", color: Metro.faint) { model.arm(gun) { $0 = Arming() } }.disabled(arm.isEmpty).opacity(arm.isEmpty ? 0.4 : 1) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 24)], alignment: .leading, spacing: 6) { ForEach(Arming.Knob.allCases.filter { table.number(gun.type, $0) != nil }) { k in let own = table.number(gun.type, k) ?? 1
                    VStack(alignment: .leading, spacing: 0) { HStack { Text(k.title).font(.plain(14)); Spacer(); Text(k.words(arm[k], own)).font(.plain(14)).monospacedDigit().foregroundStyle(arm[k] == 1 ? Metro.dim : .white) }
                        Scrub(value: Self.spot(k, arm[k]), total: 1) { let v = Self.value(k, $0); model.arm(gun) { $0[k] = abs(v - 1) < 0.05 ? 1 : v } }.accessibilityLabel(k.title).accessibilityValue(k.words(arm[k], own)); Text(k.hint).font(.plain(11)).foregroundStyle(Metro.dim) } } }
                HStack(spacing: 8) { if gun.episode == .iv, Play.app != nil { Flat(title: "try it in the game", icon: "gamecontroller", color: Metro.magenta) { model.tryGuns() } }; Flat(title: none && modded ? "take changes out" : "use all changed weapons in Liberty Pro Max", icon: "tray.and.arrow.down", color: Metro.emerald) { model.installGuns() }.disabled(model.busy || (none && !modded)).opacity(none && !modded ? 0.4 : 1) }.padding(.top, 4)
                Text("Everyone in the city who carries this weapon gets the change too. Your game's files stay as they are, and trying it uses separate saves.").font(.plain(11)).foregroundStyle(Metro.dim)
            } }.frame(maxHeight: 340)
        }.foregroundStyle(.white).padding(.horizontal, 34).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading)
            .task { let a = model.assets!, g = gun; let m = await Task.detached { a.model(g.model, g.episode) }.value; if !Task.isCancelled { stage.show(m, close: Self.close(m)) } }
    }
}
