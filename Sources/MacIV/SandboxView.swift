import MetalKit
import SwiftUI

/// Shows either the whole sandbox or, in photo mode, nothing but the picture.
struct SandboxShell<V: View>: View {
    @ObservedObject var photo: PhotoMode; let stage: SandboxStage; @ViewBuilder let full: () -> V
    var body: some View { if photo.on { ZStack { SceneView(source: stage, clear: Stage.clear); PhotoBar(photo: photo) } } else { full() } }
}
#if os(macOS)
/// The whole window: the city, with a flat panel for adding things and a bar for the time and weather.
struct SandboxView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var stage: SandboxStage
    @State private var panel = true
    @State private var sure = false
    @State private var map = false
    @AppStorage("sandboxMap") private var small = true
    var body: some View { SandboxShell(photo: stage.photo, stage: stage) { full } }
    private var full: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ZStack {
                    Color.black
                    SceneView(source: stage, clear: Stage.clear)
                    if stage.chosen != nil || stage.quest != nil { StageMarks(stage: stage) }
                    if let s = stage.status { if s.hasPrefix("loading") { Loading(text: s).background(Metro.back) } else { Text(s).font(.light(22)).padding(40).frame(maxWidth: .infinity, maxHeight: .infinity).background(Metro.back) } }
                    HStack(alignment: .top, spacing: 14) {
                        Round(icon: "arrow.left", help: "back") { model.leaveSandbox() }
                        VStack(alignment: .leading, spacing: 2) { Text(stage.place.lowercased()).font(.light(26)); if !stage.note.isEmpty { Text(stage.note).font(.plain(12)) } }.shadow(color: .black, radius: 3).allowsHitTesting(false)
                        Spacer(); if stage.film == nil, stage.quest == nil, stage.status == nil, Play.app != nil { Round(icon: "gamecontroller", help: "play here in the game, with all weapons and cheats. rumour has it four typed letters do more") { if let q = stage.roam { model.playInGame(sandbox: q, stage.episode) } else { stage.say("move closer to the ground first") } } }; if stage.status == nil, stage.quest == nil { Round(icon: "camera", help: "photo mode (P)") { stage.openPhoto() } }; Round(icon: "map", on: small, help: "small map") { small.toggle() }; Round(icon: "sidebar.right", on: panel, help: "panel") { panel.toggle() }
                    }.padding(.horizontal, 24).padding(.top, 38).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    if small, stage.status == nil { MiniMap(stage: stage, map: stage.radar) { map = true }.padding(.leading, 22).padding(.bottom, 18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading) }
                    VStack(spacing: 10) {
                        if stage.film != nil { FilmLine(stage: stage, clock: stage.reel) }
                        if stage.city != nil, let b = stage.brick { BrickBar(stage: stage, b: b) } else if let t = stage.picked { WhileStill(clock: stage.reel) { ThingBar(stage: stage, t: t) } }
                        else { Text(stage.film != nil && stage.brush == nil ? "click someone, move the time, then drag them where they should be by then" : stage.brush.map { "click where to put \($0.title)   esc to stop" } ?? (stage.walking ? "drag to look   W A S D to walk   shift to run   space to jump   G to fly" : "drag to look   W A S D to move   Q E down and up   shift faster   scroll sets speed   G to walk")).font(.plain(12)).padding(8).background(Color.black.opacity(0.6)).allowsHitTesting(false) }
                    }.padding(.bottom, 14).frame(maxHeight: .infinity, alignment: .bottom)
                    if map { BigMap(stage: stage, map: stage.radar) { map = false } }
                }.clipped()
                if panel { SandboxPanel(stage: stage, game: model.choices, gmod: model.gmod, gmodNote: model.gmodNote, bring: model.pickGmod, bringSound: model.pickSound, moves: model.moves, readMoves: model.readMoves).frame(width: 290).background(Metro.panel) }
            }
            if stage.film != nil { FilmBar(stage: stage, clock: stage.reel) }
            HStack(spacing: 14) {
                if stage.film == nil { Round(icon: stage.flowing ? "pause.fill" : "play.fill", size: 42, help: stage.flowing ? "stop the clock" : "let time pass") { stage.flowing.toggle() } }
                Text(String(format: "%02d:%02d", Int(stage.hour) % 24, Int(stage.hour * 60) % 60)).monospacedDigit().frame(width: 42)
                Scrub(value: stage.hour, total: 23.99) { stage.hour = $0 }.accessibilityLabel("time of day").frame(minWidth: 120)
                Pivot(items: Weather.allCases.map { ($0, $0.title) }, pick: $stage.weather, size: 13)
                Rectangle().fill(Metro.faint).frame(width: 1, height: 26)
                if stage.film == nil, stage.quest == nil { Pivot(items: [(false, "fly"), (true, "walk")], pick: $stage.walking) }
                Round(icon: "figure.walk", on: stage.alive, help: "traffic and people") { stage.alive.toggle() }
                Round(icon: stage.hearing ? "speaker.wave.2" : "speaker.slash", on: stage.hearing, help: "sound") { stage.hearing.toggle() }
                Round(icon: "sun.max", on: stage.effects, help: "shadows and reflections") { stage.effects.toggle() }
                Round(icon: "arrow.uturn.backward", help: "undo") { stage.undoLast() }
                Round(icon: "trash", help: "remove everything you added") { sure = true }.disabled(stage.things.isEmpty || stage.city != nil)
            }.font(.plain(13)).padding(.horizontal, 20).frame(height: 66).background(Metro.panel)
        }.foregroundStyle(.white).dropDestination(for: URL.self) { u, _ in let s = u.filter { Shelf.playable.contains($0.pathExtension.lowercased()) }, g = u.filter { !s.contains($0) }; if !s.isEmpty { model.bringSounds(s) }; if !g.isEmpty { model.bringGmod(g) }; return true }
            .alert("Remove everything you added?", isPresented: $sure) { Button("Remove", role: .destructive) { stage.clear() }; Button("Cancel", role: .cancel) {} } message: { Text("Undo brings it back while the sandbox is open.") }
    }
}
#endif
/// What can be done with the chosen car, person or object.
struct ThingBar: View {
    #if os(macOS)
    @EnvironmentObject var model: AppModel
    #endif
    @ObservedObject var stage: SandboxStage; let t: Thing
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if t.kind == .person { Pivot(items: Act.all.map { ($0.id, $0.id) }, pick: Binding { t.act } set: { a in stage.edit { $0.act = a } }, size: 14); if t.act.contains("/") { Text(t.act).font(.plain(11)).foregroundStyle(Metro.dim) } }
            if t.kind == .car || Crowd.isJet(t.model), stage.film == nil { let flies = stage.crowd.flies(t); HStack(spacing: 14) { Pivot(items: [("park", "parked"), ("auto", flies ? "flies by itself" : "drives by itself"), ("path", "my path")], pick: Binding { t.drive ?? "park" } set: { stage.drive($0) }, size: 14); if t.drive == "path" { if stage.drawing { Flat(title: flies ? "fly" : "drive", icon: "play.fill") { stage.finishPath() } } else { Flat(title: "new path", color: Metro.faint) { stage.clearPath() } } } }
                if stage.drawing { Text(flies ? "click the places it should fly over, one by one. A helicopter lands on the last one, or goes round and round if that is near the start." : "click the road where the car should go, point by point. End near the start to go round and round.").font(.plain(11)) } }
            if stage.posing { Text("drag a dot to move that limb. Scroll to twist it. esc when done.").font(.plain(11)) }
            HStack(spacing: 10) {
                Round(icon: "rotate.left", help: "turn left (R)") { stage.turn(.pi / 12) }; Round(icon: "rotate.right", help: "turn right (shift R)") { stage.turn(-.pi / 12) }
                Round(icon: "arrow.up", help: "raise") { stage.edit { $0.z += 0.1 } }; Round(icon: "arrow.down", help: "lower") { stage.edit { $0.z -= 0.1 } }
                if t.kind == .person { Round(icon: "figure.arms.open", on: stage.posing, help: "move single limbs") { stage.posing.toggle() }; if t.limbs != nil { Round(icon: "arrow.counterclockwise", help: "let the animation move every limb again") { stage.resetPose() } } }
                #if os(macOS)
                if t.kind == .person, stage.film != nil || t.limbs != nil { Round(icon: "figure.walk.motion", help: "save this as a movement for the game's animations") { model.keepMovement(stage) } }
                #endif
                if t.kind == .car || t.kind == .person { Round(icon: t.kind == .car ? "paintbrush" : "tshirt", help: t.kind == .car ? "another colour" : "other clothes") { stage.restyle() } }
                Round(icon: "plus.square.on.square", help: "copy") { stage.copy() }; Round(icon: "trash", help: "remove (delete)") { stage.remove() }; Round(icon: "xmark", help: "done (esc)") { stage.chosen = nil }
            }
        }.padding(12).background(Color.black.opacity(0.7))
    }
}

