import AVFoundation
import Foundation

/// The sounds of the internet café: the mouse, the keys, and the ringtones that can be tried out on one of the sites. The game's sound list says what each is made of.
final class WebSounds: @unchecked Sendable {
    private let names: SoundNames, found: [UInt32: (SoundBank.Entry, FileEntry)], lock = NSLock()
    private var made: [String: Data] = [:], endless = Set<String>()
    static let click = "MOUSE_SINGLE_CLICK", back = "WEB_BACK_OR_FORWARD_SHORTCUT", key = "COMPUTER_KEYBOARDS_TYPING_HIT_A_KEY"
    static func ring(_ n: Int) -> String { String(format: "MOBILE_PHONE_RING_%02d", n) }

    init(_ lib: GameLibrary) {
        names = SoundNames(lib.root); var f: [UInt32: (SoundBank.Entry, FileEntry)] = [:]
        for p in ["pc/audio/sfx/resident.rpf", "pc/audio/sfx/general.rpf"] {
            for (_, e) in lib.table(p) { if let b = SoundBank(head: e) { for q in b.entries where f[q.hash] == nil { f[q.hash] = (q, e) } } }
        }
        found = f
    }
    /// A sound by its name, ready to be played. Where the game picks one of several at random, so does this.
    /// Keys of the phone all have the same name but a tone each, by their place: `key` counts from the top left, three in a row.
    func wav(_ n: String, key: Int? = nil) -> Data? {
        let name = n; let n = key.map { "\(name) \($0)" } ?? name; lock.lock(); defer { lock.unlock() }; if let d = made[n] { return d }
        var chance = false; let got: Sound?; if let key { got = tone(joaat(name), key, 0) } else { let w = build(joaat(name), &chance, 0).map(whole); got = w?.0; if w?.1 == true { endless.insert(n) } }
        guard let s = got, !s.left.isEmpty else { return nil }; let d = s.wav; if !chance { made[n] = d }; return d
    }
    /// Whether a sound made before goes on until it is stopped.
    func goesOn(_ n: String) -> Bool { lock.lock(); defer { lock.unlock() }; return endless.contains(n) }
    /// Whether the game has a sound of this name.
    func has(_ n: String) -> Bool { names.entry(joaat(n)) != nil }
    private func at(_ rate: Double, _ s: Sound) -> [Float] {
        if s.rate == rate { return s.left }; let n = Int(Double(s.left.count) * rate / s.rate), k = s.rate / rate, last = s.left.count - 1
        return (0..<n).map { i in let x = Double(i) * k, j = min(Int(x), last), f = Float(x - Double(j)); return s.left[j] * (1 - f) + s.left[min(j + 1, last)] * f }
    }
    /// The sounds in a list stand at its very end, each with a number, after how many there are.
    private func list(_ b: Blob, _ size: Int) -> [UInt32] { for n in 1...40 where size - 8 * n - 1 > 12 && Int(b.u8(size - 8 * n - 1)) == n { return (0..<n).map { b.u32(size - 8 * (n - $0)) } }; return [] }
    /// A key's tone is two at once, as on every phone: one for the row and one for the column. Both are the same recording, played higher or lower.
    private func tone(_ h: UInt32, _ key: Int, _ deep: Int) -> Sound? {
        guard deep < 10, let d = names.entry(h), d.count > 20 else { return nil }; let b = Blob(d), bits = b.u8(11), after = 16 + 2 * (bits & 7).nonzeroBitCount
        func bent(_ s: Sound?) -> Sound? { guard let s else { return nil }; let loud = bits & 1 != 0 ? Float(pow(10, Double(min(0, b.i16(15))) / 2000)) : 1, up = bits & 4 != 0 ? Double(b.i16(15 + 2 * (bits & 3).nonzeroBitCount)) : 0, x = s.left.map { $0 * loud }; return Sound(rate: s.rate * pow(2, up / 1200), left: x, right: x) }
        switch b.u8(0) {
        case 21: return bent(tone(b.u32(after), key, deep + 1))
        case 6: return bent(tone(b.u32(d.count - 4), key, deep + 1))
        case 7: return list(b, d.count).lazy.compactMap { self.tone($0, key, deep + 1) }.first
        case 13: let all = list(b, d.count).compactMap { tone($0, key, deep + 1) }.map { at(32000, $0) }; guard let n = all.map(\.count).min(), n > 0 else { return nil }; let x = (0..<n).map { i in all.reduce(Float(0)) { $0 + $1[i] } / Float(all.count) }; return bent(Sound(rate: 32000, left: x, right: x))
        case 16: let n = Int(b.u8(after + 4)), k = n == 3 ? key % 3 : key / 3; guard k < n, after + 9 + 4 * k <= d.count else { return nil }; return tone(b.u32(after + 5 + 4 * k), key, deep + 1)
        case 2:
            guard let s = tone(b.u32(d.count - 4), key, deep + 1), !s.left.isEmpty else { return nil }; let hold = min(1000, max(20, Int(Int32(bitPattern: b.u32(21))))), n = Int(Double(hold) * s.rate / 1000), m = Int(0.004 * s.rate)
            let x = (0..<n + m).map { i in s.left[i % s.left.count] * min(1, Float(i) / Float(m), Float(n + m - i) / Float(m)) }; return Sound(rate: s.rate, left: x, right: x)
        case 24: return nil
        default: var c = false; return build(h, &c, 0)?.sound }
    }
    /// A piece of a sound, where its repeating part begins, and whether it goes on until it is stopped.
    private struct Piece { var sound: Sound, loop: Int? = nil, forever = false }
    /// What every sound can have on top: how loud, how high and after what pause. A hundred is a half tone. Which of them follow is told by the bits of one number.
    private struct Extra { var loud: Float = 1, pitch = 1.0, wait = 0.0
        init(_ b: Blob) { let set = b.u8(11); var o = 15; for k in 0..<8 where set & (1 << k) != 0 { let v = Double(b.i16(o)); o += 2; switch k { case 0: loud = Float(pow(10, v / 2000)); case 2: pitch = pow(2, v / 1200); case 6: wait = Double(b.u16(o - 2)) / 1000; default: break } } }
    }
    private static func silence(_ t: Double) -> Sound { let x = [Float](repeating: 0, count: Int(t * 32000)); return Sound(rate: 32000, left: x, right: x) }
    /// `long` is for how many seconds a repeating sound is needed at least.
    private func build(_ h: UInt32, _ chance: inout Bool, _ deep: Int, _ long: Double = 0) -> Piece? {
        guard deep < 9, let d = names.entry(h), d.count > 19 else { return nil }; let b = Blob(d), extra = Extra(b)
        // A sound can be nothing but a pause.
        guard var p = bare(h, d, b, &chance, deep, long * extra.pitch) else { return extra.wait > 0 ? Piece(sound: Self.silence(extra.wait)) : nil }
        let r = p.sound.rate * extra.pitch, gap = Int(extra.wait * r), x = [Float](repeating: 0, count: gap) + (extra.loud == 1 ? p.sound.left : p.sound.left.map { $0 * extra.loud }); p.sound = Sound(rate: r, left: x, right: x); p.loop = p.loop.map { $0 + gap }; return p
    }
    private func bare(_ h: UInt32, _ d: Data, _ b: Blob, _ chance: inout Bool, _ deep: Int, _ long: Double) -> Piece? {
        let own = b.u32(d.count - 4)
        switch b.u8(0) {
        case 12:
            guard let (q, e) = found[own], let s = SoundBank(head: e)?.decode(q, from: e) else { return nil }; guard let l = q.loop, l < s.left.count, Double(s.left.count) / s.rate < long else { return Piece(sound: s, loop: q.loop) }
            var x = s.left; while Double(x.count) / s.rate < long { x += s.left[l...] }; return Piece(sound: Sound(rate: s.rate, left: x, right: x), loop: l)
        case 1:
            // Again and again: so many times, or until it is stopped.
            guard var p = build(own, &chance, deep + 1, long) else { return nil }; let n = Int(b.i16(d.count - 8)); if n < 0 { p.loop = nil; p.forever = true; return p }
            if n > 1, n < 20 { let x = Array(repeatElement(p.sound.left, count: n).joined()); p = Piece(sound: Sound(rate: p.sound.rate, left: x, right: x)) }; return p
        case 2:
            // Another sound, cut off after so many thousandths of a second and then faded out.
            let hold = Int(Int32(bitPattern: b.u32(d.count - 44))), fade = Int(Int32(bitPattern: b.u32(d.count - 40)))
            guard let p = build(own, &chance, deep + 1, hold > 0 && hold < 120_000 ? Double(hold + max(4, min(fade, 5000))) / 1000 + 0.01 : long), !p.sound.left.isEmpty else { return nil }; let s = p.sound
            guard hold > 0, hold < 120_000 else { return p }
            let n = Int(Double(hold) * s.rate / 1000), m = max(Int(0.004 * s.rate), fade > 0 ? Int(Double(min(fade, 5000)) * s.rate / 1000) : 0), have = s.left.count, all = p.loop == nil ? min(n + m, have) : n + m
            var x = [Float](repeating: 0, count: all); for i in 0..<all { let k = i < have ? i : p.loop! + (i - have) % (have - p.loop!); x[i] = s.left[k] * (i < n ? 1 : 1 - Float(i - n) / Float(m)) }
            return Piece(sound: Sound(rate: s.rate, left: x, right: x))
        case 7:
            // Several, one after the other.
            var x: [Float] = []; for k in list(b, d.count) { if let p = build(k, &chance, deep + 1) { x += at(32000, p.sound) } }
            return x.isEmpty ? nil : Piece(sound: Sound(rate: 32000, left: x, right: x))
        case 13:
            // Several at the same time.
            var x: [Float] = [], forever = false; for k in list(b, d.count) { guard let p = build(k, &chance, deep + 1, long) else { continue }; forever = forever || p.forever; let y = at(32000, p.sound); if y.count > x.count { x += [Float](repeating: 0, count: y.count - x.count) }; for i in y.indices { x[i] += y[i] } }
            return x.isEmpty ? nil : Piece(sound: Sound(rate: 32000, left: x, right: x), forever: forever)
        case 6: return names.has(own) ? build(own, &chance, deep + 1, long) : nil
        default:
            let all = list(b, d.count), k = b.u8(0) == 14 && !all.isEmpty ? all : names.parts(h); if k.count > 1 { chance = true }
            for c in k.shuffled() { if let p = build(c, &chance, deep + 1, long) { return p } }; return nil
        }
    }
    /// Sounds that go on until they are stopped are made long enough to be played over and over without a seam.
    private func whole(_ p: Piece) -> (Sound, Bool) {
        let s = p.sound, n = s.left.count, from = p.loop ?? 0; guard p.forever || p.loop != nil, n > from else { return (s, false) }
        var x = s.left; let short = Double(n - from) / s.rate < 8; if short || from > 0 { while Double(x.count) / s.rate < (from > 0 ? 60 : 8) { x += s.left[from...] } }; return (Sound(rate: s.rate, left: x, right: x), from == 0)
    }
}

/// Plays them: any number of clicks, but one ringtone at a time.
@MainActor final class WebSpeaker {
    private var clicks: [AVAudioPlayer] = [], tone: AVAudioPlayer?; private let quiet = CommandLine.arguments.contains("--mute")
    func play(_ d: Data?, ring: Bool = false, on: Bool = false) {
        guard !quiet, let d, let p = try? AVAudioPlayer(data: d) else { return }; clicks.removeAll { !$0.isPlaying }
        p.volume = ring ? 0.8 : 0.6; if on { p.numberOfLoops = -1 }; if ring { tone?.stop(); tone = p } else { clicks.append(p) }; p.play()
    }
    func hush() { tone?.stop(); tone = nil }
}
