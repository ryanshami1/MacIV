import SwiftUI
import WebKit

/// The computers in the game's internet cafés, with the game's own pages, letters and sounds. What the game would do because of a click, like paying for a ringtone or answering a mission's email, is only shown; the saved game stays as it is.
@MainActor final class Computer: NSObject, ObservableObject, WKScriptMessageHandler {
    /// The cafés differ in what is on the radio.
    enum Cafe: String, CaseIterable { case outlook = "outlook park", easton = "lower easton", holland = "north holland", berchem = "berchem"
        var station: String { switch self { case .outlook, .berchem: "radio_classical_ambient"; case .easton: "radio_dance_rock"; case .holland: "radio_jazz_nation" } } }
    private struct Visit { let address: String, numbers: [Int32] }
    @Published private(set) var ready = false
    @Published private(set) var emails = 0
    @Published private(set) var fromSave = false
    @Published private(set) var failed = false
    @Published var cafe = Cafe(rawValue: UserDefaults.standard.string(forKey: "cafe") ?? "") ?? .outlook { didSet { if cafe != oldValue { if !CommandLine.arguments.contains("--unsaved") { UserDefaults.standard.set(cafe.rawValue, forKey: "cafe") }; playing = false; music() } } }
    let view: WKWebView
    private let files = WebFiles(), speaker = WebSpeaker(); private var world: WebWorld?, sounds: WebSounds?, memory = WebMemory(save: nil), script: WebScript?, past: [Visit] = [], spot = -1, timer: Timer?, shell = false, playing = false, address = "", page: WebPage?, turn = 0
    private weak var radio: Radio?; private var watch: NSObjectProtocol?
    private static let desktop = "hidden/OScafe.html"

