import Foundation

// The game has over 300 archives, and an app opened from the Finder may only have 256 files open. Without this the rest can't be read, and even Apple's sound code fails.
do { var r = rlimit(); if getrlimit(RLIMIT_NOFILE, &r) == 0, r.rlim_cur < 8192 { r.rlim_cur = min(r.rlim_max, 8192); setrlimit(RLIMIT_NOFILE, &r) } }
let args = CommandLine.arguments
if args.count > 1, args[1] == "--survey" { Survey.run(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--snapshot" { Snapshot.run(args.dropFirst(2).map { $0 }) }
if args.count > 2, args[1] == "--near", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root), let c = lib.cutscenes.first(where: { $0.id == args[2] }) {
    World(lib, c.episode).describe(c.file.sections[0].offset, Float(args.count > 3 ? args[3] : "15") ?? 15)
}
if args.count > 3, args[1] == "--materials", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root), let c = lib.cutscenes.first(where: { $0.id == args[2] }) {
    let a = Assets(lib); var seen = Set<String>()
    func show(_ n: String, _ g: GPUModel) { for m in g.meshes { let s = "\(n) | \(m.shader) | \(m.textureName) | fmt \(m.diffuse.map { "\($0.pixelFormat.rawValue)" } ?? "MISSING") mode \(m.u.mode) blend \(m.blended) v \(m.vertexCount) color \(String(m.vb.contents().load(fromByteOffset: 32, as: UInt32.self), radix: 16))"; if seen.insert(s).inserted { print(s) } } }
    if args[3] == "cast" { for s in c.file.sections { for m in s.models { show(m.model, a.model(m.model, c.episode)) } } }
    else { for i in a.world(c.episode).around([c.file.sections[0].offset], radius: Float(args[3]) ?? 10, removing: []) { show(i.object.name, a.mapModel(i.object, c.episode)) } }
}
if args.count > 1, args[1] == "--index", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) {
    let t = Date(), x = GameIndex(lib); print(x.items.count, "files,", x.archives.count, "archives in", -t.timeIntervalSinceNow, "s; unreadable:", x.problems)
    for k in Kind.allCases { print(k.rawValue, x.items.lazy.filter { $0.kind == k }.count) }
    // Spot-check the decoders on a spread of files.
    let audio = x.items.filter { $0.kind == .audio }, pick = stride(from: 0, to: audio.count, by: max(1, audio.count / 400)).map { audio[$0] }
    let l = NSLock(); var bank = 0, stream = 0, bad = 0, sounds = 0, none: [String] = []
    DispatchQueue.concurrentPerform(iterations: pick.count) { i in autoreleasepool {
        let d = pick[i].load()
        if let b = SoundBank(d) { let r = b.entries.prefix(8).map { b.decode($0) }, m = r.filter { $0.mismatches > 0 }.count; if r.contains(where: { $0.clipped > $0.sound.left.count / 200 }) { l.lock(); none.append("clipping " + pick[i].name); l.unlock() }; l.lock(); bank += 1; sounds += b.entries.count; bad += m; l.unlock() }
        else if let s = SoundTrack(pick[i].entry!, name: pick[i].name) { l.lock(); stream += 1; bad += s.mismatches; l.unlock() }
        else { l.lock(); none.append(pick[i].archive + "/" + pick[i].name); l.unlock() }
    } }
    print("audio sample:", bank, "banks (\(sounds) sounds),", stream, "streams,", bad, "mismatches, unreadable:", none.count, none.prefix(5))
}
if args.count > 3, args[1] == "--tree", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root), let c = lib.cutscenes.first(where: { $0.id == args[2] }) { for n in args.dropFirst(3) { print("==", n); World(lib, c.episode).tree(n, from: c.file.sections[0].offset) } }
if args.count > 1, args[1] == "--strip" { Snapshot.strip(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--pick" { Snapshot.pick(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--motion" { Snapshot.motion(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--bone" { Snapshot.bone(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--check" { Snapshot.check(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--rest" { Snapshot.rest(args.dropFirst(2).map { $0 }) }
if args.count > 2, args[1] == "--find", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) { World(lib, .iv).find(args[2]) }
if args.count > 1, args[1] == "--view" { Snapshot.view(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--bench" { Snapshot.bench(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--audit" { Audit.run(args.dropFirst(2).map { $0 }) }
if args.count > 2, args[1] == "--exports" { Audit.exports(URL(fileURLWithPath: args[2])) }
if args.count > 2, args[1] == "--cat", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) { for i in GameIndex(lib).items where i.file.lowercased() == args[2].lowercased() { print("--", i.archive); print(Preview.readable(i.load())) } }
if args.count > 1, args[1] == "--groups", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) { World(lib, args.count > 2 ? Episode(rawValue: args[2]) ?? .iv : .iv).groups() }
if args.count > 2, args[1] == "--names", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) { for i in GameIndex(lib).items where (i.archive + "/" + i.name).lowercased().contains(args[2].lowercased()) { print(i.archive, i.name, i.size) } }
if args.count > 2, args[1] == "--props" { Audit.props(args[2]) }
if args.count > 1, args[1] == "--cast" { Audit.cast() }
if args.count > 3, args[1] == "--mods" { ModCheck.run(URL(fileURLWithPath: args[2]), URL(fileURLWithPath: args[3])) }
if args.count > 1, args[1] == "--import" { ImportCheck.run() }
if args.count > 1, args[1] == "--tools" { ToolCheck.run(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--web" { WebCheck.run() }
if args.count > 2, args[1] == "--websites" { SiteCheck.run(args[2]) }
if args.count > 1, args[1] == "--guide" { Task { @MainActor in CityCheck.guide() }; RunLoop.main.run() }
if args.count > 1, args[1] == "--radio" { Task { @MainActor in await CityCheck.radio() }; RunLoop.main.run() }
if args.count > 2, args[1] == "--extras" { let o = args[2]; Task { @MainActor in await CityCheck.extras(URL(fileURLWithPath: o)); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--renewal" { do { try Renewal.set(args[2] == "on"); print("renewal is \(Renewal.on ? "on" : "off")"); exit(0) } catch { print(error.localizedDescription); exit(1) } }
if args.count > 1, args[1] == "--installer" { Task { @MainActor in await Installer.check(); exit(0) }; RunLoop.main.run() }
if args.count > 1, args[1] == "--updates" { Task { await Updates.check(); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--pink" { ModCheck.pink(URL(fileURLWithPath: args[2])) }
if args.count > 4, args[1] == "--raw", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) { for n in args.dropFirst(4) { try? lib.archive(args[3])[n]?.load().write(to: URL(fileURLWithPath: args[2]).appendingPathComponent(n)) }; exit(0) }
if args.count > 2, args[1] == "--garry" { CityCheck.garry(URL(fileURLWithPath: args[2])) }
if args.count > 1, args[1] == "--city" { CityCheck.run(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--lamps" { CityCheck.lamps(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--part" { CityCheck.part(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--fly" { CityCheck.fly(args.dropFirst(2).map { $0 }) }
if args.count > 1, args[1] == "--clips" { CityCheck.clips(args.dropFirst(2).map { $0 }) }
if args.count > 2, args[1] == "--gmod" { Audit.gmod(args.dropFirst(2).map { $0 }) }
if args.count > 2, args[1] == "--tv" { TVCheck.run(args.dropFirst(2).map { $0 }) }
if args.count > 2, args[1] == "--flight" { let o = args[2]; Task { @MainActor in await CityCheck.flight(o); exit(0) }; RunLoop.main.run() }
if args.count > 3, args[1] == "--effects" { let o = args[2], p = args[3]; Task { @MainActor in await EffectCheck.run(o, p); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--paint" { let o = args[2]; MainActor.assumeIsolated { PaintCheck.run(o) }; exit(0) }
if args.count > 3, args[1] == "--pages" { let l = Array(args.dropFirst(2)).filter { !$0.hasPrefix("--") }; MainActor.assumeIsolated { MoreCheck.pages(l) } }
if args.count > 1, args.count == 2 || args[2] == "--pictures", ["--saves", "--weapons", "--phone", "--tv"].contains(args[1]) { let w = args[1]; MainActor.assumeIsolated { MoreCheck.run(w) } }
if args.count > 1, args[1] == "--missions" { CityCheck.missions() }
if args.count > 1, args[1] == "--facing" { MainActor.assumeIsolated { CityCheck.facing() } }
if args.count > 2, args[1] == "--city" { let o = args[2]; Task { @MainActor in await CityCheck.edit(o); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--sandbox" { let o = args[2]; Task { @MainActor in await CityCheck.sandbox(o); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--sound" { let o = args[2], h = args.count > 3 ? args[3] : ""; Task { @MainActor in await CityCheck.sound(o, h); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--rides" { let o = args[2]; Task { @MainActor in await CityCheck.rides(o); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--trialmods" { GameCheck.mods(URL(fileURLWithPath: args[2]), Set(args.dropFirst(3))) }
if args.count > 3, args[1] == "--trialstory" { GameCheck.story(URL(fileURLWithPath: args[2]), Int(args[3]) ?? 8, args.count > 4 ? Int(args[4]) ?? 0 : 0) }
if args.count > 2, args[1] == "--trial" { GameCheck.missions(URL(fileURLWithPath: args[2])) }
if args.count > 2, args[1] == "--play" { CityCheck.play(URL(fileURLWithPath: args[2])) }
if args.count > 3, args[1] == "--faces" { let l = Array(args.dropFirst(2)); Task { @MainActor in await CityCheck.faces(l); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--clip" { let o = args[2]; Task { @MainActor in await CityCheck.clip(o); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--film" { let o = args[2]; Task { @MainActor in await CityCheck.film(o); exit(0) }; RunLoop.main.run() }
if args.count > 2, args[1] == "--crowd" { let o = args[2]; Task { @MainActor in await CityCheck.crowd(o); exit(0) }; RunLoop.main.run() }
// `--serve <code>` shares the game with i4 without a window, until it is stopped.
if args.count > 2, args[1] == "--serve", let root = GameLibrary.guesses().compactMap(GameLibrary.locate).first, let lib = try? GameLibrary(root: root) { MainActor.assumeIsolated { let s = Share(code: Wire.clean(args[2])); var was = ""; s.start(lib)
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated { let now = "\(s.phase), port \(s.port ?? 0), \(s.guests) connected"; if now != was { was = now; print(now); fflush(stdout) } } } }; RunLoop.main.run() }
// Only the real app opens a window; the bare command never does, whatever it is asked.
if Bundle.main.bundleIdentifier != nil { MacIVApp.main() }
