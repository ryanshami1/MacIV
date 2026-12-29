import AVFoundation
import SwiftUI

/// Someone in the police database. The game's main script fills it with these numbers; names, crimes and addresses are words from the player's own game.
struct Suspect: Identifiable {
    let id: Int, first: String, last: String, address: String, crime: String, photo: String
    /// 0 is Broker, Dukes and Bohan, 1 Algonquin and 2 Alderney; the people from the story have none.
    var district: Int? { id <= 30 ? (id - 1) / 10 : nil }
    static let all: [Suspect] = {
        let w: [(String, String, String, String)] = [("MAXWELL", "CAUGHLIN", "GRV", "m_y_gafr_hi_02"), ("PRESTON", "PECINOVSKY", "CCF", "m_y_galb_lo_01"), ("ANTONIO", "RIVETTE", "RACK", "m_m_fatmob_01"), ("FERNANDO", "TISDEL", "DWI", "m_y_glat_hi_02_b"), ("BERT", "REKER", "DRG", "m_y_gbik_hi_02"), ("SCOTT", "GUZOWSKI", "GRV", "m_y_drug_01"), ("FREDDY", "PAPARO", "GTA", "m_m_gjam_hi_01"), ("RODRIGO", "STAVNES", "RACK", "m_y_bronx_01"), ("TYLER", "PICKREL", "DWI", "m_y_gafr_lo_02"), ("ALONSO", "GORALSKI", "PROS", "m_y_grus_lo_01"),
            ("SHON", "KIKUCHI", "GRV", "m_y_gtri_lo_02"), ("LINO", "FRIDDELL", "HR", "m_y_gru2_lo_01"), ("DARREN", "COVEY", "AD", "m_y_streetpunk_04"), ("LEO", "BRODELL", "DRG", "m_o_gjam_lo_01"), ("JIMMY", "KAND", "GRV", "m_y_dealer"), ("CHRISTOV", "MAHONVIC", "GTA", "m_y_grus_lo_01_b"), ("SIMON", "NASHLY", "RACK", "m_y_gbik_lo_02"), ("BARRY", "LAMORA", "DWI", "m_y_bronx_b"), ("JUAN", "HAIMO", "PROS", "m_y_runner"), ("TOMMY", "FRANCOVIC", "RACK", "m_o_grus_hi_01"),
            ("MARTY", "BOLDENOW", "GRV", "m_y_dealer_b"), ("KEENAN", "BURDETT", "ARMRO", "m_y_chopshop_02"), ("PHIL", "BACERRA", "HR", "bacerra"), ("DANNY", "HATMAKER", "AD", "danny"), ("MERVIN", "ESKUCHEN", "DRG", "m_y_downtown_03"), ("NOEL", "KATSUDA", "GRV", "katsuda"), ("FREDERICK", "HARRISON", "GTA", "wilbert"), ("RODNEY", "MCENIRY", "RACK", "m_y_giri_lo_01_b"), ("GLENN", "LUSHBAUGH", "DWI", "m_m_gjam_hi_01_b"), ("SERGI", "SZERBIN", "PROS", "m_y_streetpunk_02"),
            ("ADAM", "DIMAYEV", "TER", "adam"), ("LYLE", "RIVAS", "DRG", "lylerivas"), ("BUCKY", "SLIGO", "HR", "bucky_sligo_01"), ("MIKHAIL", "FAUSTIN", "EXT", "faustin"), ("DIMITRI", "RASCALOV", "ML", "dmitri"), ("JACOB", "HUGHES", "IFD", "little_jacob"), ("TEAFORE", "DAVIES", "AM", "real_badman"), ("MANNY", "ESCUELLA", "DPO", "manny"), ("ELIZABETA", "TORRES", "DPO", "elizabeta"), ("BRUCIE", "KIBBUTZ", "STDI", "brucie"), ("RAY", "BOCCINO", "RACK", "ray_boccino"), ("JIMMY", "PEGORINO", "RACK", "jimmy_pegorino"), ("PHIL", "BELL", "RACK", "phil_bell"), ("VLAD", "GLEBOV", "RSG", "vlad"), ("TREY", "STEWART", "PTD", "playboy_x"), ("DWAYNE", "FORGE", "COKE", "dwayne_forge"), ("PACKIE", "MCREARY", "ARMRO", "packie_mcreary"), ("GERRY", "MCREARY", "RACK", "gerry_mcreary"), ("ED", "LOW", "IEX", "eddie_low"), ("CLARENCE", "LITTLE", "PTD", "clarence"), ("MARNIE", "ALLEN", "PROST", "marnie"), ("IVAN", "Bytchkov", "GRA", "ivan"), ("GRACIE", "ANCELOTTI", "DWI", "gracie"), ("TOM", "RIVAS", "SOL", "french_tom")]
        return w.enumerated().map { i, p in Suspect(id: i + 1, first: "PD_" + p.0, last: "PD_" + p.1, address: i < 30 ? "PDB_ADDR_\(i)" : i == 30 ? "PD_H_BK_CCS" : i == 31 ? "PD_BK_HM_9" : i == 32 ? "PD_H_BK_BUG" : "PD_H_BK_UN", crime: "PD_CRM_" + p.2, photo: p.3) }
    }()
}

