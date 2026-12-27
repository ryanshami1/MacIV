import SwiftUI

/// Cutscenes one under the other, each filling the screen: swipe up for the next. The one after is made ready while you watch.
@MainActor final class Feed: ObservableObject {
    @Published private(set) var list: [Cutscene] = []
    @Published var at: String? { didSet { if at != oldValue { settle() } } }
    @Published private(set) var players: [String: CutscenePlayer] = [:]
    @Published var muted = false { didSet { for p in players.values { p.muted = muted } } }
    @Published private(set) var liked = UserDefaults.standard.stringArray(forKey: "liked") ?? [] { didSet { UserDefaults.standard.set(liked, forKey: "liked") } }
    /// Only the ones with a heart.
    @Published private(set) var hearts = false
    private var assets: Assets?, turn = 0, open = false, held = false

    func fill(_ all: [Cutscene], hearts h: Bool) {
        clear(); hearts = h; list = h ? liked.reversed().compactMap { id in all.first { $0.id == id } } : all.filter { $0.file.duration > 4 }.shuffled(); at = list.first?.id
    }
    func start(_ a: Assets) { assets = a; open = true; held = false; UIApplication.shared.isIdleTimerDisabled = true; settle() }
    func stop() { open = false; UIApplication.shared.isIdleTimerDisabled = false; clear() }
    private func clear() { turn += 1; for p in players.values { p.close() }; players = [:] }
    func like(_ c: Cutscene, _ on: Bool) { liked.removeAll { $0 == c.id }; if on { liked.append(c.id) } }

    /// Waits a moment, so that nothing is loaded for scenes that are only swiped past.
    private func settle() {
        turn += 1; let t = turn; held = false; for (id, p) in players where id != at { p.pause() }; guard open else { return }
        Task { try? await Task.sleep(for: .milliseconds(players[at ?? ""] == nil ? 250 : 0)); guard t == turn, open, let i = list.firstIndex(where: { $0.id == at }) else { return }
            let near = Set([i, i + 1].filter { $0 < list.count }.map { list[$0].id }); for (id, p) in players where !near.contains(id) { p.close(); players[id] = nil }; ready(list[i].id) }
    }
    /// The one on the screen comes first; only when it is loaded does the next one start loading.
    func ready(_ id: String) {
        guard open, id == at, let i = list.firstIndex(where: { $0.id == id }) else { return }; let p = player(list[i]); guard p.status.map({ !$0.hasPrefix("loading") }) ?? true else { return }
        if !held, !p.playing { p.play() }; guard p.whole else { return }; if i + 1 < list.count { _ = player(list[i + 1]) }
    }
    private func player(_ c: Cutscene) -> CutscenePlayer {
        if let p = players[c.id] { return p }; let p = CutscenePlayer(c, assets!, autoplay: false); p.muted = muted; if CommandLine.arguments.contains("--mute") { p.quiet = true }
        p.onEnd = { [weak p] in Task { @MainActor in if p?.closed == false { p?.play() } } }; players[c.id] = p; return p
    }
    func toggle() { guard let p = players[at ?? ""] else { return }; held = p.playing; p.toggle() }
    func rest() { held = true; for p in players.values { p.pause() } }
}

