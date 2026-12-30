import SwiftUI

/// A round pad under the thumb that works the same keys as on the Mac: a little for walking, all the way for running.
struct Stick: View {
    let source: SceneSource; @State private var at = CGSize.zero; private let r: CGFloat = 56
    var body: some View {
        ZStack { Circle().fill(Color.black.opacity(0.35)); Circle().stroke(.white.opacity(0.7), lineWidth: 1.6); Circle().fill(.white.opacity(0.85)).frame(width: 46, height: 46).offset(at) }.frame(width: r * 2, height: r * 2).contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in let x = g.location.x - r, y = g.location.y - r, d = max(1, hypot(x, y)), k = min(1, r / d); at = CGSize(width: x * k, height: y * k); press(at) }.onEnded { _ in at = .zero; press(.zero) })
            .onDisappear { press(.zero) }.accessibilityLabel("move")
    }
    private func press(_ s: CGSize) { let far = hypot(s.width, s.height) > r * 0.92, t = r * 0.3; for (k, on) in [(UInt16(13), s.height < -t), (1, s.height > t), (0, s.width < -t), (2, s.width > t)] { _ = source.key(k, down: on, shift: far) } }
}
/// Works as long as it is held.
struct Hold: View { let icon: String, key: UInt16, help: String, source: SceneSource; @State private var on = false
    var body: some View { Image(systemName: icon).font(.system(size: 18)).frame(width: 48, height: 48).foregroundStyle(on ? .black : .white).background(Circle().fill(on ? .white : Color.black.opacity(0.35))).overlay(Circle().stroke(.white.opacity(0.7), lineWidth: 1.6)).contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !on { on = true; _ = source.key(key, down: true, shift: false) } }.onEnded { _ in on = false; _ = source.key(key, down: false, shift: false) }).onDisappear { _ = source.key(key, down: false, shift: false) }.accessibilityLabel(help).accessibilityAddTraits(.isButton) } }
/// Walking or flying with both thumbs.
struct Pads: View { let source: SceneSource; var walks = false
    var body: some View { HStack(alignment: .bottom) { Stick(source: source); Spacer(); VStack(spacing: 10) { if walks { Hold(icon: "arrow.up.to.line", key: 49, help: "jump", source: source) } else { Hold(icon: "chevron.up", key: 14, help: "up", source: source); Hold(icon: "chevron.down", key: 12, help: "down", source: source) } } } } }

struct TouchPhoto: View { @ObservedObject var photo: PhotoMode
    var body: some View { VStack(spacing: 10) {
        Text(photo.note.isEmpty ? "tap something to focus on it" : photo.note).font(.plain(12)).padding(8).background(Color.black.opacity(0.6)).allowsHitTesting(false)
        VStack(spacing: 6) {
            HStack { Text("zoom").frame(width: 40, alignment: .leading); Scrub(value: Double(75 - photo.fov), total: 67) { photo.fov = 75 - Float($0) }; Text("blur").frame(width: 34); Scrub(value: Double(photo.focus.blur), total: 1) { photo.focus.blur = Float($0) } }
            HStack(spacing: 14) { Flat(title: "save picture", icon: "camera") { photo.wide = 3840; photo.save() }; Spacer(); Round(icon: "xmark", size: 40, help: "leave photo mode") { photo.on = false } }
        }.font(.plain(13)).padding(12).background(Metro.panel.opacity(0.92)) }.frame(maxWidth: 560) } }

