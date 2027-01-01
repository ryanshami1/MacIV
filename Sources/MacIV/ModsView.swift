import SwiftUI
import UniformTypeIdentifiers

extension AppModel {
    /// Turning edit mode on asks once per install, because from then on the real game changes.
    func setEditing(_ on: Bool) {
        guard on, lib != nil else { editing = false; return }
        if shop == nil { do { shop = try Workshop(lib) } catch { say(error.localizedDescription); return } }
        let key = "editAgreed-" + lib.root.path
        if !UserDefaults.standard.bool(forKey: key) {
            guard Self.ask("Change your real game?", "Edit mode changes the game in\n\(lib.root.path)\n\nMacIV keeps the original of everything it touches, so you can undo each change or restore everything. Other apps that use this folder, such as Liberty Pro Max, get the changes too.\n\nQuit the game before you change anything.", "Turn On") else { return }
            UserDefaults.standard.set(true, forKey: key)
        }
        editing = true
    }
    static func ask(_ title: String, _ text: String, _ yes: String) -> Bool {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.addButton(withTitle: yes); a.addButton(withTitle: "Cancel"); return a.runModal() == .alertFirstButtonReturn
    }
    func say(_ s: String) { notice = s; Task { try? await Task.sleep(for: .seconds(7)); if notice == s { notice = nil } } }

    /// Runs a change off the main thread, then reads the game again so every page shows the new state.
    func change(_ doing: String, _ work: @escaping @Sendable (Workshop) throws -> String) {
        if shop == nil { setEditing(true) }; guard let s = shop, !busy else { return }
        busy = true; notice = doing; stop()
        Task {
            let r = await Task.detached(priority: .userInitiated) { do { return try work(s) } catch { return error.localizedDescription } }.value
            await reload(); busy = false; say(r)
        }
    }
    func write(_ title: String, _ w: [Write]) { change("changing the game") { try $0.apply(title, w); return title } }

    func pick(_ message: String, _ types: [UTType] = [], many: Bool = false, folders: Bool = false) -> [URL] {
        let p = NSOpenPanel(); p.canChooseFiles = true; p.canChooseDirectories = folders; p.allowsMultipleSelection = many; p.message = message; p.prompt = "Choose"; if !types.isEmpty { p.allowedContentTypes = types }
        return p.runModal() == .OK ? p.urls : []
    }
    func pickMod() { stop(); page = .mods; let u = pick("Choose a mod: a folder, a zip or oiv package, or the files themselves", many: true, folders: true); if !u.isEmpty { readMod(u) } }
    func readMod(_ u: [URL]) {
        guard toPort || editing || { setEditing(true); return editing }(), !busy, let l = lib else { return }
        plan?.discard(); plan = nil; busy = true; notice = "reading the mod"; stop(); page = .mods; let x = index
        Task {
            let r = await Task.detached { Result { try ModPlan.read(u, l, x) } }.value; busy = false; notice = nil
            switch r { case .success(let p): if p.items.isEmpty { p.discard(); say("MacIV found nothing in there that belongs in GTA IV.") } else { plan = p }; case .failure(let e): say(e.localizedDescription) }
        }
    }
    func install(_ p: ModPlan) {
        if toPort { plan = nil; port("installing \(p.title)") { m, l in defer { p.discard() }; try m.install(p.title, p.writes(port: true), l); return "installed \(p.title) for Liberty Pro Max" }; return }
        guard editing || { setEditing(true); return editing }() else { return }; plan = nil; change("installing \(p.title)") { defer { p.discard() }; try $0.apply(p.title, p.writes(), mod: true); return "installed \(p.title)" }
    }
    /// The same as `change`, for Liberty Pro Max's mods folder. The game's own files don't change, so nothing has to be read again.
    func port(_ doing: String, _ work: @escaping @Sendable (PortMods, GameLibrary) throws -> String) {
        guard !busy, let l = lib else { return }; busy = true; notice = doing
        Task { let r = await Task.detached(priority: .userInitiated) { do { return try work(PortMods(), l) } catch { return error.localizedDescription } }.value; busy = false; version += 1; say(r) }
    }
    func compare(_ title: String, _ make: @escaping @Sendable (GameLibrary, Workshop?) throws -> [Pair]) {
        guard let l = lib, !busy else { return }; let s = shop; Task { switch await Task.detached(operation: { Result { try make(l, s) } }).value { case .success(let p): comparison = Comparison(title: title, pairs: p); case .failure(let e): say(e.localizedDescription) } }
    }
    func takeOut(_ m: PortMods.Mod, on: Bool = true) { if Self.ask("Take out “\(m.title)”?", "Its folder goes to the Trash. Your game isn't changed.", "Take Out") { port("taking out \(m.title)") { p, _ in try p.remove(m, on: on); return "\(m.title) is in the Trash" } } }
    func restoreAll() {
        guard Self.ask("Restore everything?", "This takes out every mod and change made with MacIV and puts the original files back.", "Restore") else { return }
        change("restoring the originals") { try $0.restoreAll(); return "the original files are back" }
    }

