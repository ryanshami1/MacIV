import SwiftUI

/// Copies of saved games. The game keeps its saves in numbered slots; MacIV's copies lie in a folder of its own, each with a name.
struct SaveShelf: Sendable {
    /// Where the game's saves are, and where the copies go.
    let slots: [URL], home: URL; var trash = true
    static let usual = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/Saves")
    private static let way = "gtaiv/drive_c/Documents and Settings/Player/Local Settings/Application Data/Rockstar Games/GTA IV/savegames"
    /// `--saves-folder <folder>` uses the folders `game` and `copies` in it, for tests.
    init() {
        let a = CommandLine.arguments; if let i = a.firstIndex(of: "--saves-folder"), i + 1 < a.count { let u = URL(fileURLWithPath: a[i + 1]); self.init([u.appendingPathComponent("game")], u.appendingPathComponent("copies")); return }
        self.init([FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Self.way)], Self.usual)
    }
    init(_ s: [URL], _ h: URL) { slots = s; home = h }

    /// A saved game in one of the game's slots.
    struct Slot: Identifiable, Equatable, Sendable { let url: URL, date: Date, save: Live.Save?, hash: String; var id: String { url.path }; var file: String { url.lastPathComponent }; var title: String { save?.title ?? "" }; var game: String { save.flatMap { $0.game == 0 ? nil : CompanionView.games[min(2, $0.game)] } ?? "" } }
    /// What is written next to a copy.
    struct Note: Codable, Equatable, Sendable { var name: String; let file: String, folder: String, saved: Date, made: Date, hash: String; var auto = false }
    struct Copy: Identifiable, Equatable, Sendable { let dir: URL, note: Note, save: Live.Save?; var id: String { dir.lastPathComponent } }

    /// The number the player sees: SGTA400 is slot 1.
    static func number(_ f: String) -> Int? { let u = f.uppercased(); guard u.hasPrefix("SGTA"), u.count == 7, let n = Int(u.suffix(2)), n < 16 else { return nil }; return n + 1 }
    static func date(_ u: URL) -> Date { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date ?? .distantPast }

    func games(_ names: [Int: String]) -> [Slot] {
        var out: [Slot] = []; for s in slots { for u in (FileManager.default.enumerator(at: s, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []) where Self.number(u.lastPathComponent) != nil { guard let d = try? Data(contentsOf: u) else { continue }; let t = Self.date(u); out.append(Slot(url: u, date: t, save: Live.save(d, names, t), hash: Workshop.hash(d))) } }
        return out.sorted { $0.date > $1.date }
    }
    func copies(_ names: [Int: String]) -> [Copy] {
        ((try? FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: nil)) ?? []).compactMap { d in guard let n = note(d) else { return nil }; return Copy(dir: d, note: n, save: (try? Data(contentsOf: d.appendingPathComponent(n.file))).flatMap { Live.save($0, names, n.saved) }) }.sorted { $0.note.made > $1.note.made }
    }
    private func note(_ d: URL) -> Note? { (try? Data(contentsOf: d.appendingPathComponent("note.json"))).flatMap { try? JSONDecoder().decode(Note.self, from: $0) }.flatMap { Self.number($0.file) == nil ? nil : $0 } }
    private func write(_ n: Note, _ d: URL) throws { try JSONEncoder().encode(n).write(to: d.appendingPathComponent("note.json"), options: .atomic) }

    /// Copies a slot. The copy is made under a hidden name and only shown once it reads back the same.
    @discardableResult func keep(_ u: URL, _ name: String, auto: Bool = false) throws -> Note {
        let f = FileManager.default, d = try Data(contentsOf: u), id = UUID().uuidString, tmp = home.appendingPathComponent("." + id); guard Self.number(u.lastPathComponent) != nil, !d.isEmpty else { throw ViewerError("That isn't a saved game.") }
        try f.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? f.removeItem(at: tmp) }
        let n = Note(name: name, file: u.lastPathComponent, folder: u.deletingLastPathComponent().path, saved: Self.date(u), made: Date(), hash: Workshop.hash(d), auto: auto), to = tmp.appendingPathComponent(n.file); try d.write(to: to); try write(n, tmp)
        guard let back = try? Data(contentsOf: to), Workshop.hash(back) == n.hash else { throw ViewerError("The copy didn't come out right, so it was thrown away. Is the disk full?") }; try f.moveItem(at: tmp, to: home.appendingPathComponent(id)); return n
    }
    func rename(_ c: Copy, _ name: String) throws { var n = c.note; n.name = name; n.auto = false; try write(n, c.dir) }
    /// Copies go to the Trash, so one thrown away by mistake can be put back.
    func remove(_ c: Copy) throws { if trash { try FileManager.default.trashItem(at: c.dir, resultingItemURL: nil) } else { try FileManager.default.removeItem(at: c.dir) } }
    /// Puts a copy back into its slot. What is in the slot now is copied first.
    func restore(_ c: Copy) throws {
        if Workshop.running() { throw ViewerError("The game is running. Quit it first, then try again.") }
        let f = FileManager.default, d = try Data(contentsOf: c.dir.appendingPathComponent(c.note.file)); guard Workshop.hash(d) == c.note.hash else { throw ViewerError("This copy is damaged, so your save was left as it is.") }
        var folder = URL(fileURLWithPath: c.note.folder), dir: ObjCBool = false
        if !f.fileExists(atPath: folder.path, isDirectory: &dir) || !dir.boolValue { guard let s = slots.first(where: { f.fileExists(atPath: $0.path) }), let u = try f.contentsOfDirectory(at: s, includingPropertiesForKeys: nil).first(where: { $0.lastPathComponent.hasPrefix("user_") }) else { throw ViewerError("The game's folder for saves isn't there. Start the game once, then try again.") }; folder = u }
        let to = folder.appendingPathComponent(c.note.file)
        if let now = try? Data(contentsOf: to) { let h = Workshop.hash(now); if h == c.note.hash { throw ViewerError("That is the save you have already.") }; if !copies([:]).contains(where: { $0.note.hash == h }) { try keep(to, "before going back to \(c.note.name)") } }
        try d.write(to: to, options: .atomic); try f.setAttributes([.modificationDate: c.note.saved], ofItemAtPath: to.path)
        guard let back = try? Data(contentsOf: to), Workshop.hash(back) == c.note.hash else { throw ViewerError("The save couldn't be written properly. What was there before is among your copies.") }
    }
    /// Writes changes into a save. It is copied first, and read back afterwards.
    func change(_ s: Slot, _ c: SaveEditor.Change, _ lib: GameLibrary) throws {
        func quiet() throws { if Workshop.running() { throw ViewerError("The game is running. Quit it first, then try again.") } }
        try quiet(); let d = try Data(contentsOf: s.url); guard Workshop.hash(d) == s.hash else { throw ViewerError("The game has saved in this slot in the meantime. Look at it again first.") }; let when = Self.date(s.url)
        let was = try SaveEditor(d, lib), new = try was.changed(c), now = try SaveEditor(new, lib), hash = Workshop.hash(new); guard hash != s.hash else { throw ViewerError("There is nothing to change.") }
        let want = Set(was.missions.filter(\.passed).map(\.id)).union(c.story.flatMap { was.need($0) } ?? []).intersection(was.missions.map(\.id)); // a few are part of the story but not in the list
         guard now.cash == c.cash ?? was.cash, Set(now.missions.filter(\.passed).map(\.id)) == want else { throw ViewerError("The changed save didn't come out right, so yours was left as it is.") }
        if !copies([:]).contains(where: { $0.note.hash == s.hash }) { try keep(s.url, "before changing " + (s.title.isEmpty ? "slot \(Self.number(s.file) ?? 0)" : s.title.lowercased())) }
        try quiet(); try new.write(to: s.url, options: .atomic); guard let back = try? Data(contentsOf: s.url), Workshop.hash(back) == hash else { try d.write(to: s.url, options: .atomic); try? FileManager.default.setAttributes([.modificationDate: when], ofItemAtPath: s.url.path); throw ViewerError("The save couldn't be written properly, so the old one was put back.") }
    }
    /// Copies every save that has no copy yet, and keeps the ten newest of those it made by itself.
    func keepNew() throws -> Int {
        let have = Set(copies([:]).map(\.note.hash)), new = games([:]).filter { !have.contains($0.hash) }; for s in new { try keep(s.url, s.title.isEmpty ? "by itself" : s.title.lowercased(), auto: true) }
        for c in copies([:]).filter(\.note.auto).dropFirst(10) { try remove(c) }; return new.count
    }
}

