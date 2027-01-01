import SwiftUI

enum Page: String { case start, cutscenes, missions, sandbox, cars, weapons, life, wardrobe, phone, tv, radio, tw, saves, files, mods, i4 }

@MainActor final class AppModel: ObservableObject {
    enum Phase { case idle, loading, ready, setup(Needs), failed(String) }
    @Published var phase = Phase.idle
    @Published var page = Page.start { willSet { let o: [Page] = [.start, .cutscenes, .missions, .sandbox, .cars, .weapons, .life, .wardrobe, .phone, .tv, .radio, .tw, .saves, .files, .mods, .i4]; back = (o.firstIndex(of: newValue) ?? 0) < (o.firstIndex(of: page) ?? 0) } }
    /// Whether the last page change went back, so that the new page comes in from the left.
    private(set) var back = false
    @Published var player: CutscenePlayer?
    @Published var notice: String?
    @Published var kind: Kind?
    @Published var archive: String?
    @Published var search = ""
    @Published var item: GameItem?
    @Published var scene: String?
    @Published var episode: Episode?
    @Published var story = Episode.iv
    @Published var mission: String?
    @Published private(set) var missions: [Mission] = []
    @Published private(set) var sandbox: SandboxStage?
    @Published var choices: [Thing.Kind: [Choice]] = [:]
    /// The same lists from Garry's Mod, and what is going on with them.
    @Published private(set) var gmod: [Thing.Kind: [Choice]] = [:]
    @Published private(set) var gmodNote = ""
    /// Every animation people can do.
    @Published private(set) var moves: [String] = []
    @Published private(set) var shelf: Shelf?
    /// Cars and the changes to how they drive.
    @Published var garage: Garage?
    @Published var tunes: [String: Tuning] = [:]
    var saving: Task<Void, Never>?, arming: Task<Void, Never>?
    /// Weapons and the changes to them.
    @Published var armory: Armory?
    @Published var arms: [String: Arming] = [:]
    @Published var climate: Climate?; var climating: Task<Void, Never>?
    @Published var phone: PhoneBook?
    /// Television or the shows on stage, and whether the picture fills the window.
    @Published var onStage = CommandLine.arguments.contains("--stage")
    @Published var tvBig = false
    let saves = SaveDesk(); private(set) lazy var tv = TVSet()
    let radio = Radio(), share = Share(), installer = Installer(); private(set) lazy var computer = Computer()
    private var shelving = false
    func readMoves() { guard moves.isEmpty, let l = lib else { return }; Task { let m = await Task.detached(priority: .userInitiated) { Moves.all(l) }.value; if lib === l { moves = m } } }
    private var cameFrom = Page.start, later: [Cutscene] = []
    @Published var editing = false
    @Published var busy = false
    @Published var plan: ModPlan?
    @Published var comparison: Comparison?
    @Published var version = 0
    /// Whether mods go to Liberty Pro Max's own folder, or into the game's files.
    @Published var toPort = UserDefaults.standard.object(forKey: "modsToPort") as? Bool ?? true { didSet { if !CommandLine.arguments.contains("--unsaved") { UserDefaults.standard.set(toPort, forKey: "modsToPort") } } }
    /// A newer MacIV on GitHub, if there is one.
    @Published private(set) var newer: String?
    /// `aloud` also says so when there is nothing new, for the menu.
    func lookForUpdate(aloud: Bool = false) {
        if let v = option("--newer") { newer = v; return }; if !aloud, CommandLine.arguments.contains("--unsaved") { return }
        Task { do { newer = try await Updates.look(now: aloud); if aloud { say(newer.map { "MacIV \($0) is out. The start page has a link to it." } ?? "MacIV \(Updates.current) is the newest version.") } } catch { if aloud { say((error as? ViewerError)?.localizedDescription ?? "GitHub couldn't be reached. Check your internet connection.") } } }
    }
    var shop: Workshop?
    private(set) var lib: GameLibrary!, assets: Assets!, index = GameIndex(), scenes: [SceneInfo] = []