    func replace(_ i: GameItem) {
        guard let u = pick("Choose the file to put in place of \(i.file)").first else { return }
        guard let d = try? Data(contentsOf: u) else { say("That file couldn't be read."); return }
        if Rewriter.isResource(i.load().prefix(16)), !Rewriter.isResource(d.prefix(16)) { say("\(u.lastPathComponent) isn't a GTA IV file of the same type."); return }
        write("replaced \(i.name)", [i.write(d)])
    }
    func remove(_ i: GameItem) { if Self.ask("Remove \(i.file)?", "It comes out of \(i.archive). You can undo this on the Mods page.", "Remove") { item = nil; write("removed \(i.name)", [i.write(nil)]) } }
    func addFiles(to a: String) {
        let u = pick("Choose files to add to \(a)", many: true); guard !u.isEmpty else { return }
        let sound = a.lowercased().hasSuffix(".rpf") && a.lowercased().contains("audio")
        let w = u.compactMap { f in (try? Data(contentsOf: f)).map { Write(archive: a, name: sound ? "#\(Rewriter.number(f.deletingPathExtension().lastPathComponent))" : f.lastPathComponent, data: $0) } }; guard w.count == u.count else { say("One of those files couldn't be read."); return }
        write(w.count == 1 ? "added \(w[0].name)" : "added \(w.count) files to \((a as NSString).lastPathComponent)", w)
    }
    func repaint(_ i: GameItem, _ t: TextureData) {
        guard let u = pick("Choose a picture for \(t.name). It is resized to \(t.width) × \(t.height).", [.image]).first else { return }
        change("changing \(t.name)") { try $0.apply("new picture for \(t.name)", [i.write(try Paint.replace(i.load(), t, with: u))]); return "changed \(t.name)" }
    }
}
extension GameItem {
    /// The name used inside the archive; sound archives go by number.
    func write(_ d: Data?) -> Write { loose != nil ? .init(archive: nil, name: name, data: d) : .init(archive: archive, name: raw, data: d) }
}

