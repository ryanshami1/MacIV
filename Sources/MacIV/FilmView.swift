import SwiftUI

/// The strip under the view while making a scene: time runs left to right, with a row for the camera, what is said, and everyone in it.
struct FilmBar: View {
    @ObservedObject var stage: SandboxStage
    @ObservedObject var clock: FilmClock
    @State private var held: (UUID, Double)?
    private let names: CGFloat = 150
    var body: some View {
        if let f = stage.film {
            let lanes = Self.lanes(f.cues ?? [])
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Round(icon: clock.playing ? "pause.fill" : "play.fill", size: 38, help: clock.playing ? "pause (space)" : "play (space)") { stage.play() }
                    Text(String(format: "%.1f / %.0f s", clock.time, f.length)).monospacedDigit().frame(width: 92, alignment: .leading)
                    Round(icon: "minus", size: 24, help: "5 seconds shorter") { stage.filmEdit { f in let last = max(f.keys.values.flatMap { $0 }.map(\.time).max() ?? 0, f.shots.last?.time ?? 0, f.lines.map { $0.time }.max() ?? 0, f.cues?.map(\.time).max() ?? 0, 1); f.length = max(last, f.length - 5) }; stage.seek(clock.time) }
                    Round(icon: "plus", size: 24, help: "5 seconds longer") { stage.filmEdit { $0.length = min(600, $0.length + 5) } }
                    TextField("title", text: Binding { stage.film?.title ?? "" } set: { t in stage.rename(t) }).textFieldStyle(.plain).font(.light(18)).frame(width: 150)
                    Flat(title: "camera here", icon: "video") { stage.shoot() }.help("the film shows this view from this moment on")
                    Flat(title: "say", icon: "text.bubble", color: Metro.faint) { stage.say() }.help("add a subtitle at this moment")
                    if stage.picked != nil { Flat(title: "key", icon: "diamond", color: Metro.faint) { stage.keyHere() }.help("hold this position until now") }
                    selected(f); Spacer(minLength: 0)
                    if let e = clock.exporting { Text("saving \(Int(e * 100))%").monospacedDigit(); Round(icon: "xmark", size: 26, help: "stop") { stage.stopExport = true } } else { Flat(title: "save video", icon: "square.and.arrow.down", color: Metro.faint) { stage.exportFilm() } }
                    Flat(title: "done", color: Metro.faint) { stage.closeFilm() }
                }
                GeometryReader { g in let w = g.size.width - names - 12
                    ZStack(alignment: .topLeading) {
                        ScrollView { VStack(spacing: 2) {
                            row("camera", on: false, w, f.length, pick: {}) { ForEach(f.shots) { s in mark(s.id, s.time, w, f.length, icon: s.glide ? "arrow.right" : "video.fill", color: Metro.accent) } }
                            row("lines", on: false, w, f.length, pick: {}) { ForEach(f.lines) { l in Text(l.text).font(.plain(10)).lineLimit(1).padding(.horizontal, 4).frame(width: max(14, w * l.length / f.length), height: 18, alignment: .leading).background(stage.mark == l.id ? Metro.magenta : Metro.magenta.opacity(0.55)).offset(x: w * l.time / f.length).gesture(slide(l.id, l.time, w, f.length)) } }
                            ForEach(lanes.indices, id: \.self) { i in row(i == 0 ? "sounds" : "", on: false, w, f.length, pick: {}) { ForEach(lanes[i]) { q in let wide = max(10, w * min(q.length, f.length - q.time) / f.length); Text(q.title).font(.plain(10)).lineLimit(1).padding(.horizontal, 4).frame(width: wide, height: 18, alignment: .leading).background(stage.mark == q.id ? Metro.emerald : Metro.emerald.opacity(0.55)).contentShape(Rectangle()).offset(x: w * q.time / f.length).gesture(slide(q.id, q.time, w, f.length)).accessibilityLabel(String(format: "sound at %.1f seconds: %@", q.time, q.title)) } } }
                            ForEach(stage.things) { t in row(stage.name(t), on: stage.chosen == t.id, w, f.length, pick: { stage.chosen = t.id }) { ForEach(f.keys[t.id] ?? []) { k in mark(k.id, k.time, w, f.length, icon: "diamond.fill", color: .orange) { stage.chosen = t.id } } } }
                        } }
                        Rectangle().fill(.white).frame(width: 1.5).offset(x: names + w * clock.time / f.length).allowsHitTesting(false)
                    }
                }.frame(height: 128)
            }.font(.plain(13)).padding(.horizontal, 20).padding(.vertical, 10).background(Metro.panel).disabled(clock.exporting != nil && false)
        }
    }
    /// Sounds that overlap go on rows of their own.
    static func lanes(_ l: [Film.Cue]) -> [[Film.Cue]] {
        var out: [[Film.Cue]] = [[]]; for q in l.sorted(by: { $0.time < $1.time }) { if let i = out.firstIndex(where: { ($0.last.map { $0.time + $0.length } ?? 0) <= q.time + 0.01 }) { out[i].append(q) } else { out.append([q]) } }; return out
    }
    @ViewBuilder private func selected(_ f: Film) -> some View {
        if let m = stage.mark {
            if let s = f.shots.first(where: { $0.id == m }) { Pivot(items: [(false, "cut"), (true, "glide")], pick: Binding { s.glide } set: { g in stage.filmEdit { f in if let i = f.shots.firstIndex(where: { $0.id == m }) { f.shots[i].glide = g } } }, size: 13).help("jump to this view, or move to it from the one before") }
            if let l = f.lines.first(where: { $0.id == m }) { TextField("what is said", text: Binding { l.text } set: { t in stage.word(m, t) }).textFieldStyle(.plain).foregroundStyle(.black).padding(.horizontal, 8).frame(width: 220, height: 28).background(.white)
                Round(icon: "minus", size: 24, help: "shorter") { stage.filmEdit { f in if let i = f.lines.firstIndex(where: { $0.id == m }) { f.lines[i].length = max(0.5, f.lines[i].length - 0.5) } } }; Round(icon: "plus", size: 24, help: "longer") { stage.filmEdit { f in if let i = f.lines.firstIndex(where: { $0.id == m }) { f.lines[i].length += 0.5 } } } }
            if let q = f.cues?.first(where: { $0.id == m }) {
                Round(icon: "speaker.minus", size: 24, help: "quieter") { stage.cue { $0.volume = max(0.05, $0.volume / 1.25) } }; Text("\(Int((q.volume * 100).rounded()))%").monospacedDigit().frame(width: 40); Round(icon: "speaker.plus", size: 24, help: "louder") { stage.cue { $0.volume = min(4, $0.volume * 1.25) } }
                Round(icon: "minus", size: 24, help: "end sooner") { stage.cue { $0.length = max(0.2, min($0.length, f.length - $0.time) - ($0.length > 5 ? 1 : 0.25)) } }
                if let w = q.who, let t = stage.things.first(where: { $0.id == w }) { Flat(title: "from " + String(stage.name(t).prefix(16)), color: Metro.faint) { stage.cue { $0.who = nil } }.help("make it come from everywhere") } else { Flat(title: "from everywhere", color: Metro.faint) { if let t = stage.picked { stage.cue { $0.who = t.id } } else { stage.say("click someone first, then press this again") } }.help("make it come from whoever is chosen") }
            }
            Round(icon: "trash", size: 28, help: "remove this mark") { stage.removeMark() }
        }
    }
    private func row<C: View>(_ n: String, on: Bool, _ w: CGFloat, _ length: Double, pick: @escaping () -> Void, @ViewBuilder _ marks: () -> C) -> some View {
        HStack(spacing: 0) {
            Button(action: pick) { Text(n).font(.plain(12)).lineLimit(1).foregroundStyle(on ? .white : Metro.dim).frame(width: names - 8, height: 20, alignment: .leading) }.buttonStyle(.plain).padding(.trailing, 8)
            ZStack(alignment: .leading) { Rectangle().fill(on ? Color.white.opacity(0.17) : Metro.faint).contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { v in if clock.playing { stage.play() }; stage.mark = nil; stage.seek(Double(v.location.x / w) * length) }); marks() }.frame(width: w, height: 20)
        }
    }
    private func slide(_ id: UUID, _ time: Double, _ w: CGFloat, _ length: Double, _ also: @escaping () -> Void = {}) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { v in if clock.playing { stage.play() }; if held?.0 != id { held = (id, time); stage.mark = id; also(); stage.seek(time); stage.push() }; if abs(v.translation.width) > 3 { stage.slide(id, held!.1 + Double(v.translation.width / w) * length) } }.onEnded { _ in held = nil; stage.keep() }
    }
    private func mark(_ id: UUID, _ time: Double, _ w: CGFloat, _ length: Double, icon: String, color: Color, _ also: @escaping () -> Void = {}) -> some View {
        Image(systemName: icon).font(.system(size: 11)).foregroundStyle(stage.mark == id ? .white : color).frame(width: 18, height: 20).contentShape(Rectangle()).offset(x: w * time / length - 9).gesture(slide(id, time, w, length, also)).accessibilityLabel(String(format: "mark at %.1f seconds", time))
    }
}
/// What is being said, over the picture.
struct FilmLine: View { let stage: SandboxStage; @ObservedObject var clock: FilmClock
    var body: some View { if let t = stage.film?.line(clock.time) { Text(t).font(.system(size: 22)).multilineTextAlignment(.center).shadow(color: .black, radius: 3).shadow(color: .black, radius: 2).padding(.horizontal, 80).allowsHitTesting(false) } } }
