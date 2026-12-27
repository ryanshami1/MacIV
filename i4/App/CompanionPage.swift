import SwiftUI

/// Asks MacIV about the game that is running on the Mac, as long as the page is open.
@MainActor final class Follower: ObservableObject {
    @Published private(set) var live = Live()
    @Published private(set) var came = Date()
    @Published private(set) var problem = "looking for the game"
    private(set) var map: RadarMap?; private weak var lib: GameLibrary?
    func open(_ l: GameLibrary) { if lib !== l || map == nil { lib = l; map = RadarMap(l) } }
    func follow() async {
        while !Task.isCancelled {
            let r = await Task.detached(priority: .userInitiated) { Remote.shared.ask(.init(path: Wire.live)) }.value; if Task.isCancelled { return }
            switch r {
            case .data(let d): if let l = try? JSONDecoder().decode(Live.self, from: d) { if l != live { live = l; came = Date() }; problem = "" }
            case .refused: problem = "MacIV on your Mac is an older version. Open the newest one there."
            case .silent: problem = "MacIV on your Mac doesn't answer."; live.playing = false }
            try? await Task.sleep(for: .seconds(problem.isEmpty ? 1 : 3))
        }
    }
}

struct CompanionPage: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var follower: Follower; @ObservedObject var offline: Offline; @Environment(\.scenePhase) private var phase
    var body: some View {
        Group {
            if offline.on { VStack(alignment: .leading, spacing: 14) { Text("The companion follows the game on your Mac, so it doesn't work in offline mode.").font(.light(20)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true); Flat(title: "turn offline mode off", color: Metro.emerald) { offline.on = false } }.frame(maxWidth: 420, maxHeight: .infinity, alignment: .topLeading) }
            else if let m = follower.map { CompanionView(live: follower.live, came: follower.came, map: m, problem: follower.problem) } else { Color.clear }
        }.padding(.horizontal, 20)
            .onAppear { follower.open(model.lib); UIApplication.shared.isIdleTimerDisabled = true }.onDisappear { UIApplication.shared.isIdleTimerDisabled = model.offline.busy != nil || model.player != nil }
            .task(id: "\(offline.on) \(phase == .active)") { if !offline.on, phase == .active { await follower.follow() } }
    }
}
