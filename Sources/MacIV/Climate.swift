import SwiftUI

/// How the city is: its traffic, its people and its light, as factors of the game's own numbers.
struct Climate: Codable, Equatable {
    enum Table: String { case streets = "common/data/popcycle.dat", light = "pc/data/timecyc.dat", people = "common/data/pedpersonality.dat" }
    enum Knob: String, Codable, CaseIterable, Identifiable { case cars, parked, police, walkers, brave, tough, strong, sun, shade, sky, haze, view, bloom, contrast, colour, warmth
        var id: String { rawValue }
        var table: Table { switch self { case .cars, .parked, .police, .walkers: .streets; case .brave, .tough, .strong: .people; default: .light } }
        var columns: [Int] { switch self { case .walkers: [0, 1]; case .cars: [2]; case .parked: [3]; case .police: [4, 5]; case .brave: [4]; case .strong: [5]; case .tough: [6]; case .sun: [57]; case .shade: [58, 59]; case .sky: [60]; case .haze: [24]; case .view: [23]; case .bloom: [38]; case .contrast: [46, 49]; case .colour: [45, 48]; case .warmth: [39, 41] } }
        /// Numbers the game can't take more or less of.
        var limits: ClosedRange<Double> { switch self { case .parked, .police: 0...100; case .cars: 0...60; case .walkers: 0...80; case .brave: 0...5; case .warmth: 0...255; case .colour: 0...2; default: -1e9...1e9 } }
        var title: String { switch self { case .cars: "traffic"; case .parked: "parked cars"; case .police: "police"; case .walkers: "people on foot"; case .brave: "courage"; case .tough: "how much they can take"; case .strong: "how hard they hit"; case .sun: "sun and moon"; case .shade: "light in the shade"; case .sky: "sky"; case .haze: "haze"; case .view: "how far you see"; case .bloom: "glow"; case .contrast: "contrast"; case .colour: "colours"; case .warmth: "warmth" } }
        var hint: String { switch self { case .cars: "The game stops at what it has room for."; case .parked: "How many spaces are taken."; case .police: "Patrol cars and officers on foot."; case .walkers: "The game stops at what it has room for."; case .brave: "The brave fight back, the others run."; case .tough: "Against fists."; case .strong: "With their fists."; case .sun: "How bright what they shine on is."; case .shade: "Low makes dark nights."; case .sky: "How bright it is."; case .haze: "More brings the mist closer."; case .view: "Where the city ends in fog."; case .bloom: "Light that spills over."; case .contrast: "Soft or hard."; case .colour: "From grey to loud."; case .warmth: "From blue to orange." } }
        /// The mist starts closer when there is more of it.
        var turned: Bool { self == .haze || self == .tough }
        var range: ClosedRange<Double> { switch self { case .contrast: 0.6...1.6; case .warmth: 0.6...1.5; case .colour: 0.1...2.5; case .view: 0.2...3; case .cars, .walkers, .parked, .police: 0.05...6; default: 0.1...6 } }
    }
    var knobs: [String: Double] = [:]
    /// A weather whose light every other one gets too, and whether everybody carries a gun.
    var always: Int?, armed: Bool?
    subscript(_ k: Knob) -> Double { get { knobs[k.rawValue] ?? 1 } set { let v = newValue.isFinite ? min(k.range.upperBound, max(k.range.lowerBound, newValue)) : 1; knobs[k.rawValue] = abs(v - 1) < 0.004 ? nil : v } }
    var isEmpty: Bool { knobs.isEmpty && always == nil && armed != true }
    static let presets: [(String, Climate)] = [("rush hour", .init(knobs: ["cars": 3, "walkers": 2.5])), ("ghost town", .init(knobs: ["cars": 0.05, "walkers": 0.05, "parked": 0.3, "haze": 4, "colour": 0.4, "police": 0.05])), ("miami", .init(knobs: ["sun": 1.5, "colour": 1.7, "warmth": 1.18, "haze": 0.3, "view": 1.6], always: 0)), ("noir", .init(knobs: ["colour": 0.1, "contrast": 1.3, "shade": 0.5, "bloom": 1.6])), ("riot", .init(knobs: ["brave": 5, "strong": 2.5, "tough": 2, "walkers": 2], armed: true))]
    static let title = "MacIV city life", file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/climate.json")
    static func saved() -> Climate { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Climate.self, from: $0) } ?? Climate() }
    func save() { try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true); try? JSONEncoder().encode(self).write(to: Self.file, options: .atomic) }

    private static func spots(_ l: Substring) -> [Range<String.Index>] { var out: [Range<String.Index>] = [], from: String.Index?; for i in l.indices { if l[i].isWhitespace || l[i] == "," { if let f = from { out.append(f..<i); from = nil } } else if from == nil { from = i } }; if let f = from { out.append(f..<l.endIndex) }; return out }
    /// A number written the way the game had it: whole where it was whole.
    private static func write(_ v: Double, like s: Substring) -> String { s.contains(".") ? String(format: "%.\(max(1, s.split(separator: ".").last?.count ?? 2))f", locale: Locale(identifier: "en_US_POSIX"), v) : String(Int(v.rounded())) }
    /// One of the tables with the changes in it. All that isn't changed stays letter for letter.
    func apply(_ t: Table, to text: String) -> String {
        let k = Knob.allCases.filter { $0.table == t && self[$0] != 1 }; if k.isEmpty, !(t == .light && always != nil), !(t == .people && armed == true) { return text }
        var lines = text.components(separatedBy: "\n"), rows: [Int] = []
        for (i, l) in lines.enumerated() { guard let f = l.unicodeScalars.first(where: { !CharacterSet.whitespaces.contains($0) }), f != "/", f != "#" else { continue }; let n = Self.spots(l[...]).count; if t == .streets ? n == 48 : t == .light ? n >= 120 : n >= 12 { rows.append(i) } }
        if t == .light, let a = always, rows.count % 11 == 0, a * 11 + 11 <= rows.count { let own = (0..<11).map { lines[rows[a * 11 + $0]] }; for (j, r) in rows.enumerated() { lines[r] = own[j % 11] } }
        for r in rows { let l = lines[r], w = Self.spots(l[...]); var new: [(Range<String.Index>, String)] = []
            for q in k { for (j, c) in q.columns.enumerated() where c < w.count { let s = l[w[c]]; guard let v = Double(s) else { continue }; var f = q.turned ? 1 / self[q] : self[q]; if q == .warmth, j == 1 { f = 1 / f }; let x = max(min(q.limits.lowerBound, v), min(max(q.limits.upperBound, v), v * f)); if x != v { new.append((w[c], Self.write(x, like: s))) } } }
            for (at, s) in new.sorted(by: { $0.0.lowerBound > $1.0.lowerBound }) { lines[r].replaceSubrange(at, with: s) }
            if t == .people, armed == true, !lines[r].lowercased().contains("+cancarryweapons") { let cr = lines[r].hasSuffix("\r"); var s = cr ? String(lines[r].dropLast()) : lines[r]; while s.last?.isWhitespace == true { s.removeLast() }; lines[r] = s + (s.hasSuffix(",") ? "   " : ",   ") + "+cancarryweapons" + (cr ? "\r" : "") } }
        return lines.joined(separator: "\n")
    }
    /// The changed tables of all three games, by their place.
    func files(_ root: URL) -> [String: Data] {
        var out: [String: Data] = [:]; for e in Episode.allCases { for t in [Table.streets, .light, .people] { let p = e.rawValue + t.rawValue; guard let d = try? Data(contentsOf: root.appendingPathComponent(p)), let s = String(data: d, encoding: .isoLatin1) else { continue }; let n = apply(t, to: s); if n != s, let x = n.data(using: .isoLatin1) { out[p] = x } } }; return out
    }
}

