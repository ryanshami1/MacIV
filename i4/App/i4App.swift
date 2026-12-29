import AVFoundation
import Network
import SwiftUI

@main struct I4App: App {
    @StateObject private var model = AppModel(); @Environment(\.scenePhase) private var phase
    var body: some Scene { WindowGroup { RootView().environmentObject(model).preferredColorScheme(.dark).statusBarHidden().persistentSystemOverlays(.hidden).onAppear { model.start() } }
        .onChange(of: phase) { _, p in if p == .active { Remote.shared.wake() } else if p == .background { model.player?.pause(); for f in Remote.shared.files { f.remember() } } } }
}

enum Page: String { case start, companion, feed, story, cutscenes, missions, sandbox, wardrobe, radio, offline }

/// The same job as in MacIV, with the game's files coming from there.
@MainActor final class AppModel: ObservableObject {
    enum Phase: Equatable { case idle, connect, loading(String, Double?), ready }
    struct SceneInfo: Identifiable { let cut: Cutscene, cast: String, find: String, lines: [(Subtitle, String)]; var id: String { cut.id } }
    @Published var phase = Phase.idle
    @Published var page = Page.start { willSet { let o: [Page] = [.start, .companion, .feed, .story, .cutscenes, .missions, .sandbox, .wardrobe, .radio, .offline]; back = (o.firstIndex(of: newValue) ?? 0) < (o.firstIndex(of: page) ?? 0) } }
    private(set) var back = false
    @Published var player: CutscenePlayer?
    @Published private(set) var sandbox: SandboxStage?
    @Published var notice: String?
    @Published var problem = ""
    @Published var scene: String?
    @Published var episode: Episode?
    @Published var story = Episode.iv
    @Published var mission: String?
    /// Whether the Mac answered last time.
    @Published private(set) var reach = false
    @Published private(set) var missions: [Mission] = []
    @Published var choices: [Thing.Kind: [Choice]] = [:]
    @Published private(set) var moves: [String] = []
    private(set) var lib: GameLibrary!, assets: Assets!, all: [SceneInfo] = [], shelf: Shelf?, shelving = false, later: [Cutscene] = [], tale: Episode?, cameFrom = Page.start, coming: CutscenePlayer?
    let radio = Radio(), offline = Offline(), feed = Feed(), finder = Finder(), follower = Follower()
    var mac: String { Remote.shared.listing?.name ?? "the Mac" }
    /// Offline, only what can be played.
    var scenes: [SceneInfo] { offline.on ? all.filter { offline.has($0.cut) } : all }

