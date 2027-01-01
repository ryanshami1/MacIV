import SwiftUI
import UniformTypeIdentifiers
import simd

extension SandboxStage {
    enum Aim: Equatable { case start, step(UUID) }

    /// Starts a mission from what is in the sandbox now, or opens one. The sandbox is kept aside and comes back afterwards.
    func open(quest q: Quest?) {
        if film != nil { closeFilm() }; closeQuest(); if walking { walking = false }; outside = settledThings; chosen = nil; brush = nil; placing = nil
        if let q { quest = q; hour = q.hour; weather = q.weather; things = q.things; episode = q.from; if q.start.count == 3 { let f = Crowd.heading(q.turn); look(from: SIMD3(q.start[0], q.start[1], q.start[2]) - f * 9 + [0, 0, 5], q.turn, -0.35) } }
        else { var n = Quest(); let used = Set(Quest.saved().map(\.title)); var i = 1; while used.contains("mission \(i)") { i += 1 }; n.title = "mission \(i)"; n.hour = hour; n.weather = weather; n.from = episode; quest = n }
        crowd.recallAll(); for i in things.indices where things[i].kind == .car { things[i].drive = "park" }; undoAll(); restart(); keep()
    }
    func closeQuest() { guard quest != nil else { return }; saveQuest(); quest = nil; placing = nil; chosen = nil; things = outside ?? []; outside = nil; undoAll(); restart(); keep() }
    /// The mission as it stands, with everyone where they are now.
    var questNow: Quest? { guard var q = quest else { return nil }; q.things = settledThings; q.hour = hour; q.weather = weather; q.parts = q.parts.filter { p in q.things.contains { $0.id == p.key } }; return q }
    func saveQuest() {
        guard savesFilms, let q = questNow else { return }; do { try FileManager.default.createDirectory(at: Quest.folder, withIntermediateDirectories: true); try JSONEncoder().encode(q).write(to: q.file, options: .atomic) } catch { say("the mission couldn't be saved: \(error.localizedDescription)") }
    }
    func questEdit(_ go: (inout Quest) -> Void) { guard var q = quest else { return }; go(&q); quest = q; saveQuest() }
    /// Puts the start or a goal where the player clicked.
    func placed(_ p: SIMD3<Float>) {
        guard let s = placing else { return }; let at = [p.x, p.y, p.z]; switch s { case .start: questEdit { $0.start = at; $0.turn = camera.yaw }; case .step(let id): questEdit { q in if let i = q.steps.firstIndex(where: { $0.id == id }) { q.steps[i].at = at } } }; placing = nil
    }
    /// Where the player would stand in the real game now: on the ground below the view, with everything around.
    var roam: Quest? {
        guard let z = ground?.below(camera.eye + [0, 0, 1]) ?? ground?.below(camera.eye + [0, 0, 300], 600) else { return nil }
        var q = Quest(); q.title = "sandbox"; q.start = [camera.eye.x, camera.eye.y, max(0, z)]; q.turn = camera.yaw; q.hour = hour; q.weather = weather; q.things = settledThings; return q
    }
    func goal(_ g: Quest.Goal) {
        var s = Quest.Step(goal: g, text: Quest.usual(g)); if let k = g.about { guard let t = picked, t.kind == k else { say(k == .person ? "click the person first" : k == .car ? "click the car first" : "click the object first"); return }; s.who = t.id }; if g == .survive { s.amount = 60 }; if g == .lose { s.amount = 2 }
        questEdit { $0.steps.append(s); if g == .kill, let w = s.who, $0.parts[w] == nil { $0.parts[w] = .init(enemy: true, weapon: 7) } }; if g.place { chosen = nil; brush = nil; placing = .step(s.id) }
    }
}

#if os(macOS)
private struct StepKey: EnvironmentKey { static let defaultValue: UUID? = nil }
extension EnvironmentValues { fileprivate var step: UUID? { get { self[StepKey.self] } set { self[StepKey.self] = newValue } } }
/// A small field for a number that belongs to one of the goals.
private struct StepNumber: View {
    @Environment(\.step) var step; let stage: SandboxStage, value: Int, range: ClosedRange<Int>, set: (Int, inout Quest.Step) -> Void
    var body: some View { TextField("0", text: Binding { "\(value)" } set: { t in let v = max(range.lowerBound, min(range.upperBound, Int(t.filter(\.isNumber)) ?? range.lowerBound)); stage.questEdit { q in if let i = q.steps.firstIndex(where: { $0.id == step }) { set(v, &q.steps[i]) } } }).textFieldStyle(.plain).padding(4).frame(width: 46).background(Metro.faint) }
}