/// Saved scenes, in the side panel.
struct SceneList: View {
    @ObservedObject var stage: SandboxStage; let find: String
    @State private var films: [Film] = []
    @State private var gone: Film?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Flat(title: "new scene", icon: "plus") { stage.open(nil) }
            Text(stage.film == nil ? "Starts with what is in the sandbox now." : "Move the time, then move people and cars: they get there by themselves.").font(.plain(11)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            ScrollView { LazyVStack(spacing: 0) { ForEach(films.filter { find.isEmpty || $0.title.lowercased().contains(find) }) { f in HStack(spacing: 0) { Row(title: f.title, detail: "\(Int(f.length)) s   \(f.things.count) in it   \(f.shots.count) shots", on: stage.film?.id == f.id) { if stage.film?.id != f.id { stage.open(f) } }; Button { gone = f } label: { Image(systemName: "trash").foregroundStyle(Metro.dim).frame(width: 30, height: 44) }.buttonStyle(Press()).help("move to the Trash").accessibilityLabel("remove \(f.title)") } } } }
        }.onAppear(perform: read).onChange(of: stage.film?.id) { read() }.onChange(of: stage.film?.title) { read() }
            .alert("Move “\(gone?.title ?? "")” to the Trash?", isPresented: Binding { gone != nil } set: { if !$0 { gone = nil } }) { Button("Move to Trash", role: .destructive) { if let f = gone { stage.trash(f); read() } }; Button("Cancel", role: .cancel) {} }
    }
    private func read() { stage.saveFilm(); films = Film.saved(stage.filmFolder) }
}
