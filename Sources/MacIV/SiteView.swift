import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// The website that is being made, and the café's browser showing it.
@MainActor final class SiteDesk: NSObject, ObservableObject, WKScriptMessageHandler {
    @Published private(set) var sites: [MySite] = []
    @Published var site: MySite? { didSet { if site != oldValue { changed() } } }
    @Published var page = 0 { didSet { if page != oldValue { block = nil; draw(top: true) } } }
    @Published var block: UUID?
    @Published private(set) var failed = ""
    let view: WKWebView, shelf: SiteShelf
    private let files = WebFiles(); private var lib: GameLibrary?, world: WebWorld?, like: SitePattern?, shell = false, wait: Task<Void, Never>?, turn = 0

    override init() {
        shelf = .usual
        let c = WKWebViewConfiguration(); c.setURLSchemeHandler(files, forURLScheme: WebWorld.scheme); c.websiteDataStore = .nonPersistent(); view = WKWebView(frame: .zero, configuration: c); super.init()
        c.userContentController.add(Leash(self), name: "web"); view.setValue(false, forKey: "drawsBackground")
    }
    private final class Leash: NSObject, WKScriptMessageHandler { weak var to: SiteDesk?; init(_ d: SiteDesk) { to = d }; func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(c, didReceive: m) } }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: String], let k = d["k"] else { return }
        if k == "ready" { shell = true; draw(top: true) }
        // A link to another page of the site opens that page.
        if k == "go", let s = site, let v = d["v"], let i = s.pages.firstIndex(where: { s.target("page:" + $0.name) == v }) { page = i }
    }

    func start(_ l: GameLibrary) {
        sites = shelf.list(); guard lib !== l else { return }; lib = l
        Task { let r = await Task.detached(priority: .userInitiated) { Result { (try SitePattern(l), WebWorld(l)) } }.value
            switch r { case .success(let (p, w)): like = p; world = w; files.world = w; view.loadHTMLString(webShell, baseURL: URL(string: WebWorld.scheme + "://game/")); case .failure(let e): failed = e.localizedDescription } }
        if CommandLine.arguments.contains("--make"), let f = sites.first { open(f) }
    }
    func open(_ s: MySite) { site = s; page = 0; block = s.pages[0].blocks.first?.id; draw(top: true) }
    func new() { var n = 1; while sites.contains(where: { $0.address == MySite.new(n).address }) { n += 1 }; let s = MySite.new(n); do { try shelf.save(s); sites = shelf.list(); open(s) } catch { failed = error.localizedDescription } }
    func close() { save(); site = nil; sites = shelf.list() }
    func throwAway(_ s: MySite) { try? FileManager.default.trashItem(at: shelf.folder(s), resultingItemURL: nil); site = nil; sites = shelf.list() }
    private func save() { guard let s = site else { return }; do { try shelf.save(s); failed = "" } catch { failed = error.localizedDescription } }
    private func changed() { guard site != nil else { return }; wait?.cancel(); wait = Task { try? await Task.sleep(for: .milliseconds(250)); guard !Task.isCancelled else { return }; save(); draw(top: false) } }

    /// Writes the page the way the game will get it, reads that again and shows it, so what is seen is what was written.
    func draw(top: Bool) {
        guard shell, let world, let like, let s = site, s.pages.indices.contains(page) else { return }; turn += 1; let t = turn, p = s.pages[page], shelf = shelf, a = s.address + "/" + p.name + ".html", shown = page == 0 ? s.address : a
        Task {
            let r = await Task.detached(priority: .userInitiated) { () -> Result<WebPage, Error> in Result { var one = s; one.pages = [p]; world.put(try shelf.writes(one, like)); guard let w = world.page(a) else { throw ViewerError("This page couldn't be written.") }; return w } }.value
            guard t == turn else { return }
            switch r { case .failure(let e): failed = e.localizedDescription
            case .success(let w): let told: [String: Any] = ["html": w.body, "css": w.css, "back": w.back, "url": shown, "desk": false, "can": [false, false], "side": "twat", "fill": [String: String]()]
                _ = try? await view.callAsyncJavaScript("const was = at; show(p); if (keep) { scroll(was); setTimeout(() => scroll(was), 60) }", arguments: ["p": told, "keep": !top], contentWorld: .page)
                if CommandLine.arguments.contains("--make") { picture() } }
        }
    }
    private func picture() {
        let a = CommandLine.arguments; guard let i = a.firstIndex(of: "--picture"), i + 1 < a.count else { return }
        Task { try? await Task.sleep(for: .milliseconds(900)); if let c = (try? await view.takeSnapshot(configuration: nil))?.cgImage(forProposedRect: nil, context: nil, hints: nil) { c.write(URL(fileURLWithPath: a[i + 1])) } }
    }
}