struct TouchPlayer: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var player: CutscenePlayer; @ObservedObject var photo: PhotoMode; @State private var bars = true; @State private var more = false; @State private var turn = 0
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let s = player.status { if s.hasPrefix("loading") { Loading(text: s) } else { Text(s).font(.light(20)).multilineTextAlignment(.center).padding(30) } }
            else { SceneView(source: player, clear: Stage.clear, tapped: { if !photo.on { withAnimation(.easeOut(duration: 0.15)) { bars.toggle() }; rest() } }).ignoresSafeArea() }
            if photo.on { VStack { Spacer(); Pads(source: player); TouchPhoto(photo: photo) }.padding(12) } else {
                VStack(spacing: 10) {
                    if bars || player.status != nil { HStack(spacing: 14) { Round(icon: "arrow.left", size: 40, help: "back") { model.stop() }; Text(player.cut.name).font(.light(24)).shadow(color: .black, radius: 3); Spacer(); if !model.later.isEmpty { Round(icon: "forward.end.fill", size: 40, help: "next cutscene") { model.skip() } }; if player.status == nil { Round(icon: "camera", size: 40, help: "photo mode") { player.openPhoto() }; Round(icon: "slider.horizontal.3", size: 40, help: "light, camera and speed") { more = true } } } }
                    Spacer(); if player.free, player.status == nil { Pads(source: player) }
                    if player.showText, !player.line.isEmpty { Text(player.line).font(.system(size: 18, weight: .medium)).multilineTextAlignment(.center).shadow(color: .black, radius: 2, x: 1, y: 1).allowsHitTesting(false) }
                    if bars, player.status == nil { HStack(spacing: 12) {
                        Round(icon: player.playing ? "pause.fill" : "play.fill", size: 46, help: player.playing ? "pause" : "play") { player.toggle(); rest() }; Text(player.shown.clock).monospacedDigit(); Scrub(value: player.shown, total: player.duration) { player.seek($0); rest() }; Text(player.duration.clock).monospacedDigit().foregroundStyle(Metro.dim)
                    }.font(.plain(13)).padding(.horizontal, 12).padding(.vertical, 8).background(Metro.panel.opacity(0.85)) }
                }.padding(12)
            }
        }.onChange(of: player.playing) { rest() }.sheet(isPresented: $more) { Looks(player: player).presentationDetents([.medium, .large]).presentationBackground(Metro.panel) }
    }
    /// The buttons go away by themselves while a scene plays.
    private func rest() { turn += 1; let t = turn; Task { try? await Task.sleep(for: .seconds(4)); if t == turn, player.playing, !player.free, !more { withAnimation(.easeOut(duration: 0.3)) { bars = false } } } }
}
private struct Looks: View { @ObservedObject var player: CutscenePlayer
    var body: some View { ScrollView { VStack(alignment: .leading, spacing: 18) {
        Pivot(items: [(false, "scene camera"), (true, "free camera")], pick: $player.free, size: 18); Pivot(items: [(0.25, "¼×"), (0.5, "½×"), (1.0, "1×"), (2.0, "2×")], pick: $player.speed, size: 18)
        Check(title: "subtitles", on: player.showText) { player.showText.toggle() }; Check(title: player.silent ? "sound (the game has none for this scene)" : "sound", on: !player.muted && !player.silent) { player.muted.toggle() }
        Pivot(items: [(true, "city light"), (false, "plain light")], pick: $player.effects, size: 18)
        if player.effects { Daytime(hour: Binding { Double(player.hour) } set: { player.hour = Float($0) }); Skies(pick: $player.weather)
            Text(player.own ? "This scene keeps its own time and weather." : "What you pick is remembered for this scene.").font(.plain(13)).foregroundStyle(Metro.dim)
            if player.own { HStack(spacing: 8) { Flat(title: "use for all scenes", color: Metro.faint) { player.useEverywhere() }; Flat(title: "back to usual", color: Metro.faint) { player.forgetSky() } } } }
    }.foregroundStyle(.white).padding(24).frame(maxWidth: .infinity, alignment: .leading) } } }
struct Daytime: View { @Binding var hour: Double; var body: some View { HStack(spacing: 12) { Text(String(format: "%02d:%02d", Int(hour) % 24, Int(hour * 60) % 60)).monospacedDigit().frame(width: 48, alignment: .leading); Scrub(value: hour, total: 23.99) { hour = $0 }.accessibilityLabel("time of day") } } }
struct Skies: View { @Binding var pick: Weather; var body: some View { Flow(gap: 14) { ForEach(Weather.allCases, id: \.self) { w in Button { pick = w } label: { Text(w.title).font(.plain(16)).foregroundStyle(pick == w ? .white : Metro.dim).padding(.vertical, 4) }.buttonStyle(Press()).accessibilityAddTraits(pick == w ? .isSelected : []) } } } }
struct Check: View { let title: String, on: Bool, action: () -> Void
    var body: some View { Button(action: action) { HStack(spacing: 10) { ZStack { Rectangle().stroke(.white, lineWidth: 1.5); if on { Rectangle().fill(Metro.accent).padding(3) } }.frame(width: 20, height: 20); Text(title).font(.plain(16)) }.frame(minHeight: 36) }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : []) } }

