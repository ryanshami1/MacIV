import AVFoundation
import SwiftUI

/// Reads a long recording piece by piece, because some stations are one hour in a single file.
final class TrackReader: @unchecked Sendable {
    private struct Chunk { let start: Int, src: Int, value: Int32, index: Int32, left: Float, right: Float, plain: Bool; var size: Int { plain ? 1024 : 4096 } }
    let rate: Double, frames: Int; private let file: FileEntry; private var chunks: [Chunk] = []
    init?(_ e: FileEntry, name: String) {
        guard let i = SoundTrack.info(e), i.rate > 0 else { return nil }; file = e; rate = i.rate; let n = i.channels; let first = Blob(e.archive.read(e.offset, 0x400)), start = first.int(0x2C)
        guard start > 0, start < e.size, start < 32 << 20 else { return nil }; let h = Blob(e.archive.read(e.offset, start + min(1 << 20, e.size - start))), blocks = h.int(8), size = h.int(12), info = 0x30 + 16 * n; frames = h.int(info + 16)
        guard blocks > 0, blocks < 1 << 16, size > 0, size < 32 << 20, frames > 0 else { return nil }
        var full = 0; for q in 0..<n { full += h.int(start + h.int(start) + 16 * q + 4) }; let pcm = (h.int(start + 8) + 8 * full + 2047) / 2048 * 2048; guard full > 0, pcm > 0, pcm < size else { return nil }
        let names = [joaat(name + "_left"), joaat(name + "_right"), joaat(name + "_centre")]
        for k in 0..<blocks { let base = start + k * size; guard base + 64 < e.size else { break }; let b = Blob(e.archive.read(e.offset + base, min(pcm, e.size - base))), chans = b.int(0), seek = b.int(8)
            for c in 0..<n { let ch = info + h.int(0x30 + 16 * c), states = h.int(ch + 0x34), st = ch + 0x38, plain = h.u32(ch + 0x1C) == 1, id = h.u32(0x30 + 16 * c + 8); var l: Float = 0.707, r: Float = 0.707
                if id == names[0] || (n == 2 && !names.contains(id) && c == 0) { l = 1; r = 0 }; if id == names[1] || (n == 2 && !names.contains(id) && c == 1) { l = 0; r = 1 }; if n == 1 { l = 1; r = 1 }
                let from = b.int(chans + 16 * c), count = b.int(chans + 16 * c + 4); guard count >= 0, count < 1 << 16 else { continue }
                for j in 0..<count { let s = b.int(seek + 8 * (from + j)), i = s / 4096, src = base + pcm + (from + j) * 2048; guard s >= 0, plain || i < states, s < frames, src + 2048 <= e.size else { continue }; chunks.append(Chunk(start: s, src: src, value: plain ? 0 : Int32(h.i16(st + 3 * i)), index: plain ? 0 : Int32(min(88, h.u8(st + 3 * i + 2))), left: l, right: r, plain: plain)) } } }
        guard !chunks.isEmpty else { return nil }; chunks.sort { $0.start < $1.start }
    }
    /// Sound from one frame on, stopping at the end of the recording.
    func read(_ from: Int, _ count: Int) -> (left: [Float], right: [Float]) {
        let n = max(0, min(count, frames - from)); var L = [Float](repeating: 0, count: n), R = L; guard n > 0 else { return (L, R) }
        var a = 0, b = chunks.count; while a < b { let m = (a + b) / 2; if chunks[m].start + chunks[m].size <= from { a = m + 1 } else { b = m } }
        while a < chunks.count, chunks[a].start < from + n { let c = chunks[a]; a += 1; let d = file.archive.read(file.offset + c.src, 2048); var p = c.value, x = c.index, w = c.start - from
            if c.plain { let s = Blob(d); for q in 0..<min(1024, d.count / 2) { if w >= 0, w < n { let f = Float(s.i16(2 * q)) / 32768; L[w] += f * c.left; R[w] += f * c.right }; w += 1 }; continue }
            for byte in d { for code in [Int32(byte & 15), Int32(byte >> 4)] { let s = SoundTrack.step[Int(x)]; var q = s >> 3; if code & 1 != 0 { q += s >> 2 }; if code & 2 != 0 { q += s >> 1 }; if code & 4 != 0 { q += s }
                p = min(32767, max(-32768, code & 8 != 0 ? p - q : p + q)); x = min(88, max(0, x + SoundTrack.shift[Int(code & 7)])); if w >= 0, w < n { let f = Float(p) / 32768; L[w] += f * c.left; R[w] += f * c.right }; w += 1 } } }
        return (L, R)
    }
}

