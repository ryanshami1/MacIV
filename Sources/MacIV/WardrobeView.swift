import SwiftUI

struct WardrobeView: View {
    @EnvironmentObject var model: AppModel; @StateObject private var stage = ModelStage(); @State private var who = Episode.iv; @State private var worn: [Int: [Int]] = [:]; @State private var options: [Int: [Outfit.Option]] = [:]; @State private var shown: Episode?
    /// From top to bottom, only what there is a choice of.
    private var slots: [Int] { [7, 0, 8, 6, 1, 3, 4, 2, 5].filter { let o = options[$0] ?? []; return o.count > 1 || (o.first?.colours ?? 1) > 1 } }
    var body: some View {
        Beside {
            VStack(alignment: .leading, spacing: 14) {
                Pivot(items: [(Episode.iv, "niko"), (.tlad, "johnny"), (.tbogt, "luis")], pick: $who, size: 20)
                ScrollView { VStack(alignment: .leading, spacing: 16) { ForEach(slots, id: \.self) { s in let o = options[s]!, w = worn[s] ?? [0, 0], i = o.firstIndex { $0.piece == w[0] } ?? 0
                    VStack(alignment: .leading, spacing: 6) { Text(Outfit.name(s, who)).font(.light(20))
                        if o.count > 1 { Step(text: "\(i + 1) of \(o.count)", what: Outfit.name(s, who)) { d in worn[s] = [o[(i + d + o.count) % o.count].piece, 0] } }
                        if o[i].colours > 1 { Step(text: "colour \(w[1] + 1) of \(o[i].colours)", what: Outfit.name(s, who) + " colour") { d in worn[s] = [o[i].piece, (w[1] + d + o[i].colours) % o[i].colours] } } } } }.padding(2) }
                HStack(spacing: 8) { Flat(title: "surprise me", icon: "shuffle") { for s in slots where s != 0 { if let o = options[s]?.randomElement() { worn[s] = [o.piece, .random(in: 0..<o.colours)] } } }; Flat(title: "start over", icon: "arrow.uturn.backward", color: Metro.faint) { worn = [:] } }
                Text("Kept for the sandbox and your own scenes, and worn when you play the sandbox in the game. Cutscenes and missions keep their own clothes.").font(.plain(11)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            }
        } view: {
            SceneView(source: stage, clear: (0.07, 0.07, 0.08))
        }.foregroundStyle(.white)
            .onChange(of: who, initial: true) { options = Outfit.options(model.lib, who); worn = Outfit.get(who) }
            .task(id: Key(who: who, worn: worn)) { let a = model.assets!, e = who, w = worn; Outfit.set(w, e); let g = await Task.detached { a.model("player", e, variation: Outfit.pieces(w.filter { $0.value != [0, 0] })) }.value; if !Task.isCancelled { stage.show(g, keep: shown == e); shown = e; if let c = await Task.detached(operation: { Moves.idle(a.lib) }).value, !Task.isCancelled { stage.move(c) } } }
    }
    private struct Key: Hashable { let who: Episode, worn: [Int: [Int]] }
}
private struct Step: View { let text: String, what: String, go: (Int) -> Void
    var body: some View { HStack { Round(icon: "chevron.left", size: 28, help: "\(what): one back") { go(-1) }; Text(text).font(.plain(13)).foregroundStyle(Metro.dim).frame(maxWidth: .infinity); Round(icon: "chevron.right", size: 28, help: "\(what): next") { go(1) } } } }
