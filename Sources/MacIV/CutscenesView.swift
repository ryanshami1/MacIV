import SwiftUI

struct CutscenesView: View {
    @EnvironmentObject var model: AppModel
    @State private var text = ""; private var ep: Episode? { model.episode }
    private var list: [AppModel.SceneInfo] { let q = text.lowercased(); return model.scenes.filter { (ep == nil || $0.cut.episode == ep) && (q.isEmpty || $0.find.contains(q)) } }
    var body: some View {
        Split(open: model.scenes.contains { $0.id == model.scene }, close: { model.scene = nil }) {
            VStack(alignment: .leading, spacing: 10) {
                Search(hint: "name, character or line", text: $text)
                Pivot(items: [(Episode?.none, "all"), (.iv, "iv"), (.tlad, "damned"), (.tbogt, "gay tony")], pick: $model.episode)
                let l = list
                ScrollViewReader { r in
                    ScrollView { LazyVStack(spacing: 0) { ForEach(l) { s in Row(title: s.cut.name, detail: s.cut.file.duration.clock + "  " + s.cast, on: model.scene == s.id) { model.scene = s.id }.id(s.id) } } }
                        .onAppear { if let s = model.scene { r.scrollTo(s, anchor: .center) } }
                }
                Text("\(l.count) cutscenes").font(.plain(11)).foregroundStyle(Metro.dim)
            }
        } detail: {
            if let s = model.scenes.first(where: { $0.id == model.scene }) { SceneDetail(info: s).id(s.id).arrive(50) }
            else { Text("pick a cutscene").font(.light(26)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }
}

struct SceneDetail: View {
    @EnvironmentObject var model: AppModel
    let info: AppModel.SceneInfo
    private struct Thing: Identifiable { let id: String, name: String, kind: GameLibrary.ModelKind }
    private var things: [Thing] { var seen = Set<String>(); return info.cut.file.sections.flatMap(\.models).filter { seen.insert($0.model.lowercased()).inserted }.map { Thing(id: $0.model, name: People.name($0.model, info.cut.episode), kind: model.lib.kind($0, info.cut.episode)) } }
    var body: some View {
        let c = info.cut, f = c.file, t = things
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            Text(c.name).font(.system(size: 54, weight: .thin)); Text(c.episode.title).font(.plain(14)).foregroundStyle(Metro.dim).padding(.top, -14)
            Flow(gap: 8) {
                Tile(title: "play", value: f.duration.clock, icon: "play.fill", color: Metro.cobalt) { model.play(c) }
                #if os(macOS)
                if c.parent == nil, Play.app != nil { Tile(title: "play in the game", value: "", icon: "gamecontroller", color: Metro.magenta) { model.playInGame(c) }.help("opens Liberty Pro Max and plays this scene there") }
                #else
                KeepTile(cut: c)
                #endif
                fact("\(f.sections.count)", f.sections.count == 1 ? "part" : "parts", "square.stack")
                fact("\(Set(f.sections.map(\.camera)).count)", "camera", "video")
                fact("\(Set(f.sections.flatMap(\.lights)).count)", "lights", "lightbulb")
                fact(c.sound.isEmpty ? "none" : "yes", "sound", c.sound.isEmpty ? "speaker.slash" : "speaker.wave.2")
            }
            if let p = c.parent { Text("This is a piece of \(p) and uses its sound.").foregroundStyle(Metro.dim) }
            if c.sound.isEmpty { Text("The game has no sound track for this one.").foregroundStyle(Metro.dim) }
            ForEach([(GameLibrary.ModelKind.character, "characters", Metro.cyan), (.vehicle, "vehicles", Metro.orange), (.prop, "props", Metro.steel)], id: \.1) { k, title, color in
                let l = t.filter { $0.kind == k }
                if !l.isEmpty { Heading(title); Flow { ForEach(l) { x in Text(x.name).font(.plain(13)).padding(.horizontal, 10).padding(.vertical, 7).background(color).help(x.id) } } }
            }
            #if os(macOS)
            HStack(spacing: 8) {
                if !c.sound.isEmpty { Flat(title: "export sound", icon: "square.and.arrow.down", color: Metro.emerald) { let lib = model.lib!; model.export { d in try Exporter.check(d, lib); guard let s = Sound.timeline(c) else { return "the sound couldn't be read" }; try s.wav.write(to: d.appendingPathComponent(Exporter.safe(c.name) + ".wav")); return "saved \(c.name).wav" } } }
                if !info.lines.isEmpty { Flat(title: "export subtitles", icon: "square.and.arrow.down", color: Metro.violet) { let lib = model.lib!, l = info.lines; model.export { d in try Exporter.check(d, lib); try Self.srt(l).write(to: d.appendingPathComponent(Exporter.safe(c.name) + ".srt"), atomically: true, encoding: .utf8); return "saved \(c.name).srt" } } }
            }.padding(.top, 8)
            #endif
            Heading("subtitles")
            if info.lines.isEmpty { Text(f.subtitles.isEmpty ? "none in this scene" : "the game's text file has no words for this scene").foregroundStyle(Metro.dim) }
            LazyVStack(alignment: .leading, spacing: 5) { ForEach(Array(info.lines.enumerated()), id: \.offset) { _, l in HStack(alignment: .top, spacing: 14) { Text(l.0.start.clock).foregroundStyle(Metro.dim).monospacedDigit().frame(width: 40, alignment: .leading); Text(l.1).textSelection(.enabled) } } }
        }.font(.plain(14)).foregroundStyle(.white).padding(.horizontal, Split<EmptyView, EmptyView>.edge).padding(.bottom, 40).frame(maxWidth: .infinity, alignment: .leading) }
    }
    private func fact(_ v: String, _ t: String, _ icon: String) -> some View { VStack(alignment: .leading, spacing: 0) { Image(systemName: icon).font(.light(20)); Spacer(); Text(v).font(.light(28)); Text(t).font(.plain(14)) }.padding(14).frame(width: 110, height: 150, alignment: .leading).background(Metro.faint).accessibilityElement(children: .combine) }
    nonisolated static func srt(_ l: [(Subtitle, String)]) -> String {
        func s(_ t: Double) -> String { let m = Int((t * 1000).rounded()); return String(format: "%02d:%02d:%02d,%03d", m / 3_600_000, m / 60000 % 60, m / 1000 % 60, m % 1000) }
        return l.enumerated().map { "\($0 + 1)\n\(s($1.0.start)) --> \(s($1.0.start + $1.0.length))\n\($1.1)\n" }.joined(separator: "\n")
    }
}
/// Wrapping row.
struct Flow: Layout { var gap: CGFloat = 6
    private func run(_ w: CGFloat, _ s: Subviews) -> (CGSize, [CGPoint]) { var x: CGFloat = 0, y: CGFloat = 0, h: CGFloat = 0, p: [CGPoint] = [], m: CGFloat = 0
        for v in s { let z = v.sizeThatFits(.unspecified); if x > 0, x + z.width > w { x = 0; y += h + gap; h = 0 }; p.append(.init(x: x, y: y)); x += z.width + gap; h = max(h, z.height); m = max(m, x) }; return (.init(width: min(w, m), height: y + h), p) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { run(proposal.width ?? 600, subviews).0 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { for (v, p) in zip(subviews, run(b.width, subviews).1) { v.place(at: .init(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) } }
}

#if os(macOS)
struct PlayerView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var player: CutscenePlayer
    var body: some View { PlayerShell(player: player, photo: player.photo) }
}
private struct PlayerShell: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var player: CutscenePlayer
    @ObservedObject var photo: PhotoMode
    @State private var light = false; @State private var casting = false
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) { if casting, !photo.on, player.status == nil { CastPanel(player: player) { casting = false } }
            ZStack(alignment: .bottom) {
                Color.black
                if let s = player.status { VStack { if s.hasPrefix("loading") { Loading(text: s) } else { Text(s).font(.light(22)).foregroundStyle(.white).padding(40) } }.frame(maxWidth: .infinity, maxHeight: .infinity) }
                else { SceneView(source: player, clear: Stage.clear) }
                if photo.on { PhotoBar(photo: photo) } else {
                    if player.showText, !player.line.isEmpty { Text(player.line).font(.system(size: 22, weight: .medium)).multilineTextAlignment(.center).foregroundStyle(.white).shadow(color: .black, radius: 2, x: 1, y: 1).padding(.horizontal, 80).padding(.bottom, 26).allowsHitTesting(false) }
                    if player.free { Text("drag to look   W A S D to move   Q E down and up   shift faster   scroll sets speed").font(.plain(12)).foregroundStyle(.white).padding(8).background(Color.black.opacity(0.65)).frame(maxHeight: .infinity, alignment: .top).padding(.top, 34).allowsHitTesting(false) }
                    HStack(spacing: 14) { Round(icon: "arrow.left", help: "back") { model.stop() }; Text(player.cut.name).font(.light(26)).shadow(color: .black, radius: 3) }.foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(.leading, 24).padding(.top, 38)
                }
            }.clipped() }
            if !photo.on {
                if let c = player.clip { ClipBar(player: player, clip: c) }
                HStack(spacing: 14) {
                    Round(icon: player.playing ? "pause.fill" : "play.fill", size: 42, help: player.playing ? "pause" : "play") { player.toggle() }
                    Text(player.shown.clock).monospacedDigit().frame(width: 40, alignment: .trailing)
                    Scrub(value: player.shown, total: player.duration, marked: player.clip.map { ($0.start, $0.end) }) { player.seek($0) }
                    Text(player.duration.clock).monospacedDigit().foregroundStyle(Metro.dim)
                    Pivot(items: [(0.25, "¼×"), (0.5, "½×"), (1.0, "1×"), (2.0, "2×")], pick: $player.speed)
                    Rectangle().fill(Metro.faint).frame(width: 1, height: 26)
                    Pivot(items: [(false, "scene camera"), (true, "free camera")], pick: $player.free)
                    Round(icon: "scissors", on: player.clip != nil, help: "save a clip as a video") { if player.clip == nil { player.openClip() } else { player.clip = nil } }
                    Round(icon: "camera", help: "photo mode (P)") { player.openPhoto() }
                    Round(icon: "person.2", on: casting || !player.parts.isEmpty, help: "who plays whom") { casting.toggle() }
                    Round(icon: "sun.max", on: player.effects, help: "light and weather") { light.toggle() }.popover(isPresented: $light, arrowEdge: .top) { LightPanel(player: player) }
                    Round(icon: "captions.bubble", on: player.showText, help: "subtitles") { player.showText.toggle() }
                    Round(icon: player.silent || player.muted ? "speaker.slash" : "speaker.wave.2", on: !player.muted && !player.silent, help: player.silent ? "the game has no sound for this scene" : "sound") { player.muted.toggle() }
                }.font(.plain(13)).foregroundStyle(.white).padding(.horizontal, 20).frame(height: 66).background(Metro.panel).disabled(player.stage == nil || player.saving != nil || player.clip?.recording == true)
            }
        }
    }
}
/// The people of the scene, and everyone who can play the chosen one.
private struct CastPanel: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var player: CutscenePlayer; let done: () -> Void
    @State private var part: String?; @State private var text = ""; @State private var all: [Candidate]?
    private func name(_ a: Actor) -> String { a.model == "player" ? People.name("player", a.episode) : SandboxStage.person(a.model) }
    private func name(_ m: String) -> String { name(Actor(m, player.cut.episode)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let part {
                Text("who plays \(name(part))?").font(.light(24)); Search(hint: "search", text: $text)
                if let all { let q = text.lowercased(), l = q.isEmpty ? all : all.filter { $0.title.contains(q) || $0.detail.lowercased().contains(q) }
                    ScrollView { LazyVStack(spacing: 0) {
                        if q.isEmpty { Row(title: name(part), detail: "as usual", on: player.parts[part] == nil) { player.give(part, to: nil) } }
                        ForEach(l) { c in Row(title: c.title, detail: c.detail + (c.talks ? "" : "   the face stays still"), on: player.parts[part] == c.who) { player.give(part, to: c.who) } }
                    } }; if l.isEmpty { Text("Nobody has that name.").foregroundStyle(Metro.dim) }
                } else { Loading(text: "reading the characters"); Spacer() }
                HStack(spacing: 10) { Flat(title: "back") { self.part = nil; text = "" }; if player.dressing { Text("getting ready").foregroundStyle(Metro.dim) } }
            } else {
                Text("who plays whom").font(.light(24)); Text("Click someone to give their part to somebody else. It stays that way in this scene, in its photos and in its videos. The game isn't changed.").font(.plain(12)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
                let l = Casting.people(player.cut, model.lib); if l.isEmpty { Text("There are no people in this scene.").foregroundStyle(Metro.dim) }
                ScrollView { LazyVStack(spacing: 0) { ForEach(l, id: \.self) { p in Row(title: name(p), detail: player.parts[p].map { "played by " + name($0) } ?? "plays their own part", on: player.parts[p] != nil) { part = p } } } }
                HStack(spacing: 8) { Flat(title: "done", action: done); if !player.parts.isEmpty { Flat(title: "everyone as usual", color: Metro.faint) { player.give(nil, to: nil) } } }
            }
        }.font(.plain(13)).foregroundStyle(.white).padding(.horizontal, 20).padding(.top, 40).padding(.bottom, 16).frame(width: 320).frame(maxHeight: .infinity, alignment: .topLeading).background(Metro.panel)
            .task { let lib = model.lib!; all = await Task.detached(priority: .userInitiated) { Casting.all(lib) }.value }
    }
}
private struct LightPanel: View {
    @ObservedObject var player: CutscenePlayer
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Pivot(items: [(true, "city light"), (false, "plain light")], pick: $player.effects)
            if player.effects {
                HStack(spacing: 10) { Text(String(format: "%02d:%02d", Int(player.hour) % 24, Int(player.hour * 60) % 60)).monospacedDigit().frame(width: 42); Scrub(value: Double(player.hour), total: 23.99) { player.hour = Float($0) }.accessibilityLabel("time of day").frame(width: 300) }
                Pivot(items: Weather.allCases.map { ($0, $0.title) }, pick: $player.weather, size: 13)
                Text(player.own ? "This scene keeps its own time and weather." : "The game's files don't say when a scene plays, so pick a time you like. MacIV remembers it for this scene.").font(.plain(11)).foregroundStyle(Metro.dim)
                HStack(spacing: 8) { Flat(title: "use for all scenes", color: Metro.faint) { player.useEverywhere() }; Flat(title: "back to usual", color: Metro.faint) { player.forgetSky() } }.disabled(!player.own).opacity(player.own ? 1 : 0.4)
            } else { Text("The same even light everywhere, without shadows, sky or sea.").font(.plain(11)).foregroundStyle(Metro.dim) }
        }.font(.plain(13)).foregroundStyle(.white).padding(18).frame(width: 430, alignment: .leading).background(Metro.panel)
    }
}
/// Start, end and camera of the piece to save.
private struct ClipBar: View {
    @ObservedObject var player: CutscenePlayer; let clip: Clip
    private func at(_ t: Double) -> String { t.clock + String(format: ".%d", Int(t * 10) % 10) }
    var body: some View {
        HStack(spacing: 10) {
            if let s = player.saving {
                Text("saving the video").frame(width: 120, alignment: .leading); GeometryReader { g in ZStack(alignment: .leading) { Rectangle().fill(Metro.faint); Rectangle().fill(Metro.accent).frame(width: g.size.width * s) } }.frame(height: 6); Text("\(Int(s * 100))%").monospacedDigit().frame(width: 40); Flat(title: "stop", color: Metro.faint) { player.stopSaving = true }
            } else {
                Flat(title: "start here  \(at(clip.start))", icon: "arrow.right.to.line", color: Metro.faint) { player.markStart() }.disabled(clip.recording); Flat(title: "end here  \(at(clip.end))", icon: "arrow.left.to.line", color: Metro.faint) { player.markEnd() }.disabled(clip.recording)
                Flat(title: clip.recording ? "stop recording" : clip.flight.isEmpty ? "fly the camera" : "fly again", icon: clip.recording ? "stop.fill" : "record.circle", color: clip.recording ? .red : Metro.faint) { player.fly() }
                Text(player.note.isEmpty ? clip.recording ? "fly now, it stops by itself" : !clip.flight.isEmpty ? "your own camera" : player.free ? "the free camera, standing still" : "the scene's camera" : player.note).foregroundStyle(Metro.dim).lineLimit(1)
                Spacer(minLength: 0); Pivot(items: [(720, "720p"), (1080, "1080p"), (2160, "4K")], pick: Binding { clip.height } set: { player.clip?.height = $0 }, size: 13)
                Flat(title: "save video", icon: "square.and.arrow.down") { player.saveClip() }.disabled(clip.recording); Round(icon: "xmark", size: 28, help: "close") { player.clip = nil }.disabled(clip.recording)
            }
        }.font(.plain(13)).foregroundStyle(.white).padding(.horizontal, 20).frame(height: 50).background(Color(red: 0.09, green: 0.09, blue: 0.1))
    }
}
#endif