struct Station: Identifiable, @unchecked Sendable { let id: String, title: String, about: String, songs: [Track], talk: [Track]
    struct Track: Hashable, Sendable { let pack: String, file: String, name: String, title: String, artist: String, song: String, length: Double; var kind = Kind.show; var fixed: Bool { kind != .show } }
    /// Adverts and the news are heard to the end.
    enum Kind: Hashable, Sendable { case show, advert, news(Int) }
    /// What plays in the breaks: only on the stations for which the game itself lists adverts. The mixes, the ambient stations and public radio have none.
    var adverts: [Track] = [], news: [Track] = []
    /// The same station in another part of the game, with songs of its own. It is chosen on the station's page.
    var others: [Station] = [], part = ""
    var versions: [Station] { others.isEmpty ? [] : [self] + others }
    func holds(_ id: String?) -> Bool { id == self.id || others.contains { $0.id == id } }
    private static let known: [String: (String, String)] = ["radio_afro_beat": ("if99", "international funk"), "radio_babylon": ("tuff gong", "reggae"), "radio_beat_95": ("the beat 102.7", "new york hip hop"), "radio_bobby_konders": ("massive b", "dancehall"), "radio_classical_ambient": ("the journey", "ambient"), "radio_dance_mix": ("electro-choc", "electro"), "radio_dance_rock": ("radio broker", "new rock"), "radio_fusion_fm": ("fusion fm", "jazz fusion"), "radio_hardcore": ("l.c.h.c.", "hardcore"), "radio_jazz_nation": ("jnr", "jazz"), "radio_k109_the_studio": ("k109 the studio", "disco"), "radio_lazlow": ("integrity 2.0", "talk"), "radio_liberty_rock": ("liberty rock radio", "classic rock"), "radio_ny_classics": ("the classics", "old hip hop"), "radio_plr": ("public liberty radio", "talk"), "radio_ramjamfm": ("ram jam fm", "reggae and dub"), "radio_san_juan_sounds": ("san juan sounds", "latin"), "radio_the_vibe": ("the vibe 98.8", "soul"), "radio_vcfm": ("vice city fm", "the eighties"), "radio_vladivostok": ("vladivostok fm", "eastern europe"), "radio_wktt": ("wktt", "talk"), "radio_meditation": ("self-actualization fm", "relaxing")]
    /// The game's own logo for each station, by the name of its picture.
    private static let marks = ["afro_beat": "if99", "babylon": "tuffgong", "beat_95": "beat", "bobby_konders": "massiveb", "classical_ambient": "thejourney", "dance_mix": "electrochoc", "dance_rock": "radiobroker", "fusion_fm": "fusion", "hardcore": "lchc", "jazz_nation": "jnr", "k109_the_studio": "k109", "lazlow": "integrity", "liberty_rock": "lrr", "meditation": "selfactualizationfm", "ny_classics": "theclassics", "plr": "plr", "ramjamfm": "ramjamfm", "san_juan_sounds": "sanjuan", "the_vibe": "thevibe", "vcfm": "vicecityfm", "vladivostok": "vladivostok", "wktt": "wktt"]
    var logo: String { Self.marks[(id.split(separator: "/").last ?? "").replacingOccurrences(of: "radio_", with: "")] ?? "" }
    static func logos(_ lib: GameLibrary) -> [String: CGImage] {
        var out: [String: CGImage] = [:]
        for f in ["pc/textures/radio_hud_colored.wtd", "TLAD/pc/textures/radio_hud_colored_eflc.wtd"] { guard let d = try? Data(contentsOf: lib.root.appendingPathComponent(f)), let r = Resource(d) else { continue }
            for t in Models.textures(r).values { let n = ((t.name as NSString).lastPathComponent as NSString).deletingPathExtension.replacingOccurrences(of: "_col", with: ""); if out[n] == nil { out[n] = clear(t) } } }
        return out
    }
    /// The pictures have a black background. It is taken away from the edges inwards, up to the grey line around each logo, and so are the empty edges.
    private static func clear(_ t: TextureData) -> CGImage? {
        guard let p = t.pixels(level: 0) else { return nil }; var b = [UInt8](p.bytes); let w = p.width, h = p.height; guard w > 1, h > 1, b.count >= w * h * 4 else { return nil }; var x0 = w, x1 = -1, y0 = h, y1 = -1
        var out = [Bool](repeating: false, count: w * h), todo: [Int] = []
        func visit(_ x: Int, _ y: Int) { guard x >= 0, y >= 0, x < w, y < h else { return }; let k = y * w + x; if !out[k], max(b[k * 4], b[k * 4 + 1], b[k * 4 + 2]) < 14 { out[k] = true; todo.append(k) } }
        for x in 0..<w { visit(x, 0); visit(x, h - 1) }; for y in 0..<h { visit(0, y); visit(w - 1, y) }
        while let k = todo.popLast() { let x = k % w, y = k / w; visit(x - 1, y); visit(x + 1, y); visit(x, y - 1); visit(x, y + 1) }
        for y in 0..<h { for x in 0..<w { let k = y * w + x; if out[k] { for c in 0..<4 { b[k * 4 + c] = 0 } } else { b[k * 4 + 3] = 255; x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } } }
        guard x1 >= x0, let d = CGDataProvider(data: Data(b) as CFData), let i = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: d, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return i.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
    }
    /// Songs the game has no text for, from the published track lists. One that isn't sure is left out, and then shows its name from the file.
    private static let named: [String: (String, String)] = [
        "breakout": ("swing out sister", "breakout"), "buffalostance": ("neneh cherry", "buffalo stance"), "cuddlytoy": ("roachford", "cuddly toy"), "divineemotions": ("narada", "divine emotions"),
        "findthetime": ("five star", "find the time"), "heartandsoul": ("t'pau", "heart and soul"), "icantwait": ("nu shooz", "i can't wait"), "idontwantalover": ("texas", "i don't want a lover"),
        "kayleigh": ("marillion", "kayleigh"), "labouroflove": ("hue and cry", "labour of love"), "lovechanges": ("climie fisher", "love changes (everything)"), "maneater": ("hall & oates", "maneater"),
        "misfit": ("curiosity killed the cat", "misfit"), "peopleholdon": ("coldcut feat. lisa stansfield", "people hold on"), "politicsofdancing": ("re-flex", "the politics of dancing"), "somethingaboutyou": ("level 42", "something about you"),
        "staywithmetonight": ("jeffrey osborne", "stay with me tonight"), "thelook": ("roxette", "the look"), "voicescarry": ("'til tuesday", "voices carry"), "waitingforastar": ("boy meets girl", "waiting for a star to fall"),
        "whenlovebreaksdown": ("prefab sprout", "when love breaks down"), "wishingiwaslucky": ("wet wet wet", "wishing i was lucky"), "wishingwell": ("terence trent d'arby", "wishing well"), "pony": ("ginuwine", "pony"),
        "truthdontdie": ("femi kuti", "truth don die"), "takintheatrain": ("duke ellington", "take the \"a\" train"), "nightandday": ("charlie parker", "night and day"), "dayinthelife": ("murphy's law", "a day in the life"),
        "rasins": ("ryo kawasaki", "raisins"), "oofpleasure": ("ray lynch", "the oh of pleasure"), "ztwig": ("aphex twin", "z twig"), "libertycity": ("seryoga", "the invasion"),
        "radio_dance_rock/cocaine": ("cheeseburger", "cocaine"), "radio_dance_rock/teenager": ("teenager", "pony"),
        // These are named otherwise in the files. ZiT numbers the songs of a station in the order of the files, which tells them apart.
        "add_speed": ("seryoga", "dobav' skorost"), "bego_rancho_song": ("riffmaster", "begu (rancho song)"), "hot_summer": ("delice", "goryacheye leto"), "karaoke": ("aleksey bolshoy", "ya nenavizhu karaoke"),
        "radio_vladivostok/play": ("kievelektro", "gulyaj, slavyane!! (ft. alyona vinnitskaya)"), "radio_jazz_nation/more": ("miles davis", "move"), "cryinforlove": ("ramp", "daylight"), "eightmaidenvoyage": ("global communication", "5:23"),
        "cosmogonicmyth": ("larry heard", "cosmology myth"), "orb": ("the orb", "a huge ever growing pulsating brain that rules from the centre of the ultraworld"), "radio_dance_rock/onandon": ("the pistolas", "take it with a kiss"), "radio_liberty_rock/cocaine": ("steve marriott", "cocaine"),
    ]
    private static let selling: Set<String> = ["afro_beat", "babylon", "dance_rock", "fusion_fm", "hardcore", "jazz_nation", "k109_the_studio", "lazlow", "liberty_rock", "san_juan_sounds", "the_vibe", "vcfm", "vladivostok", "wktt"]
    /// The adverts and the bulletins of Weazel News, of which 49 and 50 are empty. A few adverts are in Russian or Spanish and belong to one station; a few more are in the folder, but the game never plays them.
    private static func breaks(_ lib: GameLibrary, _ banks: [UInt32: String]) -> (adverts: [Track], news: [Track]) {
        func read(_ p: String, _ make: (String, String, Double) -> Track?) -> [Track] { lib.table(p).compactMap { k, e in guard let i = SoundTrack.info(e), i.duration > 1 else { return nil }; return make(k, (k.hasPrefix("#") ? UInt32(k.dropFirst()).flatMap { banks[$0] } ?? k : k).lowercased(), i.duration) }.sorted { $0.name < $1.name } }
        let a = "pc/audio/sfx/radio_adverts.rpf", n = "pc/audio/sfx/radio_news.rpf"
        return (read(a) { k, w, l in guard w.hasPrefix("ad"), let i = Int(w.dropFirst(2).prefix(3)), ![52, 76, 85, 86].contains(i) else { return nil }; return Track(pack: a, file: k, name: w, title: "advert", artist: "", song: "advert", length: l, kind: .advert) },
                read(n) { k, w, l in guard w.hasPrefix("news_"), let i = Int(w.dropFirst(5)), (1...70).contains(i), i != 49, i != 50 else { return nil }; return Track(pack: n, file: k, name: w, title: "weazel news", artist: "", song: "weazel news", length: l, kind: .news(i)) })
    }
    /// The bulletins each mission's script releases once it is passed. Those from 51 on belong to no mission and can be heard at any time.
    private static let released: [String: [Int]] = ["roman1": [1], "roman2": [2], "roman4": [3], "vlad1": [4], "vlad2": [5], "roman6": [6], "roman7": [7], "vlad3": [8], "vlad4": [9], "faustin3": [10], "faustin5": [11], "faustin6": [12], "roman9": [13], "elizabeta2": [15], "brucie1": [16], "roman11": [17], "francis1": [18], "brucie3b": [19], "brucie5p": [20], "francis2b": [21], "dwayne1": [22], "playboy3": [23], "dwayne3": [24], "packie1": [25], "cia4": [26], "packie3": [27], "derrick1": [28], "gerry1": [29], "derrick3": [30], "ray5": [31], "francis5": [32, 33], "ray6": [34], "gerry3b": [35], "gerry5": [36], "bell2": [37], "jimmy1": [38], "jimmy2": [39], "jimmy3": [41], "gambetti1": [42], "finale1c": [43, 44], "finale2": [45, 46, 48]]
    static func stories(_ passed: [String]) -> Set<Int> { Set(passed.flatMap { released[$0.lowercased()] ?? [] }) }
    /// Everything the game's folders hold, as stations. Adverts, news and weather belong to all of them.
    static func all(_ lib: GameLibrary) -> [Station] {
        var out: [Station] = []; let banks = SoundNames.banks(lib.root), extra = breaks(lib, banks); var spotted: [String: String] = [:], singer: [String: (String, String)] = [:]
        // The game's text names artist and song for every track that a phone call can look up. Where two songs share a name, only the name is sure.
        for e in Episode.allCases { if let g = GameText(lib.root.appendingPathComponent(e.rawValue + "common/text/american.gxt")) { for t in g.tableNames { for v in g.lines(t).values.sorted() { guard let (who, song) = Live.song(v) else { continue }; let k = plain(song), full = "\(who), \(song)"; spotted[k] = spotted[k] == nil || spotted[k].map(plain) == plain(full) ? full : song; singer[full] = (who, song) } } } }
        for f in ["pc/audio/sfx", "TLAD/pc/audio/sfx", "TBoGT/pc/audio/sfx"] { for p in ((try? FileManager.default.contentsOfDirectory(atPath: lib.root.path + "/" + f)) ?? []).sorted() where p.lowercased().hasSuffix(".rpf") && p.lowercased().contains("radio") {
            let id = String(p.dropLast(4)).lowercased(); if ["radio_adverts", "radio_news", "radio_weather", "radio_extratracks", "radio_independence"].contains(id) { continue }; var songs: [Track] = [], talk: [Track] = []
            for (k, e) in lib.table(f + "/" + p) { guard let i = SoundTrack.info(e), i.duration > 1 else { continue }; let n = k.hasPrefix("#") ? UInt32(k.dropFirst()).flatMap { banks[$0] } ?? k : k
                let w = n.lowercased(), short = w.split(separator: "_").first.map(String.init) ?? w, chat = ["id", "solo", "intro", "to", "general", "time", "dj", "outro", "mono", "night", "morning", "evening"].contains(short) || (i.duration < 60 && spotted[plain(w)] == nil)
                let sure = (named[id + "/" + w] ?? named[w]).map { $0.0 + ", " + $0.1 }, found = named[id + "/" + w].map { $0.0 + ", " + $0.1 } ?? spotted[plain(w)].flatMap { singer[$0] == nil ? nil : $0 } ?? sure ?? spotted.first { $0.key.count > 5 && w.count > 5 && ($0.key.hasPrefix(plain(w)) || plain(w).hasPrefix($0.key)) }?.value ?? spotted[plain(w)]
                let own = n.hasPrefix("#") || i.duration > 1200 ? "" : Shelf.plain(n), title = found ?? (n.hasPrefix("#") ? "" : Shelf.plain(n)), split = found.flatMap { singer[$0] } ?? (named[id + "/" + w] ?? named[w])
                let t = Track(pack: f + "/" + p, file: k, name: n, title: title, artist: split?.0 ?? "", song: split?.1 ?? found ?? own, length: i.duration); if chat { talk.append(t) } else { songs.append(t) } }
            if songs.isEmpty { songs = talk; talk = [] }; guard !songs.isEmpty else { continue }
            let k = known[id] ?? (id.replacingOccurrences(of: "ep1_", with: "").replacingOccurrences(of: "ep2_", with: "").replacingOccurrences(of: "radio_", with: "").replacingOccurrences(of: "_", with: " "), f.hasPrefix("TLAD") ? "the lost and damned" : f.hasPrefix("TBoGT") ? "gay tony" : ""); out.append(Station(id: f + "/" + id, title: k.0, about: k.1, songs: songs.sorted { $0.name < $1.name }, talk: talk.sorted { $0.name < $1.name })); let own = id.replacingOccurrences(of: "radio_", with: "")
            if f == "pc/audio/sfx", selling.contains(own) { out[out.count - 1].adverts = extra.adverts.filter { (own == "vladivostok" || !$0.name.contains("russian")) && (own == "san_juan_sounds" || !$0.name.contains("spanish")) }; out[out.count - 1].news = extra.news } } }
        // Gay Tony's Vladivostok FM is one long mix, which lies among the episode's other sounds.
        let club = "TBoGT/pc/audio/sfx/EP2_SFX.rpf"; if let k = out.firstIndex(where: { $0.id == "pc/audio/sfx/radio_vladivostok" }), let (f, e) = lib.table(club).first(where: { ($0.key.hasPrefix("#") ? UInt32($0.key.dropFirst()).flatMap { banks[$0] } ?? "" : $0.key).lowercased() == "eurobeat_mix" }), let i = SoundTrack.info(e) {
            out[k].part = "gta iv"; out[k].others = [Station(id: "TBoGT/pc/audio/sfx/radio_vladivostok", title: out[k].title, about: "club music", songs: [Track(pack: club, file: f, name: "EUROBEAT_MIX", title: "eurobeat mix", artist: "", song: "eurobeat mix", length: i.duration)], talk: [], part: "gay tony")] }
        return out.sorted { $0.title < $1.title }
    }
    static func plain(_ s: String) -> String { String(s.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isASCII && ($0.isLetter || $0.isNumber) }) }
}