    override init() {
        let c = WKWebViewConfiguration(); c.setURLSchemeHandler(files, forURLScheme: WebWorld.scheme); c.websiteDataStore = .nonPersistent(); view = WKWebView(frame: .zero, configuration: c)
        super.init(); c.userContentController.add(Leash(self), name: "web"); view.setValue(false, forKey: "drawsBackground"); view.allowsMagnification = false
    }
    /// Keeps the page from holding on to the computer.
    private final class Leash: NSObject, WKScriptMessageHandler { weak var to: Computer?; init(_ c: Computer) { to = c }; func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(c, didReceive: m) } }

    /// Sits down at the computer.
    func enter(_ lib: GameLibrary, _ r: Radio) {
        radio = r; r.read(lib); music(); if world?.lib === lib { recall(); return }
        ready = false; shell = false; world = nil; sounds = nil; let t = CommandLine.arguments
        Task {
            let w = await Task.detached(priority: .userInitiated) { WebWorld(lib) }.value; failed = w.font == nil || w.page(Self.desktop) == nil; guard !failed else { return }
            world = w; files.world = w; recall(); past = [Visit(address: Self.desktop, numbers: [])]; spot = 0
            // For tests: opens an address by itself.
            if let i = t.firstIndex(of: "--address"), i + 1 < t.count { past.append(Visit(address: t[i + 1], numbers: [])); spot = 1 }
            view.loadHTMLString(webShell, baseURL: URL(string: WebWorld.scheme + "://game/")); ready = true
            sounds = await Task.detached(priority: .userInitiated) { WebSounds(lib) }.value
        }
    }
    /// Gets up again.
    func leave() { timer?.invalidate(); timer = nil; speaker.hush(); if playing { radio?.stop(); playing = false } }
    /// Reads the inbox and the news from the newest save.
    private func recall() {
        let a = CommandLine.arguments, u = a.firstIndex(of: "--save").flatMap { $0 + 1 < a.count ? URL(fileURLWithPath: a[$0 + 1]) : nil } ?? LiveReader.newest()?.0
        memory = WebMemory(save: u.flatMap { try? Data(contentsOf: $0) }); emails = memory.emails; fromSave = memory.saved; if shell { open() }
    }
    private func music() {
        guard let radio, radio.on == nil || playing || radio.on.map({ s in Cafe.allCases.contains { s.id.hasSuffix($0.station) } }) == true else { return }
        if let s = radio.stations.first(where: { $0.id == "pc/audio/sfx/" + cafe.station }) { if radio.on?.id != s.id { radio.tune(s) }; playing = true; return }
        // The stations are still being read.
        Task { [weak self] in try? await Task.sleep(for: .milliseconds(400)); guard let self, self.radio?.stations.isEmpty == true || !self.playing, self.view.window != nil else { return }; self.music() }
    }

    // MARK: going places

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: String], let k = d["k"] else { return }; let v = d["v"] ?? ""
        switch k {
        case "ready": shell = true; open()
        case "click": speaker.play(sounds?.wav(WebSounds.click)); case "key": speaker.play(sounds?.wav(WebSounds.key))
        case "back": speaker.play(sounds?.wav(WebSounds.back)); go(-1); case "forward": speaker.play(sounds?.wav(WebSounds.back)); go(1)
        case "home": visit(WebWorld.home); case "mail": visit(WebWorld.mail)
        case "typed": visit(v)
        case "go": follow(v)
        case "error": NSLog("tw@ page: %@", v)
        default: break }
    }
    private func go(_ by: Int) { guard past.indices.contains(spot + by), spot + by > 0 else { return }; spot += by; open() }
    private func visit(_ a: String, _ numbers: [Int32] = []) { past = Array(past.prefix(spot + 1)) + [Visit(address: a, numbers: numbers)]; spot = past.count - 1; open() }
    private func follow(_ h: String) {
        if h.uppercased() == "BACK" { go(-1); return }
        guard let n = Int32(h) else { if !h.isEmpty, h != "#" { visit(world?.full(h, from: address) ?? h) }; return }
        if n == 1001 { visit(WebWorld.home) } else if n == 1000, address == Self.desktop { past = [past[0]]; spot = 0; open() } else { step(click: n) }
    }
    /// Shows the page that is on now, after the moment the game takes for it.
    private func open() {
        guard let world, past.indices.contains(spot) else { return }; let v = past[spot]; turn += 1; let t = turn; timer?.invalidate(); script?.leave(); script = nil; speaker.hush(); view.evaluateJavaScript("wait()")
        Task {
            let first = world.page(v.address), a = first == nil ? WebWorld.wrong : v.address; try? await Task.sleep(for: .milliseconds(v.address == Self.desktop ? 60 : 280)); guard t == turn, let p = first ?? world.page(a) else { return }
            address = a; page = p; script = world.script(a, memory, v.numbers, asked: v.address); script?.run(); let desk = v.address == Self.desktop
            let told: [String: Any] = ["html": p.body, "css": p.css, "back": p.back, "url": desk ? "" : v.address, "desk": desk, "can": [spot > 1, spot + 1 < past.count], "side": "twat", "fill": filling()]
            _ = try? await view.callAsyncJavaScript("show(p)", arguments: ["p": told], contentWorld: .page); script?.changed = false; hear(); if moved() { return }; picture()
            if script?.done == false { timer = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } } }
        }
    }
    /// For tests: `--picture <file>` saves what the screen shows, `--press <link,link>` first clicks on some links or buttons, or types a `=text`.
    private var presses = CommandLine.arguments.firstIndex(of: "--press").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1].split(separator: ",").map(String.init) : nil } ?? []
    private func picture() {
        let a = CommandLine.arguments; guard let i = a.firstIndex(of: "--picture"), i + 1 < a.count else { return }
        let t = turn; Task { try? await Task.sleep(for: .milliseconds(1200)); guard t == turn else { return }; if !presses.isEmpty { let r = try? await view.callAsyncJavaScript("return press(w)", arguments: ["w": presses.removeFirst()], contentWorld: .page); NSLog("tw@ page: %@", "\(r ?? "?")"); try? await Task.sleep(for: .milliseconds(100)); if t == turn { picture() }; return }
            guard let p = try? await view.takeSnapshot(configuration: nil), let c = p.cgImage(forProposedRect: nil, context: nil, hints: nil) else { NSLog("tw@ page: no picture"); return }; _ = c.write(URL(fileURLWithPath: a[i + 1])); NSLog("tw@ page: picture saved") }
    }
    private func filling() -> [String: String] { guard let world, let page else { return [:] }; return world.common(page, memory).merging(script?.filled ?? [:]) { $0.isEmpty || !$1.isEmpty ? $1 : $0 }.mapValues { world.dress($0, address) } }
    /// Lets the page's script go on, and shows what it changed.
    private func step(click: Int32? = nil) {
        guard let script else { return }; script.run(click: click); hear(); if moved() { return }
        if script.changed { script.changed = false; view.callAsyncJavaScript("fill(o)", arguments: ["o": filling()], in: nil, in: .page) }; if script.done { timer?.invalidate() }
    }
    private func hear() { for s in script?.takeSounds() ?? [] { switch s { case .named(let n): speaker.play(sounds?.wav(n)); case .ring(let n): speaker.play(sounds?.wav(WebSounds.ring(n)), ring: true); case .quiet: speaker.hush() } } }
    /// Whether the script sent the player on to another page.
    private func moved() -> Bool { guard let (a, n) = memory.next() else { return false }; visit(a, n); return true }
}

