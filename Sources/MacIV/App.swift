import SwiftUI

enum Page: String { case start, cutscenes, files, mods }

@MainActor final class AppModel: ObservableObject {
    enum Phase { case idle, loading, ready, failed(String) }
    @Published var phase = Phase.idle
    @Published var page = Page.start
    @Published var player: CutscenePlayer?
    @Published var notice: String?
    @Published var kind: Kind?
    @Published var archive: String?
    @Published var search = ""
    @Published var item: GameItem?
    @Published var scene: String?
    @Published var episode: Episode?
    @Published var editing = false
    @Published var busy = false
    @Published var plan: ModPlan?
    @Published var version = 0
    var shop: Workshop?
    private(set) var lib: GameLibrary!, assets: Assets!, index = GameIndex(), scenes: [SceneInfo] = []

    struct SceneInfo: Identifiable { let cut: Cutscene, cast: String, find: String, lines: [(Subtitle, String)]; var id: String { cut.id } }

    /// `--open <cutscene>`, `--page <name>`, `--game <folder>`, `--mod <file>`, `--item <file>` start the app at a given place; `--log <file>` writes playback figures, `--hold <seconds>` stops the clock there, `--mute` plays without sound.
    private func option(_ n: String) -> String? { let a = CommandLine.arguments; return a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }

    func start() {
        guard case .idle = phase else { return }
        if let p = option("--game") { open(URL(fileURLWithPath: p)); return }
        var tries = GameLibrary.bundledGuess; if let p = UserDefaults.standard.string(forKey: "gameFolder") { tries.insert(URL(fileURLWithPath: p), at: 0) }
        if let u = tries.lazy.compactMap(GameLibrary.locate).first { open(u) } else { phase = .failed("MacIV couldn't find Grand Theft Auto IV on this Mac.") }
    }
    func open(_ u: URL) {
        phase = .loading; editing = false; shop = nil; plan?.discard(); plan = nil; item = nil
        Task {
            do {
                try await load(u)
                shop = try? Workshop(lib); UserDefaults.standard.set(lib.root.path, forKey: "gameFolder"); phase = .ready
                if let p = option("--page").flatMap(Page.init) { page = p }
                if let m = option("--mod") { readMod([URL(fileURLWithPath: m)]) }
                if let n = option("--scene") { page = .cutscenes; scene = n }
                if let n = option("--item"), let i = index.items.first(where: { $0.file == n || $0.archive + "/" + $0.file == n }) { page = .files; search = i.file; item = i }
                if let n = option("--open"), let c = lib.cutscenes.first(where: { $0.id == n }) { page = .cutscenes; scene = n; play(c); if let t = option("--at").flatMap(Double.init) { player?.seek(t) } }
            } catch { phase = .failed(error.localizedDescription) }
        }
    }
    /// Reads the game again after a change, staying on the same page and file.
    func reload() async {
        let old = item; do { try await load(lib.root) } catch { phase = .failed("The game can't be read any more: \(error.localizedDescription)"); return }
        item = old.flatMap { o in index.items.first { $0.archive == o.archive && $0.raw == o.raw } }; version += 1
    }
    private func load(_ u: URL) async throws {
                let (l, x, s) = try await Task.detached(priority: .userInitiated) { () -> (GameLibrary, GameIndex, [SceneInfo]) in
                    let l = try GameLibrary(root: u); let s = l.cutscenes.map { c in
                        var seen = Set<String>(), cast: [String] = []
                        for m in c.file.sections.flatMap(\.models) where l.kind(m, c.episode) == .character && seen.insert(m.model.lowercased()).inserted { cast.append(People.name(m.model, c.episode)) }
                        let t = l.subtitles(c); return SceneInfo(cut: c, cast: cast.joined(separator: ", "), find: ([c.name, cast.joined(separator: " ")] + t.map(\.1)).joined(separator: " ").lowercased(), lines: t) }
                    return (l, GameIndex(l), s)
                }.value
                lib = l; index = x; scenes = s; assets = Assets(l)
    }
    func chooseFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.message = "Choose your Grand Theft Auto IV folder"; p.prompt = "Open"
        if p.runModal() == .OK, let u = p.url { open(u) }
    }
    func play(_ c: Cutscene) {
        let p = CutscenePlayer(c, assets); p.onExit = { [weak self] in self?.stop() }
        if let f = option("--log") { FileManager.default.createFile(atPath: f, contents: nil); if let h = FileHandle(forWritingAtPath: f) { p.log = { h.write(Data(($0 + "\n").utf8)) } } }
        if CommandLine.arguments.contains("--mute") { p.quiet = true }; p.hold = option("--hold").flatMap(Double.init); player = p
    }
    func stop() { player?.close(); player = nil }
    func browse(_ k: Kind?) { kind = k; archive = nil; search = ""; page = .files }

    /// Runs an export off the main thread and reports what happened.
    func export(_ work: @escaping @Sendable (URL) throws -> String) {
        guard let d = Exporter.pickFolder() else { return }
        notice = "exporting"
        Task { let r = await Task.detached { do { return try work(d) } catch { return error.localizedDescription } }.value; notice = r; try? await Task.sleep(for: .seconds(6)); if notice == r { notice = nil } }
    }
}