struct FeedPage: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var feed: Feed; @Environment(\.scenePhase) private var phase
    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            GeometryReader { g in
                ScrollView(.vertical) { LazyVStack(spacing: 0) { ForEach(feed.list) { c in FeedScene(feed: feed, cut: c, player: feed.players[c.id]).frame(width: g.size.width, height: g.size.height).clipped() } }.scrollTargetLayout() }
                    .scrollTargetBehavior(.paging).scrollPosition(id: $feed.at).scrollIndicators(.never)
            }.ignoresSafeArea()
            if feed.list.isEmpty { Text(feed.hearts ? "Tap the heart on a cutscene to find it here." : "No cutscenes are on this device yet. Get some on the offline page.").font(.light(20)).multilineTextAlignment(.center).padding(40).frame(maxHeight: .infinity) }
            HStack(spacing: 14) {
                Round(icon: "arrow.left", size: 40, help: "back") { model.page = .start }
                Pivot(items: [(false, "for you"), (true, "favourites")], pick: Binding { feed.hearts } set: { h in if h != feed.hearts { feed.fill(model.scenes.map(\.cut), hearts: h) } }, size: 18); Spacer()
                Round(icon: feed.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", size: 40, help: feed.muted ? "sound on" : "sound off") { feed.muted.toggle() }
            }.padding(12).shadow(color: .black.opacity(0.7), radius: 4)
        }.onAppear { model.radio.pause(true); if feed.list.isEmpty { feed.fill(model.scenes.map(\.cut), hearts: false) }; feed.start(model.assets) }.onDisappear { feed.stop() }
            .onChange(of: phase) { _, p in if p == .background { feed.rest() } }
    }
}

private struct FeedScene: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var feed: Feed; let cut: Cutscene, player: CutscenePlayer?; @State private var beat = false
    private var liked: Bool { feed.liked.contains(cut.id) }
    var body: some View {
        let info = model.all.first { $0.id == cut.id }, mission = model.missions.first { $0.scenes.contains(cut.id) }
        ZStack(alignment: .bottomLeading) {
            Color.black; if let player { Playing(player: player, feed: feed) } else { Loading(text: "loading") }
            Color.clear.contentShape(Rectangle()).onTapGesture(count: 2) { feed.like(cut, true); withAnimation(.spring(duration: 0.25)) { beat = true }; Task { try? await Task.sleep(for: .milliseconds(600)); withAnimation { beat = false } } }.onTapGesture { feed.toggle() }.accessibilityLabel("play or pause").accessibilityAddTraits(.isButton)
            if beat { Image(systemName: "heart.fill").font(.system(size: 90)).foregroundStyle(Metro.accent).frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false).transition(.scale.combined(with: .opacity)) }
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    if let player { Words(player: player) }
                    Text(mission?.title ?? cut.name).font(.light(26)); Text(cut.episode.title).font(.plain(14)); if let i = info, !i.cast.isEmpty { Text(i.cast).font(.plain(12)).lineLimit(2).opacity(0.85) }
                }.allowsHitTesting(false); Spacer(minLength: 0)
                VStack(spacing: 14) { Round(icon: liked ? "heart.fill" : "heart", size: 46, on: liked, help: liked ? "remove from favourites" : "add to favourites") { feed.like(cut, !liked) }
                    Round(icon: "arrow.up.left.and.arrow.down.right", size: 46, help: "open in the player") { let t = player?.time ?? 0; model.play(cut); model.player?.seek(t) } }
            }.shadow(color: .black.opacity(0.9), radius: 4).padding(.horizontal, 16).padding(.bottom, 44)
        }
    }
    private struct Playing: View { @ObservedObject var player: CutscenePlayer; let feed: Feed
        var body: some View { ZStack {
            if let s = player.status { if s.hasPrefix("loading") { Loading(text: s) } else { Text(s).font(.light(18)).multilineTextAlignment(.center).padding(40).frame(maxWidth: .infinity, maxHeight: .infinity) } }
            else { if feed.at == player.cut.id { SceneView(source: player, clear: Stage.clear).allowsHitTesting(false); if !player.playing { Image(systemName: "play.fill").font(.system(size: 54)).opacity(0.8).shadow(radius: 6) } }
                VStack { Spacer(); GeometryReader { g in Rectangle().fill(.white.opacity(0.8)).frame(width: g.size.width * player.shown / max(0.1, player.duration)) }.frame(height: 2) }.padding(.bottom, 30) }
        }.onChange(of: player.status, initial: true) { feed.ready(player.cut.id) }.onChange(of: player.whole) { if player.status == nil { feed.ready(player.cut.id) } } } }
    private struct Words: View { @ObservedObject var player: CutscenePlayer; var body: some View { if !player.line.isEmpty { Text(player.line).font(.system(size: 17, weight: .medium)).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8) } } }
}