/// The missions made by the player, in the sandbox's panel.
struct QuestList: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var stage: SandboxStage; let find: String
    @State private var list: [Quest] = []
    @State private var gone: Quest?
    private static var type: UTType { UTType(filenameExtension: Quest.ending) ?? .json }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let q = stage.quest { editor(q) } else {
                HStack { Flat(title: "new mission", icon: "plus") { stage.open(quest: nil) }; Flat(title: "open file", color: Metro.faint) { bring() } }
                Text("Put people and cars in the city, add goals, and play it in the real game with Liberty Pro Max.").font(.plain(11)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
                ScrollView { LazyVStack(spacing: 0) { ForEach(list.filter { find.isEmpty || $0.title.lowercased().contains(find) }) { q in HStack(spacing: 0) { Row(title: q.title, detail: "\(q.steps.count) goals   \(q.things.count) in it", on: false) { stage.open(quest: q) }; Button { gone = q } label: { Image(systemName: "trash").foregroundStyle(Metro.dim).padding(8) }.buttonStyle(Press()).help("remove").accessibilityLabel("remove \(q.title)") } } } }
            }
        }.onAppear { stage.brush = nil; read() }.onChange(of: stage.quest?.id) { read() }
            .alert("Move “\(gone?.title ?? "")” to the Trash?", isPresented: Binding { gone != nil } set: { if !$0 { gone = nil } }) { Button("Move to Trash", role: .destructive) { if let q = gone { do { try FileManager.default.trashItem(at: q.file, resultingItemURL: nil) } catch { stage.say(error.localizedDescription) }; read() } }; Button("Cancel", role: .cancel) {} }
    }
    private func editor(_ q: Quest) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 12) {
            HStack { Round(icon: "arrow.left", size: 28, help: "all missions") { stage.closeQuest() }; field("name", q.title) { t in stage.questEdit { $0.title = t } }.font(.light(18)) }
            HStack { Flat(title: "play", icon: "gamecontroller") { if let n = stage.questNow { stage.saveQuest(); model.playInGame(n) } }; Flat(title: "share", icon: "square.and.arrow.up", color: Metro.faint) { share() } }
            Flat(title: stage.placing == .start ? "click the ground" : q.start.isEmpty ? "choose the start" : "move the start", icon: "figure.stand", color: q.start.isEmpty ? Metro.accent : Metro.faint) { stage.brush = nil; stage.chosen = nil; stage.placing = stage.placing == .start ? nil : .start }
            if Play.games(stage.assets.lib).count > 1 { Text("played in").font(.plain(11)).foregroundStyle(Metro.dim); Picker("played in", selection: Binding { q.from } set: { e in stage.questEdit { $0.from = e }; stage.episode = e }) { ForEach(Play.games(stage.assets.lib), id: \.self) { Text($0.title.lowercased()).tag($0) } }.labelsHidden().frame(width: 230) }
            Text("player carries").font(.plain(11)).foregroundStyle(Metro.dim); weapons(q.weapon) { w in stage.questEdit { $0.weapon = w } }
            HStack { Text("reward  $").font(.plain(12)); field("0", "\(q.money)") { t in stage.questEdit { $0.money = max(0, min(1_000_000, Int(t.filter(\.isNumber)) ?? 0)) } }.frame(width: 90) }
            if let t = stage.picked, t.kind == .person { let p = q.parts[t.id] ?? .init()
                Heading("this person"); Pivot(items: [(false, "peaceful"), (true, "enemy")], pick: Binding { p.enemy } set: { e in stage.questEdit { $0.parts[t.id, default: .init()].enemy = e } }, size: 14); weapons(p.weapon) { w in stage.questEdit { $0.parts[t.id, default: .init()].weapon = w } }
                Toggle("the mission is lost if they die", isOn: Binding { p.guarded ?? false } set: { g in stage.questEdit { $0.parts[t.id, default: .init()].guarded = g ? true : nil } }).font(.plain(12)).toggleStyle(.checkbox) }
            Heading("goals")
            ForEach(Array(q.steps.enumerated()), id: \.element.id) { i, s in VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) { Text("\(i + 1)").font(.light(18)).frame(width: 20); Text(s.goal.name).font(.plain(12)).foregroundStyle(Metro.dim); Spacer()
                    if s.goal.place { small("mappin.and.ellipse", stage.placing == .step(s.id) ? "click the ground" : "move the place") { stage.brush = nil; stage.placing = .step(s.id) } }
                    if i > 0 { small("arrow.up", "earlier") { stage.questEdit { $0.steps.swapAt(i, i - 1) } } }; small("trash", "remove") { stage.placing = nil; stage.questEdit { $0.steps.removeAll { $0.id == s.id } } } }
                field("what the game tells the player", s.text) { t in stage.questEdit { q in if let k = q.steps.firstIndex(where: { $0.id == s.id }) { q.steps[k].text = t } } }.font(.plain(12))
                HStack(spacing: 6) { if s.goal == .survive { number(s.amount ?? 60, 1...3600) { v, x in x.amount = v }; Text("seconds") } else { if s.goal == .lose { number(s.amount ?? 2, 1...6) { v, x in x.amount = v }; Text("stars") }; number(s.limit ?? 0, 0...3600) { v, x in x.limit = v == 0 ? nil : v }; Text((s.limit ?? 0) == 0 ? "no time limit" : "seconds to do it") } }.font(.plain(11)).foregroundStyle(Metro.dim).environment(\.step, s.id) } }
            VStack(alignment: .leading, spacing: 6) { Flat(title: "go to a place", icon: "mappin", color: Metro.faint) { stage.goal(.go) }; Flat(title: "take out this person", icon: "scope", color: Metro.faint) { stage.goal(.kill) }; Flat(title: "get in this car", icon: "car", color: Metro.faint) { stage.goal(.enter) }; Flat(title: "drive this car somewhere", icon: "road.lanes", color: Metro.faint) { stage.goal(.drive) }
                Flat(title: "bring this person somewhere", icon: "person.2", color: Metro.faint) { stage.goal(.bring) }; Flat(title: "pick up this object", icon: "shippingbox", color: Metro.faint) { stage.goal(.collect) }; Flat(title: "wreck this car", icon: "flame", color: Metro.faint) { stage.goal(.wreck) }; Flat(title: "take out every enemy", icon: "person.3", color: Metro.faint) { stage.goal(.clear) }; Flat(title: "stay alive for a while", icon: "timer", color: Metro.faint) { stage.goal(.survive) }; Flat(title: "lose the police", icon: "star", color: Metro.faint) { stage.goal(.lose) } }
            Text(stage.placing != nil ? "Click the ground in the city." : "Click someone, a car or an object in the city, then add a goal about it. GMod models and effects don't come along into the game.").font(.plain(11)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
        }.padding(.bottom, 20) }
    }
    private func number(_ v: Int, _ r: ClosedRange<Int>, _ set: @escaping (Int, inout Quest.Step) -> Void) -> some View { StepNumber(stage: stage, value: v, range: r, set: set) }
    private func small(_ icon: String, _ help: String, _ go: @escaping () -> Void) -> some View { Button(action: go) { Image(systemName: icon).frame(width: 22, height: 22) }.buttonStyle(Press()).help(help).accessibilityLabel(help) }
    private func field(_ hint: String, _ v: String, _ set: @escaping (String) -> Void) -> some View { TextField(hint, text: Binding { v } set: { set(String($0.prefix(160))) }).textFieldStyle(.plain).padding(6).background(Metro.faint) }
    private func weapons(_ now: Int, _ set: @escaping (Int) -> Void) -> some View { Picker("weapon", selection: Binding { now } set: { set($0) }) { ForEach(Quest.weapons, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().frame(width: 150) }
    private func read() { list = Quest.saved() }
    private func bring() {
        let p = NSOpenPanel(); p.allowedContentTypes = [Self.type]; p.message = "Choose a MacIV mission"; p.prompt = "Open"; guard p.runModal() == .OK, let u = p.url else { return }
        guard var q = Quest.read(u) else { stage.say("that file isn't a MacIV mission"); return }; q.id = UUID(); stage.open(quest: q); stage.saveQuest()
    }
    private func share() {
        guard let q = stage.questNow else { return }; let p = NSSavePanel(); p.allowedContentTypes = [Self.type]; p.nameFieldStringValue = q.title.replacingOccurrences(of: "/", with: "-"); p.message = "Anyone with MacIV and their own copy of GTA IV can open this file."; guard p.runModal() == .OK, let u = p.url else { return }
        do { try JSONEncoder().encode(q).write(to: u, options: .atomic); stage.say("saved \(u.lastPathComponent)") } catch { stage.say(error.localizedDescription) }
    }
}
#endif