/// The pictures and words of the police computer, from the player's own game.
struct PoliceArt: @unchecked Sendable {
    var parts: [String: CGImage] = [:], photos: [Int: CGImage] = [:], words: [String: String] = [:], beeps: [PoliceBeeps.Kind: Data] = [:]
    static let labels = ["PC_MM_TT0", "PC_MM_OP1", "PC_MM_OP2", "PC_MM_OP3", "PC_MM_OP4", "PC_SSL_TT0", "PC_SSL_OP1", "PC_SSL_OP2", "PC_MRS_TT0", "PC_MW_TT0", "PC_MW_TT1", "PC_CSW_TT0", "PC_CSW_TT1", "PC_CSW_TT3", "PC_UB_DEAD", "PC_JAIL", "PC_MISSING", "PC_NRSRCH", "PC_SR_FAIL", "PC_PHOTOFAIL", "PC_REQFAIL", "KYB_DEL", "KYB_ENTER", "KEY_SPACE", "KEY_EN"]
    static func read(_ lib: GameLibrary) -> PoliceArt {
        var a = PoliceArt(); func pictures(_ f: String) -> [String: TextureData] { guard let d = try? Data(contentsOf: lib.root.appendingPathComponent("pc/textures/\(f).wtd")), let r = Resource(d) else { return [:] }; return Dictionary(Models.textures(r).values.map { ((($0.name as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased(), $0) }, uniquingKeysWith: { x, _ in x }) }
        for (n, t) in pictures("policecomputer") { a.parts[n] = t.image(near: 1024) }
        let p = ["pdbmostwantedeast", "pdbmostwantedmh", "pdbmostwantednj", "pdbstory"].map(pictures)
        for s in Suspect.all { a.photos[s.id] = p[s.district ?? 3][s.photo]?.image(near: 512); for l in [s.first, s.last, s.address, s.crime] { a.words[l] = lib.words(l) } }
        if let s = PoliceBeeps.loop(lib), !s.left.isEmpty { for k in PoliceBeeps.Kind.allCases { a.beeps[k] = PoliceBeeps.make(k, s).wav } }
        for l in labels { a.words[l] = lib.words(l) }; return a
    }
    func say(_ l: String) -> String { words[l] ?? "" }
    func name(_ s: Suspect) -> String { say(s.first) + " " + say(s.last) }
}

/// The beeps of the police computer. The game has one looping beep and plays it for a moment, higher for a hit and lower for a miss.
@MainActor final class PoliceBeeps {
    enum Kind: CaseIterable { case start, move, forwards, back, key, found, missed }
    private var players: [Kind: AVAudioPlayer] = [:]
    init(_ s: [Kind: Data]) { for (k, d) in s { players[k] = try? AVAudioPlayer(data: d); players[k]?.prepareToPlay() } }
    func play(_ k: Kind) { guard !CommandLine.arguments.contains("--mute"), let p = players[k] else { return }; p.currentTime = 0; p.play() }
    /// Seconds and how many half tones up for each beep, and the pauses as nil, all from the game's own sound list.
    nonisolated static func pattern(_ k: Kind) -> [(Double, Double?)] { switch k { case .start: [(0.2, 0), (0.1, 6)]; case .found: [(0.05, 0), (0.2, nil), (0.15, 6)]; case .missed: [(0.05, 0), (0.2, nil), (0.15, -6)]; default: [(0.05, 0)] } }
    nonisolated static func loop(_ lib: GameLibrary) -> Sound? {
        for (_, e) in lib.table("pc/audio/sfx/resident.rpf").merging(lib.table("pc/audio/sfx/general.rpf"), uniquingKeysWith: { a, _ in a }) { if let b = SoundBank(head: e), let q = b.entries.first(where: { $0.hash == joaat("POLICE_COMPUTER_BEEP_LOOP") }) { return b.decode(q, from: e) } }; return nil
    }
    nonisolated static func make(_ k: Kind, _ s: Sound) -> Sound {
        var out: [Float] = []; for (t, up) in pattern(k) { let n = Int(t * s.rate); guard let up else { out += [Float](repeating: 0, count: n); continue }; let step = pow(2, up / 12), m = Double(s.left.count)
            for i in 0..<n { let x = (Double(i) * step).truncatingRemainder(dividingBy: m), a = Int(x), f = Float(x - Double(a)), edge = min(1, Float(min(i, n - 1 - i)) / 60); out.append((s.left[a] * (1 - f) + s.left[(a + 1) % s.left.count] * f) * 0.25 * edge) } }
        return Sound(rate: s.rate, left: out, right: out)
    }
}

/// The computer in the game's police cars, with its own pictures, words, colours and places on the screen.
struct PoliceComputer: View {
    enum Page: Equatable { case menu, method, typing, busy, found, list, person(Int), note(String) }
    let save: Live.Save?, art: PoliceArt
    @State private var page: Page
    @State private var pick = 0
    @State private var before: [(Page, Int)] = []
    @State private var typed = ""
    @State private var hits: [Suspect] = []
    @State private var district: Int
    @State private var beeps: PoliceBeeps?
    init(save: Live.Save?, art: PoliceArt, x: Double, y: Double, page: Page = .menu) { var save = save; if let i = CommandLine.arguments.firstIndex(of: "--done"), i + 1 < CommandLine.arguments.count { save?.wanted = CommandLine.arguments[i + 1].split(separator: ",").compactMap { Int($0) } }; self.save = save; self.art = art; _page = State(initialValue: page); _district = State(initialValue: x < -750 ? 2 : x < 620 && !(y > 1250 && x > 150) ? 1 : 0) }
    private static let yellow = Color(red: 243 / 255, green: 193 / 255, blue: 34 / 255), blue = Color(red: 0, green: 165 / 255, blue: 231 / 255), navy = Color(red: 0, green: 2 / 255, blue: 46 / 255)
    private struct Key { let label: String, letter: String, x: Double, y: Double, wide: Double, part: String }
    private static let keys: [Key] = {
        var k: [Key] = []; for (r, (l, x)) in [("QWERTYUIOP", 0.229), ("ASDFGHJKL", 0.25), ("ZXCVBNM", 0.289)].enumerated() { for (i, c) in l.enumerated() { k.append(.init(label: String(c), letter: String(c), x: x + 0.06 * Double(i), y: 0.392 + 0.1 * Double(r), wide: 0.046, part: "keybut")) } }
        return k + [.init(label: "KYB_DEL", letter: "<", x: 0.747, y: 0.592, wide: 0.1, part: "enterbut0"), .init(label: "KEY_SPACE", letter: " ", x: 0.359, y: 0.692, wide: 0.255, part: "spacebar0"), .init(label: "KYB_ENTER", letter: "\n", x: 0.6, y: 0.692, wide: 0.15, part: "enterbut0")]
    }()
    private var listed: [Suspect] { Suspect.all.filter { $0.district == district } }
    private func dead(_ i: Int) -> Bool { save?.wanted?.contains(i) == true }
    private var rows: Int { switch page { case .menu: 4; case .method: 2; case .found: hits.count; case .list: 10; case .typing: Self.keys.count; default: 0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Canvas { g, size in draw(g, size) }.aspectRatio(0.736 * 16 / (0.728 * 9), contentMode: .fit).frame(maxWidth: 900)
                .overlay { GeometryReader { b in Color.clear.contentShape(Rectangle()).gesture(SpatialTapGesture().onEnded { tap($0.location, b.size) }) } }.accessibilityElement().accessibilityLabel(spoken)
            HStack(spacing: 12) {
                Round(icon: "chevron.left", size: 48, help: "back") { back() }.disabled(before.isEmpty).opacity(before.isEmpty ? 0.35 : 1)
                Spacer(minLength: 0)
                if rows > 0 { if page == .typing { Round(icon: "chevron.backward.2", size: 48, help: "previous key") { move(-1) }; Round(icon: "chevron.forward.2", size: 48, help: "next key") { move(1) } } else { Round(icon: "chevron.up", size: 48, help: "up") { move(-1) }; Round(icon: "chevron.down", size: 48, help: "down") { move(1) } }; Round(icon: "checkmark", size: 48, on: true, help: "select") { choose() } }
            }.frame(maxWidth: 900)
            if page == .list { Pivot(items: [(0, "broker, dukes, bohan"), (1, "algonquin"), (2, "alderney")], pick: Binding { district } set: { district = $0; pick = 0 }, size: 18) }
            if let w = save?.wanted { VStack(alignment: .leading, spacing: 6) {
                Text("\(w.count) of 30 most wanted done").font(.light(22)); GeometryReader { b in ZStack(alignment: .leading) { Rectangle().fill(Metro.faint); Rectangle().fill(Metro.cobalt).frame(width: b.size.width * Double(w.count) / 30) } }.frame(height: 10)
                Text("Those you have dealt with are red in the list. This comes from your newest save.").font(.plain(13)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: 560, alignment: .leading) } else { Text("Without a saved game that MacIV can read, nobody is marked as done.").font(.plain(13)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true) }
        }
        .onAppear { if beeps == nil { beeps = PoliceBeeps(art.beeps); beeps?.play(.start) } }
        .task(id: page) { if page == .busy { try? await Task.sleep(for: .seconds(1.2)); guard page == .busy else { return }; beeps?.play(hits.isEmpty ? .missed : .found); pick = 0; page = hits.isEmpty ? .note("PC_SR_FAIL") : .found } else if case .note = page { try? await Task.sleep(for: .seconds(3)); if case .note = page { back(quiet: true) } } }
    }
    private var spoken: String {
        switch page {
        case .menu: return "Police computer. " + art.say("PC_MM_OP\(pick + 1)"); case .method: return art.say("PC_SSL_OP\(pick + 1)"); case .typing: return "Typed: \(typed). Key: " + (Self.keys[pick].label.count == 1 ? Self.keys[pick].label : art.say(Self.keys[pick].label)); case .busy: return art.say("PC_NRSRCH")
        case .found: return hits.indices.contains(pick) ? art.name(hits[pick]) : ""; case .list: let s = listed[pick]; return art.name(s) + ", " + art.say(s.crime) + (dead(s.id) ? ", done" : ""); case .person(let i): let s = Suspect.all[i - 1]; return [art.name(s), art.say(s.address), art.say(s.crime), dead(i) ? art.say("PC_UB_DEAD") : ""].joined(separator: ", "); case .note(let n): return art.say(n)
        }
    }

    // MARK: using it
    private func go(_ p: Page) { if case .note = p { beeps?.play(.missed) } else { beeps?.play(.forwards) }; before.append((page, pick)); page = p; pick = 0 }
    private func back(quiet: Bool = false) { guard let (p, k) = before.popLast() else { return }; if !quiet { beeps?.play(.back) }; page = p; pick = k }
    private func move(_ d: Int) { if rows > 0 { let n = min(rows - 1, max(0, pick + d)); if n != pick { pick = n; beeps?.play(.move) } } }
    private func choose() {
        switch page {
        case .menu: switch pick { case 1: go(.method); case 2: go(.list); default: go(.note("PC_REQFAIL")) }
        case .method: if pick == 0 { typed = ""; go(.typing) } else { go(.note("PC_PHOTOFAIL")) }
        case .typing: press(Self.keys[pick])
        case .found: if hits.indices.contains(pick) { go(.person(hits[pick].id)) }
        case .list: go(.person(listed[pick].id))
        default: break
        }
    }
    private func press(_ k: Key) {
        beeps?.play(.key)
        switch k.letter { case "<": typed = String(typed.dropLast()); case "\n": let w = typed.lowercased().split(separator: " "); guard !w.isEmpty else { return }; hits = Array(Suspect.all.filter { s in w.allSatisfy { p in art.say(s.first).lowercased().hasPrefix(p) || art.say(s.last).lowercased().hasPrefix(p) } }.prefix(5)); page = .busy; before.append((.typing, pick)); default: if typed.count < 18, k.letter != " " || !typed.isEmpty { typed += k.letter } }
    }
    private func tap(_ p: CGPoint, _ size: CGSize) {
        let x = p.x / size.width * 0.736 + 0.132, y = p.y / size.height * 0.728 + 0.111
        switch page {
        case .menu, .method, .found: let r = Int(((y - (page == .found ? 0.35 : 0.385)) / (page == .found ? 0.06 : 0.08)).rounded(.down)); if (0..<rows).contains(r) { pick = r; choose() }
        case .list: let r = Int(((y - 0.3027) / 0.0447).rounded(.down)); if (0..<10).contains(r) { pick = r; choose() }
        case .typing: if let i = Self.keys.firstIndex(where: { abs($0.x - x) < $0.wide / 2 + 0.008 && abs($0.y - y) < 0.05 }) { pick = i; press(Self.keys[i]) }
        case .note: back()
        default: break
        }
    }

    // MARK: drawing it, with the places the game's own script uses
    private func draw(_ g: GraphicsContext, _ size: CGSize) {
        let h = size.height / 0.728, w = size.width / 0.736; func at(_ x: Double, _ y: Double) -> CGPoint { .init(x: (x - 0.132) * w, y: (y - 0.111) * h) }
        func box(_ x: Double, _ y: Double, _ bw: Double, _ bh: Double) -> CGRect { let c = at(x, y); return .init(x: c.x - bw * w / 2, y: c.y - bh * h / 2, width: bw * w, height: bh * h) }
        func rect(_ x: Double, _ y: Double, _ bw: Double, _ bh: Double, _ c: Color) { g.fill(Path(box(x, y, bw, bh)), with: .color(c)) }
        func part(_ n: String, _ x: Double, _ y: Double, _ bw: Double, _ bh: Double) { if let i = art.parts[n] { g.draw(Image(decorative: i, scale: 1), in: box(x, y, bw, bh)) } }
        func text(_ t: String, _ x: Double, _ y: Double, _ s: Double, _ c: Color, _ a: UnitPoint = .topLeading, width: Double = 0.68) { var z = s * 0.052 * h; var r = g.resolve(Text(t).font(.custom("Helvetica-Bold", fixedSize: z)).foregroundStyle(c)); let m = r.measure(in: .init(width: 9999, height: 999)).width; if m > width * w { z *= width * w / m; r = g.resolve(Text(t).font(.custom("Helvetica-Bold", fixedSize: z)).foregroundStyle(c)) }; g.draw(r, at: at(x, y), anchor: a) }
        rect(0.5, 0.475, 0.736, 0.728, Self.navy); part("mainmenu", 0.5, 0.475, 0.736, 0.728); part("lcpdtitle", 0.643, 0.161, 0.42, 0.0777); part("badge", 0.195, 0.181, 0.0952, 0.1372)
        func option(_ l: String, _ i: Int, _ y: Double) { text(art.say(l), 0.185, y, 0.8, pick == i ? .white : Self.blue); if pick == i { part("starselect", 0.165, y + 0.024, 0.026, 0.039) } }
        switch page {
        case .menu: text(art.say("PC_MM_TT0"), 0.185, 0.265, 1, Self.yellow); for i in 0..<4 { option("PC_MM_OP\(i + 1)", i, 0.4 + 0.08 * Double(i)) }
        case .method: text(art.say("PC_SSL_TT0"), 0.185, 0.265, 1, Self.yellow); for i in 0..<2 { option("PC_SSL_OP\(i + 1)", i, 0.4 + 0.08 * Double(i)) }
        case .typing:
            rect(0.5, 0.288, 0.583, 0.07, Self.yellow); rect(0.5, 0.288, 0.578, 0.058, Self.navy); if typed.isEmpty { text(art.say("KEY_EN"), 0.217, 0.288, 0.7, Self.blue, .leading) } else { text(typed + "_", 0.217, 0.288, 0.8, .white, .leading, width: 0.55) }
            for (i, k) in Self.keys.enumerated() { let on = i == pick; part(on ? (k.part == "keybut" ? "keybut1" : k.part.replacingOccurrences(of: "0", with: "1")) : k.part, k.x, k.y, k.wide, 0.065); text(k.label.count == 1 ? k.label : art.say(k.label), k.x, k.y, 0.7, on ? .white : Self.navy, .center, width: k.wide * 0.85) }
        case .busy: text(art.say("PC_NRSRCH"), 0.5, 0.475, 0.9, Self.yellow, .center)
        case .note(let n): text(art.say(n), 0.5, 0.475, 0.9, Self.yellow, .center)
        case .found: text(art.say("PC_MRS_TT0"), 0.185, 0.28, 0.8, Self.yellow); for (i, s) in hits.enumerated() { let y = 0.36 + 0.06 * Double(i), c = pick == i ? Color.white : Self.blue; text(art.say(s.last), 0.185, y, 0.8, c, width: 0.3); text(art.say(s.first), 0.5, y, 0.8, c, width: 0.3); if pick == i { part("starselect", 0.165, y + 0.024, 0.026, 0.039) } }
        case .list:
            text(art.say("PC_MW_TT0"), 0.329, 0.268, 0.85, Self.yellow, .center); text(art.say("PC_MW_TT1"), 0.671, 0.268, 0.85, Self.yellow, .center)
            rect(0.5, 0.525, 0.681, 0.442, Self.yellow); rect(0.5, 0.325 + 0.0447 * Double(pick), 0.681, 0.044, Self.blue); for i in 0..<9 { rect(0.5, 0.3468 + 0.0447 * Double(i), 0.681, 0.004, Self.navy) }; rect(0.5, 0.525, 0.005, 0.442, Self.navy)
            for (i, s) in listed.enumerated() { let y = 0.325 + 0.0447 * Double(i), c = dead(s.id) ? Color(red: 0.85, green: 0, blue: 0) : .black; text(art.name(s), 0.329, y, 0.62, c, .center, width: 0.32); text(art.say(s.crime), 0.671, y, 0.62, c, .center, width: 0.32) }
        case .person(let i):
            let s = Suspect.all[i - 1], done = dead(i); text(art.say("PC_CSW_TT0"), 0.185, 0.28, 0.75, Self.yellow, width: 0.34); text(art.name(s), 0.185, 0.335, 0.8, Self.blue, width: 0.34); text(art.say("PC_CSW_TT1"), 0.185, 0.42, 0.75, Self.yellow, width: 0.34); text(art.say(s.address), 0.185, 0.475, 0.8, Self.blue, width: 0.34); text(art.say("PC_CSW_TT3"), 0.185, 0.56, 0.75, Self.yellow, width: 0.34); text(art.say(s.crime), 0.185, 0.615, 0.8, Self.blue, width: 0.34)
            rect(0.683, 0.502, 0.275, 0.418, Self.yellow); rect(0.683, 0.502, 0.265, 0.404, .white); part("measuring_board", 0.683, 0.502, 0.265, 0.404); if let p = art.photos[i] { g.draw(Image(decorative: p, scale: 1), in: box(0.683, 0.502, 0.265, 0.404)) }
            text(art.name(s), 0.683, 0.668, 0.4, .white, .center, width: 0.17); if done { text(art.say("PC_UB_DEAD"), 0.683, 0.735, 0.75, .red, .center) }
        }
    }
}