struct TouchSandbox: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var stage: SandboxStage
    var body: some View { Inner(stage: stage, photo: stage.photo) }
    private struct Inner: View {
        @EnvironmentObject var model: AppModel; @ObservedObject var stage: SandboxStage; @ObservedObject var photo: PhotoMode; @State private var add = false; @State private var sky = false; @State private var map = false; @State private var sure = false; @AppStorage("sandboxMap") private var small = true
        var body: some View {
            ZStack {
                Color.black.ignoresSafeArea()
                ZStack { SceneView(source: stage, clear: Stage.clear); if stage.chosen != nil, !photo.on { StageMarks(stage: stage) } }.ignoresSafeArea()
                if photo.on { VStack { Spacer(); Pads(source: stage); TouchPhoto(photo: photo) }.padding(12) } else {
                    if let s = stage.status { ZStack { Metro.back.ignoresSafeArea(); if s.hasPrefix("loading") { Loading(text: s) } else { Text(s).font(.light(20)).padding(30) } } }
                    VStack(spacing: 10) {
                        HStack(alignment: .top, spacing: 10) {
                            Round(icon: "arrow.left", size: 40, help: "back") { model.leaveSandbox() }
                            VStack(alignment: .leading, spacing: 2) { Text(stage.place.lowercased()).font(.light(20)).lineLimit(2); if !stage.note.isEmpty { Text(stage.note).font(.plain(12)) } }.shadow(color: .black, radius: 3).allowsHitTesting(false); Spacer(minLength: 0)
                            if stage.status == nil { Round(icon: "camera", size: 40, help: "photo mode") { stage.openPhoto() }; Round(icon: "sun.max", size: 40, help: "time, weather and traffic") { sky = true }; Round(icon: stage.walking ? "airplane" : "figure.walk", size: 40, help: stage.walking ? "fly" : "walk") { stage.walking.toggle() }; Round(icon: "plus", size: 40, help: "add things and go places") { add = true } }
                        }
                        if stage.status == nil {
                            Spacer(); if let b = stage.brush { HStack { Text("tap where to put \(b.title)").font(.plain(13)); Round(icon: "xmark", size: 34, help: "stop placing") { stage.brush = nil } }.padding(10).background(Color.black.opacity(0.6)) }
                            if let t = stage.picked { ScrollView(.horizontal) { ThingBar(stage: stage, t: t) }.scrollIndicators(.never).fixedSize(horizontal: false, vertical: true) }
                            else { HStack(alignment: .bottom) { if small { MiniMap(stage: stage, map: stage.radar) { map = true }.scaleEffect(0.7, anchor: .bottomLeading).frame(width: 130, height: 120, alignment: .bottomLeading) }; Spacer() } }
                            Pads(source: stage, walks: stage.walking)
                        } else { Spacer() }
                    }.padding(12)
                    if map { BigMap(stage: stage, map: stage.radar) { map = false }.ignoresSafeArea() }
                }
            }.sheet(isPresented: $add) { SandboxPanel(stage: stage, game: model.choices, gmod: [:], gmodNote: "", bring: {}, bringSound: {}, moves: model.moves, readMoves: model.readMoves).foregroundStyle(.white).presentationDetents([.medium, .large]).presentationBackground(Metro.panel).presentationBackgroundInteraction(.enabled(upThrough: .medium)) }
                .onReceive(stage.$brush) { if $0 != nil { add = false } }
                .sheet(isPresented: $sky) { ScrollView { VStack(alignment: .leading, spacing: 18) {
                    Daytime(hour: Binding { stage.hour } set: { stage.hour = $0 }); Skies(pick: $stage.weather)
                    Check(title: "let time pass", on: stage.flowing) { stage.flowing.toggle() }; Check(title: "traffic and people", on: stage.alive) { stage.alive.toggle() }; Check(title: "sound", on: stage.hearing) { stage.hearing.toggle() }; Check(title: "shadows and reflections", on: stage.effects) { stage.effects.toggle() }; Check(title: "small map", on: small) { small.toggle() }
                    HStack(spacing: 8) { Flat(title: "undo", icon: "arrow.uturn.backward", color: Metro.faint) { stage.undoLast() }; Flat(title: "remove everything", icon: "trash", color: Metro.faint) { sure = true }.disabled(stage.things.isEmpty) }
                }.foregroundStyle(.white).padding(24).frame(maxWidth: .infinity, alignment: .leading) }.presentationDetents([.medium, .large]).presentationBackground(Metro.panel).alert("Remove everything you added?", isPresented: $sure) { Button("Remove", role: .destructive) { stage.clear() }; Button("Cancel", role: .cancel) {} } }
        }
    }
}
