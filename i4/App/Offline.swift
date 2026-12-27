import SwiftUI

/// What can be kept in one go.
enum Pack: String, CaseIterable, Identifiable { case city, tlad, tbogt, radio, voices
    var id: String { rawValue }
    var title: String { switch self { case .city: "gta iv and the city"; case .tlad: "lost and damned"; case .tbogt: "ballad of gay tony"; case .radio: "radio"; case .voices: "voices and effects" } }
    var about: String { switch self { case .city: "every cutscene of the main story, and the whole sandbox"; case .tlad: "its cutscenes and places, together with gta iv and the city"; case .tbogt: "its cutscenes and places, together with gta iv and the city"; case .radio: "all stations"; case .voices: "traffic, steps and people talking in the sandbox" } }
    var icon: String { switch self { case .city: "building.2"; case .tlad: "bicycle"; case .tbogt: "sparkles"; case .radio: "radio"; case .voices: "waveform" } }
    var color: Color { switch self { case .city: Metro.cobalt; case .tlad: Metro.orange; case .tbogt: Metro.magenta; case .radio: Metro.emerald; case .voices: Metro.violet } }
    static func of(_ path: String) -> Pack {
        let l = path.lowercased(); if l.contains("audio/sfx/radio_") { return .radio }; if l.hasPrefix("tlad/") { return .tlad }; if l.hasPrefix("tbogt/") { return .tbogt }
        return l.contains("pc/audio/") && !l.hasSuffix("sfx/cutscenes.rpf") ? .voices : .city
    }
}

/// Offline mode, and keeping things on this device for it.
@MainActor final class Offline: ObservableObject {
    /// Uses only what is on this device and never looks for the Mac.
    @Published var on = UserDefaults.standard.bool(forKey: "offline") { didSet { UserDefaults.standard.set(on, forKey: "offline"); Remote.shared.allow(!on); if on { stop() } } }
    @Published private(set) var sizes: [Pack: (have: Int, all: Int)] = [:]
    @Published private(set) var scenes = Set(UserDefaults.standard.stringArray(forKey: "keptScenes") ?? []) { didSet { UserDefaults.standard.set(Array(scenes), forKey: "keptScenes") } }
    /// What is being fetched now.
    @Published private(set) var busy: Pack?
    @Published private(set) var fetching: String?
    @Published var note = ""
    private var job: Task<Void, Never>?, turn = 0