/// Hidden while a scene plays.
private struct WhileStill<C: View>: View { @ObservedObject var clock: FilmClock; @ViewBuilder let content: () -> C; var body: some View { if !clock.playing, clock.exporting == nil { content() } } }

struct SandboxPanel: View {
    let stage: SandboxStage, game: [Thing.Kind: [Choice]], gmod: [Thing.Kind: [Choice]], gmodNote: String, bring: () -> Void, bringSound: () -> Void, moves: [String], readMoves: () -> Void
    enum Tab: String { case car, person, object, effect, place, move, scene, sound, quest, city }
    /// Which list is open at first.
    static var first = Tab.car
    @State private var tab = SandboxPanel.first
    @State private var text = ""
    @State private var brush: String?
    @AppStorage("sandboxGmod") private var other = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Pivot(items: [(Tab.car, "cars"), (.person, "people"), (.object, "objects"), (.effect, "effects")], pick: $tab, size: 15)
            #if os(macOS)
            Pivot(items: [(Tab.place, "places"), (.move, "moves"), (.scene, "scenes")], pick: $tab)
            Pivot(items: [(Tab.sound, "sounds"), (.quest, "missions"), (.city, "city")], pick: $tab)
            #else
            Pivot(items: [(Tab.place, "places"), (.move, "moves")], pick: $tab)
            #endif
            if !(tab == .quest && stage.quest != nil) { Search(hint: tab == .place ? "neighbourhood" : tab == .move ? "walk, sit, fight, wave" : tab == .sound ? "words, or a name" : "search", text: $text) }; let q = text.lowercased()
            if tab == .place {
                Pivot(items: [(Episode.iv, "iv"), (.tlad, "damned"), (.tbogt, "gay tony")], pick: Binding { stage.episode } set: { stage.episode = $0 }, size: 13)
                ScrollView { LazyVStack(spacing: 0) { ForEach(stage.spots.filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.area.contains(q) }) { s in Row(title: s.title, detail: s.area, on: false) { stage.go(s) } } } }
            } else if tab == .scene { SceneList(stage: stage, find: q)
            } else if tab == .quest {
                #if os(macOS)
                QuestList(stage: stage, find: q)
                #endif
            } else if tab == .city {
                #if os(macOS)
                CityPanel(stage: stage, find: q)
                #endif
            } else if tab == .sound { SoundList(stage: stage, find: q, bring: bringSound)
            } else if tab == .move {
                let l = moves.filter { m in q.split(separator: " ").allSatisfy { m.contains($0) } }; Text(moves.isEmpty ? "reading the animations" : "click a person, then pick what they do").font(.plain(11)).foregroundStyle(Metro.dim)
                ScrollView { LazyVStack(spacing: 0) { ForEach(l, id: \.self) { m in let i = m.lastIndex(of: "/") ?? m.startIndex; Row(title: m[m.index(after: i)...].replacingOccurrences(of: "_", with: " "), detail: String(m[..<i]), on: false) { if stage.picked?.kind == .person { stage.edit { $0.act = m } } else { stage.say("click a person first") } } } } }.onAppear(perform: readMoves)
                Text("\(l.count) animations").font(.plain(11)).foregroundStyle(Metro.dim)
            } else {
                #if os(macOS)
                if tab != .effect { HStack { Pivot(items: [(false, "gta iv"), (true, "gmod")], pick: $other, size: 13); Spacer(); if other { Button(action: bring) { Image(systemName: "plus") }.buttonStyle(Press()).help("import a GMod addon, model or folder").accessibilityLabel("import") } } }
                #endif
                let lists = other && tab != .effect ? gmod : game, k: Thing.Kind = tab == .car ? .car : tab == .person ? .person : tab == .effect ? .effect : .object, l = (lists[k] ?? []).filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.model.contains(q) || (other && $0.detail.lowercased().contains(q)) }
                if other, !gmodNote.isEmpty { Text(gmodNote).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true) } else if lists.isEmpty { Text("reading the lists").foregroundStyle(Metro.dim) }
                if ["phys", "gravity gun", "tool gun", "toolgun", "spawn menu", "spawnmenu", "garry"].contains(where: { q.hasPrefix($0) }) { Text("you won't find that in a list. close the search, look at the street and type what this list is called").foregroundStyle(Metro.accent).fixedSize(horizontal: false, vertical: true) }
                ScrollView { LazyVStack(spacing: 0) { ForEach(l) { c in Row(title: c.title, detail: c.detail, on: brush == c.id) { stage.brush = brush == c.id ? nil : c } } } }
                Text("\(l.count) to choose from").font(.plain(11)).foregroundStyle(Metro.dim).help(other ? "they would rather be out there, where someone types their name" : "")
            }
        }.padding(.horizontal, 14).padding(.top, Split<EmptyView, EmptyView>.panelTop).padding(.bottom, 10).onReceive(stage.$brush) { brush = $0?.id }.onChange(of: tab) { text = ""; if tab != .city, stage.city != nil { stage.editCity(false) } }
    }
}
