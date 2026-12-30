import AVFoundation
import SwiftUI

/// What is on television in Liberty City. The films are the player's own; the times of the programmes are MacIV's.
struct Channel: Identifiable, Hashable, Sendable {
    struct Show: Hashable, Sendable { let at: Double, title: String, about: String }
    let id: String, name: String, episode: Episode, shows: [Show]
    static let all: [Channel] = [
        .init(id: "movies/CNT.bik", name: "cnt", episode: .iv, shows: [.init(at: 0, title: "coming up", about: "What else is on CNT."), .init(at: 31, title: "i'm rich", about: "A look at people with far too much money."), .init(at: 943, title: "adverts", about: "A word from the sponsors."), .init(at: 1077, title: "the serrated edge", about: "Estell and Luther sell knives. All night."), .init(at: 1791, title: "adverts", about: "Helicopter tours and more."), .init(at: 1889, title: "a history of liberty city", about: "Part one, from the first settlers on."), .init(at: 3042, title: "coming up", about: "This fall on CNT.")]),
        .init(id: "movies/weazel.bik", name: "weazel", episode: .iv, shows: [.init(at: 0, title: "the men's room", about: "Bas and Jeremy talk about being men."), .init(at: 575, title: "adverts", about: "A word from the sponsors."), .init(at: 642, title: "ricky gervais", about: "Live at Split Sides."), .init(at: 842, title: "adverts", about: "A word from the sponsors."), .init(at: 935, title: "republican space rangers", about: "Three soldiers bring freedom to other planets."), .init(at: 1475, title: "adverts", about: "Election time."), .init(at: 1593, title: "venturas poker challenge", about: "Celebrities who can't play cards."), .init(at: 2141, title: "adverts", about: "And a warning from Weazel News."), .init(at: 2231, title: "katt williams", about: "Live at Split Sides."), .init(at: 2495, title: "coming up", about: "New on Weazel.")]),
        .init(id: "TLAD/movies/CNTep1.bik", name: "cnt", episode: .tlad, shows: [.init(at: 0, title: "adverts", about: "A word from the sponsors."), .init(at: 16, title: "a history of liberty city", about: "Part two: building big, ripping people off.")]),
        .init(id: "TLAD/movies/weazelep1.bik", name: "weazel", episode: .tlad, shows: [.init(at: 0, title: "weazel news", about: "What to be afraid of tonight."), .init(at: 26, title: "republican space rangers", about: "The rangers guard the border of the universe.")]),
        .init(id: "TBoGT/movies/CNTep2.bik", name: "cnt", episode: .tbogt, shows: [.init(at: 0, title: "adverts", about: "A word from the sponsors."), .init(at: 20, title: "princess robot bubblegum", about: "A cartoon that is not for children.")]),
        .init(id: "TBoGT/movies/weazelep2.bik", name: "weazel", episode: .tbogt, shows: [.init(at: 0, title: "weazel news", about: "What to be afraid of tonight."), .init(at: 36, title: "the men's room", about: "Bas and Jeremy are back."), .init(at: 589, title: "adverts", about: "A word from the undertaker.")])]
    func show(at t: Double) -> Int { shows.lastIndex { $0.at <= t + 0.01 } ?? 0 }
}