    struct SceneInfo: Identifiable { let cut: Cutscene, cast: String, find: String, lines: [(Subtitle, String)]; var id: String { cut.id } }

    /// `--open <cutscene>`, `--page <name>`, `--game <folder>`, `--mod <file>`, `--item <file>` start the app at a given place; `--log <file>` writes playback figures, `--hold <seconds>` stops the clock there, `--mute` plays without sound.
    private func option(_ n: String) -> String? { let a = CommandLine.arguments; return a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }

    func start() {
        if Renewal.on, !CommandLine.arguments.contains("--unsaved") { Task.detached(priority: .utility) { try? Renewal.copy() } }
        guard case .idle = phase else { return }; lookForUpdate()
        if let p = option("--game") { open(URL(fileURLWithPath: p)); return }
        if let s = option("--setup") { if s == "none" { phase = .setup(Needs()) } else if s == "game" { phase = .setup(Needs(game: Needs.now().game)) } else { phase = .setup(Needs.now(fresh: true)) }; return }
        let n = Needs.now(); if n.met, let u = n.game { open(u) } else { phase = .setup(n) }
    }
    /// On the setup page: goes on as soon as nothing is missing any more.
    func lookAgain() {
        guard case .setup(let old) = phase, option("--setup") == nil || option("--setup") == "fresh" else { return }; let n = Needs.now(fresh: option("--setup") != nil); if n.met, let u = n.game { open(u) } else if n != old { phase = .setup(n) }
    }
    func open(_ u: URL) {
        closeSandbox(); if page == .sandbox { page = .start }; choices = [:]; gmod = [:]; moves = []; shelf = nil; garage = nil; armory = nil; phone = nil; tvBig = false; tv.off(); radio.stop(); phase = .loading; editing = false; shop = nil; plan?.discard(); plan = nil; item = nil
        Task {
            do {
                try await load(u)
                shop = try? Workshop(lib); UserDefaults.standard.set(lib.root.path, forKey: "gameFolder"); if let l = lib { let r = LiveReader(l); radio.ask = { r.now().save?.passed } }; phase = .ready; saves.read(lib); saves.sweep(); if share.wanted || share.phase == .on || CommandLine.arguments.contains("--share") { share.start(lib) }
                if let p = option("--page").flatMap(Page.init) { page = p; if p == .sandbox { enterSandbox() } }
                if let m = option("--mission"), let x = missions.first(where: { $0.id == m }) { page = .missions; story = x.episode; mission = m }
                if let m = option("--mod") { readMod([URL(fileURLWithPath: m)]) }
                if let n = option("--scene") { page = .cutscenes; scene = n }
                if let n = option("--item"), let i = index.items.first(where: { $0.file == n || $0.archive + "/" + $0.file == n }) { page = .files; search = i.file; item = i }
                if let n = option("--open"), let c = lib.cutscenes.first(where: { $0.id == n }) { page = .cutscenes; scene = n; play(c); if let t = option("--at").flatMap(Double.init) { player?.seek(t) } }
            } catch { phase = .failed(error.localizedDescription) }
        }
    }
    /// Reads the game again after a change, staying on the same page and file.
    func reload() async {
        let old = item; choices = [:]; garage = nil; armory = nil; do { try await load(lib.root) } catch { phase = .failed("The game can't be read any more: \(error.localizedDescription)"); return }
        item = old.flatMap { o in index.items.first { $0.archive == o.archive && $0.raw == o.raw } }; version += 1; if share.phase == .on { share.start(lib) }
    }
    private func load(_ u: URL) async throws {
                let (l, x, s, m) = try await Task.detached(priority: .userInitiated) { () -> (GameLibrary, GameIndex, [SceneInfo], [Mission]) in
                    let l = try GameLibrary(root: u); let s = l.cutscenes.map { c in
                        var seen = Set<String>(), cast: [String] = []
                        for m in c.file.sections.flatMap(\.models) where l.kind(m, c.episode) == .character && seen.insert(m.model.lowercased()).inserted { cast.append(People.name(m.model, c.episode)) }
                        let t = l.subtitles(c); return SceneInfo(cut: c, cast: cast.joined(separator: ", "), find: ([c.name, cast.joined(separator: " ")] + t.map(\.1)).joined(separator: " ").lowercased(), lines: t) }
                    return (l, GameIndex(l), s, Missions.read(l))
                }.value
                lib = l; index = x; scenes = s; missions = m; assets = Assets(l)
    }
    func chooseFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.message = "Choose your Grand Theft Auto IV folder"; p.prompt = "Open"
        guard p.runModal() == .OK, let u = p.url else { return }
        guard case .setup = phase else { open(u); return }
        if let g = GameLibrary.locate(u) { UserDefaults.standard.set(g.path, forKey: "gameFolder"); lookAgain() } else { say("that folder has no GTAIV.exe with the game's files next to it") }
    }
    /// Plays scenes one after another, as in the story.
    func playAll(_ c: [Cutscene]) { guard let f = c.first else { return }; play(f); later = Array(c.dropFirst()) }
    private func next() { guard !later.isEmpty else { return }; let l = later; player?.close(); player = nil; playAll(l) }
    func enterSandbox(at c: Cutscene? = nil) {
        guard sandbox == nil, lib != nil else { return }; if page != .sandbox { cameFrom = page }; page = .sandbox
        let s = SandboxStage(assets, at: c.map { ($0.file.sections[0].offset + [0, 0, 1.7], 0, 0) }, saves: !CommandLine.arguments.contains("--unsaved")); if let c { s.episode = c.episode }; s.onExit = { [weak self] in self?.leaveSandbox() }; s.onSecret = { [weak self, weak s] in guard let self, let s, Play.app != nil else { return }; if s.episode != .iv { s.say("almost. that word only works in gta iv's own city") } else if let q = s.roam { self.playGarry(q) } else { s.say("move closer to the ground first") } }; sandbox = s
        if gmod.isEmpty { readGmod() }; readShelf()
        if choices.isEmpty { let l = lib!, a = assets!; Task { let c = await Task.detached(priority: .userInitiated) { SandboxStage.choices(l, a) }.value; if lib === l { choices = c } } }
    }
    func readGmod() {
        guard let a = assets else { return }; gmodNote = "looking for garry's mod"
        Task { let g = await Task.detached(priority: .userInitiated) { a.gmod.choices }.value; guard assets === a else { return }; gmod = g; gmodNote = g.values.allSatisfy(\.isEmpty) ? "Garry's Mod isn't on this Mac. Import an addon to use its models." : "" }
    }
    func pickGmod() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = true; p.allowsMultipleSelection = true; p.message = "Choose GMod addons (.gma), models (.mdl) or unpacked addon folders"; p.prompt = "Import"
        if p.runModal() == .OK { bringGmod(p.urls) }
    }
    /// Copies addons into MacIV's own folder and adds their models to the lists.
    func bringGmod(_ urls: [URL]) {
        guard !urls.isEmpty, let a = assets else { return }; notice = "importing"
        Task { let said = await Task.detached { urls.map { u in do { return try Gmod.bring(u) } catch { return error.localizedDescription } } }.value
            a.forgetGmod(); readGmod(); let t = said.joined(separator: "\n"); notice = t; try? await Task.sleep(for: .seconds(7)); if notice == t { notice = nil } }
    }
    /// Every sound in the game, read once.
    func readShelf() {
        guard let l = lib else { return }; if let s = shelf, s.lib === l { sandbox?.listen(s, aloud: !CommandLine.arguments.contains("--mute")); return }; guard !shelving else { return }; shelving = true
        Task { let s = await Task.detached(priority: .userInitiated) { Shelf(l) }.value; shelving = false; if lib === l { shelf = s; sandbox?.listen(s, aloud: !CommandLine.arguments.contains("--mute")) } else { readShelf() } }
    }
    func pickSound() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.allowedContentTypes = [.audio]; p.message = "Choose sounds for your scenes"; p.prompt = "Add"; if p.runModal() == .OK { bringSounds(p.urls) }
    }
    func bringSounds(_ urls: [URL]) {
        guard let s = shelf else { sandbox?.say("the sounds are still being read"); return }
        Task { let r = await Task.detached { urls.map { u -> Result<Shelf.Noise, Error> in Result { try s.bring(u) } } }.value; var said: [String] = []
            for x in r { switch x { case .success(let n): said.append("added \(n.title)"); if sandbox?.film != nil, urls.count == 1 { sandbox?.sound(n) }; case .failure(let e): said.append(e.localizedDescription) } }; sandbox?.objectWillChange.send(); sandbox?.say(said.joined(separator: ", ")) }
    }
    /// Opens the real game at a mission.
    func playInGame(_ m: Mission) { opening(m.title, m.episode) { try await Play.open(m, $0) } }
    func playInGame(_ c: Cutscene) { opening(c.name, c.episode) { try await Play.open(c, $0) } }
    func playInGame(_ q: Quest) { opening(q.title, q.from) { try await Play.open(q, $0) } }
    func playInGame(sandbox q: Quest, _ e: Episode) { opening("the sandbox", e) { try await Play.open(sandbox: q, e, $0) } }
    func playGarry(_ q: Quest) { guard let a = assets else { return }; opening("garry's mode", .iv) { _ in try await Play.open(garry: q, a) } }
    func opening(_ what: String, _ e: Episode, _ go: @escaping @MainActor (GameLibrary) async throws -> Void) {
        guard let l = lib else { return }; radio.pause(true); let t = e == .iv ? "opening \(what) in the game" : "opening the game: choose Episodes from Liberty City, then \(e.title), then Start. \(what) comes after the opening credits"; notice = t; Task { var said = t; do { try await go(l) } catch { said = error.localizedDescription; notice = said }; try? await Task.sleep(for: .seconds(9)); if notice == said { notice = nil } }
    }
    func explore(_ c: Cutscene) { stop(); enterSandbox(at: c) }
    func leaveSandbox() { closeSandbox(); page = cameFrom }
    func closeSandbox() { sandbox?.close(); sandbox = nil }
    func play(_ c: Cutscene) {
        later = []; radio.pause(true); let p = CutscenePlayer(c, assets); p.onExit = { [weak self] in self?.stop() }; p.onEnd = { [weak self] in self?.next() }
        if let f = option("--log") { FileManager.default.createFile(atPath: f, contents: nil); if let h = FileHandle(forWritingAtPath: f) { p.log = { h.write(Data(($0 + "\n").utf8)) } } }
        if CommandLine.arguments.contains("--mute") { p.quiet = true }; p.hold = option("--hold").flatMap(Double.init); player = p
    }
    func stop() { later = []; player?.close(); player = nil }
    func browse(_ k: Kind?) { kind = k; archive = nil; search = ""; page = .files }

    /// Runs an export off the main thread and reports what happened.
    func export(_ work: @escaping @Sendable (URL) throws -> String) {
        guard let d = Exporter.pickFolder() else { return }
        notice = "exporting"
        Task { let r = await Task.detached { do { return try work(d) } catch { return error.localizedDescription } }.value; notice = r; try? await Task.sleep(for: .seconds(6)); if notice == r { notice = nil } }
    }
}


