import SwiftUI

extension AppModel {
    func readGarage() {
        guard garage == nil, let l = lib, let a = assets else { return }; if tunes.isEmpty, !CommandLine.arguments.contains("--unsaved") { tunes = Garage.saved() }; let have = choices[.car]
        Task { let (g, c) = await Task.detached(priority: .userInitiated) { () -> (Garage, [Thing.Kind: [Choice]]?) in if let have { return (Garage(l, have), nil) }; let c = SandboxStage.choices(l, a); return (Garage(l, c[.car] ?? []), c) }.value; if lib === l { garage = g; if let c, choices.isEmpty { choices = c } } }
    }
    func tune(_ c: Garage.Car, _ change: (inout Tuning) -> Void) { var t = tunes[c.key] ?? Tuning(); change(&t); tunes[c.key] = t.isEmpty ? nil : t; let all = tunes; saving?.cancel(); if CommandLine.arguments.contains("--unsaved") { return }; saving = Task { try? await Task.sleep(for: .milliseconds(400)); if !Task.isCancelled { Garage.save(all) } } }
    func tryCar(_ c: Garage.Car) { guard let g = garage else { return }; let f = g.files(tunes); opening(c.choice.title, .iv) { try await Play.open(car: c, f, $0) } }
    /// Puts the changed cars into Liberty Pro Max's mods folder, or takes them out when nothing is changed any more.
    func installTuning() {
        guard let g = garage else { return }; let f = g.files(tunes), n = tunes.values.filter { !$0.isEmpty }.count
        port("putting your cars in the game") { m, l in if f.isEmpty { if let old = m.list().first(where: { $0.title == Garage.title }) { try m.remove(old) }; return "every car drives as it used to" }; try m.install(Garage.title, f.map { Write(archive: nil, name: $0.key, data: $0.value) }, l); return n == 1 ? "1 tuned car is in Liberty Pro Max" : "\(n) tuned cars are in Liberty Pro Max" }
    }
    func track(_ on: Bool) { Tracker.on = on; objectWillChange.send() }
    func installTracker(_ on: Bool) {
        port(on ? "adding the car tracker" : "taking the car tracker out") { m, l in if on { try m.install(Tracker.title, try Tracker.writes(l), l); return "your last car is on the map in Liberty Pro Max" }; if let old = m.list().first(where: { $0.title == Tracker.title }) { try m.remove(old) }; return "the car tracker is out" }
    }
}

struct CarsView: View {
    @EnvironmentObject var model: AppModel; @State private var text = ""; @State private var pick: String?; @State private var tuned = false; @State private var modded = false; @State private var tracked = false
    private func list(_ g: Garage) -> [Garage.Car] { let q = text.lowercased(); return g.cars.filter { (!tuned || model.tunes[$0.key] != nil) && (q.isEmpty || $0.choice.title.lowercased().contains(q) || $0.choice.detail.lowercased().contains(q)) } }
    var body: some View {
        if let g = model.garage { HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Search(hint: "car", text: $text); Pivot(items: [(false, "all"), (true, "tuned")], pick: $tuned); let l = list(g)
                ScrollView { LazyVStack(spacing: 0) { ForEach(l) { c in Row(title: c.choice.title.lowercased(), detail: c.choice.detail + (model.tunes[c.key] != nil ? "  tuned" : ""), on: pick == c.id) { pick = c.id } } } }
                Heading("track my car"); Text("Your last car stays on the game's map, so you always find it again.").font(.plain(11)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
                Check(title: "in games opened from MacIV", on: Tracker.on) { model.track(!Tracker.on) }; Check(title: "in Liberty Pro Max itself", on: tracked) { model.installTracker(!tracked) }.disabled(model.busy)
            }.frame(width: 300).padding(.leading, 28).padding(.bottom, 14)
            if let c = g.cars.first(where: { $0.id == pick }) { CarPage(car: c, garage: g, modded: modded).id(c.id).arrive(50) } else { Text("pick a car").font(.light(26)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }.task(id: model.version) { let l = await Task.detached { PortMods().list().map(\.title) }.value; modded = l.contains(Garage.title); tracked = l.contains(Tracker.title) }.onAppear { if pick == nil { pick = CommandLine.arguments.firstIndex(of: "--car").flatMap { i in g.cars.first { $0.choice.model == CommandLine.arguments[min(i + 1, CommandLine.arguments.count - 1)] }?.id } } } }
        else { Loading(text: "opening the garage").frame(maxWidth: .infinity, maxHeight: .infinity).onAppear { model.readGarage() } }
    }
}
/// A square that is filled when on.
struct Check: View { let title: String, on: Bool, action: () -> Void
    var body: some View { Button(action: action) { HStack(spacing: 8) { ZStack { Rectangle().stroke(.white, lineWidth: 1.5); if on { Rectangle().fill(Metro.accent).padding(3) } }.frame(width: 16, height: 16); Text(title).font(.plain(13)) }.foregroundStyle(.white).frame(height: 24) }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : []) } }