    func whole(_ p: Pack) -> Bool { sizes[p].map { $0.all > 0 && $0.have >= $0.all } ?? false }
    func has(_ c: Cutscene) -> Bool { scenes.contains(c.id) || (whole(.city) && (c.episode == .iv || whole(c.episode == .tlad ? .tlad : .tbogt))) }
    func measure() { Task { let s = await Task.detached { Self.count() }.value; sizes = s } }
    nonisolated private static func count() -> [Pack: (have: Int, all: Int)] { var s: [Pack: (have: Int, all: Int)] = [:]; for f in Remote.shared.files where f.packed { let p = Pack.of(f.info.path), o = s[p] ?? (0, 0); s[p] = (o.have + f.bytes, o.all + f.info.size) }; return s }
    static var room: Int { (try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage.map(Int.init) ?? 0 }

    func keep(_ p: Pack) {
        guard busy == nil, !on else { return }; let todo = (p == .tlad || p == .tbogt) && !whole(.city) ? [Pack.city, p] : [p], left = todo.reduce(0) { $0 + (sizes[$1].map { $0.all - $0.have } ?? 0) }
        if left + 500_000_000 > Self.room { note = "That needs \(left.bytes), and there is only \(Self.room.bytes) free here."; return }
        note = ""; turn += 1; let t = turn; UIApplication.shared.isIdleTimerDisabled = true
        job = Task { var ok = true
            for q in todo where ok { busy = q; let files = Remote.shared.files.filter { $0.packed && Pack.of($0.info.path) == q && !$0.whole }.sorted { $0.info.size < $1.info.size }
                ok = await withTaskGroup(of: Bool.self) { g in var next = 0, all = true; func more() { if next < files.count { let f = files[next]; next += 1; g.addTask { await Self.fill(f) } } }; for _ in 0..<3 { more() }
                    while let r = await g.next() { if !r { all = false; g.cancelAll(); break }; more() }; return all } }
            guard t == turn else { return }; busy = nil; UIApplication.shared.isIdleTimerDisabled = false; measure(); if !ok, !Task.isCancelled { note = "The Mac stopped answering. What has come is kept; press again to go on." } }
        Task { while busy != nil, t == turn { sizes = await Task.detached { Self.count() }.value; try? await Task.sleep(for: .seconds(1)) } }
    }
    nonisolated private static func fill(_ f: Kept) async -> Bool {
        var at = 0; while at < f.info.size { if Task.isCancelled { f.remember(); return false }; let from = at; let ok = await withCheckedContinuation { c in DispatchQueue.global(qos: .utility).async { c.resume(returning: f.fetch(from, Wire.most) || f.fetch(from, Wire.most)) } }; if !ok { f.remember(); return false }; at += Wire.most }
        f.remember(); return true
    }
    func stop() { turn += 1; job?.cancel(); job = nil; busy = nil; UIApplication.shared.isIdleTimerDisabled = false; measure() }
    /// Frees the room a pack takes, and with it whatever single cutscenes used from there.
    func remove(_ p: Pack) { stop(); Task { await Task.detached { for f in Remote.shared.files where Pack.of(f.info.path) == p { f.empty() } }.value; if p != .radio, p != .voices { scenes = [] }; measure() } }

    /// Loads a cutscene the way playing does, which brings everything it needs.
    func keep(_ c: Cutscene, _ a: Assets) {
        guard fetching == nil, !on, !has(c) else { return }; fetching = c.id; note = ""
        Task { let ok = await Task.detached(priority: .userInitiated) { () -> Bool in let before = ReadFile.allMisses, fresh = Assets(a.lib), s = Stage(c, fresh); _ = Sound.timeline(c); for f in Remote.shared.files { f.remember() }; guard s.camera(0) != nil, ReadFile.allMisses == before, case .data = Remote.shared.ask(.init()) else { return false }; return true }.value
            fetching = nil; if ok { scenes.insert(c.id) } else { note = "The cutscene couldn't be kept. Is MacIV still open?" }; measure() }
    }
}

/// The button on a cutscene's page.
struct KeepTile: View { @EnvironmentObject var model: AppModel; let cut: Cutscene
    var body: some View { Inner(offline: model.offline, cut: cut) }
    private struct Inner: View { @EnvironmentObject var model: AppModel; @ObservedObject var offline: Offline; let cut: Cutscene
        var body: some View { let has = offline.has(cut), now = offline.fetching == cut.id
            Tile(title: has ? "works offline" : now ? "fetching it" : "keep for offline", value: "", icon: has ? "checkmark" : now ? "arrow.down" : "arrow.down.to.line", color: has ? Metro.steel : Metro.emerald) { offline.keep(cut, model.assets) }.disabled(has || offline.fetching != nil || offline.on) } }
}

struct OfflinePage: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var offline: Offline; @State private var gone: Pack?; @State private var forget = false
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 14) {
            Button { offline.on.toggle() } label: { HStack { VStack(alignment: .leading, spacing: 2) { Text("offline mode").font(.light(24)); Text(offline.on ? "only what is on this device" : model.reach ? "off, getting what is needed from " + model.mac : "off, but MacIV doesn't answer right now").font(.plain(12)).opacity(0.85) }; Spacer(); ZStack(alignment: offline.on ? .trailing : .leading) { Rectangle().stroke(.white, lineWidth: 2); Rectangle().fill(.white).frame(width: 14).padding(2) }.frame(width: 52, height: 24) }.padding(16).background(offline.on ? Metro.accent : Metro.panel) }.buttonStyle(Press()).accessibilityAddTraits(offline.on ? .isSelected : [])
            Text("Everything you open stays on this device. To be ready for a trip, keep a whole part here; single cutscenes have a button on their own page.").font(.plain(13)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            if !offline.note.isEmpty { Text(offline.note).font(.plain(13)).foregroundStyle(Metro.orange).fixedSize(horizontal: false, vertical: true) }
            ForEach(Pack.allCases) { p in let s = offline.sizes[p] ?? (0, 0); if s.all > 0 { row(p, s.have, s.all) } }
            Text("\(Offline.room.bytes) free on this device. Keep i4 open while it fetches; it goes on where it stopped.").font(.plain(12)).foregroundStyle(Metro.dim)
            Flat(title: "forget this mac and remove everything", icon: "trash", color: Metro.faint) { forget = true }.padding(.top, 10)
        }.foregroundStyle(.white).frame(maxWidth: 700).padding(.horizontal, 20).padding(.bottom, 30).frame(maxWidth: .infinity, alignment: .leading) }.onAppear { offline.measure() }
            .alert("Remove \(gone?.title ?? "") from this device?", isPresented: Binding { gone != nil } set: { if !$0 { gone = nil } }) { Button("Remove", role: .destructive) { if let p = gone { offline.remove(p) } }; Button("Cancel", role: .cancel) {} } message: { Text("You can get it again from MacIV. Single cutscenes you kept go too.") }
            .alert("Forget this Mac?", isPresented: $forget) { Button("Forget", role: .destructive) { model.forget() }; Button("Cancel", role: .cancel) {} } message: { Text("All game files are removed from this device. Nothing changes on the Mac.") }
    }
    private func row(_ p: Pack, _ have: Int, _ all: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: p.icon).font(.system(size: 22, weight: .light)).frame(width: 52, height: 52).background(p.color)
            VStack(alignment: .leading, spacing: 3) { Text(p.title).font(.plain(16)); Text(p.about).font(.plain(11)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
                GeometryReader { g in ZStack(alignment: .leading) { Rectangle().fill(Metro.faint); Rectangle().fill(p.color).frame(width: g.size.width * Double(have) / Double(max(1, all))) } }.frame(height: 4)
                Text(have >= all ? "all here, \(all.bytes)" : "\(have.bytes) of \(all.bytes)").font(.plain(11)).monospacedDigit().foregroundStyle(Metro.dim) }
            if offline.busy == p { Round(icon: "pause.fill", size: 40, help: "stop fetching \(p.title)") { offline.stop() } }
            else if have < all { Round(icon: "arrow.down", size: 40, help: "keep \(p.title)") { offline.keep(p) }.disabled(offline.busy != nil || offline.on).opacity(offline.busy != nil || offline.on ? 0.35 : 1) }
            if have > 0, offline.busy == nil { Round(icon: "trash", size: 40, help: "remove \(p.title)") { gone = p } }
        }
    }
}
