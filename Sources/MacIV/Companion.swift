import SwiftUI

/// The second screen while playing: the map with the player on it, the numbers from the saved game, and the song in the car. i4 shows it with what MacIV reads on the Mac.
struct CompanionView: View {
    enum Part: String { case map, player, story, stats, lcpd }
    let live: Live, came: Date; @ObservedObject var map: RadarMap; var problem = ""
    @State private var part: Part
    @State private var full = false
    @State private var game: Int?
    static let games = ["gta iv", "the lost and damned", "the ballad of gay tony"]
    /// The save on show: the newest, or that of the story that was picked.
    private var saves: [Live.Save] { (live.save.map { [$0] } ?? []) + (live.others ?? []) }
    private var chosen: Live.Save? { saves.first { $0.game == game } ?? live.save }
    init(live: Live, came: Date, map: RadarMap, problem: String = "", part: Part = .map) { self.live = live; self.came = came; self.map = map; self.problem = problem; _part = State(initialValue: part) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) { Pivot(items: [(Part.map, "map"), (.player, "player"), (.story, "story"), (.stats, "stats"), (.lcpd, "lcpd")], pick: $part, size: 20); Spacer(minLength: 0) }
            HStack(spacing: 8) { Rectangle().fill(live.playing ? .green : Metro.orange).frame(width: 8, height: 8); Text(state).font(.plain(13)).foregroundStyle(Metro.dim).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            if !live.song.isEmpty, live.playing { HStack(spacing: 10) { Image(systemName: "music.note").font(.system(size: 18)).frame(width: 44, height: 44).background(Metro.magenta); VStack(alignment: .leading, spacing: 1) { Text(live.song).font(.light(20)).lineLimit(1); Text(live.artist).font(.plain(12)).foregroundStyle(Metro.dim).lineLimit(1) } }.accessibilityElement(children: .combine) }
            if saves.count > 1, [.player, .story, .stats].contains(part) { Pivot(items: saves.map(\.game).sorted().map { ($0, Self.games[min(2, max(0, $0))]) }, pick: Binding { chosen?.game ?? 0 } set: { game = $0 }, size: 16) }
            switch part {
            case .map: if live.known { LiveMap(live: live, came: came, map: map) } else { empty("Start GTA IV in Liberty Pro Max and the map shows where you are.") }
            case .player: if let s = chosen { page { player(s) } } else { noSave }
            case .story: if let s = chosen { page { story(s) } } else { noSave }
            case .lcpd: if let a = map.police { page { PoliceComputer(save: live.save, art: a, x: live.x, y: live.y, page: Self.asked) } } else { empty("connecting").onAppear { map.readPolice() } }
            case .stats: if let s = chosen { page { numbers(s) } } else { noSave }
            }
        }.foregroundStyle(.white)
    }
    /// For tests: `--lcpd <page>` opens the police computer there.
    private static var asked: PoliceComputer.Page { let a = CommandLine.arguments; guard let i = a.firstIndex(of: "--lcpd"), i + 1 < a.count else { return .menu }; switch a[i + 1] { case "list": return .list; case "typing": return .typing; case "method": return .method; default: return Int(a[i + 1]).map { .person(min(54, max(1, $0))) } ?? .menu } }
    private var state: String { if !problem.isEmpty { return problem }; if live.playing { return "playing now, " + (live.car ? "in a car" : live.inside ? "indoors" : "on foot") + (live.place.isEmpty ? "" : " in " + live.place) + ", " + live.clock }; return live.known ? "the game isn't open; you were last in " + live.place + " at " + live.clock : "the game isn't open" }
    private var noSave: some View { empty("There is no saved game yet. The numbers come from your newest save.") }
    private func empty(_ t: String) -> some View { Text(t).font(.light(20)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true).padding(.top, 20).frame(maxWidth: 420, maxHeight: .infinity, alignment: .topLeading) }
    private func page<V: View>(@ViewBuilder _ v: () -> V) -> some View { ScrollView { VStack(alignment: .leading, spacing: 14) { v() }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 24) } }

    @ViewBuilder private func player(_ s: Live.Save) -> some View {
        Flow(gap: 8) {
            block("money", "$" + Int(s.value(108) ?? 0).formatted(), Metro.emerald, wide: true); block("game done", Self.percent(s.done), Metro.cobalt, wide: true)
            block("played", Self.time(s.value(44) ?? 0), Metro.violet); block("days in the city", whole(s, 260), Metro.steel); block("missions passed", whole(s, 253), Metro.orange); block("missions failed", whole(s, 254), Metro.magenta)
            block("died", whole(s, 261), Metro.steel); block("busted", whole(s, 419), Metro.cyan)
        }
        if !s.title.isEmpty { Heading(s.game == 0 ? "last mission" : "last mission in " + Self.games[min(2, s.game)]); Text(s.title.lowercased()).font(.light(28)).fixedSize(horizontal: false, vertical: true) }
        Text("from your save of " + s.date.formatted(date: .abbreviated, time: .shortened) + ". Save in the game to bring it up to date.").font(.plain(12)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
    }
    @ViewBuilder private func story(_ s: Live.Save) -> some View {
        let k = min(2, max(0, s.game)); Heading("missions"); ForEach(Self.people[k], id: \.0) { n, i in bar(n, s.value(i) ?? 0, Metro.accent) }
        Heading("friends"); ForEach(Self.friends[k], id: \.0) { n, i in bar(n, s.value(i) ?? 0, Metro.emerald) }
        if k == 2 { Heading("mission scores"); let done = s.stats.filter { Self.scores.contains($0.id) && $0.value > 0 }; if done.isEmpty { Text("The score of each mission you finish comes here.").font(.plain(14)).foregroundStyle(Metro.dim) }; ForEach(done) { x in bar(x.name.lowercased(), x.value, Metro.magenta, 210) } }
        if k == 0 { Heading("girlfriends"); ForEach([("michelle", 36), ("kate", 38), ("carmen", 30), ("alex", 32), ("kiki", 34)], id: \.0) { n, i in bar(n, s.value(i) ?? 0, Metro.magenta) } }
    }
    static let friends = [[("roman", 1), ("jacob", 5), ("dwayne", 11), ("brucie", 14), ("packie", 20)], [("jim", 124), ("terry", 130), ("clay", 132)], [("henrique", 195), ("armando", 198)]]
    /// How well each of Gay Tony's missions went.
    static let scores = Set([189, 190, 193, 194, 202, 230, 231, 232, 233, 234, 237] + Array(213...227))
    static let people = [[("roman", 3), ("vlad", 4), ("jacob", 7), ("faustin", 8), ("manny", 9), ("elizabeta", 10), ("dwayne", 13), ("brucie", 16), ("playboy", 17), ("francis", 18), ("u.l. paper", 19), ("packie", 22), ("ray", 23), ("gerry", 24), ("derrick", 25), ("bernie", 26), ("bell", 27), ("gambetti", 28), ("jimmy", 29)], [("billy", 121), ("jim", 122), ("stubbs", 125), ("ashley", 126), ("elizabeta", 127), ("ray", 128)], [("tony", 188), ("yusuf", 191), ("mori", 192), ("armando", 197), ("bulgarin", 200), ("rocco", 201)]]
    private func bar(_ n: String, _ v: Double, _ c: Color, _ wide: CGFloat = 92) -> some View {
        HStack(spacing: 12) { Text(n).font(.plain(15)).lineLimit(1).frame(width: wide, alignment: .leading); GeometryReader { g in ZStack(alignment: .leading) { Rectangle().fill(Metro.faint); Rectangle().fill(c).frame(width: g.size.width * max(0, min(1, v / 100))) } }.frame(height: 10); Text("\(Int(v.rounded()))%").font(.plain(13)).foregroundStyle(Metro.dim).monospacedDigit().frame(width: 44, alignment: .trailing) }.frame(height: 26).frame(maxWidth: 560).accessibilityElement().accessibilityLabel("\(n), \(Int(v.rounded())) percent")
    }
    @ViewBuilder private func numbers(_ s: Live.Save) -> some View {
        ForEach((s.game == 0 ? [] : [("only in " + Self.games[min(2, s.game)], Self.extra[min(2, s.game)])]) + Self.groups, id: \.0) { t, ids in Heading(t); VStack(spacing: 0) { ForEach(ids, id: \.self) { i in if let x = s.stats.first(where: { $0.id == i }) { HStack { Text(x.name.lowercased()).font(.plain(15)); Spacer(); Text(Self.shown(x)).font(.plain(15)).foregroundStyle(Metro.dim).monospacedDigit() }.frame(height: 32).accessibilityElement(children: .combine) } } }.frame(maxWidth: 560) }
    }
    static let extra = [[], [177, 142, 138, 144, 167, 143, 136, 137, 178, 179, 180, 181, 396, 400, 402], [243, 244, 207, 208, 209, 210, 206, 203, 247, 228, 205, 204, 245, 246, 212, 211, 235, 229, 236, 410, 408]]
    static let groups: [(String, [Int])] = [("getting around", [80, 77, 78, 79, 76, 85, 86, 81, 274, 275, 268, 270, 262]), ("fights", [257, 273, 289, 290, 291, 40, 287, 294, 278, 279, 45]), ("money", [93, 119, 109, 117, 106, 92, 97, 98, 102, 90, 94]), ("around the city", [361, 286, 269, 305, 306, 374, 283, 301, 316, 319, 325, 332, 365])]
    static func shown(_ s: Live.Stat) -> String {
        switch s.id { case 40, 41, 0..<40: return percent(s.value); case 44...55, 65...69: return time(s.value); case 76...81, 85, 86: return Measurement(value: s.value, unit: UnitLength.meters).converted(to: .miles).value.formatted(.number.precision(.fractionLength(1))) + " mi"; case 90...109, 117, 119, 120, 228, 229, 235, 236: return "$" + Int(s.value).formatted(); default: return Int(s.value).formatted() }
    }
    static func percent(_ v: Double?) -> String { (v ?? 0).formatted(.number.precision(.fractionLength(0...1))) + "%" }
    static func time(_ ms: Double) -> String { let m = Int(ms / 60000); return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min" }
    private func whole(_ s: Live.Save, _ i: Int) -> String { Int(s.value(i) ?? 0).formatted() }
    private func block(_ t: String, _ v: String, _ c: Color, wide: Bool = false) -> some View { VStack(alignment: .leading, spacing: 0) { Spacer(minLength: 0); Text(v).font(.light(wide ? 36 : 26)).lineLimit(1).minimumScaleFactor(0.5); Text(t).font(.plain(13)) }.padding(12).frame(width: wide ? 308 : 150, height: 100, alignment: .leading).background(c).accessibilityElement(children: .combine) }
}

/// The city with the player on it. It follows along until it is dragged; a tap sets a marker.
struct LiveMap: View {
    let live: Live, came: Date; @ObservedObject var map: RadarMap
    @State private var zoom = 0.55
    @State private var middle: CGPoint?
    @State private var from: CGPoint?
    @State private var grown: Double?
    @State private var old: Live?
    @State private var turned = Date.distantPast
    @State private var shown: Contact?
    @State private var named: (String, CGPoint)?
    @AppStorage("mapLater") private var later = false
    @AppStorage("liveMarker") private var marker = ""
    /// Everything on the map that can be tapped: people whose story has begun, and the shops and safehouses that are open. With "later" on, the others too, but pale.
    private struct Pin { let at: CGPoint, icon: Int, contact: Contact?, name: String, pale: Bool }
    private var passed: Set<String> { Set(live.save?.passed ?? []) }
    private var pins: [Pin] {
        guard let s = live.save, s.passed != nil else { return [] }; let done = passed; var out = (s.blips ?? []).map { Pin(at: .init(x: $0.x, y: $0.y), icon: $0.icon, contact: nil, name: Contact.shops[$0.icon] ?? "place", pale: false) }
        for c in Contact.all { let begun = c.jobs.contains { done.contains($0.script) }; if !begun, !later { continue }; let next = c.next(done), spot = next?.place ?? (begun ? c.jobs.last { done.contains($0.script) && $0.place != nil } : c.jobs.first { $0.place != nil })?.place
            if let p = spot.flatMap({ Contact.places[$0] }) { var q = CGPoint(x: p.x, y: p.y); while out.contains(where: { hypot($0.at.x - q.x, $0.at.y - q.y) < 12 }) { q.x += 30 }; out.append(Pin(at: q, icon: p.icon, contact: c, name: c.name, pale: next?.place == nil)) } }
        return out
    }
    private var goal: CGPoint? { let p = marker.split(separator: " ").compactMap { Double($0) }; return p.count == 2 ? .init(x: p[0], y: p[1]) : nil }
    private static let arrow = Path { p in p.move(to: .init(x: 0, y: -13)); p.addLine(to: .init(x: 10, y: 11)); p.addLine(to: .init(x: 0, y: 6)); p.addLine(to: .init(x: -10, y: 11)); p.closeSubpath() }
    /// On the way from the last place to the new one, so that the arrow glides instead of jumping.
    private func place(_ t: Date) -> (CGPoint, Double) {
        guard let o = old, live.playing, hypot(o.x - live.x, o.y - live.y) < 400 else { return (.init(x: live.x, y: live.y), live.heading) }; let k = max(0, min(1, t.timeIntervalSince(turned) / live.every)); var d = (live.heading - o.heading).truncatingRemainder(dividingBy: 360); if d > 180 { d -= 360 } else if d < -180 { d += 360 }
        return (.init(x: o.x + (live.x - o.x) * k, y: o.y + (live.y - o.y) * k), o.heading + d * min(1, k * 3))
    }
    var body: some View {
        GeometryReader { box in let fit = min(box.size.width, box.size.height) / 6000, k = max(fit, zoom)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !live.playing && from == nil)) { now in Canvas { g, size in draw(g, size, k, now.date) } }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in guard grown == nil, hypot(v.translation.width, v.translation.height) > 6 || from != nil else { return }; let f = from ?? middle ?? place(Date()).0; from = f; middle = .init(x: max(-3000, min(3000, f.x - v.translation.width / k)), y: max(-3000, min(3000, f.y + v.translation.height / k))) }
                    .onEnded { v in defer { from = nil }; guard from == nil, grown == nil else { return }; let m = middle ?? place(Date()).0, x = m.x + (v.location.x - box.size.width / 2) / k, y = m.y - (v.location.y - box.size.height / 2) / k; if let p = pins.filter({ hypot($0.at.x - x, $0.at.y - y) * k < 24 }).min(by: { hypot($0.at.x - x, $0.at.y - y) < hypot($1.at.x - x, $1.at.y - y) }) { if let c = p.contact { shown = c } else { named = (p.name, p.at) }; return }; named = nil; if let q = goal, hypot(q.x - x, q.y - y) * k < 26 { marker = "" } else { marker = "\(Int(x)) \(Int(y))" } })
                .simultaneousGesture(MagnifyGesture().onChanged { v in let q = grown ?? k; grown = q; zoom = max(fit, min(2.2, q * v.magnification)) }.onEnded { _ in Task { grown = nil } })
                .overlay(alignment: .topTrailing) { VStack(spacing: 10) { Round(icon: "plus", size: 44, help: "closer") { zoom = min(2.2, k * 1.5) }; Round(icon: "minus", size: 44, help: "further") { zoom = max(fit, k / 1.5) }; Round(icon: middle == nil ? "location.fill" : "location", size: 44, on: middle == nil, help: "follow me") { middle = nil }; Round(icon: later ? "eye" : "eye.slash", size: 44, on: later, help: later ? "hide people you haven't met" : "show people you haven't met") { later.toggle() } }.padding(10) }
                .overlay(alignment: .bottomLeading) { if let q = goal { let d = hypot(q.x - live.x, q.y - live.y); HStack(spacing: 10) { Rectangle().fill(Metro.magenta).frame(width: 10, height: 10); Text("marker " + (d < 1000 ? "\(Int(d / 10) * 10) m" : String(format: "%.1f km", d / 1000)) + " away").font(.plain(13)); Button("clear") { marker = "" }.font(.plain(13)).buttonStyle(Press()).foregroundStyle(Metro.dim) }.padding(10).background(Color.black.opacity(0.75)) } }
        }.clipped().overlay { if let c = shown { ContactCard(contact: c, art: map.art, passed: passed) { shown = nil } } }.onAppear { map.readAll(); map.readArt(); let a = CommandLine.arguments; if let i = a.firstIndex(of: "--contact"), i + 1 < a.count { shown = Contact.all.first { $0.id == a[i + 1] } } }.onChange(of: live) { o, n in if n.count != o.count || n.x != o.x || n.y != o.y { let (p, h) = place(Date()); var a = o; a.x = p.x; a.y = p.y; a.heading = h; old = a; turned = Date() } }.accessibilityElement(children: .contain).accessibilityLabel("map")
    }
    private func draw(_ g: GraphicsContext, _ size: CGSize, _ k: Double, _ t: Date) {
        let (me, heading) = place(t), m = middle ?? me; func at(_ x: Double, _ y: Double) -> CGPoint { .init(x: size.width / 2 + (x - m.x) * k, y: size.height / 2 - (y - m.y) * k) }
        g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(RadarMap.sea)); let o = at(-3000, 3000); if let w = map.whole { g.draw(Image(decorative: w, scale: 1), in: CGRect(x: o.x, y: o.y, width: 6000 * k, height: 6000 * k)) } else { g.draw(Text("reading the map").font(.light(20)).foregroundStyle(.white), at: .init(x: size.width / 2, y: size.height / 3)) }
        if live.trail.count > 3 { var p = Path(); p.move(to: at(live.trail[0], live.trail[1])); for i in stride(from: 2, to: live.trail.count - 1, by: 2) where i < live.trail.count - 2 { p.addLine(to: at(live.trail[i], live.trail[i + 1])) }; p.addLine(to: at(me.x, me.y)); g.stroke(p, with: .color(Metro.accent.opacity(0.8)), style: .init(lineWidth: 4, lineCap: .round, lineJoin: .round)) }
        for p in pins { let c = at(p.at.x, p.at.y); guard c.x > -30, c.y > -30, c.x < size.width + 30, c.y < size.height + 30 else { continue }; let s: CGFloat = p.contact == nil ? 24 : 32, b = CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s); var h = g; h.opacity = p.pale ? 0.45 : 1; if let i = map.art.icons[p.icon] { h.draw(Image(decorative: i, scale: 1), in: b) } else { h.fill(Path(b), with: .color(p.contact == nil ? Metro.emerald : Metro.orange)) } }
        if let n = named { let c = at(n.1.x, n.1.y), t = g.resolve(Text(n.0).font(.plain(13)).foregroundStyle(.white)), w = t.measure(in: size); let b = CGRect(x: c.x - w.width / 2 - 7, y: c.y - 42, width: w.width + 14, height: 24); g.fill(Path(b), with: .color(.black.opacity(0.8))); g.draw(t, at: .init(x: b.midX, y: b.midY)) }
        if let q = goal { var p = Path(); p.move(to: at(me.x, me.y)); p.addLine(to: at(q.x, q.y)); g.stroke(p, with: .color(Metro.magenta), style: .init(lineWidth: 2, dash: [6, 5])); let c = at(q.x, q.y), b = CGRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16); g.fill(Path(b), with: .color(Metro.magenta)); g.stroke(Path(b), with: .color(.white), lineWidth: 2) }
        if let c = live.parked, c.count == 2 { let q = at(c[0], c[1]), b = CGRect(x: q.x - 13, y: q.y - 13, width: 26, height: 26); g.fill(Path(b), with: .color(Metro.cyan)); g.draw(Text(Image(systemName: "car.fill")).font(.system(size: 13)).foregroundStyle(.white), at: q) }
        var a = g; let q = at(me.x, me.y); a.translateBy(x: q.x, y: q.y); a.rotate(by: .degrees(-heading)); a.fill(Self.arrow, with: .color(live.playing ? .white : Color(white: 0.7))); a.stroke(Self.arrow, with: .color(.black), lineWidth: 1.5)
    }
}