/// Unpacks a film a little ahead of what is shown. Everything here runs on one queue.
final class TVFeed: @unchecked Sendable {
    struct Shot: @unchecked Sendable { let time: Double, image: CGImage }
    struct Piece: @unchecked Sendable { let shots: [Shot], left: [Float], right: [Float], end: Bool }
    let film: BinkFile; var rate: Double? { sound?.rate }
    private let picture: BinkPicture, sound: BinkSound?, lead: Double; private var next = 0, from = 0, ear = 0, skip = 0
    init?(_ u: URL, _ t: BinkTables) {
        guard let f = BinkFile(u) else { return nil }; film = f; picture = BinkPicture(f, t); sound = BinkSound(f); lead = Self.lead(f, sound)
    }
    /// Sound is stored some way ahead of its picture. How far shows in the first seconds of the film, where nothing came before.
    static func lead(_ f: BinkFile, _ s: BinkSound?) -> Double { guard let s else { return 0 }; let n = min(f.frames, 240); return Double(samples(f, s, 0..<n)) / s.rate - Double(n) / f.rate }
    /// Each packet starts with how many bytes its sound takes up when unpacked, two for a sample.
    static func samples(_ f: BinkFile, _ s: BinkSound, _ r: Range<Int>) -> Int { r.reduce(0) { a, i in guard let d = f.packet(i)?.sound, d.count > 4 else { return a }; return a + Blob(d).int(0) / (2 * s.channels) } }
    /// Goes to a time. The pictures before it back to the last whole one are only unpacked, not shown.
    func seek(_ t: Double) {
        from = max(0, min(film.frames - 1, Int(t * film.rate))); next = film.start(from); sound?.forget(); let s = Double(from) / film.rate
        guard let r = sound?.rate else { return }; ear = lead > 0 && s < lead + 0.1 ? 0 : max(0, Int((s - lead) * film.rate) - 2); let have = ear == 0 ? 0 : Double(ear) / film.rate + lead; skip = Int((s - have) * r)
        while next < from { if let p = film.packet(next) { picture.read(p.picture) }; next += 1 }
    }
    /// The next picture alone, and whether the film is over after it. For a set that is only looked at.
    func look() -> (CGImage?, Bool) { guard next < film.frames else { return (nil, true) }; if let p = film.packet(next) { picture.read(p.picture) }; next += 1; return (picture.image(), next >= film.frames) }
    func piece(_ n: Int) -> Piece {
        var shots: [Shot] = [], l: [Float] = [], r: [Float] = []; let stop = min(film.frames, next + n)
        while next < stop { if let p = film.packet(next) { picture.read(p.picture); if let i = picture.image() { shots.append(Shot(time: Double(next) / film.rate, image: i)) } }; next += 1 }
        // As much sound as belongs to these pictures: it lies in earlier packets.
        if let s = sound { let to = Double(next) / film.rate - lead; while ear < film.frames, Double(ear) / film.rate < to || (next >= film.frames) || ear == 0 { if let p = film.packet(ear) { let c = s.read(p.sound); if let a = c.first { l += a; r += c.count > 1 ? c[1] : a } }; ear += 1 }; let k = min(max(0, skip), l.count); l.removeFirst(k); r.removeFirst(k); skip -= k }
        return Piece(shots: shots, left: l, right: r, end: next >= film.frames)
    }
}

/// The television: a channel, where it is, and the picture right now.
@MainActor final class TVSet: ObservableObject {
    @Published private(set) var channel: Channel?; @Published private(set) var time = 0.0; @Published private(set) var playing = false; @Published private(set) var trouble = ""
    @Published var volume: Float = 0.8 { didSet { loud() } }
    let layer = CALayer(); private(set) var length = 0.0; private(set) var drawn = 0
    private let voice = Voice(), queue = DispatchQueue(label: "tv", qos: .userInitiated); private var tables: BinkTables?, feed: TVFeed?, shots: [TVFeed.Shot] = [], timer: Timer?, base = 0.0, run = 0, filling = false, ended = false, deaf = false, clock: Date?, spent = 0.0, last = (0, Date()), noise: [CGImage] = [], flick: Date?
    init() { layer.contentsGravity = .resizeAspect; layer.backgroundColor = .black; layer.actions = ["contents": NSNull()] }
    private func loud() { voice.volume = CommandLine.arguments.contains("--mute") ? 0 : volume }