struct ModsView: View {
    @EnvironmentObject var model: AppModel
    @State private var over = false; @State private var packing = false; @State private var beaten: [String: [(place: String, by: String)]] = [:]
    var body: some View {
        Group { if let p = model.plan { PlanView(plan: p).id(p.id) } else if let c = model.comparison { CompareView(what: c).id(c.id) } else if packing { pack } else { list } }
            .foregroundStyle(.white).padding(.horizontal, 28).padding(.bottom, 16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(Rectangle().stroke(.white, lineWidth: 2).opacity(over ? 0.8 : 0).padding(8).allowsHitTesting(false))
            .dropDestination(for: URL.self) { u, _ in model.readMod(u); return true } isTargeted: { over = $0 }
    }
    private var pack: some View {
        let port = model.toPort, c = port ? PortMods().list().reversed().map { (id: $0.name, title: $0.title, files: $0.files.count) } : (model.shop?.edits ?? []).filter(\.on).map { (id: $0.id.uuidString, title: $0.title, files: $0.changes.count) }
        return PackView(choices: c, writes: { ids, shop, lib in
            guard port else { return try shop?.writes(Set(ids.compactMap(UUID.init))) ?? [] }; let m = PortMods(); return try m.list().filter { ids.contains($0.name) }.flatMap { try m.writes($0, lib) }
        }) { packing = false }
    }
    private var list: some View {
        let e = model.shop?.edits ?? [], mods = model.toPort ? PortMods().list() : [], rest = model.toPort ? PortMods().resting() : [], none = model.toPort ? mods.isEmpty && rest.isEmpty : e.isEmpty, lost = Edit.beaten(e.reversed()), anyOn = model.toPort ? !mods.isEmpty : e.contains(where: \.on)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) { Flat(title: "install a mod", icon: "plus") { model.pickMod() }
                Pivot(items: [(true, "liberty pro max"), (false, "game folder")], pick: $model.toPort).padding(.horizontal, 10); Spacer()
                if model.toPort { Flat(title: "show folder", icon: "folder", color: Metro.faint) { let u = PortMods.usual; try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); NSWorkspace.shared.open(u) } }
                else { Flat(title: model.editing ? "edit mode is on" : "edit mode is off", icon: model.editing ? "lock.open" : "lock", color: model.editing ? Metro.orange : Metro.faint) { model.setEditing(!model.editing) } } }
            if !none { HStack(spacing: 8) {
                Flat(title: anyOn ? "everything off" : "everything on", icon: "power", color: Metro.faint) { let on = !anyOn; if model.toPort { model.port(on ? "switching your mods on" : "switching your mods off") { m, l in try m.setAll(on: on, l); return on ? "your mods are on again" : "the game is clean, your mods are kept" } } else { model.change(on ? "putting your mods back" : "cleaning the game") { try $0.setAll(on: on); return on ? "your mods are on again" : "the game is clean, your mods are kept" } } }
                if anyOn { Flat(title: "make a mod", icon: "shippingbox", color: Metro.faint) { packing = true } }; if !model.toPort { Flat(title: "restore everything", icon: "arrow.uturn.backward", color: Metro.faint) { model.restoreAll() } }; Spacer(); Text("the higher one wins").font(.plain(12)).foregroundStyle(Metro.dim) } }
            Text(model.toPort ? "Drop a mod here to use it in Liberty Pro Max, also in missions opened from MacIV. Your game's files stay as they are. Program mods (.asi, .dll) don't run there."
                 : model.editing ? "Drop a mod here, or open a file on the files page to replace or remove it." : "Mods here change the game's own files. Turn on edit mode first, or drop a mod here to turn it on.").font(.plain(12)).foregroundStyle(Metro.dim)
            if none { Text(model.toPort ? "no mods yet" : "nothing changed yet").font(.light(26)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { ScrollView { LazyVStack(alignment: .leading, spacing: 2) {
                if model.toPort { ForEach(mods.reversed()) { m in ModRow(mod: m, on: true, lost: beaten[m.name] ?? [], first: m.name == mods.last?.name, last: m.name == mods.first?.name) }; ForEach(rest) { ModRow(mod: $0, on: false, lost: [], first: true, last: true).id("off " + $0.name) } }
                else { ForEach(e) { x in EditRow(edit: x, lost: lost[x.id] ?? [], first: x.id == e.first?.id, last: x.id == e.last?.id) } } } } }
        }.disabled(model.busy).task(id: "\(model.version) \(model.toPort)") { guard model.toPort, let l = model.lib else { return }; beaten = await Task.detached { PortMods().beaten(l) }.value }
    }
}
/// The parts both kinds of rows share.
private struct Line<More: View>: View {
    let title: String, detail: String, on: Bool, lost: [(place: String, by: String, bad: Bool)], first: Bool, last: Bool, out: (String, String)
    let set: (Bool) -> Void, move: (Int) -> Void, look: () -> Void, remove: () -> Void; @ViewBuilder let more: More; @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding { on } set: { set($0) }).toggleStyle(.switch).labelsHidden().controlSize(.small).accessibilityLabel(title)
                Button { open.toggle() } label: { HStack(spacing: 10) { Image(systemName: open ? "chevron.down" : "chevron.right").frame(width: 14)
                    VStack(alignment: .leading, spacing: 1) { Text(title).font(.plain(15)).lineLimit(1); Text(detail).font(.plain(11)).foregroundStyle(Metro.dim) }; Spacer() }.opacity(on ? 1 : 0.5) }.buttonStyle(Press())
                if !first { Round(icon: "arrow.up", size: 28, help: "let it win over the one above") { move(1) } }; if !last { Round(icon: "arrow.down", size: 28, help: "let the one below win over it") { move(-1) } }
                Flat(title: "compare", icon: "rectangle.split.2x1", color: Metro.faint, action: look); Flat(title: out.0, icon: out.1, color: Metro.faint, action: remove) }
            if let w = lost.first { let bad = lost.contains { $0.bad }; Text(lost.count == 1 ? "“\(w.by)” changes \((w.place as NSString).lastPathComponent) too, and wins" : "\(lost.count) of its files are changed again by others, such as \((w.place as NSString).lastPathComponent) by “\(w.by)”, and those win").font(.plain(12)).foregroundStyle(bad ? .white : Metro.dim).padding(bad ? 6 : 0).background(bad ? Metro.orange : .clear).padding(.leading, 60) }
            if open { more }
        }.padding(10).background(Metro.panel)
    }
}
private struct ModRow: View {
    @EnvironmentObject var model: AppModel
    let mod: PortMods.Mod, on: Bool, lost: [(place: String, by: String)], first: Bool, last: Bool
    var body: some View {
        Line(title: mod.title, detail: "\(mod.files.count) file\(mod.files.count == 1 ? "" : "s")   " + mod.date.formatted(date: .abbreviated, time: .shortened), on: on, lost: lost.map { ($0.place, $0.by, true) }, first: first, last: last, out: ("take out", "trash"),
             set: { v in let m = mod; model.port(v ? "switching \(m.title) on" : "switching \(m.title) off") { p, l in try p.set(m, on: v, l); return "\(m.title) is \(v ? "on" : "off")" } }, move: { d in let m = mod; model.port("changing the order") { p, _ in try p.move(m, by: d); return "the order is changed" } },
             look: { let m = mod, o = on; model.compare("what “\(m.title)” changes") { l, _ in try PortMods().writes(m, l, on: o).enumerated().map { i, w in Pair(id: i, archive: w.archive, name: w.name) { (l.now(w), w.data) } } } }, remove: { model.takeOut(mod, on: on) }) {
            ForEach(mod.files.prefix(200), id: \.self) { Text($0).font(.plain(11)).foregroundStyle(Metro.dim).lineLimit(1).truncationMode(.middle).padding(.leading, 60) } }
    }
}
private struct EditRow: View {
    @EnvironmentObject var model: AppModel
    let edit: Edit, lost: [(place: String, by: Edit)], first: Bool, last: Bool
    var body: some View {
        // Changes made here build on each other, so only one that came from elsewhere can wipe out another's work.
        Line(title: edit.title, detail: "\(edit.changes.count) file\(edit.changes.count == 1 ? "" : "s")   " + edit.date.formatted(date: .abbreviated, time: .shortened) + (edit.finished ? "" : "   interrupted"), on: edit.on, lost: lost.map { ($0.place, $0.by.title, $0.by.mod == true) }, first: first, last: last, out: ("undo", "arrow.uturn.backward"),
             set: { v in let e = edit; model.change(v ? "putting \(e.title) back" : "switching \(e.title) off") { try $0.set(e.id, on: v); return "\(e.title) is \(v ? "on" : "off")" } }, move: { d in let e = edit; model.change("changing the order") { try $0.move(e.id, by: d); return "the order is changed" } },
             look: { let e = edit; model.compare(e.title) { _, s in e.changes.enumerated().map { i, c in Pair(id: i, archive: c.archive, name: c.name) { try s?.look(e.id, c) ?? (nil, nil) } } } }, remove: { let e = edit; model.change("undoing \(e.title)") { try $0.undo(e.id); return "undone: \(e.title)" } }) {
            ForEach(edit.changes.prefix(200).indices, id: \.self) { i in let c = edit.changes[i]; Text((c.afterHash == nil ? "removed  " : c.before == nil && c.beforeHash == nil && edit.on ? "added  " : "replaced  ") + c.place).font(.plain(11)).foregroundStyle(Metro.dim).lineLimit(1).truncationMode(.middle).padding(.leading, 60) } }
    }
}
/// What a mod is about to change, before anything happens.
private struct PlanView: View {
    @EnvironmentObject var model: AppModel
    @State var plan: ModPlan                  // its own copy, so it stays valid while the page closes
    private var port: Bool { model.toPort }
    /// Files that changes already in the game have touched.
    private var claimed: [String: String] { var o: [String: String] = [:]; if port { for m in PortMods().list() { for f in m.files where !f.lowercased().hasSuffix(".img") { o[PortMods.key(f)] = m.title } } } else { for e in (model.shop?.edits ?? []).reversed() where e.on { for c in e.changes { o[c.place.lowercased()] = e.title } } }; return o }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) { Text(plan.title).font(.light(28)).lineLimit(1); Spacer(); Text("install for").font(.plain(13)).foregroundStyle(Metro.dim); Pivot(items: [(true, "liberty pro max"), (false, "game folder")], pick: $model.toPort) }
            if !plan.plugins.isEmpty { Text(port ? "This mod includes program code (\(plan.plugins.map { ($0 as NSString).lastPathComponent }.joined(separator: ", "))), which Liberty Pro Max can't run, so that is left out. If the mod depends on it, it won't work there." : "This mod includes program code (\(plan.plugins.map { ($0 as NSString).lastPathComponent }.joined(separator: ", "))) that runs with the game. Only install it if you trust where it came from.").font(.plain(13)).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Metro.orange) }
            ScrollView { LazyVStack(alignment: .leading, spacing: 2) {
                ForEach($plan.items) { $i in HStack(alignment: .top, spacing: 10) {
                    Text((i.file as NSString).lastPathComponent).font(.plain(14)).lineLimit(1).truncationMode(.middle).frame(width: 240, alignment: .leading).help(i.file)
                    VStack(alignment: .leading, spacing: 3) {
                        if let n = i.note { Text(n).font(.plain(12)).foregroundStyle(Metro.dim) }
                        ForEach(i.spots.indices, id: \.self) { k in Toggle(isOn: Binding { i.pick.contains(k) } set: { if $0 { i.pick.insert(k) } else { i.pick.remove(k) } }) { Text(i.spots[k].text + (i.spots[k].exists ? "" : "   new")).font(.plain(12)).lineLimit(1).truncationMode(.middle) }.toggleStyle(.checkbox).disabled(i.blocked || ModPlan.refusal(i, k, port: port) != nil).opacity(ModPlan.refusal(i, k, port: port) == nil ? 1 : 0.45); if let r = ModPlan.refusal(i, k, port: port) { Text(r).font(.plain(12)).foregroundStyle(Metro.orange) } }
                        if let w = i.pick.sorted().compactMap({ claimed[i.spots[$0].place.lowercased()] }).first { Text("“\(w)” changes this too. The one you install now wins; the order can be changed afterwards.").font(.plain(12)).foregroundStyle(Metro.orange) }
                    }; Spacer(minLength: 0) }.padding(8).background(Metro.panel) }
                if !plan.skipped.isEmpty { Heading("left out"); ForEach(plan.skipped.prefix(100), id: \.self) { Text($0).font(.plain(12)).foregroundStyle(Metro.dim).lineLimit(1).truncationMode(.middle) } }
            } }
            let n = plan.count(port: port)
            HStack(spacing: 8) { Flat(title: "install \(n) change\(n == 1 ? "" : "s")", icon: "checkmark") { model.install(plan) }.disabled(n == 0).opacity(n == 0 ? 0.4 : 1); Flat(title: "cancel", color: Metro.faint) { plan.discard(); model.plan = nil } }
        }
    }
}
/// A data file that can be changed and saved.
struct TextEdit: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem, text: String; @State private var now = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextPreview(text: text, edited: model.editing ? $now : nil)
            if model.editing { HStack { Spacer(); Flat(title: "save", icon: "checkmark") {
                var s = now.replacingOccurrences(of: "\r\n", with: "\n"); if text.contains("\r\n") { s = s.replacingOccurrences(of: "\n", with: "\r\n") }
                guard let d = s.data(using: .isoLatin1) else { model.say("There's a character in there the game can't show."); return }; model.write("edited \(item.name)", [item.write(d)])
            }.disabled(now == text || model.busy).opacity(now == text ? 0.4 : 1) } }
        }.onAppear { now = text }
    }
}