@MainActor final class SaveDesk: ObservableObject {
    @Published private(set) var games: [SaveShelf.Slot]?; @Published private(set) var copies: [SaveShelf.Copy] = []; @Published var said = ""
    @Published private(set) var busy = false
    @Published var auto = !CommandLine.arguments.contains("--unsaved") && UserDefaults.standard.bool(forKey: "savesAuto") { didSet { if !CommandLine.arguments.contains("--unsaved") { UserDefaults.standard.set(auto, forKey: "savesAuto") }; if auto { sweep() } } }
    private var names: [Int: String] = [:]; private let shelf = SaveShelf()
    func read(_ lib: GameLibrary) { if names.isEmpty { names = LiveReader.names(lib.root) }; let s = shelf, n = names; Task { let r = await Task.detached(priority: .userInitiated) { (s.games(n), s.copies(n)) }.value; (games, copies) = r } }
    func sweep() { guard auto, !busy else { return }; work("") { let n = try $0.keepNew(); return n == 0 ? "" : n == 1 ? "1 new save copied" : "\(n) new saves copied" } }
    func work(_ doing: String, _ go: @escaping @Sendable (SaveShelf) throws -> String) {
        guard !busy else { return }; busy = true; said = doing; let s = shelf, n = names
        Task { let r = await Task.detached(priority: .userInitiated) { () -> (String, [SaveShelf.Slot], [SaveShelf.Copy]) in let t: String; do { t = try go(s) } catch { t = error.localizedDescription }; return (t, s.games(n), s.copies(n)) }.value; (said, games, copies) = r; busy = false }
    }
}

