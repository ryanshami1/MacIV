import SwiftUI

/// The sounds tab of the sandbox: search, listen, and put into the scene.
struct SoundList: View {
    @ObservedObject var stage: SandboxStage
    let find: String, bring: () -> Void
    @AppStorage("soundKind") private var kind = Shelf.Kind.line
    @State private var own = true
    @State private var shown: [Shelf.Noise] = []
    @State private var total = 0
    @State private var on: String?
    private static let most = 1500
    private struct Ask: Hashable { let kind: Shelf.Kind, find: String, voice: String?, ready: Bool, mine: Int }
    private var voice: String? { kind == .voice && own ? stage.picked.flatMap { $0.kind == .person ? stage.shelf?.voice($0.model) : nil } : nil }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Pivot(items: Shelf.Kind.allCases.map { ($0, $0.title) }, pick: $kind, size: 12)
            if kind == .mine { Flat(title: "add a sound file", icon: "plus", action: bring) }
            if kind == .voice, stage.picked?.kind == .person { Pivot(items: [(true, "this person's voice"), (false, "everyone")], pick: $own, size: 12) }
            Text(hint).font(.plain(11)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            ScrollView { LazyVStack(spacing: 0) { ForEach(shown) { n in HStack(spacing: 6) {
                Button { on == n.id ? stop() : listen(n) } label: { Image(systemName: on == n.id ? "stop.fill" : "play.fill").font(.system(size: 11)).frame(width: 28, height: 28).background(on == n.id ? Metro.emerald : Metro.faint) }.buttonStyle(Press()).help("listen").accessibilityLabel("listen to \(n.title)")
                Row(title: n.title, detail: (n.length < 60 ? String(format: "%.1f s", n.length) : n.length.clock) + "   " + n.detail, spoken: n.said, on: false) { if stage.film != nil { stop(); stage.sound(n) } else { listen(n) } }.help(n.title) } } } }
            Text(total > Self.most ? "first \(Self.most) of \(total). Search to find more" : "\(total) sounds").font(.plain(11)).foregroundStyle(Metro.dim)
        }.task(id: Ask(kind: kind, find: find, voice: voice, ready: stage.shelf != nil, mine: stage.shelf?.lists[.mine]?.count ?? 0)) { await search() }.onDisappear(perform: stop)
    }
    private var hint: String {
        if stage.shelf == nil { return "reading the game's sounds" }; if stage.film == nil { return "Click to listen. Open a scene to use them in it." }
        switch kind { case .line: return "What the characters say. Click one to add it with its subtitle; whoever is chosen says it."; case .voice: return "What people say in passing. Whoever is chosen says it."; case .effect: return "Doors, engines, guns, steps. It comes from whoever is chosen, or from everywhere."; case .place: return "Bars, shops, a busker."; case .music: return "The radio stations, adverts and news."; case .mine: return "Your own sounds, also by dropping them on the window." }
    }
    private func search() async {
        guard let s = stage.shelf else { return }; if !find.isEmpty { try? await Task.sleep(for: .milliseconds(150)); if Task.isCancelled { return } }
        let l = voice.flatMap { s.voices[$0] } ?? s.lists[kind] ?? [], w = find.split(separator: " ").map(String.init)
        let r = await Task.detached(priority: .userInitiated) { w.isEmpty ? l : l.filter { n in w.allSatisfy { n.find.contains($0) } } }.value; if Task.isCancelled { return }; total = r.count; shown = Array(r.prefix(Self.most))
    }
    private func listen(_ n: Shelf.Noise) {
        guard let s = stage.shelf else { return }; stop(); on = n.id
        Task { guard let x = await Task.detached(priority: .userInitiated, operation: { s.read(n.id) }).value else { if on == n.id { on = nil; stage.say("that sound can't be played") }; return }; guard on == n.id else { return }; stage.ears.test(x, n.id); try? await Task.sleep(for: .seconds(x.duration)); if on == n.id { on = nil } }
    }
    private func stop() { on = nil; stage.ears.hush() }
}