    func watch(_ c: Channel, _ root: URL, at t: Double = 0) {
        halt(); trouble = ""; if tables == nil { tables = BinkTables(root) }; guard let q = tables else { trouble = "The television needs binkw32.dll from the game's folder, and it isn't there."; return }
        guard let f = TVFeed(root.appendingPathComponent(c.id), q) else { channel = nil; trouble = "This channel isn't in your game."; return }
        if noise.isEmpty, let s = TVFeed(root.appendingPathComponent("movies/static.bik"), q) { s.seek(0); noise = s.piece(12).shots.map(\.image) }
        feed = f; channel = c; length = f.film.seconds; if let r = f.rate { voice.tune(r) }; loud(); flick = noise.isEmpty ? nil : Date(); seek(t); play()
    }
    func seek(_ t: Double) {
        guard let f = feed else { return }; run += 1; voice.set(false); voice.clear(); base = max(0, min(length - 0.5, t)); base = (base * f.film.rate).rounded(.down) / f.film.rate; time = base; shots = []; ended = false; spent = 0; clock = nil; filling = true; deaf = f.rate == nil; let r = run, at = base
        queue.async { [weak self] in f.seek(at + 0.001); let p = f.piece(12); DispatchQueue.main.async { MainActor.assumeIsolated { self?.take(p, r) } } }
    }
    private func take(_ p: TVFeed.Piece, _ r: Int) { guard r == run else { return }; filling = false; shots += p.shots; ended = p.end; if !deaf { voice.add(p.left, p.right) }; if playing { if clock == nil { go() } } else if let s = shots.first { layer.contents = s.image; drawn += 1 } }
    private func go() { clock = Date(); last = (voice.taken, Date()); if !deaf { voice.start(); voice.set(true) } }
    func play() { guard feed != nil, !playing else { return }; if ended, shots.isEmpty { seek(0) }; playing = true; if !shots.isEmpty { go() }; let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }; RunLoop.main.add(t, forMode: .common); timer = t }
    func pause() { guard playing else { return }; if deaf { spent = now - base }; playing = false; clock = nil; voice.set(false); timer?.invalidate(); timer = nil }
    func halt() { playing = false; timer?.invalidate(); timer = nil; run += 1; voice.stop(); voice.clear(); shots = []; feed = nil; clock = nil; filling = false; spent = 0 }
    func off() { halt(); channel = nil; layer.contents = nil }
    /// The sound sets the pace. When nobody takes any, because there is no sound output or the sound is over, the clock on the wall goes on from there.
    private var now: Double { deaf ? base + spent + (clock.map { Date().timeIntervalSince($0) } ?? 0) : base + voice.heard }
    /// Whether there is a sound output; only for the check.
    var working: Bool { !deaf }
    private func listen() { guard !deaf, clock != nil else { return }; let n = voice.taken; if n != last.0 { last = (n, Date()) } else if Date().timeIntervalSince(last.1) > 0.7 { spent = voice.heard; deaf = true; voice.set(false); clock = Date() } }
    private func tick() {
        guard let f = feed else { return }; listen(); let t = now
        if let s = flick { let gone = Date().timeIntervalSince(s); if gone < 0.35 || shots.isEmpty { layer.contents = noise[Int(gone * 30) % noise.count]; if gone < 5 { return } }; flick = nil }
        var show: TVFeed.Shot?; while let s = shots.first, s.time <= t { show = s; shots.removeFirst() }; if let s = show { layer.contents = s.image; drawn += 1 }
        if abs(t - time) > 0.2 { time = max(base, t) }
        if !filling, !ended, shots.count < 24 { filling = true; let r = run; queue.async { [weak self] in let p = f.piece(12); DispatchQueue.main.async { MainActor.assumeIsolated { self?.take(p, r) } } } }
        if ended, shots.isEmpty, t >= length - 0.2 { pause(); time = length; if let c = channel, let i = Channel.all.firstIndex(of: c) { trouble = ""; after?(Channel.all[(i + 1) % Channel.all.count]) } }
    }
    /// What to do when the programme is over.
    var after: ((Channel) -> Void)?
}

private struct TVScreen: NSViewRepresentable { let set: TVSet
    final class Holder: NSView { override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); layer?.sublayers?.forEach { $0.frame = bounds }; CATransaction.commit() } }
    func makeNSView(context: Context) -> Holder { let v = Holder(); v.wantsLayer = true; set.layer.removeFromSuperlayer(); v.layer?.addSublayer(set.layer); return v }
    func updateNSView(_ v: Holder, context: Context) {}
}

