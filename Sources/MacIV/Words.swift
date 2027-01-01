import SwiftUI

/// All the text of one language, taken apart so that single lines can be changed and the file written again.
struct WordFile: Sendable {
    struct Line: Identifiable, Sendable { let id: Int, key: UInt32; var text: String
        /// Where its words stood among the others; the game's files keep them in another order than the names.
        fileprivate let rank: Int }
    struct Table: Identifiable, Sendable { let name: String; var lines: [Line]; var id: String { name } }
    var tables: [Table]; private let mark: UInt32

    init?(_ d: Data) {
        let b = Blob(d); guard d.count > 24, b.u32(4) == 0x4C424154 else { return nil }; mark = b.u32(0); var t: [Table] = [], id = 0
        for i in 0..<b.int(8) / 12 {
            var o = b.int(20 + 12 * i); if b.u32(o) != 0x59454B54 { o += 8 }; guard b.u32(o) == 0x59454B54 else { return nil }
            let n = b.int(o + 4) / 8, w = o + 8 + n * 8; guard b.u32(w) == 0x54414454 else { return nil }
            t.append(Table(name: b.cstr(12 + 12 * i, max: 8), lines: (0..<n).map { k in
                var p = w + 8 + b.int(o + 8 + 8 * k), s: [UInt16] = []; while p + 2 <= b.count, case let c = b.u16(p), c != 0 { s.append(c); p += 2 }; id += 1
                return Line(id: id, key: b.u32(o + 12 + 8 * k), text: String(decoding: s, as: UTF16.self), rank: b.int(o + 8 + 8 * k)) }))
        }
        tables = t
    }
    func data() -> Data {
        func four(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(truncatingIfNeeded: v).littleEndian) { Data($0) } }; func name(_ s: String) -> Data { let u = Data(s.utf8.prefix(8)); return u + Data(count: 8 - u.count) }
        var list = Data(), body = Data(); let start = 12 + 12 * tables.count
        for (i, t) in tables.enumerated() {
            while body.count % 4 != 0 { body.append(0) }; list += name(t.name) + four(start + body.count); if i > 0 { body += name(t.name) }
            var keys = Data(), text = Data(), at = [Int](repeating: 0, count: t.lines.count); for k in t.lines.indices.sorted(by: { t.lines[$0].rank < t.lines[$1].rank }) { at[k] = text.count; let u = Array(t.lines[k].text.utf16) + [0]; u.withUnsafeBytes { text += Data($0) } }; for (k, l) in t.lines.enumerated() { keys += four(at[k]) + four(Int(l.key)) }
            body += Data("TKEY".utf8) + four(keys.count) + keys + Data("TDAT".utf8) + four(text.count) + text
        }
        return four(Int(mark)) + Data("TABL".utf8) + four(list.count) + list + body
    }
}

/// The page for a text file: find a line, change it, save them all together.
struct WordsPreview: View {
    @EnvironmentObject var model: AppModel
    let item: GameItem; @State var file: WordFile
    @State private var search = ""; @State private var table: String?; @State private var pick: Int?; @State private var now = ""; @State private var changed = Set<Int>(); @State private var found: [WordFile.Line] = []; @State private var total = 0; @State private var names: [UInt32: String] = [:]
    private static let limit = 1000
    private struct Query: Hashable { let s: String, t: String?, n: Int, k: Int }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) { Search(hint: "words or name", text: $search).frame(width: 240)
                Menu { Button("all") { table = nil }; ForEach(file.tables) { t in Button("\(t.name)  (\(t.lines.count))") { table = t.name } } } label: { Text(table ?? "all tables").font(.plain(13)) }.menuStyle(.borderlessButton).fixedSize()
                Spacer(); Text(total > found.count ? "first \(found.count.formatted()) of \(total.formatted())" : "\(total.formatted()) lines").font(.plain(12)).foregroundStyle(Metro.dim)
                if !changed.isEmpty { Flat(title: "save \(changed.count) change\(changed.count == 1 ? "" : "s")", icon: "checkmark") { model.write("changed \(changed.count) line\(changed.count == 1 ? "" : "s") in \(item.file)", [item.write(file.data())]) }.disabled(model.busy) } }
            ScrollView { LazyVStack(alignment: .leading, spacing: 1) { ForEach(found) { l in
                Button { pick = l.id; now = l.text } label: { HStack(alignment: .top, spacing: 12) {
                    Text(names[l.key] ?? String(format: "%08x", l.key)).font(.plain(11)).foregroundStyle(Metro.dim).frame(width: 110, alignment: .leading)
                    Text(l.text.replacingOccurrences(of: "~n~", with: " ")).font(.plain(13)).lineLimit(2).multilineTextAlignment(.leading); Spacer(minLength: 0) }.padding(.vertical, 5).padding(.horizontal, 8).background(pick == l.id ? Metro.accent : changed.contains(l.id) ? Metro.faint : .clear) }.buttonStyle(Press()) } } }
            if let p = pick { VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $now).font(.plain(14)).scrollContentBackground(.hidden).foregroundStyle(.white).padding(8).background(Metro.panel).frame(height: 96).disabled(!model.editing)
                HStack { Text(model.editing ? "Parts between two ~ are the game's own signs: ~n~ is a new line, ~r~ is red, ~s~ goes back. Leave them where they are." : "Turn on edit mode on the mods page to change this.").font(.plain(12)).foregroundStyle(Metro.dim); Spacer()
                    if model.editing { Flat(title: "change", icon: "pencil") { set(p) }.disabled(now == found.first { $0.id == p }?.text) } } } }
        }.task(id: Query(s: search, t: table, n: changed.count, k: names.count)) {
            let f = file, s = search.lowercased(), t = table, n = names; if !s.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }; if Task.isCancelled { return }
            let r = await Task.detached { f.tables.filter { t == nil || $0.name == t }.flatMap(\.lines).filter { s.isEmpty || $0.text.lowercased().contains(s) || n[$0.key]?.lowercased().contains(s) == true || String(format: "%08x", $0.key) == s } }.value; if Task.isCancelled { return }; total = r.count; found = Array(r.prefix(Self.limit))
        }.task { let l = model.lib!, e = item.episode; names = await Task.detached { ScriptText.words(l, e) }.value }
    }
    private func set(_ id: Int) { for i in file.tables.indices { if let k = file.tables[i].lines.firstIndex(where: { $0.id == id }) { file.tables[i].lines[k].text = now.replacingOccurrences(of: "\n", with: "~n~"); changed.insert(id); return } } }
}