    func option(_ n: String) -> String? { let a = CommandLine.arguments; return a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
    func start() {
        guard phase == .idle else { return }; try? AVAudioSession.sharedInstance().setCategory(.playback); try? AVAudioSession.sharedInstance().setActive(true)
        Remote.shared.heard = { [weak self] ok in Task { @MainActor in if let self, self.reach != ok { self.reach = ok } } }; Remote.shared.allow(!offline.on)
        if let a = option("--address"), let c = option("--code") { connect(Self.endpoint(a), c); return }
        let d = UserDefaults.standard; guard let c = d.string(forKey: "code"), let e = Self.saved() else { phase = .connect; return }; connect(e, c)
    }
    static func endpoint(_ s: String) -> NWEndpoint { let p = s.split(separator: ":"); return .hostPort(host: .init(String(p.first ?? "")), port: p.count > 1 ? .init(String(p[1])) ?? .init(rawValue: Wire.port)! : .init(rawValue: Wire.port)!) }
    private static func saved() -> NWEndpoint? { let d = UserDefaults.standard; if let a = d.string(forKey: "address") { return endpoint(a) }; return d.string(forKey: "macName").map { .service(name: $0, type: Wire.service, domain: "local.", interface: nil) } }
    func connect(_ e: NWEndpoint, _ code: String) {
        let code = Wire.clean(code), known = Remote.shared.usable, off = offline.on; problem = ""; phase = .loading(off ? "opening the game" : "looking for MacIV", nil); finder.stop()
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { [weak self] in Remote.shared.aim(e, code); if off { return }
                    do { try Remote.shared.sync { p in Task { @MainActor in self?.phase = .loading("getting the game's lists from your Mac", p) } } } catch { if !known { throw error } } }.value
                let d = UserDefaults.standard; if !off { d.set(code, forKey: "code"); if case .service(let n, _, _, _) = e { d.set(n, forKey: "macName"); d.removeObject(forKey: "address") } else if case .hostPort(let h, let p) = e { d.set("\(h):\(p.rawValue)", forKey: "address") } }
                phase = .loading("opening the game", nil); try await load(); phase = .ready; offline.measure(); if !off, !reach { say("MacIV doesn't answer. What you kept on this device still works.") }; arrive()
            } catch { problem = error.localizedDescription; phase = .connect }
        }
    }
    /// For tests: goes straight to a page or scene.
    private func arrive() { if let p = option("--page").flatMap(Page.init) { if p == .sandbox { enterSandbox() } else { page = p } }; if let n = option("--scene") { page = .cutscenes; scene = n }; if let n = option("--open"), let c = lib.cutscenes.first(where: { $0.id == n }) { play(c); if let t = option("--at").flatMap(Double.init) { player?.seek(t) } }; if let n = option("--keep"), let c = lib.cutscenes.first(where: { $0.id == n }) { offline.keep(c, assets) } }
    private func load() async throws {
        let root = Remote.shared.root, (l, s, m) = try await Task.detached(priority: .userInitiated) { () -> (GameLibrary, [SceneInfo], [Mission]) in
            let l = try GameLibrary(root: root); let s = l.cutscenes.map { c in
                var seen = Set<String>(), cast: [String] = []; for m in c.file.sections.flatMap(\.models) where l.kind(m, c.episode) == .character && seen.insert(m.model.lowercased()).inserted { cast.append(People.name(m.model, c.episode)) }
                let t = l.subtitles(c); return SceneInfo(cut: c, cast: cast.joined(separator: ", "), find: ([c.name, cast.joined(separator: " ")] + t.map(\.1)).joined(separator: " ").lowercased(), lines: t) }
            let m = Missions.read(l)
            // The archives' tables of contents, so that everything can be found later without the Mac.
            let packed = Remote.shared.files.filter(\.packed); DispatchQueue.concurrentPerform(iterations: packed.count) { i in _ = l.table(packed[i].info.path) }; for f in packed { f.remember() }; return (l, s, m) }.value
        guard !s.isEmpty else { throw ViewerError("The game's files couldn't be read. Try again with MacIV open.") }; lib = l; all = s; missions = m; radio.ask = { guard case .data(let d) = Remote.shared.ask(.init(path: Wire.live)) else { return nil }; return (try? JSONDecoder().decode(Live.self, from: d))?.save?.passed }; let a = Assets(l); assets = a
        // The list of everything in the city, which every scene needs, so that the first one doesn't have to wait for it.
        Task.detached(priority: .utility) { _ = a.world(.iv) }
    }
    func forget() { stop(); closeSandbox(); radio.stop(); offline.stop(); offline.on = false; Remote.shared.forget(); for k in ["code", "macName", "address", "keptScenes"] { UserDefaults.standard.removeObject(forKey: k) }; lib = nil; assets = nil; all = []; missions = []; choices = [:]; moves = []; shelf = nil; page = .start; phase = .connect }
    func say(_ s: String) { notice = s; Task { try? await Task.sleep(for: .seconds(6)); if notice == s { notice = nil } } }

    func play(_ c: Cutscene) {
        if offline.on, !offline.has(c) { say("This cutscene isn't on this device."); return }; later = []; radio.pause(true)
        let ready = coming?.cut.id == c.id; if !ready { coming?.close() }; let p = ready ? coming! : CutscenePlayer(c, assets); coming = nil; p.onExit = { [weak self] in self?.stop() }; p.onEnd = { [weak self] in self?.next() }; if CommandLine.arguments.contains("--mute") { p.quiet = true }; p.hold = option("--hold").flatMap(Double.init); player = p; UIApplication.shared.isIdleTimerDisabled = true; if ready { if p.status == nil { p.play() } else { Task { while p.status?.hasPrefix("loading") == true, !p.closed { try? await Task.sleep(for: .milliseconds(50)) }; if player === p { p.play() } } } }
    }
    /// While one scene plays, the next one is made ready.
    private func prepare() { guard let p = player, let n = later.first, !offline.on || offline.has(n) else { return }
        Task { while player === p, !p.closed, !p.whole || p.status != nil { try? await Task.sleep(for: .milliseconds(200)) }; if player === p, !p.closed, later.first?.id == n.id, coming == nil { let q = CutscenePlayer(n, assets, autoplay: false); q.quiet = p.quiet; coming = q } } }
    func playAll(_ c: [Cutscene]) { guard let f = c.first else { return }; play(f); later = player == nil ? [] : Array(c.dropFirst()); prepare(); if let e = tale, player != nil { UserDefaults.standard.set(f.id, forKey: "story" + e.rawValue) } }
    /// Where the story was left: a scene, "end", or nil when it hasn't been started.
    func place(_ e: Episode) -> String? { UserDefaults.standard.string(forKey: "story" + e.rawValue) }
    func playStory(_ e: Episode, from id: String?) {
        var l = Tale.missions(missions, e).flatMap(\.scenes).compactMap { n in lib.cutscenes.first { $0.id == n } }; if let id, let i = l.firstIndex(where: { $0.id == id }) { l = Array(l[i...]) }
        if offline.on { let had = l.first; l = l.filter(offline.has); if had?.id != l.first?.id { say(l.isEmpty ? "Nothing of this story is on this device. Get it on the offline page." : "Offline, only the cutscenes on this device are shown.") } }
        tale = e; playAll(l); if player == nil { tale = nil }
    }
    /// On to the next cutscene without waiting for the end.
    func skip() { next() }
    private func next() { guard !later.isEmpty else { if let e = tale { UserDefaults.standard.set("end", forKey: "story" + e.rawValue); stop() }; return }; let l = later; player?.close(); player = nil; playAll(l) }
    func stop() { coming?.close(); coming = nil; later = []; tale = nil; player?.close(); player = nil; UIApplication.shared.isIdleTimerDisabled = offline.busy != nil }

    func explore(_ c: Cutscene) { stop(); enterSandbox(at: c) }
    func enterSandbox(at c: Cutscene? = nil) {
        guard sandbox == nil, lib != nil else { return }; if offline.on, !offline.whole(.city) { say("For the sandbox without your Mac, keep \"gta iv and the city\" on the offline page first."); return }
        cameFrom = page; let s = SandboxStage(assets, at: c.map { ($0.file.sections[0].offset + [0, 0, 1.7], 0, 0) }, saves: !CommandLine.arguments.contains("--unsaved")); if let c { s.episode = c.episode }; s.onExit = { [weak self] in self?.leaveSandbox() }; sandbox = s; radio.pause(true); readShelf()
        if choices.isEmpty { let l = lib!, a = assets!; Task { let c = await Task.detached(priority: .userInitiated) { SandboxStage.choices(l, a) }.value; if lib === l { choices = c } } }
    }
    func leaveSandbox() { closeSandbox(); page = cameFrom }
    func closeSandbox() { sandbox?.close(); sandbox = nil }
    func readMoves() { guard moves.isEmpty, let l = lib else { return }; Task { let m = await Task.detached(priority: .userInitiated) { Moves.all(l) }.value; if lib === l { moves = m } } }
    private func readShelf() {
        guard let l = lib, !(offline.on && !offline.whole(.voices)) else { return }; if let s = shelf { sandbox?.listen(s, aloud: !CommandLine.arguments.contains("--mute")); return }; guard !shelving else { return }; shelving = true
        Task { let s = await Task.detached(priority: .utility) { Shelf(l) }.value; shelving = false; if lib === l { shelf = s; sandbox?.listen(s, aloud: !CommandLine.arguments.contains("--mute")) } }
    }
}

/// Looks for Macs that share their game.
@MainActor final class Finder: ObservableObject {
    @Published var found: [NWEndpoint] = []; @Published var blocked = false; private var b: NWBrowser?
    func start() { guard b == nil else { return }; let n = NWBrowser(for: .bonjour(type: Wire.service, domain: nil), using: NWParameters()); b = n
        n.browseResultsChangedHandler = { [weak self] r, _ in let l = r.map(\.endpoint).sorted { Self.name($0) < Self.name($1) }; Task { @MainActor in self?.found = l } }
        n.stateUpdateHandler = { [weak self] s in var no = false; if case .waiting = s { no = true }; if case .failed = s { no = true }; let x = no; Task { @MainActor in self?.blocked = x } }; n.start(queue: .main) }
    func stop() { b?.cancel(); b = nil }
    nonisolated static func name(_ e: NWEndpoint) -> String { if case .service(let n, _, _, _) = e { return n }; return "\(e)" }
}
