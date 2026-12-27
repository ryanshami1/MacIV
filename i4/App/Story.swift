import SwiftUI

/// A whole story as one long film: every mission's cutscenes, one after the other, going on where you stopped.
enum Tale {
    /// The missions roughly as the story goes; the game itself sorts them by who gives them. Missions that aren't listed come at the end.
    private static func order(_ e: Episode) -> [Int] { switch e {
        case .iv: [1, 2, 3, 96, 4, 5, 6, 19, 15, 16, 17, 18, 20, 7, 22, 9, 23, 21, 24, 25, 26, 27, 28, 11, 12, 29, 30, 38, 31, 39, 13, 32, 40, 42, 36, 58, 33, 37, 59, 34, 60, 47, 54, 48, 50, 51, 44, 45, 46, 61, 62, 63, 55, 56, 64, 65, 73, 75, 52, 53, 66, 67, 68, 69, 70, 71, 76, 77, 78, 35, 79, 82, 81, 72, 88, 89, 84, 85, 83, 86, 90, 87, 14, 93]
        case .tlad: [1, 2, 3, 4, 7, 8, 10, 17, 5, 19, 20, 21, 6, 22, 23, 11, 12, 18, 13, 24, 14, 16]
        case .tbogt: [1, 2, 23, 21, 3, 13, 22, 17, 14, 4, 15, 7, 18, 19, 5, 8, 24, 9, 25, 10, 11, 20, 26, 27, 12] } }
    static func missions(_ all: [Mission], _ e: Episode) -> [Mission] { let o = order(e); func at(_ m: Mission) -> Int { o.firstIndex(of: m.number) ?? 1000 + m.number }; return all.filter { $0.episode == e && !$0.scenes.isEmpty }.sorted { at($0) < at($1) } }
}

struct StoryPage: View {
    @EnvironmentObject var model: AppModel; @State private var again = false
    var body: some View {
        let e = model.story, l = Tale.missions(model.missions, e), at = model.place(e), now = l.firstIndex { $0.scenes.contains(at ?? "") }, over = at == "end"
        VStack(alignment: .leading, spacing: 10) {
            Pivot(items: Episode.allCases.map { ($0, $0.title) }, pick: $model.story, size: 20).padding(.horizontal, 20)
            HStack(spacing: 8) {
                Flat(title: over ? "watch it again" : now == nil ? "start the story" : "go on", icon: "play.fill", color: Metro.cobalt) { model.playStory(e, from: over ? nil : at) }
                if now != nil { Flat(title: "from the beginning", color: Metro.faint) { again = true } }
            }.padding(.horizontal, 20)
            if let n = now { Text("You are at \(l[n].title).").font(.plain(13)).foregroundStyle(Metro.dim).padding(.horizontal, 20) }
            ScrollViewReader { r in ScrollView { LazyVStack(spacing: 0) { ForEach(Array(l.enumerated()), id: \.element.id) { i, m in
                Row(title: m.title, detail: over || i < now ?? 0 ? "watched" : m.scenes.count == 1 ? "1 cutscene" : "\(m.scenes.count) cutscenes", icon: over || i < now ?? 0 ? "checkmark" : i == now ? "play.fill" : "circle", on: i == now) { model.playStory(e, from: m.scenes.first) }.id(i) } }.padding(.horizontal, 20) }
                .onAppear { if let n = now { r.scrollTo(n, anchor: .center) } }.id(e) }
        }.alert("Start \(e.title) from the beginning?", isPresented: $again) { Button("Start") { model.playStory(e, from: nil) }; Button("Cancel", role: .cancel) {} } message: { Text("i4 forgets where you were.") }
    }
}