struct SavesView: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var desk: SaveDesk; @State private var sure: String?; @State private var changing: SaveShelf.Slot?
    var body: some View {
        if let s = changing { SaveChanger(slot: s, desk: desk) { changing = nil } }
        else if let g = desk.games { ScrollView { VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) { Text("your saves").font(.light(26)); Spacer(); Check(title: "copy new saves by itself", on: desk.auto) { desk.auto.toggle() } }
            if g.isEmpty { Text("There are no saves yet. Save in the game, then come back here.").font(.plain(14)).foregroundStyle(Metro.dim) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) { ForEach(g) { s in card(s) } }
            Text("copies").font(.light(26)).padding(.top, 10); if !desk.said.isEmpty { Text(desk.said).font(.plain(14)).foregroundStyle(.white).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Metro.accent) }
            if desk.copies.isEmpty { Text("Copy a save before a big mission, and you can always come back to that moment.").font(.plain(14)).foregroundStyle(Metro.dim) }
            VStack(spacing: 6) { ForEach(desk.copies) { c in CopyRow(copy: c, there: g.contains { $0.hash == c.note.hash }, desk: desk, sure: $sure) } }
            Text("Going back first copies the save that is in that slot now, so nothing is lost. Copies you throw away go to the Trash.").font(.plain(11)).foregroundStyle(Metro.dim)
        }.foregroundStyle(.white).padding(.horizontal, 28).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading) }.onAppear { desk.read(model.lib); desk.sweep() } }
        else { Loading(text: "looking for your saves").onAppear { desk.read(model.lib); desk.sweep() } }
    }
    private func card(_ s: SaveShelf.Slot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("slot \(SaveShelf.number(s.file) ?? 0)" + (s.game.isEmpty ? "" : ",  " + s.game)).font(.plain(12)).opacity(0.85); Text(s.title.isEmpty ? "saved game" : s.title.lowercased()).font(.light(24)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(s.date.formatted(date: .abbreviated, time: .shortened)).font(.plain(13)); if let v = s.save { Text(Self.facts(v)).font(.plain(13)).opacity(0.9) }
            HStack(spacing: 8) { Flat(title: desk.copies.contains { $0.note.hash == s.hash } ? "copy again" : "make a copy", icon: "doc.on.doc", color: .white.opacity(0.2)) { let n = s.title.isEmpty ? "my copy" : s.title.lowercased(); desk.work("copying") { try $0.keep(s.url, n); return "copied. click its name to change it" } }; if s.game.isEmpty { Flat(title: "change it", icon: "pencil", color: .white.opacity(0.2)) { desk.said = ""; changing = s } } }.disabled(desk.busy)
        }.padding(14).frame(maxWidth: .infinity, alignment: .topLeading).background(Metro.cobalt)
    }
    nonisolated static func facts(_ v: Live.Save) -> String {
        var p: [String] = []; if let x = v.done { p.append("\(Int(x.rounded())) %") }; if let x = v.value(253) { p.append("\(Int(x)) missions") }; if let x = v.value(108) { p.append("$" + Int(x).formatted()) }; if let x = v.value(260) { p.append("day \(Int(x))") }; return p.joined(separator: ",  ")
    }
}
private struct CopyRow: View {
    let copy: SaveShelf.Copy, there: Bool; @ObservedObject var desk: SaveDesk; @Binding var sure: String?; @State private var name = ""; @FocusState private var typing: Bool
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                TextField("name", text: $name).textFieldStyle(.plain).font(.light(20)).focused($typing).onSubmit { typing = false }.accessibilityLabel("name of this copy")
                Text(["slot \(SaveShelf.number(copy.note.file) ?? 0)", copy.note.saved.formatted(date: .abbreviated, time: .shortened), copy.save.map(SavesView.facts) ?? "", copy.note.auto ? "copied by itself" : ""].filter { !$0.isEmpty }.joined(separator: ",  ")).font(.plain(12)).foregroundStyle(Metro.dim).lineLimit(1)
            }; Spacer(minLength: 0)
            if sure == copy.id { Text("this replaces slot \(SaveShelf.number(copy.note.file) ?? 0)").font(.plain(12)); Flat(title: "go back", icon: "checkmark", color: Metro.emerald) { let c = copy; sure = nil; desk.work("going back") { try $0.restore(c); return "slot \(SaveShelf.number(c.note.file) ?? 0) is \(c.note.name) again" } }; Flat(title: "cancel", color: Metro.faint) { sure = nil } }
            else if there { Text("in the game now").font(.plain(12)).foregroundStyle(Metro.dim) } else { Flat(title: "go back to this", icon: "arrow.uturn.backward", color: Metro.faint) { sure = copy.id }.disabled(desk.busy) }
            Round(icon: "trash", size: 30, help: "move this copy to the Trash") { let c = copy; desk.work("") { try $0.remove(c); return "\(c.note.name) is in the Trash" } }.disabled(desk.busy)
        }.padding(.horizontal, 14).padding(.vertical, 10).background(Metro.panel).onAppear { name = copy.note.name }.onChange(of: typing) { let n = name.trimmingCharacters(in: .whitespaces); if !typing { if n.isEmpty { name = copy.note.name } else if n != copy.note.name { let c = copy; desk.work("") { try $0.rename(c, n); return "" } } } }
    }
}