/// The shows on the stages of Liberty City. They are scenes of the game like the others, but no mission leads to them.
struct Evening: Identifiable { let id: String, title: String, place: String, about: String, scenes: [String]
    static let all: [Evening] = [
        .init(id: "ricky", title: "ricky gervais", place: "split sides comedy club", about: "Three evenings with the comedian from England.", scenes: ["cm1", "cm2", "cm3"]),
        .init(id: "katt", title: "katt williams", place: "split sides comedy club", about: "Three evenings, and no holding back.", scenes: ["cm5", "cm6", "cm7"]),
        .init(id: "frankie", title: "frankie boyle", place: "split sides comedy club", about: "Four evenings from The Lost and Damned. Sit at the back.", scenes: ["TLAD/cm01_aa", "TLAD/cm02_aa", "TLAD/cm03_aa", "TLAD/cm04_aa"]),
        .init(id: "show_1", title: "kleinman, first night", place: "perestroika cabaret", about: "The Incredible Kleinman and his assistant.", scenes: ["show_1"]),
        .init(id: "show_2", title: "dusty cowpoke", place: "perestroika cabaret", about: "Just like a real Texas cowboy.", scenes: ["show_2"]),
        .init(id: "show_3", title: "bluesy st. john", place: "perestroika cabaret", about: "She sings, and Kleinman is on too.", scenes: ["show_3"]),
        .init(id: "show_4", title: "catch! and kleinman", place: "perestroika cabaret", about: "Juggling barbecue tools, then throwing knives.", scenes: ["show_4"]),
        .init(id: "show_5", title: "a sad song", place: "perestroika cabaret", about: "Bluesy St. John takes it down.", scenes: ["show_5"]),
        .init(id: "show_6", title: "master kleinman", place: "perestroika cabaret", about: "Kleinman explains who he is.", scenes: ["show_6"]),
        .init(id: "show_7", title: "catch! is back", place: "perestroika cabaret", about: "More juggling, and the best magician in Hove Beach.", scenes: ["show_7"]),
        .init(id: "show_8", title: "modern blues", place: "perestroika cabaret", about: "Bluesy St. John tries a little jazz.", scenes: ["show_8"])]
}