/// Plays a station: songs in a mixed order, with a word from the station in between.
@MainActor final class Radio: ObservableObject {
    @Published private(set) var stations: [Station] = []; @Published private(set) var on: Station?; @Published private(set) var now: Station.Track?; @Published private(set) var time = 0.0; @Published private(set) var paused = false; @Published private(set) var stuck = false
    @Published var volume: Float = 0.8 { didSet { voice.volume = volume } }
    private let voice = Voice(); private var turn = 0, lib: GameLibrary?, timer: Timer?
    private let work = DispatchQueue(label: "radio", qos: .userInitiated)
    /// What is queued: the track, where in it, and when it is heard, counted in frames played.
    private struct Part { let track: Station.Track, from: Double, at: Double, length: Double }; private var parts: [Part] = [], queued = 0.0, reader: TrackReader?, track: Station.Track?, spot = 0, order: [Station.Track] = [], filling = false, base = 0.0, past: [Station.Track] = []
    /// The big page for the station that is on.
    @Published var open = false
    @Published private(set) var logos: [String: CGImage] = [:]
    private(set) var peak: Float = 0

    func read(_ l: GameLibrary) { guard lib !== l else { return }; stop(); lib = l; stations = []; Task { let s = await Task.detached(priority: .userInitiated) { Station.all(l) }.value; if lib === l { stations = s
            // For tests: opens a station by itself, without a sound.
            let a = CommandLine.arguments; if a.contains("--mute") { volume = 0 }; if let i = a.firstIndex(of: "--station"), i + 1 < a.count, let x = s.first(where: { $0.title == a[i + 1] }) { tune(x); open = true } }; let p = await Task.detached(priority: .utility) { Station.logos(l) }.value; if lib === l { logos = p } } }
    /// Turns a station on in the version that was heard last.
    func pick(_ s: Station) { let k = UserDefaults.standard.string(forKey: "version " + s.id); tune(s.others.first { $0.id == k } ?? s) }
    /// Another version of the station that is on.
    func turn(to id: String) { guard let s = stations.first(where: { $0.holds(id) }), let v = s.versions.first(where: { $0.id == id }), v.id != on?.id else { return }; if !CommandLine.arguments.contains("--unsaved") { UserDefaults.standard.set(id, forKey: "version " + s.id) }; tune(v) }
    var versions: [Station] { stations.first { $0.holds(on?.id) }?.versions ?? [] }
    func tune(_ s: Station) {
        stop(); on = s; order = plan(s); start(); let t = turn; next(joining: true); fill(t); voice.set(true)
        if !s.news.isEmpty, let ask { Task { if let p = await Task.detached(priority: .utility, operation: ask).value, p != passed { passed = p; if t == turn, on != nil { order = plan(s) } } } }
        timer = .scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
    }
    /// The missions passed in the newest save, which decide what the news can already tell. Kept, so that the radio also knows them away from the Mac.
    var passed: [String] = (UserDefaults.standard.stringArray(forKey: "newsPassed") ?? []) { didSet { if passed != oldValue { UserDefaults.standard.set(passed, forKey: "newsPassed") } } }
    /// Asks for them again whenever a station with news is tuned in.
    var ask: (@Sendable () -> [String]?)?
    private var told: Set<Int> = [], sold: [Station.Track] = [], breaks = 0
    private func plan(_ s: Station) -> [Station.Track] { Self.order(s) { self.pause(for: s) } }
    /// A break: one or two adverts, and every other time the news.
    private func pause(for s: Station) -> [Station.Track] {
        var out: [Station.Track] = []; breaks += 1; for _ in 0..<(breaks % 2 == 0 ? 1 : 2) { if sold.isEmpty || !s.adverts.contains(sold[sold.count - 1]) { sold = s.adverts.shuffled() }; if let a = sold.popLast() { out.append(a) } }
        if breaks % 2 == 0, let n = Self.bulletin(s.news, passed, told), case .news(let i) = n.kind { told.insert(i); out.append(n) }; return out
    }
    /// The newest story that has not been told yet; then the ones that belong to no mission; then all of them again.
    static func bulletin(_ news: [Station.Track], _ passed: [String], _ told: Set<Int>) -> Station.Track? {
        func number(_ t: Station.Track) -> Int { if case .news(let i) = t.kind { return i }; return 0 }; let s = Station.stories(passed), open = news.filter { s.contains(number($0)) || number($0) > 50 }, new = open.filter { !told.contains(number($0)) }
        return new.filter { number($0) <= 50 }.max { number($0) < number($1) } ?? new.randomElement() ?? open.randomElement()
    }
    /// Song, a word from the host, song, then a break. Talk stations have a break after every show.
    static func order(_ s: Station, _ pause: () -> [Station.Track]) -> [Station.Track] { var talk = s.talk.shuffled(), out: [Station.Track] = []; let every = s.songs.count < 7 ? 1 : 2; for (i, t) in s.songs.shuffled().enumerated() { out.append(t); if !talk.isEmpty, every == 1 || i % 2 == 0 { out.append(talk.removeLast()) }; if !s.adverts.isEmpty, i % every == every - 1 { out += pause() } }; return out }
    /// While an advert or the news is on, there is no way past it.
    var held: Bool { now?.fixed == true }
    private func remember(_ t: Station.Track) { if !t.fixed { past.append(t); if past.count > 30 { past.removeFirst() } } }
    private func start() {
        voice.tune(48000); voice.volume = volume; stuck = !voice.start()
    }
    /// The next recording; joining a station lands somewhere in the middle, as with a real radio.
    private func next(joining: Bool = false) { guard let s = on else { return }; reader = nil; for _ in 0..<4 { if order.isEmpty { order = plan(s) }; guard !order.isEmpty else { return }; let t = order.removeFirst(); if let e = lib?.table(t.pack)[t.file], let r = TrackReader(e, name: t.name) { reader = r; track = t; spot = joining || t.length > 1200 ? Int(Double(r.frames) * .random(in: 0...0.7)) : 0; return } } }
    private func fill(_ t: Int) {
        guard t == turn, !filling, queued - played < 6 else { return }; if let r = reader, spot >= r.frames { next() }; guard let r = reader, let track else { return }; filling = true; let from = spot, n = Int(r.rate * 2); spot += n
        work.async { let x = r.read(from, n + 1); let frames = min(n, x.left.count), out = Int(Double(frames) * 48000 / r.rate); let step = r.rate / 48000; var top: Float = 0
            let both = [x.left, x.right].map { y -> [Float] in var d = [Float](repeating: 0, count: out); for i in 0..<out { let k = Double(i) * step, j = Int(k), f = Float(k - Double(j)); d[i] = max(-1, min(1, j + 1 < y.count ? y[j] + (y[j + 1] - y[j]) * f : y[min(j, y.count - 1)])); top = max(top, abs(d[i])) }; return d }
            let peak = top
            DispatchQueue.main.async { MainActor.assumeIsolated { self.filling = false; guard t == self.turn else { return }; if out > 0 { self.peak = peak; self.voice.add(both[0], both[1]); self.parts.append(Part(track: track, from: Double(from) / r.rate, at: self.queued, length: Double(out) / 48000)); self.queued += Double(out) / 48000 }; self.fill(t) } } }
    }
    private var played: Double { max(base, Double(voice.taken) / 48000) }
    private func tick() { guard on != nil, !paused else { return }; let p = played; base = p; while parts.count > 1, parts[0].at + parts[0].length < p { parts.removeFirst() }; if let q = parts.first { if let n = now, n != q.track { remember(n) }; now = q.track; time = q.from + max(0, min(q.length, p - q.at)) }; fill(turn) }
    /// Somewhere else in what is on now.
    func seek(_ t: Double) { if !held, let n = now { jump(n, t) } }
    /// Back to the start, or to the one before when it has only just begun.
    func back() { guard !held, let n = now else { return }; if time > 4 || past.isEmpty { jump(n, 0) } else { let p = past.removeLast(); order.insert(n, at: 0); jump(p, 0) } }
    /// Straight to one of the next.
    /// A break on the way there is still heard first.
    func go(_ t: Station.Track) {
        guard !held else { return }; var due = [track].compactMap { $0 }.filter { $0.fixed && $0 != now }; if let k = order.firstIndex(of: t) { due += order[..<k].filter(\.fixed); order.removeFirst(k + 1) }
        if due.isEmpty { if let n = now { remember(n) }; jump(t, 0) } else { track = nil; order.insert(contentsOf: due + [t], at: 0); skip() }
    }
    private func jump(_ t: Station.Track, _ at: Double) {
        guard on != nil else { return }; if track != t { if let e = lib?.table(t.pack)[t.file], let r = TrackReader(e, name: t.name) { if let q = track, q != now { order.insert(q, at: 0) }; reader = r; track = t } else { return } }
        guard let r = reader else { return }; turn += 1; voice.set(false); voice.clear(); parts = []; queued = 0; base = 0; filling = false; spot = max(0, min(r.frames - 1, Int(at * r.rate))); now = t; time = at; fill(turn); if !paused { voice.set(true) }
    }
    /// What a clip without a song is called on screen.
    static func called(_ t: Station.Track, _ s: Station) -> String { t.fixed || s.songs.contains(t) ? (t.song.isEmpty ? s.title : t.song) : t.name.lowercased().hasPrefix("id") ? "station jingle" : "the host" }
    /// What follows: songs, the host and jingles. Breaks come by surprise.
    var upcoming: [Station.Track] { guard let s = on else { return [] }; let l = (track.map { $0 == now ? [] : [$0] } ?? []) + order; return Array(l.filter { !$0.fixed }.prefix(6)) }
    /// Drops what is queued and goes on with the next recording.
    func skip() { guard on != nil, !held else { return }; if let n = now { remember(n) }; if let q = track, q != now { order.insert(q, at: 0) }; turn += 1; voice.set(false); voice.clear(); parts = []; queued = 0; base = 0; filling = false; next(); if let r = reader, r.frames > 0 { now = track; time = Double(spot) / r.rate }; fill(turn); if !paused { voice.set(true) } }
    func pause(_ p: Bool) { guard on != nil, p != paused else { return }; paused = p; if p { voice.stop() } else { start(); voice.set(true) } }
    func stop() { turn += 1; timer?.invalidate(); timer = nil; voice.stop(); voice.clear(); on = nil; now = nil; reader = nil; track = nil; parts = []; order = []; past = []; queued = 0; base = 0; time = 0; paused = false; filling = false }
}