/// Hands the page its pictures and its font. Nothing comes from the real internet.
final class WebFiles: NSObject, WKURLSchemeHandler {
    var world: WebWorld?; private var open = Set<ObjectIdentifier>()
    func webView(_ v: WKWebView, start t: WKURLSchemeTask) {
        guard let u = t.request.url, let world else { t.didFailWithError(URLError(.fileDoesNotExist)); return }; let id = ObjectIdentifier(t), path = String(u.path.dropFirst()); open.insert(id)
        DispatchQueue.global(qos: .userInitiated).async { let d = path == "font" ? world.font : world.png(path)
            DispatchQueue.main.async { [self] in guard open.remove(id) != nil else { return }
                guard let d, let r = HTTPURLResponse(url: u, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": path == "font" ? "font/ttf" : "image/png", "Content-Length": "\(d.count)", "Access-Control-Allow-Origin": "*"]) else { t.didFailWithError(URLError(.fileDoesNotExist)); return }
                t.didReceive(r); t.didReceive(d); t.didFinish() } }
    }
    func webView(_ v: WKWebView, stop t: WKURLSchemeTask) { open.remove(ObjectIdentifier(t)) }
}

private struct Screen: NSViewRepresentable { let view: WKWebView; func makeNSView(context: Context) -> WKWebView { view }; func updateNSView(_ v: WKWebView, context: Context) {} }

struct ComputerView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var computer: Computer
    private var note: String { !computer.fromSave ? "no saved game was found, so the inbox is empty" : computer.emails == 0 ? "your newest save has no emails yet" : "\(computer.emails) \(computer.emails == 1 ? "email" : "emails") from your newest save" }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                if computer.ready { Screen(view: computer.view) } else if computer.failed { Text("MacIV couldn't read the game's web pages from this folder.").font(.light(20)) } else { Text("switching the computer on").font(.light(20)).foregroundStyle(Metro.dim) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 22) {
                ForEach(Computer.Cafe.allCases, id: \.self) { c in Button { computer.cafe = c } label: { Text(c.rawValue).font(.light(18)).foregroundStyle(computer.cafe == c ? .white : Metro.dim) }.buttonStyle(.plain).accessibilityAddTraits(computer.cafe == c ? .isSelected : []) }
                Spacer(); Text(note).font(.plain(12)).foregroundStyle(Metro.dim)
            }
        }.foregroundStyle(.white).padding(.horizontal, 28).padding(.bottom, 18)
        .onAppear { computer.enter(model.lib, model.radio) }.onDisappear { computer.leave() }
    }
}