struct TVView: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var tv: TVSet
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { Pivot(items: [(false, "television"), (true, "live on stage")], pick: $model.onStage, size: 20).padding(.leading, 28); if model.onStage { stage } else { set } }.foregroundStyle(.white)
            .onAppear { tv.after = { [weak model] c in guard let model else { return }; model.tv.watch(c, model.lib.root) } }.onDisappear { if !model.tvBig { tv.pause() } }.onChange(of: model.onStage) { if model.onStage { tv.pause() } }
    }
    private func watch(_ c: Channel, at t: Double = 0) { model.radio.pause(true); if tv.channel == c { tv.seek(t); tv.play() } else { tv.watch(c, model.lib.root, at: t) } }
    private var have: [Channel] { Channel.all.filter { FileManager.default.fileExists(atPath: model.lib.root.appendingPathComponent($0.id).path) } }
    private var set: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView { VStack(alignment: .leading, spacing: 0) { if have.isEmpty { Text("Your game has no television programmes in its movies folder.").font(.plain(14)).foregroundStyle(Metro.dim) }
                ForEach(have) { c in Row(title: c.name, detail: c.episode.title.lowercased(), icon: "tv", color: c.name == "cnt" ? Metro.orange : Metro.magenta, on: tv.channel == c) { watch(c) }
                    if tv.channel == c { let now = c.show(at: tv.time); ForEach(Array(c.shows.enumerated()), id: \.offset) { i, s in Button { watch(c, at: s.at) } label: { HStack(alignment: .firstTextBaseline, spacing: 10) { Text(s.at.clock).font(.plain(11)).monospacedDigit().foregroundStyle(Metro.dim).frame(width: 38, alignment: .trailing); VStack(alignment: .leading, spacing: 1) { Text(s.title).font(.plain(14)).foregroundStyle(i == now ? .white : .white.opacity(0.7)); Text(s.about).font(.plain(11)).foregroundStyle(Metro.dim).lineLimit(2) }; Spacer(minLength: 0) }.padding(.vertical, 5).padding(.horizontal, 6).background(i == now ? Metro.faint : .clear) }.buttonStyle(Press()) } } }
            } }.frame(width: 300).padding(.leading, 28).padding(.bottom, 14)
            VStack(alignment: .leading, spacing: 10) {
                ZStack { Color.black; if tv.channel != nil { TVScreen(set: tv).onTapGesture { tv.playing ? tv.pause() : tv.play() } } else { Text(tv.trouble.isEmpty ? "pick a channel" : tv.trouble).font(.light(24)).foregroundStyle(Metro.dim).padding(30) } }.aspectRatio(4 / 3, contentMode: .fit).frame(maxWidth: .infinity, maxHeight: .infinity)
                if tv.channel != nil { TVControls(tv: tv) { model.tvBig = true } }
            }.padding(.horizontal, 34).padding(.bottom, 14)
        }
    }
    private var shown: [(Evening, [Cutscene])] { Evening.all.compactMap { s in let c = s.scenes.compactMap { id in model.lib.cutscenes.first { $0.id == id } }; return c.isEmpty ? nil : (s, c) } }
    private var stage: some View {
        ScrollView { VStack(alignment: .leading, spacing: 18) { let all = shown
            ForEach(all.map(\.0.place).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, id: \.self) { p in let here = all.filter { $0.0.place == p }
                HStack(alignment: .firstTextBaseline, spacing: 14) { Text(p).font(.light(26)); Flat(title: "whole evening, \(here.flatMap(\.1).reduce(0) { $0 + $1.file.duration }.clock)", icon: "play.fill") { model.playAll(here.flatMap(\.1)) } }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 8, alignment: .top)], alignment: .leading, spacing: 8) { ForEach(here, id: \.0.id) { s, c in Button { model.playAll(c) } label: { VStack(alignment: .leading, spacing: 4) { Image(systemName: p.contains("split") ? "music.mic" : "theatermasks").font(.system(size: 26, weight: .light)); Spacer(); Text(s.title).font(.light(22)).multilineTextAlignment(.leading); Text(s.about).font(.plain(12)).opacity(0.9).multilineTextAlignment(.leading).lineLimit(3); Text(c.reduce(0) { $0 + $1.file.duration }.clock).font(.plain(12)).opacity(0.8) }.padding(14).frame(maxWidth: .infinity, minHeight: 160, maxHeight: 160, alignment: .leading).background(p.contains("split") ? Metro.magenta : Metro.violet) }.buttonStyle(Press()) } }
            }
        }.padding(.horizontal, 28).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading) }
    }
}
private struct TVControls: View { @ObservedObject var tv: TVSet; var big = false; let size: () -> Void
    var body: some View { VStack(spacing: 6) { Scrub(value: tv.time, total: tv.length) { tv.seek($0) }
        HStack(spacing: 12) { Round(icon: "gobackward.10", help: "10 seconds back") { tv.seek(tv.time - 10) }; Round(icon: tv.playing ? "pause.fill" : "play.fill", size: 42, help: tv.playing ? "pause" : "play") { tv.playing ? tv.pause() : tv.play() }; Round(icon: "goforward.10", help: "10 seconds on") { tv.seek(tv.time + 10) }
            VStack(alignment: .leading, spacing: 1) { if let c = tv.channel { Text(c.shows[c.show(at: tv.time)].title).font(.light(20)).lineLimit(1) }; Text("\(tv.time.clock) of \(tv.length.clock)").font(.plain(12)).monospacedDigit().foregroundStyle(Metro.dim) }; Spacer()
            Image(systemName: "speaker.wave.2").font(.plain(13)).foregroundStyle(Metro.dim); Slider(value: $tv.volume, in: 0...1).frame(width: 110).controlSize(.small).accessibilityLabel("volume"); Round(icon: big ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", help: big ? "back to the page" : "fill the window", action: size) } } }
}
/// The picture as big as the window. The buttons go away while nothing moves.
struct TVBig: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var tv: TVSet; @State private var seen = true; @State private var hide: Task<Void, Never>?; @FocusState private var keys: Bool
    private func wake() { seen = true; hide?.cancel(); hide = Task { try? await Task.sleep(for: .seconds(2.5)); if !Task.isCancelled { seen = false } } }
    var body: some View { ZStack(alignment: .bottom) { Color.black; TVScreen(set: tv).onTapGesture { tv.playing ? tv.pause() : tv.play() }; if seen || !tv.playing { TVControls(tv: tv, big: true) { model.tvBig = false }.padding(.horizontal, 28).padding(.vertical, 14).background(.black.opacity(0.65)).transition(.opacity) } }.foregroundStyle(.white).animation(.easeOut(duration: 0.2), value: seen)
        .onContinuousHover { _ in wake() }.focusable().focusEffectDisabled().focused($keys).onAppear { keys = true; wake() }.onKeyPress(.space) { tv.playing ? tv.pause() : tv.play(); return .handled }.onKeyPress(.escape) { model.tvBig = false; return .handled }.onKeyPress(.leftArrow) { tv.seek(tv.time - 10); wake(); return .handled }.onKeyPress(.rightArrow) { tv.seek(tv.time + 10); wake(); return .handled } }
}
