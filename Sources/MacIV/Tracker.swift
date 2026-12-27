import Foundation

/// Keeps the player's last car on the game's map. A small script of MacIV's own does it, kept running by the game's main script.
enum Tracker {
    static let name = "maciv_car", title = "MacIV car tracker", archive = "common/data/cdimages/script.img"
    /// Whether games opened from MacIV have it.
    static var on: Bool { get { UserDefaults.standard.object(forKey: "trackCar") as? Bool ?? true } set { if !CommandLine.arguments.contains("--unsaved") { UserDefaults.standard.set(newValue, forKey: "trackCar") } } }

    /// Remembers the car the player last drove, keeps the game from clearing it away, and marks it while the player is on foot.
    static func script(_ key: GameKey, loud: Bool = false) -> Data {
        let c = Assembler(), me = 1, index = 2, car = 3, blip = 4, now = 5, driver = 6, kept = 7, loop = c.label(), foot = c.label(), gone = c.label(), fresh = c.label(), marked = c.label(), hide = c.label(), free = c.label()
        c.enter(); for v in [me, index, car, blip, now, driver, kept] { c.int(0); c.set(v) }
        // For a test: says that it runs.
        if loud { c.int(12000); c.call(0x266716AC, 1, 0); c.word("STRING"); c.word("the car tracker runs"); c.int(60000); c.int(1); c.call(0x0CA539D6, 4, 0) }
        c.mark(loop); c.int(250); c.call(0x266716AC, 1, 0); c.call(0x62E319C6, 0, 1); c.call(0x5996315E, 1, 1); c.set(index); c.get(index); c.call(0x08274BA4, 1, 1); c.unless(loop)
        c.get(index); c.address(me); c.call(0x511454A9, 2, 0); c.get(me); c.call(0x6A6B4F18, 1, 1); c.not(); c.unless(loop); c.get(me); c.call(0x71184DA3, 1, 1); c.unless(foot)
        // In a car: only one the player drives counts, not a taxi.
        c.get(me); c.address(now); c.call(0x1B067237, 2, 0); c.get(now); c.address(driver); c.call(0x22457083, 2, 0); c.get(driver); c.get(me); c.same(); c.unless(loop); c.sub(hide)
        c.get(now); c.get(car); c.same(); c.not(); c.unless(loop); c.sub(free); c.get(now); c.set(car); c.jump(loop)
        c.mark(foot); c.get(car); c.unless(loop); c.get(car); c.call(0x67A42263, 1, 1); c.unless(gone); c.get(car); c.call(0x2AAB340A, 1, 1); c.not(); c.unless(gone); c.get(blip); c.not(); c.unless(loop)
        // A car that belongs to a mission is left to the mission.
        c.get(car); c.call(0x7A422E14, 1, 1); c.not(); c.unless(marked); c.get(car); c.call(0x210A33B2, 1, 0); c.int(1); c.set(kept)
        c.mark(marked); c.get(car); c.address(blip); c.call(0x6D21564D, 2, 0); c.get(blip); c.word("Your car"); c.call(0x6C9F2330, 2, 0); c.jump(loop)
        c.mark(gone); c.sub(hide); c.sub(free); c.int(0); c.set(car); c.jump(loop)
        c.mark(hide); c.enter(); c.get(blip); c.unless(fresh); c.get(blip); c.call(0x7BBF3625, 1, 0); c.int(0); c.set(blip); c.mark(fresh); c.leave()
        let nothing = c.label(); c.mark(free); c.enter(); c.get(kept); c.unless(nothing); c.int(0); c.set(kept); c.get(car); c.call(0x67A42263, 1, 1); c.unless(nothing); c.address(car); c.call(0x20C76FD1, 1, 0); c.mark(nothing); c.leave()
        return c.script(locals: 16, key)
    }
    /// What to change in a script archive, on top of a main script that may have been changed already.
    static func files(_ main: inout Script, _ key: GameKey) -> [ArchiveOp] { main.keep(name) > 0 ? [ArchiveOp(name: name + ".sco", data: script(key))] : [] }
    /// The same for games started from Liberty Pro Max itself, as a mod in its folder.
    static func writes(_ lib: GameLibrary) throws -> [Write] {
        guard let m = lib.archive(archive)["main.sco"], var s = Script(m.load(), lib.key) else { throw ViewerError("MacIV can't read the game's main script.") }
        let f = files(&s, lib.key); guard !f.isEmpty else { throw ViewerError("MacIV can't add to the game's main script.") }; return f.map { Write(archive: archive, name: $0.name, data: $0.data) } + [Write(archive: archive, name: "main.sco", data: s.data(lib.key))]
    }
}