private struct Browser: NSViewRepresentable { let view: WKWebView; func makeNSView(context: Context) -> WKWebView { view }; func updateNSView(_ v: WKWebView, context: Context) {} }

struct SiteView: View {
    let close: () -> Void
    @EnvironmentObject var model: AppModel
    @StateObject private var desk = SiteDesk()
    static func send(_ s: MySite) -> URL {
        var c = URLComponents(string: "https://github.com/ryanshami1/twat/issues/new")!; c.queryItems = [.init(name: "title", value: "Website: " + s.address), .init(name: "body", value: "Drag \(s.address).zip in here, wait until its link shows up, then press Create.\n\n")]; return c.url!
    }
    /// Whether this site is already in the game folder, so that its address counts as its own.
    private var placed: Bool { let t = "Website " + (desk.site?.address ?? ""); return model.shop?.edits.contains { $0.title == t && $0.off != true } == true }

    var body: some View {
        Group { if desk.site != nil { editor } else { list } }.foregroundStyle(.white).padding(.horizontal, 28).padding(.top, 3).padding(.bottom, 18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .onAppear { if let l = model.lib { desk.start(l) } }.onDisappear { if desk.site != nil { desk.close() }; model.computer.mine() }
    }
    private var list: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) { Round(icon: "arrow.left", help: "back to the café", action: close); Text("your websites").font(.light(28)) }
            Text("Make a website, visit it at a tw@ café in the game, and send it in for everyone to see.").font(.plain(14)).foregroundStyle(Metro.dim)
            ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 308, maximum: 308), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                Tile(title: "new website", value: "start", icon: "plus", color: Metro.accent, wide: true) { desk.new() }
                Tile(title: "a website someone sent", value: "open", icon: "tray.and.arrow.down", color: Metro.violet, wide: true) { if let u = model.pick("Choose the zip file of a website made with MacIV", [.zip]).first { do { desk.open(try desk.shelf.open(u)) } catch { model.say(error.localizedDescription) } } }
                ForEach(desk.sites) { s in Tile(title: s.address, value: s.pages[0].title, icon: "globe", color: Metro.emerald, wide: true) { desk.open(s) } }
            } }
            if !desk.failed.isEmpty { Text(desk.failed).foregroundStyle(Metro.orange) }
        }
    }

    private var site: Binding<MySite> { Binding { desk.site ?? .new(1) } set: { desk.site = $0 } }
    private var page: Binding<MySite.Page> { Binding { let s = site.wrappedValue; return s.pages[min(desk.page, s.pages.count - 1)] } set: { guard var s = desk.site, s.pages.indices.contains(desk.page) else { return }; s.pages[desk.page] = $0; desk.site = s } }
    private var editor: some View {
        let wrong = MySite.wrong(site.wrappedValue.address, model.lib, own: placed)
        return HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) { Round(icon: "arrow.left", help: "your websites") { desk.close() }; field("address", site.address) }
                if let wrong { Text(wrong).font(.plain(12)).foregroundStyle(Metro.orange) }
                HStack(spacing: 10) { ScrollView(.horizontal) { Pivot(items: site.wrappedValue.pages.enumerated().map { ($0, $1.name == "index" ? "first page" : $1.name) }, pick: $desk.page, size: 16) }.scrollIndicators(.never); Round(icon: "plus", size: 26, help: "add a page", action: addPage) }
                ScrollView { VStack(alignment: .leading, spacing: 4) {
                    looks
                    ForEach(page.wrappedValue.blocks) { b in
                        Row(title: Self.title(b), detail: b.text.isEmpty ? "" : Self.word(b.kind), icon: Self.icon(b.kind), spoken: true, on: desk.block == b.id) { desk.block = desk.block == b.id ? nil : b.id }
                        if desk.block == b.id, let i = page.wrappedValue.blocks.firstIndex(where: { $0.id == b.id }) { details(i) }
                    }
                    Text("add").font(.light(20)).padding(.top, 12)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], spacing: 6) { ForEach(MySite.Kind.allCases, id: \.self) { k in
                        Button { add(k) } label: { VStack(alignment: .leading) { Image(systemName: Self.icon(k)).font(.system(size: 18, weight: .light)); Spacer(); Text(Self.word(k)).font(.plain(12)).lineLimit(1) }.padding(9).frame(maxWidth: .infinity, alignment: .leading).frame(height: 62).background(Metro.panel) }.buttonStyle(Press())
                    } }
                }.padding(.trailing, 6) }
            }.frame(width: 340)
            VStack(alignment: .leading, spacing: 12) {
                Browser(view: desk.view).frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 8) {
                    Flat(title: "put it in the game", icon: "gamecontroller") { install() }.disabled(wrong != nil || model.busy).opacity(wrong == nil ? 1 : 0.4)
                    Flat(title: "send it in", icon: "paperplane", color: Metro.emerald) { submit() }.disabled(wrong != nil).opacity(wrong == nil ? 1 : 0.4)
                    Spacer(); Flat(title: "delete", icon: "trash", color: Metro.faint) { if let s = desk.site, AppModel.ask("Delete \(s.address)?", "It goes to the Trash. If you put it in the game, take it out on the Mods page.", "Delete") { desk.throwAway(s) } }
                }
                Text(desk.failed.isEmpty ? "In the game, sit down at a tw@ café, click the address bar and type \(site.wrappedValue.address)." : desk.failed).font(.plain(12)).foregroundStyle(desk.failed.isEmpty ? Metro.dim : Metro.orange)
            }
        }
    }
    /// What goes for the whole page.
    private var looks: some View {
        VStack(alignment: .leading, spacing: 8) {
            named("title", page.title); if desk.page == 0 { named("made by", site.author) }
            HStack(spacing: 14) { shade("page", page.back); shade("words", page.ink); shade("links", page.links); Spacer(); if desk.page > 0 { Round(icon: "trash", size: 26, help: "delete this page") { guard var s = desk.site else { return }; let n = desk.page; desk.page = 0; s.pages.remove(at: n); desk.site = s } } }
        }.padding(.bottom, 8)
    }
    @ViewBuilder private func details(_ i: Int) -> some View {
        let id = page.wrappedValue.blocks[i].id, b: Binding<MySite.Block> = Binding { page.wrappedValue.blocks.first { $0.id == id } ?? .init(.gap) } set: { v in var p = page.wrappedValue; if let k = p.blocks.firstIndex(where: { $0.id == id }) { p.blocks[k] = v; page.wrappedValue = p } }, k = b.wrappedValue.kind
        VStack(alignment: .leading, spacing: 9) {
            if [.heading, .link].contains(k) { field("words", b.text) }
            if [.text, .beside].contains(k) { TextEditor(text: b.text).font(.plain(14)).scrollContentBackground(.hidden).padding(4).background(Metro.back).frame(height: 96).accessibilityLabel("words") }
            if [.picture, .beside].contains(k) { Flat(title: b.wrappedValue.picture.isEmpty ? "choose a picture" : "change the picture", icon: "photo", color: Metro.magenta) { choose(b) } }
            if [.picture, .beside, .link].contains(k) { HStack { field("goes to", b.link); Menu { ForEach(site.wrappedValue.pages, id: \.name) { p in Button(p.name == "index" ? "first page" : p.name) { b.wrappedValue.link = "page:" + p.name } }; Button("Eyefind") { b.wrappedValue.link = WebWorld.home }; Button("nowhere") { b.wrappedValue.link = "" } } label: { Image(systemName: "list.bullet") }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("pages to link to") } }
            if ![.line, .gap].contains(k) {
                Pivot(items: k == .beside ? [(0, "picture left"), (1, "picture right")] : [(0, "left"), (2, "middle"), (1, "right")], pick: b.align)
                if k != .picture { HStack(spacing: 4) { Text("size").font(.plain(12)).foregroundStyle(Metro.dim).padding(.trailing, 6); Pivot(items: MySite.sizes.map { ($0, "\($0)") }, pick: b.size, size: 13) } }
            }
            HStack(spacing: 14) { if k != .picture, k != .gap { shade(k == .line ? "colour" : "words", Binding { b.wrappedValue.ink ?? (k == .link ? page.wrappedValue.links : page.wrappedValue.ink) } set: { b.wrappedValue.ink = $0 }) }; if k != .line { shade("behind", Binding { b.wrappedValue.back ?? page.wrappedValue.back } set: { b.wrappedValue.back = $0 }) }
                Spacer(); Round(icon: "arrow.up", size: 26, help: "move up") { move(id, -1) }; Round(icon: "arrow.down", size: 26, help: "move down") { move(id, 1) }; Round(icon: "trash", size: 26, help: "take it out") { page.wrappedValue.blocks.removeAll { $0.id == id }; desk.block = nil } }
        }.padding(10).background(Metro.panel)
    }

    private func field(_ t: String, _ v: Binding<String>) -> some View { TextField(t, text: v).textFieldStyle(.plain).font(.plain(14)).padding(7).background(Metro.panel).accessibilityLabel(t).help(t) }
    private func named(_ t: String, _ v: Binding<String>) -> some View { HStack(spacing: 8) { Text(t).font(.plain(12)).foregroundStyle(Metro.dim).fixedSize().frame(width: 52, alignment: .leading); field(t, v) } }
    private func shade(_ t: String, _ v: Binding<UInt32>) -> some View {
        ColorPicker(selection: Binding { Color(.sRGB, red: Double(v.wrappedValue >> 16 & 255) / 255, green: Double(v.wrappedValue >> 8 & 255) / 255, blue: Double(v.wrappedValue & 255) / 255) } set: { if let c = NSColor($0).usingColorSpace(.sRGB) { v.wrappedValue = UInt32((c.redComponent * 255).rounded()) << 16 | UInt32((c.greenComponent * 255).rounded()) << 8 | UInt32((c.blueComponent * 255).rounded()) } }, supportsOpacity: false) { Text(t).font(.plain(12)).foregroundStyle(Metro.dim) }.fixedSize()
    }
    static func word(_ k: MySite.Kind) -> String { switch k { case .heading: "heading"; case .text: "text"; case .picture: "picture"; case .beside: "picture and text"; case .link: "link"; case .line: "line"; case .gap: "space" } }
    static func icon(_ k: MySite.Kind) -> String { switch k { case .heading: "textformat.size"; case .text: "text.alignleft"; case .picture: "photo"; case .beside: "photo.on.rectangle"; case .link: "link"; case .line: "minus"; case .gap: "arrow.up.and.down" } }
    static func title(_ b: MySite.Block) -> String { let t = b.text.replacingOccurrences(of: "\n", with: " "); return t.isEmpty ? word(b.kind) : String(t.prefix(60)) }

    private func add(_ k: MySite.Kind) {
        let b = MySite.Block(k, k == .heading ? "A heading" : k == .text || k == .beside ? "Some words." : k == .link ? "a link" : ""), i = page.wrappedValue.blocks.firstIndex { $0.id == desk.block }.map { $0 + 1 } ?? page.wrappedValue.blocks.count; page.wrappedValue.blocks.insert(b, at: i); desk.block = b.id
        if k == .picture || k == .beside { choose(Binding { page.wrappedValue.blocks.first { $0.id == b.id } ?? b } set: { v in if let n = page.wrappedValue.blocks.firstIndex(where: { $0.id == b.id }) { page.wrappedValue.blocks[n] = v } }) }
    }
    private func choose(_ b: Binding<MySite.Block>) { guard let s = desk.site, let u = model.pick("Choose a picture for your website", [.image]).first else { return }; do { b.wrappedValue.picture = try desk.shelf.add(u, to: s) } catch { model.say(error.localizedDescription) } }
    private func move(_ id: UUID, _ by: Int) { var p = page.wrappedValue; guard let i = p.blocks.firstIndex(where: { $0.id == id }), p.blocks.indices.contains(i + by) else { return }; p.blocks.swapAt(i, i + by); page.wrappedValue = p }
    private func addPage() { guard var s = desk.site else { return }; var n = 2; while s.pages.contains(where: { $0.name == "page\(n)" }) { n += 1 }; let f = s.pages[0]; s.pages.append(.init(name: "page\(n)", title: f.title, back: f.back, ink: f.ink, links: f.links, blocks: [.init(.heading, "Page \(n)")])); desk.site = s; desk.page = s.pages.count - 1 }

    /// It goes in as a mod of its own, so it can be taken out like any other.
    private func install() {
        guard let s = desk.site else { return }; let shelf = desk.shelf, title = "Website " + s.address; try? shelf.save(s)
        if model.toPort { model.port("putting \(s.address) in the game") { m, l in try m.install(title, try shelf.writes(s, try SitePattern(l)), l); return "\(s.address) is in the game. Turn on Load mods in Liberty Pro Max." } }
        else if let l = model.lib { do { let w = try shelf.writes(s, try SitePattern(l)); model.change("putting \(s.address) in the game") { try $0.apply(title, w, mod: true); return "\(s.address) is in the game" } } catch { model.say(error.localizedDescription) } }
    }
    private func submit() {
        guard let s = desk.site, let l = model.lib, AppModel.ask("Send in \(s.address)?", "MacIV saves a zip file with your words and pictures and opens GitHub, where you drag it in. You need a GitHub account, and anyone can see what you send.\n\nIt goes on the tw@ website once it has been approved. Only use words and pictures you may share.", "Save the File") else { return }
        let p = NSSavePanel(); p.nameFieldStringValue = s.address + ".zip"; p.prompt = "Save"; guard p.runModal() == .OK, let u = p.url else { return }
        do { try Exporter.check(u.deletingLastPathComponent(), l); try desk.shelf.save(s); try desk.shelf.export(s, to: u); NSWorkspace.shared.activateFileViewerSelecting([u]); NSWorkspace.shared.open(Self.send(s)); model.say("Drag \(u.lastPathComponent) onto the page in your browser") } catch { model.say(error.localizedDescription) }
    }
}