struct RadioView: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var radio: Radio
    private static let colors = [Metro.cobalt, Metro.magenta, Metro.emerald, Metro.orange, Metro.violet, Metro.teal, Metro.cyan, Metro.steel]
    var body: some View {
        if radio.stations.isEmpty { Loading(text: "finding the stations").frame(maxWidth: .infinity, maxHeight: .infinity) }
        else if radio.open, let s = radio.on { NowPlaying(radio: radio, station: s, color: Self.colors[(radio.stations.firstIndex { $0.holds(s.id) } ?? 0) % Self.colors.count]) }
        else { ScrollView { LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], spacing: 8) { ForEach(Array(radio.stations.enumerated()), id: \.element.id) { i, s in Button { if radio.on == nil || !s.holds(radio.on?.id) { radio.pick(s) }; radio.open = true } label: {
            VStack(alignment: .leading, spacing: 2) { HStack(alignment: .top) { Image(systemName: radio.on != nil && s.holds(radio.on?.id) ? "waveform" : "radio").font(.system(size: 24, weight: .light)); Spacer(); if let l = radio.logos[s.logo] { Image(decorative: l, scale: 1).resizable().scaledToFit().frame(width: 100, height: 50) } }; Spacer(); Text(s.title).font(.light(21)).lineLimit(2); Text(s.about).font(.plain(12)).opacity(0.85).lineLimit(1) }
                .foregroundStyle(.white).padding(12).frame(maxWidth: .infinity, minHeight: 120, maxHeight: 120, alignment: .leading).background(Self.colors[i % Self.colors.count]).overlay(Rectangle().strokeBorder(.white, lineWidth: radio.on != nil && s.holds(radio.on?.id) ? 3 : 0)) }.buttonStyle(Press()).accessibilityLabel(s.title + ", " + s.about) } }.padding(.horizontal, 28).padding(.bottom, 24) } }
    }
}
/// The station that is on, as one page: a big square cover, the song, where it is, and what comes next.
private struct NowPlaying: View {
    @ObservedObject var radio: Radio; let station: Station, color: Color
    private var song: Station.Track? { radio.now.flatMap { station.songs.contains($0) ? $0 : nil } }
    private var name: String { radio.stuck ? "no sound output" : radio.now == nil ? "tuning in" : Radio.called(radio.now!, station) }
    private var who: String { radio.now == nil || radio.stuck ? station.title : radio.held ? "on " + station.title : song == nil ? "a word from the station" : song!.artist.isEmpty ? station.title : song!.artist }
    var body: some View {
        GeometryReader { g in let wide = g.size.width > g.size.height * 1.15, side = Self.side(g.size, wide)
            if wide { HStack(alignment: .top, spacing: 28) { cover(side); ScrollView { rest }.scrollIndicators(.never) }.padding(.horizontal, 28) }
            else { ScrollView { VStack(alignment: .leading, spacing: 18) { cover(side); rest }.padding(.horizontal, 20).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never) } }
    }
    private static func side(_ s: CGSize, _ wide: Bool) -> CGFloat { let a: CGFloat = wide ? s.height - 30 : s.width - 40, b: CGFloat = wide ? s.width * 0.42 : s.height * 0.48; return max(80, min(a, b)) }
    private func cover(_ side: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) { color
            if let l = radio.logos[station.logo] { Image(decorative: l, scale: 1).resizable().interpolation(.high).scaledToFit().padding(side * 0.1).frame(width: side, height: side) } else { Image(systemName: "radio").font(.system(size: side * 0.3, weight: .ultraLight)).frame(width: side, height: side) }
            VStack(alignment: .leading, spacing: 0) { Text(station.title).font(.light(22)).lineLimit(1); Text(station.about).font(.plain(13)).opacity(0.85).lineLimit(1) }.padding(14) }.frame(width: side, height: side).accessibilityElement(children: .combine)
    }
    private var rest: some View {
        VStack(alignment: .leading, spacing: 16) {
            let v = radio.versions; if !v.isEmpty { Pivot(items: v.map { ($0.id, $0.part) }, pick: Binding { station.id } set: { radio.turn(to: $0) }, size: 20) }
            VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 38, weight: .thin)).lineLimit(3).fixedSize(horizontal: false, vertical: true); Text(who).font(.plain(18)).foregroundStyle(Metro.dim).lineLimit(2) }
            VStack(spacing: 2) { let long = radio.now?.length ?? 0; Scrub(value: min(radio.time, long), total: max(1, long)) { radio.seek($0) }.disabled(radio.held).opacity(radio.held ? 0.4 : 1); HStack { Text(radio.time.clock); Spacer(); Text(long.clock) }.font(.plain(12)).monospacedDigit().foregroundStyle(Metro.dim) }
            HStack(spacing: 18) { Round(icon: "backward.end.fill", size: 48, help: "back") { radio.back() }.disabled(radio.held).opacity(radio.held ? 0.3 : 1); Round(icon: radio.paused ? "play.fill" : "pause.fill", size: 68, on: true, help: radio.paused ? "go on" : "pause") { radio.pause(!radio.paused) }; Round(icon: "forward.end.fill", size: 48, help: "next") { radio.skip() }.disabled(radio.held).opacity(radio.held ? 0.3 : 1); Spacer(minLength: 0); Round(icon: "stop.fill", size: 40, help: "radio off") { radio.open = false; radio.stop() }; Round(icon: "square.grid.2x2", size: 40, help: "all stations") { radio.open = false } }
            HStack(spacing: 10) { Image(systemName: "speaker.wave.2").font(.system(size: 13)); Scrub(value: Double(radio.volume), total: 1) { radio.volume = Float($0) }.accessibilityLabel("volume") }
            let l = radio.upcoming; if !l.isEmpty { VStack(alignment: .leading, spacing: 0) { Text("next").font(.light(20)).padding(.bottom, 4); ForEach(l, id: \.self) { t in Row(title: Radio.called(t, station), detail: (t.artist.isEmpty ? "" : t.artist + "  ") + t.length.clock, on: false) { radio.go(t) } } }.disabled(radio.held).opacity(radio.held ? 0.4 : 1) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
/// What is on, along the bottom of every page.
struct RadioBar: View { @EnvironmentObject var model: AppModel; @ObservedObject var radio: Radio
    private func name(_ s: Station) -> String { radio.stuck ? "no sound output" : radio.now.map { Radio.called($0, s) } ?? "tuning in" }
    private func who(_ s: Station) -> String { guard let n = radio.now, !radio.stuck, !n.artist.isEmpty else { return s.title }; return n.artist + ", " + s.title }
    var body: some View { if let s = radio.on, !(model.page == .radio && radio.open) { HStack(spacing: 12) {
        Round(icon: radio.paused ? "play.fill" : "pause.fill", size: 30, help: radio.paused ? "go on" : "pause") { radio.pause(!radio.paused) }; Round(icon: "forward.fill", size: 30, help: "next on this station") { radio.skip() }.disabled(radio.held).opacity(radio.held ? 0.3 : 1)
        Button { radio.open = true; model.page = .radio } label: { VStack(alignment: .leading, spacing: 1) { Text(name(s)).font(.plain(14)).lineLimit(1); Text(who(s)).font(.plain(11)).lineLimit(1).opacity(0.8) }.contentShape(Rectangle()) }.buttonStyle(Press()).accessibilityHint("opens what is playing").layoutPriority(1); Spacer(minLength: 8)
        if let n = radio.now { Text(radio.time.clock + " / " + n.length.clock).font(.plain(11)).monospacedDigit().lineLimit(1).fixedSize().opacity(0.8) }
        #if os(macOS)
        Image(systemName: "speaker.wave.2").font(.system(size: 12)); Scrub(value: Double(radio.volume), total: 1) { radio.volume = Float($0) }.frame(width: 90).accessibilityLabel("volume")
        #endif
        Round(icon: "stop.fill", size: 30, help: "radio off") { radio.stop() }
    }.foregroundStyle(.white).padding(.horizontal, Split<EmptyView, EmptyView>.edge - 6).frame(height: 52).background(Metro.panel) } }
}
