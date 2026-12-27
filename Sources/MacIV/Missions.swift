import SwiftUI

/// One story mission, with its cutscenes in order.
struct Mission: Identifiable { let id: String, number: Int, title: String, giver: String, episode: Episode, scenes: [String] }

/// The mission list, read from the game itself: its main script names every mission's title and script, and each script names its cutscenes.
enum Missions {
    /// The words a compiled script contains.
    static func strings(_ f: FileEntry, _ key: GameKey) -> [String] {
        let raw = f.load(); guard raw.count > 24 else { return [] }
        // The code comes first, locked with the archive key in whole 16-byte pieces.
        let size = Int(raw.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) }), d = [UInt8](key.decrypt(raw.subdata(in: 24..<min(raw.count, 24 + size / 16 * 16)))); var out: [String] = [], i = 0
        while i + 2 < d.count { let c = Int(d[i + 1]), e = i + 1 + c
            if d[i] == 63 || d[i] == 67, c > 2, c < 24, e < d.count, d[e] == 0, d[(i + 2)..<e].allSatisfy({ $0 >= 32 && $0 < 127 }) { out.append(String(decoding: d[(i + 2)..<e], as: UTF8.self)); i = e + 1 } else { i += 1 } }
        return out
    }
    static func read(_ lib: GameLibrary) -> [Mission] {
        var out: [Mission] = []
        for (e, p) in [(Episode.iv, "M_"), (.tlad, "E1M_"), (.tbogt, "E2M_")] {
            let files = lib.archive(e.rawValue + "common/data/cdimages/script.img"), cuts = Dictionary(lib.cutscenes.filter { $0.episode == e }.map { ($0.name.lowercased(), $0.id) }, uniquingKeysWith: { a, _ in a }); guard let main = files["main.sco"] else { continue }
            let w = strings(main, lib.key); var list: [(Int, String, String)] = [], seen = Set<Int>()
            for i in 0..<max(0, w.count - 1) where w[i].hasPrefix(p) { guard let n = Int(w[i].dropFirst(p.count)), let t = lib.words(w[i], e), files[w[i + 1].lowercased() + ".sco"] != nil, seen.insert(n).inserted else { continue }; list.append((n, t, w[i + 1].lowercased())) }
            var scenes = [[String]](repeating: [], count: list.count); let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: list.count) { i in autoreleasepool {
                var had = Set<String>(); let s = strings(files[list[i].2 + ".sco"]!, lib.key).map { $0.lowercased() }.filter { cuts[$0] != nil && had.insert($0).inserted }
                // The opening scene comes first; scenes whose names start with "im" play during the mission.
                func rank(_ n: String) -> String { (n.hasPrefix("intro") ? "0" : n.hasPrefix("im") ? "2" : "1") + n }
                let r = s.sorted { rank($0) < rank($1) }.map { cuts[$0]! }; lock.lock(); scenes[i] = r; lock.unlock() } }
            // Some scripts also name a neighbour's scene; it belongs to the mission with the fewest.
            let all = scenes; for i in all.indices { scenes[i] = all[i].filter { x in all.indices.filter { all[$0].contains(x) }.min { (all[$0].count, $0) < (all[$1].count, $1) } == i } }
            for (i, m) in list.enumerated() { let g = m.2.prefix { !$0.isNumber }.trimmingCharacters(in: ["_"]); out.append(Mission(id: e.rawValue + m.2, number: m.0, title: m.1.replacingOccurrences(of: "...", with: "…"), giver: g, episode: e, scenes: scenes[i])) }
        }
        return out
    }
}

struct MissionsView: View {
    @EnvironmentObject var model: AppModel
    @State private var text = ""
    private var list: [Mission] { let q = text.lowercased(); return model.missions.filter { $0.episode == model.story && (q.isEmpty || $0.title.lowercased().contains(q) || $0.giver.contains(q)) } }
    var body: some View {
        Split(open: model.missions.contains { $0.id == model.mission }, close: { model.mission = nil }) {
            VStack(alignment: .leading, spacing: 10) {
                Search(hint: "mission or person", text: $text)
                Pivot(items: [(Episode.iv, "iv"), (.tlad, "damned"), (.tbogt, "gay tony")], pick: $model.story)
                let l = list
                ScrollView { LazyVStack(spacing: 0) { ForEach(l) { m in Row(title: m.title, detail: m.giver + "  " + (m.scenes.isEmpty ? "no cutscene" : m.scenes.count == 1 ? "1 cutscene" : "\(m.scenes.count) cutscenes"), on: model.mission == m.id) { model.mission = m.id } } } }
                Text("\(l.count) missions").font(.plain(11)).foregroundStyle(Metro.dim)
            }
        } detail: {
            if let m = model.missions.first(where: { $0.id == model.mission }) { detail(m).id(m.id).arrive(50) }
            else { Text(model.missions.isEmpty ? "the game's mission list can't be read" : "pick a mission").font(.light(26)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
    }
    private func detail(_ m: Mission) -> some View {
        let s = m.scenes.compactMap { id in model.scenes.first { $0.id == id } }
        return ScrollView { VStack(alignment: .leading, spacing: 14) {
            Text(m.title).font(.system(size: 48, weight: .thin)).fixedSize(horizontal: false, vertical: true); Text(m.episode.title + "  " + m.giver).font(.plain(14)).foregroundStyle(Metro.dim).padding(.top, -10)
            #if os(macOS)
            if Play.app != nil {
                HStack(spacing: 8) { Tile(title: "play in the game", value: "", icon: "gamecontroller", color: Metro.magenta) { model.playInGame(m) } }
                Text("Opens Liberty Pro Max at this mission with separate saves, so yours stay as they are. It begins from a new game, so some weapons, calls or places may be missing.").font(.plain(12)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            }
            #endif
            if s.isEmpty { Text("This mission starts without a cutscene, so there is nothing to watch.").foregroundStyle(Metro.dim) } else {
                HStack(spacing: 8) {
                    Tile(title: s.count == 1 ? "watch" : "watch all \(s.count)", value: s.reduce(0) { $0 + $1.cut.file.duration }.clock, icon: "play.fill", color: Metro.cobalt) { model.playAll(s.map(\.cut)) }
                    Tile(title: "explore the place", value: "", icon: "map", color: Metro.emerald) { model.explore(s[0].cut) }
                }
                Heading("cutscenes")
                ForEach(s) { x in HStack(alignment: .top, spacing: 12) {
                    Round(icon: "play.fill", help: "watch \(x.cut.name)") { model.play(x.cut) }; Round(icon: "map", help: "explore where \(x.cut.name) happens") { model.explore(x.cut) }
                    VStack(alignment: .leading, spacing: 2) { Text(x.cut.name + "  " + x.cut.file.duration.clock).font(.plain(15)); Text(x.cast).font(.plain(12)).foregroundStyle(Metro.dim) }
                } }
            }
        }.font(.plain(14)).foregroundStyle(.white).padding(.horizontal, Split<EmptyView, EmptyView>.edge).padding(.bottom, 40).frame(maxWidth: .infinity, alignment: .leading) }
    }
}