#if os(macOS)
extension AppModel {
    func readClimate() { if climate == nil { climate = CommandLine.arguments.contains("--unsaved") ? Climate() : Climate.saved() } }
    func set(_ go: (inout Climate) -> Void) { var c = climate ?? Climate(); go(&c); climate = c; climating?.cancel(); if CommandLine.arguments.contains("--unsaved") { return }; climating = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { c.save() } } }
    func tryClimate() { guard let c = climate, let l = lib else { return }; let f = c.files(l.root).filter { !$0.key.hasPrefix("T") }; opening("your city", .iv) { try await Play.open(armed: f, $0) } }
    func installClimate() {
        guard let c = climate else { return }
        port("putting your city life in the game") { m, l in if c.isEmpty { if let old = m.list().first(where: { $0.title == Climate.title }) { try m.remove(old) }; return "the city lives as it used to" }; try m.install(Climate.title, c.files(l.root).map { Write(archive: nil, name: $0.key, data: $0.value) }, l); return "your city life is in Liberty Pro Max" }
    }
}

struct ClimateView: View {
    @EnvironmentObject var model: AppModel; @State private var modded = false; @State private var stage: SandboxStage?
    private var c: Climate { model.climate ?? Climate() }
    private static func spot(_ k: Climate.Knob, _ v: Double) -> Double { let r = k.range; return log(v / r.lowerBound) / log(r.upperBound / r.lowerBound) }
    private static func value(_ k: Climate.Knob, _ s: Double) -> Double { let r = k.range; return r.lowerBound * pow(r.upperBound / r.lowerBound, s) }
    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                if let s = stage { LightPreview(stage: s) } else { Color.black }
                Text("The light changes in the picture right away. How full the streets get only shows in the game.").font(.plain(11)).foregroundStyle(Metro.dim)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrollView { VStack(alignment: .leading, spacing: 10) {
                Flow(gap: 8) { ForEach(Climate.presets, id: \.0) { n, a in Flat(title: n, color: c == a ? Metro.accent : Metro.faint) { model.set { $0 = a } } }; Flat(title: "back to normal", icon: "arrow.uturn.backward", color: Metro.faint) { model.set { $0 = Climate() } }.disabled(c.isEmpty).opacity(c.isEmpty ? 0.4 : 1) }
                group("streets", .streets); group("people", .people); Toggle("everyone may carry a gun", isOn: Binding { c.armed == true } set: { v in model.set { $0.armed = v ? true : nil } }).toggleStyle(.checkbox).font(.plain(14))
                group("light", .light); HStack { Text("same light in every weather").font(.plain(14)); Spacer(); Picker("weather", selection: Binding { c.always ?? -1 } set: { v in model.set { $0.always = v < 0 ? nil : v } }) { Text("no").tag(-1); ForEach(Weather.allCases, id: \.self) { Text($0.title).tag($0.rawValue) } }.labelsHidden().frame(width: 130) }
                HStack(spacing: 8) { if Play.app != nil { Flat(title: "try it in the game", icon: "gamecontroller", color: Metro.magenta) { model.tryClimate() }.disabled(c.isEmpty) }; Flat(title: c.isEmpty && modded ? "take changes out" : "use in Liberty Pro Max", icon: "tray.and.arrow.down", color: Metro.emerald) { model.installClimate() }.disabled(model.busy || c.isEmpty && !modded).opacity(c.isEmpty && !modded ? 0.4 : 1) }.padding(.top, 6)
                Text("Your game's files stay as they are, and trying it uses separate saves.").font(.plain(11)).foregroundStyle(Metro.dim)
            }.padding(.trailing, 14) }.frame(width: 380)
        }.foregroundStyle(.white).padding(.horizontal, 28).padding(.bottom, 14)
            .onAppear { model.readClimate(); if stage == nil, let a = model.assets { let s = SandboxStage(a, at: ([30, 480, 18], 0, -0.06), saves: false); s.alive = true; stage = s; s.lighting(c) } }.onChange(of: model.climate) { stage?.lighting(c) }.onDisappear { stage?.close(); stage = nil }
            .task(id: model.version) { modded = await Task.detached { PortMods().list().contains { $0.title == Climate.title } }.value }
    }
    @ViewBuilder private func group(_ t: String, _ table: Climate.Table) -> some View { Heading(t); ForEach(Climate.Knob.allCases.filter { $0.table == table }) { k in VStack(alignment: .leading, spacing: 0) {
        HStack { Text(k.title).font(.plain(14)); Spacer(); Text("\(Int((c[k] * 100).rounded())) %").font(.plain(14)).monospacedDigit().foregroundStyle(c[k] == 1 ? Metro.dim : .white) }
        Scrub(value: Self.spot(k, c[k]), total: 1) { let v = Self.value(k, $0); model.set { $0[k] = abs(v - 1) < 0.05 ? 1 : v } }.accessibilityLabel(k.title).accessibilityValue("\(Int((c[k] * 100).rounded())) percent"); Text(k.hint).font(.plain(11)).foregroundStyle(Metro.dim) } } }
}
private struct LightPreview: View {
    @ObservedObject var stage: SandboxStage
    var body: some View { VStack(spacing: 8) { ZStack { SceneView(source: stage, clear: Stage.clear); if let s = stage.status { Loading(text: s).background(Metro.back) } }
        HStack(spacing: 12) { Text(String(format: "%02d:%02d", Int(stage.hour) % 24, Int(stage.hour * 60) % 60)).monospacedDigit().frame(width: 42); Scrub(value: stage.hour, total: 23.99) { stage.hour = $0 }.accessibilityLabel("time of day"); Picker("weather", selection: $stage.weather) { ForEach(Weather.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 120) } } }
}
#endif