struct MacIVApp: App {
    @StateObject private var model = AppModel()
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    var body: some Scene {
        Window("MacIV", id: "main") {
            RootView().environmentObject(model).frame(minWidth: 980, minHeight: 620).preferredColorScheme(.dark).onAppear { model.start() }
        }.windowStyle(.hiddenTitleBar).defaultSize(width: 1280, height: 800)
            .commands { Menus(model: model) }
    }
    final class Delegate: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ n: Notification) { NSApp.setActivationPolicy(.regular); NSApp.activate() }
        /// The bar shows only MacIV's own menus; copy, paste, close and minimise keep working from the keyboard.
        func applicationWillFinishLaunching(_ n: Notification) {
            NSWindow.allowsAutomaticWindowTabbing = false
            let keys: [String: Selector] = ["x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)), "v": #selector(NSText.paste(_:)), "a": #selector(NSText.selectAll(_:)), "z": Selector(("undo:")), "w": #selector(NSWindow.performClose(_:)), "m": #selector(NSWindow.performMiniaturize(_:))]
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                guard e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command, let a = keys[e.charactersIgnoringModifiers ?? ""] else { return e }
                return NSApp.sendAction(a, to: nil, from: nil) ? nil : e
            }
        }
        func applicationDidUpdate(_ n: Notification) {
            for i in NSApp.mainMenu?.items.dropFirst() ?? [] where !Menus.titles.contains(i.title) && !i.isHidden { i.isHidden = true }
        }
        func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Metro.back.ignoresSafeArea()
            Group { switch model.phase {
            case .idle, .loading: Loading(text: "opening your game")
            case .setup(let n): SetupView(needs: n)
            case .failed(let why): VStack(alignment: .leading, spacing: 18) { Text("macIV").font(.system(size: 64, weight: .thin)); Text(why).font(.light(20)); Text("Choose the folder that has GTAIV.exe in it.").foregroundStyle(Metro.dim); Flat(title: "choose folder", icon: "folder") { model.chooseFolder() } }
                    .foregroundStyle(.white).padding(60).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            case .ready:
                if let p = model.player { PlayerView(player: p).id(ObjectIdentifier(p)).arrive(90).transition(.opacity) } else if let s = model.sandbox { SandboxView(stage: s).id(ObjectIdentifier(s)).arrive(90).transition(.opacity) } else if model.tvBig { TVBig(tv: model.tv).transition(.opacity) } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Wide(pick: model.page, items: [(Page.start, "start"), (.cutscenes, "cutscenes"), (.missions, "missions"), (.sandbox, "sandbox"), (.cars, "cars"), (.weapons, "weapons"), (.life, "city life"), (.wardrobe, "wardrobe"), (.phone, "phone"), (.tv, "tv"), (.radio, "radio"), (.tw, "tw@"), (.saves, "saves"), (.files, "files"), (.mods, "mods"), (.i4, "i4")], choose: Binding { model.page } set: { if $0 == .sandbox { model.enterSandbox() } else { model.page = $0 } }).padding(.top, 30).arrive(model.back ? -40 : 40)
                        ZStack(alignment: .topLeading) { Group { switch model.page { case .start: StartView(); case .cutscenes: CutscenesView(); case .missions: MissionsView(); case .sandbox: Color.clear; case .cars: CarsView(); case .weapons: WeaponsView(); case .life: ClimateView(); case .wardrobe: WardrobeView(); case .phone: PhoneView(desk: model.saves); case .tv: TVView(tv: model.tv); case .saves: SavesView(desk: model.saves); case .radio: RadioView(radio: model.radio).onAppear { model.radio.read(model.lib) }; case .tw: ComputerView(computer: model.computer); case .files: FilesView(); case .mods: ModsView(); case .i4: I4Page(share: model.share) } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).id(model.page).transition(.asymmetric(insertion: (calm ? AnyTransition.opacity : AnyTransition.offset(x: model.back ? -110 : 110).combined(with: .opacity)).animation(.timingCurve(0.1, 0.9, 0.2, 1, duration: 0.45).delay(0.06)), removal: AnyTransition.opacity.animation(.easeOut(duration: 0.08)))) }.animation(.default, value: model.page).clipped()
                        RadioBar(radio: model.radio)
                    }
                }
            }
            }.animation(.easeOut(duration: 0.15), value: model.player.map(ObjectIdentifier.init)).animation(.easeOut(duration: 0.15), value: model.sandbox.map(ObjectIdentifier.init))
            if let n = model.notice {  Text(n).font(.plain(14)).foregroundStyle(.white).padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Metro.accent) }
        }.ignoresSafeArea()
    }
}