/// Cash, islands, safehouses and the story of one save.
struct SaveChanger: View {
    struct Goal: Identifiable, Sendable { let mission: SaveEditor.Mission, need: [Int]; var id: Int { mission.id } }
    struct Known: Sendable { let editor: SaveEditor, goals: [Goal], names: [Int: String] }
    @EnvironmentObject var model: AppModel; let slot: SaveShelf.Slot; @ObservedObject var desk: SaveDesk; let close: () -> Void
    @State private var known: Known?; @State private var trouble = ""; @State private var cash = ""; @State private var want = SaveEditor.Change(); @State private var search = ""; @State private var sure = false; @State private var sent = false
    private var number: Int { SaveShelf.number(slot.file) ?? 0 }
    private var typed: Int? { Int(cash.filter(\.isNumber)) }
    private var change: SaveEditor.Change { var c = want; c.cash = typed == known?.editor.cash ? nil : typed; return c }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) { Round(icon: "chevron.left", help: "back to your saves", action: close); Text("change slot \(number)").font(.light(26)); Text(slot.title.lowercased()).font(.plain(14)).foregroundStyle(Metro.dim).lineLimit(1) }
            if !trouble.isEmpty { Text(trouble).font(.plain(14)).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Metro.accent) }
            if let k = known { page(k) } else if trouble.isEmpty { Loading(text: "reading this save").frame(height: 200) }
        }.foregroundStyle(.white).padding(.horizontal, 28).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading) }
        .safeAreaInset(edge: .bottom, spacing: 0) { if let k = known { bar(k) } }
        .task { let s = slot, lib: GameLibrary = model.lib; let r = await Task.detached(priority: .userInitiated) { () -> Result<Known, Error> in Result { try Self.read(s, lib) } }.value; switch r { case .success(let k): known = k; cash = k.editor.cash.map(String.init) ?? ""; case .failure(let e): trouble = e.localizedDescription } }
        .onChange(of: desk.busy) { if sent, !desk.busy { sent = false; if desk.games?.first(where: { $0.url == slot.url })?.hash != slot.hash { close() } else { trouble = desk.said } } }
    }
    nonisolated private static func read(_ s: SaveShelf.Slot, _ lib: GameLibrary) throws -> Known {
        let e = try SaveEditor(try Data(contentsOf: s.url), lib), g = e.missions.filter { !$0.passed }.compactMap { m in e.need(m.id).map { Goal(mission: m, need: $0) } }.sorted { ($0.need.count, $0.id) < ($1.need.count, $1.id) }
        return Known(editor: e, goals: g, names: Dictionary(e.missions.map { ($0.id, $0.title) }) { a, _ in a })
    }
    @ViewBuilder private func page(_ k: Known) -> some View {
        let e = k.editor
        if e.cash != nil { Heading("cash"); HStack(spacing: 8) { Text("$").font(.light(24)); TextField("0", text: $cash).textFieldStyle(.plain).font(.light(24)).frame(width: 170).padding(.horizontal, 10).padding(.vertical, 6).background(Metro.faint).accessibilityLabel("cash").onChange(of: cash) { let n = String(cash.filter(\.isNumber).prefix(9)); if n != cash { cash = n } }; ForEach([10_000, 1_000_000], id: \.self) { n in Flat(title: "+ $" + n.formatted(), color: Metro.faint) { cash = String(min(999_999_999, (typed ?? 0) + n)) } } } }
        Heading("islands"); HStack(spacing: 22) { fixed("Broker, Dukes and Bohan"); ForEach([2, 3], id: \.self) { i in let t = SaveEditor.islandNames[i] ?? ""; if e.islands[i] { fixed(t) } else { Check(title: t, on: want.islands.contains(i)) { want.islands.formSymmetricDifference([i]) } } } }
        if want.islands.contains(3), !e.islands[2] { Text("Later, when the story opens Algonquin by itself, the game may close Alderney again until the story gets there.").font(.plain(12)).foregroundStyle(Metro.dim) }
        Heading("safehouses"); HStack(spacing: 22) { ForEach(e.houses.indices, id: \.self) { i in let t = SaveEditor.houseNames[i]; if e.houses[i] { fixed(t) } else { Check(title: t, on: want.houses.contains(i)) { want.houses.formSymmetricDifference([i]) } } } }
        Heading("missions"); let done = e.missions.filter(\.passed).count
        Text("\(done) of \(e.missions.count) are done. Pick one, and it counts as done together with everything the story needs before it. You go on from there. What those missions would have paid is not added.").font(.plain(13)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
        Search(hint: "find a mission", text: $search).frame(maxWidth: 320)
        let shown = k.goals.filter { search.isEmpty || $0.mission.title.localizedCaseInsensitiveContains(search) }
        LazyVStack(spacing: 4) { ForEach(shown) { g in Row(title: g.mission.title, detail: g.need.count == 1 ? "only this one" : "\(g.need.count) missions in all", icon: want.story == g.id ? "checkmark" : "flag", on: want.story == g.id) { want.story = want.story == g.id ? nil : g.id } } }
        if shown.isEmpty { Text("No mission is called that.").font(.plain(13)).foregroundStyle(Metro.dim) }
    }
    private func words(_ k: Known) -> String {
        let c = change; var p: [String] = []; if let v = c.cash { p.append("$" + v.formatted()) }; p += c.islands.sorted().compactMap { SaveEditor.islandNames[$0] }.map { $0 + " open" }; p += c.houses.sorted().map { "safehouse in " + SaveEditor.houseNames[$0] }
        if let g = k.goals.first(where: { $0.id == c.story }) { p.append(g.need.count == 1 ? "\(g.mission.title) done" : "\(g.need.count) missions done, up to \(g.mission.title)") }; return p.joined(separator: ",  ")
    }
    private func bar(_ k: Known) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) { Text(change.empty ? "nothing changed yet" : words(k)).font(.plain(14)).lineLimit(2); Text(sure ? "This replaces slot \(number). A copy of it as it is now is kept, so you can go back." : "Your save is copied first.").font(.plain(11)).foregroundStyle(Metro.dim) }
                .help(k.goals.first { $0.id == change.story }.map { $0.need.compactMap { k.names[$0] }.joined(separator: "\n") } ?? ""); Spacer(minLength: 0)
            if sure { Flat(title: "change slot \(number)", icon: "checkmark", color: Metro.emerald) { sure = false; sent = true; trouble = ""; let s = slot, c = change, lib: GameLibrary = model.lib, n = number; desk.work("changing slot \(n)") { try $0.change(s, c, lib); return "slot \(n) is changed. the save as it was is among your copies" } }; Flat(title: "cancel", color: Metro.faint) { sure = false } }
            else { Flat(title: "save changes", icon: "square.and.arrow.down") { sure = true }.disabled(change.empty || desk.busy).opacity(change.empty ? 0.4 : 1) }
        }.foregroundStyle(.white).padding(.horizontal, 28).padding(.vertical, 12).background(Metro.panel)
    }
    private func fixed(_ t: String) -> some View { HStack(spacing: 6) { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)); Text(t).font(.plain(14)) }.foregroundStyle(Metro.dim).accessibilityElement(children: .combine).accessibilityLabel(t + ", open already") }
}