/// Readable names for the game's model names.
enum People {
    static let known = ["player": "niko", "cs_philb": "phil bell", "cs_rayb": "ray boccino", "cs_jimmyp": "jimmy pegorino"]
    static func name(_ m: String, _ e: Episode) -> String {
        let n = m.lowercased(); if n == "player" { return e == .iv ? "niko" : e == .tlad ? "johnny" : "luis" }
        if let k = known[n] { return k }
        for p in ["ig_", "cs_", "csb_"] where n.hasPrefix(p) { return n.dropFirst(p.count).replacingOccurrences(of: "_", with: " ") }
        return n.replacingOccurrences(of: "_", with: " ")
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
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Metro.back.ignoresSafeArea()
            switch model.phase {
            case .idle, .loading: Loading(text: "opening your game")
            case .failed(let why): VStack(alignment: .leading, spacing: 18) { Text("macIV").font(.system(size: 64, weight: .thin)); Text(why).font(.light(20)); Text("Choose the folder that has GTAIV.exe in it.").foregroundStyle(Metro.dim); Flat(title: "choose folder", icon: "folder") { model.chooseFolder() } }
                    .foregroundStyle(.white).padding(60).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            case .ready:
                if let p = model.player { PlayerView(player: p).id(ObjectIdentifier(p)) } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Pivot(items: [(Page.start, "start"), (.cutscenes, "cutscenes"), (.files, "files"), (.mods, "mods")], pick: $model.page, size: 42).padding(.leading, 28).padding(.top, 30)
                        Group { switch model.page { case .start: StartView(); case .cutscenes: CutscenesView(); case .files: FilesView(); case .mods: ModsView() } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            }
            if let n = model.notice { Text(n).font(.plain(14)).foregroundStyle(.white).padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Metro.accent) }
        }.ignoresSafeArea()
    }
}
/// The row of sliding dots.
struct Loading: View { let text: String; @State private var go = false
    var body: some View { VStack(spacing: 22) { ZStack { ForEach(0..<5) { i in Rectangle().fill(.white).frame(width: 6, height: 6).offset(x: go ? 160 : -160).opacity(go ? 0.2 : 1).animation(.timingCurve(0.1, 0.8, 0.9, 0.2, duration: 2).repeatForever(autoreverses: false).delay(Double(i) * 0.16), value: go) } }.frame(width: 340, height: 6)
        Text(text).font(.light(20)).foregroundStyle(.white) }.frame(maxWidth: .infinity, maxHeight: .infinity).onAppear { go = true } } }

struct StartView: View {
    @EnvironmentObject var model: AppModel
    private func n(_ k: Kind) -> String { model.index.items.lazy.filter { $0.kind == k }.count.formatted() }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 26) {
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
            VStack(alignment: .leading, spacing: 4) { Text("game folder").font(.light(20)); Text(model.lib.root.path).font(.plain(12)).foregroundStyle(Metro.dim).textSelection(.enabled); Text(model.editing ? "edit mode is on" : "MacIV only reads from it until you turn on edit mode").font(.plain(12)).foregroundStyle(Metro.dim) }
            Flat(title: "change folder", icon: "folder", color: Metro.faint) { model.chooseFolder() }
        }.foregroundStyle(.white).padding(28).frame(maxWidth: .infinity, alignment: .leading) }
    }
}