struct StartView: View {
    @EnvironmentObject var model: AppModel
    private func n(_ k: Kind) -> String { model.index.items.lazy.filter { $0.kind == k }.count.formatted() }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 26) {
            if let v = model.newer { HStack(spacing: 14) { Text("MacIV \(v) is out").font(.light(20)); Text("you have \(Updates.current)").font(.plain(13)).foregroundStyle(.white.opacity(0.8)); Spacer(); Flat(title: "see what's new", icon: "arrow.up.right", color: .white.opacity(0.22)) { NSWorkspace.shared.open(Updates.page) } }.padding(.horizontal, 14).frame(width: 624, height: 52).background(Metro.emerald) }
            HStack(alignment: .top, spacing: 8) {
                Tile(title: "cutscenes", value: "\(model.scenes.count)", icon: "play", color: Metro.cobalt, wide: true) { model.page = .cutscenes }
                Tile(title: "models", value: n(.model), icon: Metro.icon(.model), color: Metro.cyan) { model.browse(.model) }
                Tile(title: "textures", value: n(.texture), icon: Metro.icon(.texture), color: Metro.magenta) { model.browse(.texture) }
            }
            HStack(alignment: .top, spacing: 8) {
                Tile(title: "animations", value: n(.animation), icon: Metro.icon(.animation), color: Metro.orange) { model.browse(.animation) }
                Tile(title: "audio", value: n(.audio), icon: Metro.icon(.audio), color: Metro.emerald) { model.browse(.audio) }
                Tile(title: "archives", value: "\(model.index.archives.count - 1)", icon: "archivebox", color: Metro.teal, wide: true) { model.browse(nil) }
            }.padding(.top, -18)
            HStack(alignment: .top, spacing: 8) {
                Tile(title: "sandbox", value: "liberty city", icon: "map", color: Metro.violet, wide: true) { model.enterSandbox() }
                Tile(title: "missions", value: "\(model.missions.count)", icon: "flag", color: Metro.steel, wide: true) { model.page = .missions }
            }.padding(.top, -18)
            HStack(alignment: .top, spacing: 8) {
                Tile(title: "tune cars", value: "cars", icon: "car", color: Metro.magenta) { model.page = .cars }
                Tile(title: "dress niko", value: "wardrobe", icon: "tshirt", color: Metro.cyan) { model.page = .wardrobe }
                Tile(title: "listen while you look around", value: "radio", icon: "radio", color: Metro.orange, wide: true) { model.page = .radio }
                Tile(title: "go online", value: "tw@", icon: "desktopcomputer", color: Metro.emerald) { model.page = .tw }
            }.padding(.top, -18)
            HStack(alignment: .top, spacing: 8) {
                Tile(title: "copy your saves and go back to them", value: "saves", icon: "clock.arrow.circlepath", color: Metro.cobalt, wide: true) { model.page = .saves }
                Tile(title: "change weapons", value: "weapons", icon: "scope", color: Metro.steel) { model.page = .weapons }
                Tile(title: "traffic, people, light", value: "city life", icon: "slider.horizontal.3", color: Metro.teal) { model.page = .life }
                Tile(title: "niko's phone", value: "phone", icon: "candybarphone", color: Metro.teal) { model.page = .phone }
            }.padding(.top, -18)
            HStack(alignment: .top, spacing: 8) {
                Tile(title: "watch television", value: "tv", icon: "tv", color: Metro.orange) { model.onStage = false; model.page = .tv }
                Tile(title: "comedy club and cabaret", value: "live on stage", icon: "theatermasks", color: Metro.magenta, wide: true) { model.onStage = true; model.page = .tv }
            }.padding(.top, -18)
            VStack(alignment: .leading, spacing: 4) { Text("game folder").font(.light(20)); Text(model.lib.root.path).font(.plain(12)).foregroundStyle(Metro.dim).textSelection(.enabled); Text(model.editing ? "edit mode is on" : "MacIV only reads from it until you turn on edit mode").font(.plain(12)).foregroundStyle(Metro.dim) }
            Flat(title: "change folder", icon: "folder", color: Metro.faint) { model.chooseFolder() }
            Text("someone called garry left something in the sandbox").font(.plain(11)).foregroundStyle(Metro.dim.opacity(0.7)).help("four letters. type them, don't search for them")
        }.foregroundStyle(.white).padding(28).frame(maxWidth: .infinity, alignment: .leading) }
    }
}