private struct CarPage: View {
    @EnvironmentObject var model: AppModel; let car: Garage.Car, garage: Garage, modded: Bool; @StateObject private var stage = ModelStage()
    private var tune: Tuning { model.tunes[car.key] ?? Tuning() }
    private func own(_ c: Int) -> Double { garage.tables[car.table]?.number(car.handling, c) ?? 1 }
    private var drive: Double { let d = tune.drive ?? own(7); return d <= 0.1 ? 0 : d >= 0.9 ? 1 : 0.5 }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(car.choice.title.lowercased()).font(.system(size: 44, weight: .thin)).lineLimit(1); SceneView(source: stage, clear: (0.2, 0.22, 0.25)).frame(minHeight: 150)
            ScrollView { VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) { ForEach(Tuning.presets, id: \.0) { n, t in Flat(title: n, color: tune == t ? Metro.accent : Metro.faint) { model.tune(car) { $0 = t } } }; Flat(title: "back to normal", icon: "arrow.uturn.backward", color: Metro.faint) { model.tune(car) { $0 = Tuning() } }.disabled(tune.isEmpty).opacity(tune.isEmpty ? 0.4 : 1) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 24)], alignment: .leading, spacing: 6) { ForEach(Tuning.Knob.allCases) { k in
                    VStack(alignment: .leading, spacing: 0) { HStack { Text(k.title).font(.plain(14)); Spacer(); Text(k.words(tune[k], own(k.columns[0]))).font(.plain(14)).monospacedDigit().foregroundStyle(tune[k] == k.usual ? Metro.dim : .white) }
                        Scrub(value: Self.spot(k, tune[k]), total: 1) { let v = Self.value(k, $0); model.tune(car) { $0[k] = abs(v - k.usual) < (k.adds ? 0.008 : 0.03) ? k.usual : v } }.accessibilityLabel(k.title).accessibilityValue(k.words(tune[k], own(k.columns[0])))
                        Text(k.hint).font(.plain(11)).foregroundStyle(Metro.dim) } } }
                HStack(spacing: 16) { Text("engine drives").font(.plain(14)); Pivot(items: [(0.0, "rear wheels"), (0.5, "all wheels"), (1.0, "front wheels")], pick: Binding { drive } set: { d in let o = own(7), same = (o <= 0.1 ? 0 : o >= 0.9 ? 1 : 0.5) == d; model.tune(car) { $0.drive = same ? nil : d } }) }
                HStack(spacing: 8) { if car.choice.episode.isEmpty, Play.app != nil { Flat(title: "test drive", icon: "gamecontroller", color: Metro.magenta) { model.tryCar(car) } }; Flat(title: garage.files(model.tunes).isEmpty && modded ? "take tuning out" : "use all tuned cars in Liberty Pro Max", icon: "tray.and.arrow.down", color: Metro.emerald) { model.installTuning() }.disabled(model.busy || (model.tunes.isEmpty && !modded)).opacity(model.tunes.isEmpty && !modded ? 0.4 : 1) }.padding(.top, 4)
                Text("Your game's files stay as they are. A test drive uses separate saves.").font(.plain(11)).foregroundStyle(Metro.dim)
            } }.frame(maxHeight: 340)
        }.foregroundStyle(.white).padding(.horizontal, 34).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading)
            .task { let a = model.assets!, c = car.choice; let g = await Task.detached { a.model(c.model, Episode(rawValue: c.episode) ?? .iv, paint: [Self.red(a.lib), Self.red(a.lib)]) }.value; if !Task.isCancelled { stage.show(g, close: 0.7) } }
    }
    /// The reddest paint the game has, so the shape shows.
    nonisolated static func red(_ l: GameLibrary) -> Int { l.carColors.indices.max { a, b in func r(_ i: Int) -> Float { let c = l.carColors[i]; return c.x - max(c.y, c.z) }; return r(a) < r(b) } ?? 1 }
    /// Multiplying sliders have the usual value where it belongs: twice as much is as far to the right as half is to the left.
    static func spot(_ k: Tuning.Knob, _ v: Double) -> Double { let r = k.range; return k.adds ? (v - r.lowerBound) / (r.upperBound - r.lowerBound) : log(v / r.lowerBound) / log(r.upperBound / r.lowerBound) }
    static func value(_ k: Tuning.Knob, _ s: Double) -> Double { let r = k.range; return k.adds ? r.lowerBound + s * (r.upperBound - r.lowerBound) : r.lowerBound * pow(r.upperBound / r.lowerBound, s) }
}
