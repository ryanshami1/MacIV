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
        guard editing || { setEditing(true); return editing }() else { return }; plan = nil; change("installing \(p.title)") { defer { p.discard() }; try $0.apply(p.title, p.writes()); return "installed \(p.title)" }
    }
    /// The same as `change`, for Liberty Pro Max's mods folder. The game's own files don't change, so nothing has to be read again.
    func port(_ doing: String, _ work: @escaping @Sendable (PortMods, GameLibrary) throws -> String) {
        guard !busy, let l = lib else { return }; busy = true; notice = doing
        Task { let r = await Task.detached(priority: .userInitiated) { do { return try work(PortMods(), l) } catch { return error.localizedDescription } }.value; busy = false; version += 1; say(r) }
    }
    func takeOut(_ m: PortMods.Mod) { if Self.ask("Take out “\(m.name)”?", "Its folder goes to the Trash. Your game isn't changed.", "Take Out") { port("taking out \(m.name)") { p, _ in try p.remove(m); return "\(m.name) is in the Trash" } } }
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
        let w = u.compactMap { f in (try? Data(contentsOf: f)).map { Write(archive: a, name: f.lastPathComponent, data: $0) } }; guard w.count == u.count else { say("One of those files couldn't be read."); return }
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
    @State private var over = false
    var body: some View {
        Group { if let p = model.plan { PlanView(plan: p).id(p.id) } else { list } }
            .foregroundStyle(.white).padding(.horizontal, 28).padding(.bottom, 16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(Rectangle().stroke(.white, lineWidth: 2).opacity(over ? 0.8 : 0).padding(8).allowsHitTesting(false))
            .dropDestination(for: URL.self) { u, _ in model.readMod(u); return true } isTargeted: { over = $0 }
    }
    private var list: some View {
        let e = model.shop?.edits ?? [], mods = model.toPort ? PortMods().list() : []
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) { Flat(title: "install a mod", icon: "plus") { model.pickMod() }
                Pivot(items: [(true, "liberty pro max"), (false, "game folder")], pick: $model.toPort).padding(.horizontal, 10); Spacer()
                if model.toPort { Flat(title: "show folder", icon: "folder", color: Metro.faint) { let u = PortMods.usual; try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); NSWorkspace.shared.open(u) } }
                else { Flat(title: model.editing ? "edit mode is on" : "edit mode is off", icon: model.editing ? "lock.open" : "lock", color: model.editing ? Metro.orange : Metro.faint) { model.setEditing(!model.editing) }
                    if !e.isEmpty { Flat(title: "restore everything", icon: "arrow.uturn.backward", color: Metro.faint) { model.restoreAll() } } } }
            Text(model.toPort ? "Drop a mod here to use it in Liberty Pro Max, also in missions opened from MacIV. Your game's files stay as they are. Program mods (.asi, .dll) don't run there."
                 : model.editing ? "Drop a mod here, or open a file on the files page to replace or remove it." : "Mods here change the game's own files. Turn on edit mode first, or drop a mod here to turn it on.").font(.plain(12)).foregroundStyle(Metro.dim)
            if model.toPort ? mods.isEmpty : e.isEmpty { Text(model.toPort ? "no mods yet" : "nothing changed yet").font(.light(26)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { ScrollView { LazyVStack(alignment: .leading, spacing: 2) { if model.toPort { ForEach(mods) { ModRow(mod: $0) } } else { ForEach(e) { EditRow(edit: $0) } } } } }
        }.disabled(model.busy)
    }
}
private struct ModRow: View {
    @EnvironmentObject var model: AppModel
    let mod: PortMods.Mod; @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Button { open.toggle() } label: { HStack(spacing: 10) { Image(systemName: open ? "chevron.down" : "chevron.right").frame(width: 14)
                VStack(alignment: .leading, spacing: 1) { Text(mod.name).font(.plain(15)).lineLimit(1); Text("\(mod.files.count) file\(mod.files.count == 1 ? "" : "s")   " + mod.date.formatted(date: .abbreviated, time: .shortened)).font(.plain(11)).foregroundStyle(Metro.dim) }; Spacer() } }.buttonStyle(Press())
                Flat(title: "take out", icon: "trash", color: Metro.faint) { model.takeOut(mod) } }
            if open { ForEach(mod.files.prefix(200), id: \.self) { Text($0).font(.plain(11)).foregroundStyle(Metro.dim).lineLimit(1).truncationMode(.middle).padding(.leading, 24) } }
        }.padding(10).background(Metro.panel)
    }
}
private struct EditRow: View {
    @EnvironmentObject var model: AppModel
    let edit: Edit; @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Button { open.toggle() } label: { HStack(spacing: 10) { Image(systemName: open ? "chevron.down" : "chevron.right").frame(width: 14)
                VStack(alignment: .leading, spacing: 1) { Text(edit.title).font(.plain(15)).lineLimit(1); Text("\(edit.changes.count) file\(edit.changes.count == 1 ? "" : "s")   " + edit.date.formatted(date: .abbreviated, time: .shortened) + (edit.finished ? "" : "   interrupted")).font(.plain(11)).foregroundStyle(Metro.dim) }; Spacer() } }.buttonStyle(Press())
                Flat(title: "undo", icon: "arrow.uturn.backward", color: Metro.faint) { let e = edit; model.change("undoing \(e.title)") { try $0.undo(e.id); return "undone: \(e.title)" } } }
            if open { ForEach(edit.changes.prefix(200).indices, id: \.self) { i in let c = edit.changes[i]; Text((c.afterHash == nil ? "removed  " : c.beforeHash == nil ? "added  " : "replaced  ") + c.place).font(.plain(11)).foregroundStyle(Metro.dim).lineLimit(1).truncationMode(.middle).padding(.leading, 24) } }
        }.padding(10).background(Metro.panel)
    }
}
/// What a mod is about to change, before anything happens.
private struct PlanView: View {
    @EnvironmentObject var model: AppModel
    @State var plan: ModPlan                  // its own copy, so it stays valid while the page closes
    private var port: Bool { model.toPort }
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
