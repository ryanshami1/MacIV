import simd
import SwiftUI

/// What is in Niko's phone: people and what they write, ringtones, themes and pictures. All of it is read from the player's own game.
struct PhoneBook: @unchecked Sendable {
    struct Person: Identifiable { let id: Int, name: String, texts: [String], numbers: [Int] }
    struct Ring: Identifiable { let id: Int, title: String }
    struct Theme: Identifiable { let id: String, title: String, back: CGImage, logo: CGImage? }
    struct Photo: Identifiable { let id: String, image: CGImage }
    var people: [Person] = [], rings: [Ring] = [], themes: [Theme] = [], photos: [Photo] = [], keys: [CGImage] = [], art: [String: CGImage] = [:], body: Body?, words: [UInt32: String] = [:], font: CTFont?; let sounds: WebSounds
    /// The phone the game holds up when Niko takes it out, seen from the front, and where on that picture its face is. The upper part of the face is the screen, the rest the keys.
    struct Body { let image: CGImage, face: CGRect; static let screen = 0.65 }
    /// The keys in the order they lie in, three in a row.
    static let keyNames = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "star", "0", "hash"]
    /// What the phone is heard doing.
    static let press = "PHONE_PRESS_KEY", hangUp = "FRONTEND_GAME_PHONE_DIAL_HANG_UP", engaged = "PHONE_ENGAGED_TONES", message = "MOBILE_PHONE_SMS_RECIEVE", shutter = "PHONE_TAKE_PICTURE"
    /// ZiT! only sends the names of songs, which would bury everyone else's texts, so its messages are left out.
    static func advert(_ name: String) -> Bool { name.lowercased().hasPrefix("zit") }
    /// The names the phonebook has room for, as the script spells them, in its order.
    var names: [String] { ["GH", "C22", "C21", "TH", "F9", "BU", "GF", "C19", "DI", "F8", "C7b", "C5", "C12", "FT", "G20", "C18", "C25", "RJ", "G11", "GE", "LY", "F4", "MA", "C7", "G3", "MD", "F15", "C24", "C10", "C16", "F1", "C13", "C2", "DM", "WH", "GL", "GG", "AA"].filter { words[joaat("CONT_" + $0)] != nil } }

    init(_ lib: GameLibrary) {
        sounds = WebSounds(lib)
        func words(_ e: Episode) -> [UInt32: String] { GameText(lib.root.appendingPathComponent(e.rawValue + "common/text/american.gxt"))?.lines("MAIN") ?? [:] }; let m = words(.iv); self.words = m
        font = WebFont.make(lib).flatMap { CGDataProvider(data: $0 as CFData) }.flatMap { CGFont($0) }.map { CTFontCreateWithGraphicsFont($0, 100, nil, nil) }
        for c in 0..<100 { guard let n = m[joaat("TM_NAME_\(c)")] else { continue }; var t: [String] = [], k: [Int] = []; for i in 0..<500 { if let s = m[joaat("TM_\(c)_\(i)")], case let s = Self.clean(s), !s.isEmpty, s != "PLACEHOLDER", !t.contains(s) { t.append(s); k.append(i) } }
            if !t.isEmpty, !Self.advert(n) { people.append(Person(id: c, name: n.lowercased(), texts: t, numbers: k)) } }
        for i in 0..<60 { if let t = m[joaat("CP_RINGTONE_\(i)")], sounds.has(WebSounds.ring(i)), !rings.contains(where: { $0.title == t }) { rings.append(Ring(id: i, title: t)) } }
        func pictures(_ f: FileEntry) -> [String: CGImage] { guard let r = Resource(f.load()) else { return [:] }; var o: [String: CGImage] = [:]; for t in Models.textures(r).values { o[((t.name as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()] = t.image() }; return o }
        if let f = lib.table("pc/data/cdimages/scripttxds.img")["phone3d_hq.wtd"] { let q = pictures(f); self.art = q; keys = Self.keyNames.compactMap { q["keypad" + $0] } }
        body = Self.picture(lib)
        for (e, p) in [(Episode.iv, "pc/data/cdimages/scripttxds.img"), (.tlad, "TLAD/pc/data/cdimages/scripttxds.img"), (.tbogt, "TBoGT/pc/data/cdimages/e2_scripttxds.img")] {
            let t = lib.table(p), w = e == .iv ? m : words(e); for i in 0..<40 { guard let n = w[joaat("CP_ANIMTM_\(i)")], let f = t["phone3d_hq_private\(i).wtd"], case let q = pictures(f), let b = q["background"] else { continue }; themes.append(Theme(id: e.rawValue + "\(i)", title: n.lowercased(), back: b, logo: q["logo"])) }
            for n in t.keys.filter({ $0.hasPrefix("phone_photo_") }).sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) { let q = pictures(t[n]!); for k in q.keys.sorted() { photos.append(Photo(id: p + n + k, image: q[k]!)) } }
        }
    }
    private static func picture(_ lib: GameLibrary) -> Body? {
        let t = lib.table("pc/data/maps/props/lev_des/minigame.img"); guard let f = t["cj_mobile_hand_1.wdr"], let r = Resource(f.load()) else { return nil }
        let meshes = Models.meshes(r, 0); guard let glass = meshes.first(where: { $0.material.shader == "gta_emissive" }) else { return nil }; let g = Assets(lib).prop("phone", f) { t["cj_ld_phone_final.wtd"] }
        // Seen from far away through a long lens, so that it is as good as flat.
        let high = 1200, wide = Int((Float(high) * g.size.x / g.size.z).rounded()), far = g.size.z * 20; let c = ViewCamera(eye: g.center - SIMD3(0, far, 0), rotation: simd_quatf(angle: 0, axis: [0, 0, 1]), fov: 2 * atan(g.size.z * 0.505 / (far - g.size.y / 2)) * 180 / .pi), aspect = Float(wide) / Float(high)
        var u = FrameU(); u.viewProj = c.viewProj(aspect: aspect, near: far * 0.5, far: far * 2); u.eye = .init(c.eye, 1); u.ambientTop = .init(1.6, 1.65, 1.75, 0); u.ambientBottom = .init(1.1, 1.1, 1.15, 0); u.keyDir = .init(simd_normalize([0.6, 0.8, -0.7]), 0)
        // The app reads the phone in the background, but only the main thread may draw.
        func onMain<T>(_ f: @MainActor () -> T) -> T { Thread.isMainThread ? MainActor.assumeIsolated(f) : DispatchQueue.main.sync { MainActor.assumeIsolated(f) } }
        guard let i = onMain({ Snapshot.image(width: wide, height: high, clear: (0, 0, 0)) { Renderer.shared.draw($0, frame: u, lights: [], items: [SceneItem(model: g, world: matrix_identity_float4x4, pose: nil)], batches: []) } }) else { return nil }
        func at(_ x: Float, _ y: Float, _ z: Float) -> CGPoint { let p = u.viewProj * SIMD4(SIMD3(x, y, z) - c.eye, 1); return CGPoint(x: Double(p.x / p.w + 1) / 2, y: Double(1 - p.y / p.w) / 2) }
        let x = glass.vertices.map(\.px), z = glass.vertices.map(\.pz), y = glass.vertices[0].py, a = at(x.min()!, y, z.max()!), b = at(x.max()!, y, z.min()!); return Body(image: i, face: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y))
    }
    /// Without the game's marks for colours and new lines.
    static func clean(_ s: String) -> String { s.replacingOccurrences(of: "~n~", with: "\n").replacingOccurrences(of: "~[^~\\s]{1,12}~", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// What a save says about Niko's phone. The game's main script keeps all of it among its numbers.
struct PhoneSave: Equatable, Sendable {
    /// A text: who sent it, the numbers of its up to three pieces, the picture with it, and whether it has been read.
    struct Message: Equatable, Sendable { let from: Int, pieces: [Int], photo: Int, read: Bool }
    var messages: [Message] = [], contacts: [String] = [], ring = 7, type = 4, theme = 0, small = true, tones = true, asleep = false, rings: [Int] = Array(0...10), themes: [Int] = [0], days: [[Int]] = Array(repeating: [0, 0, 0, 0], count: 7)
    init(everything b: PhoneBook) {
        for p in b.people { for n in p.numbers { messages.append(Message(from: p.id, pieces: [n], photo: -1, read: true)) } }; messages.reverse()
        contacts = b.names; rings = b.rings.map(\.id); themes = Array(b.themes.indices)
    }
    /// Nil if this isn't a save of the complete edition.
    init?(_ d: Data) {
        let d = Data(d), b = Blob(d); guard d.count == 1977934, let i = d.range(of: Data("PD_CADDY\0".utf8))?.lowerBound, case let base = i - 4 * 2274, base > 0, base + 4 * 22300 < d.count else { return nil }
        func g(_ n: Int) -> Int { Int(Int32(bitPattern: b.u32(base + 4 * n))) }; func bits(_ v: Int, _ a: Int, _ n: Int) -> Int { v >> a & (1 << n - 1) }
        guard g(465) == 7, g(569) == 40, g(15946) == 57, (0...2).contains(g(101)) else { return nil }
        for k in 0..<40 { let p = 571 + 6 * k, a = g(p), c = g(p + 1); if a == -1 { continue }; messages.append(Message(from: bits(c, 14, 10), pieces: [bits(a, 0, 14), bits(a, 14, 14), bits(c, 0, 14)].filter { $0 != 16383 }, photo: g(p + 2), read: bits(c, 24, 4) != 0)) }
        messages.reverse()
        contacts = (0..<57).map { 15947 + 111 * $0 }.filter { g($0 + 33) != 0 && g($0 + 34) != -1 }.sorted { g($0 + 34) < g($1 + 34) }.map { b.cstr(base + 4 * ($0 + 35), max: 16) }
        ring = g(118); type = g(119); theme = max(0, g(190)); small = g(216) != 0; tones = g(222) != 0; asleep = g(226) != 0
        let more = g(194), looks = g(195); rings += (11...35).filter { more >> ($0 - 11) & 1 != 0 }; if more >> 25 & 1 != 0 { rings.append(36) }; themes = (0...12).filter { $0 == 0 || looks >> $0 & 1 != 0 }
        days = (0..<7).map { n in [466, 467].flatMap { [bits(g($0 + 2 * n), 0, 16), bits(g($0 + 2 * n), 16, 16)] } }
    }
}

/// The phone at work: which page it shows and what its keys do. The pages, their words and their order are those of the game's own script for it.
struct Handy {
    enum Page: Equatable { case home, menu, book, texts, text(Int), days, day(Int), pictures, picture(Int), options, types, rings, themes, note(String), call(String), dial }
    enum Key: Equatable { case up, down, select, back, digit(String), erase }
    /// What is heard after a key.
    enum Sound: Equatable { case none, key(Int), ring(Int), hush, engaged, hangUp, shutter }
    struct Row: Equatable { var title: String, detail: String? = nil, unread = false, go: Page? = nil }
    struct Place: Equatable { var page: Page, pick = 0, top = 0 }
    let book: PhoneBook; var save: PhoneSave; private(set) var stack = [Place(page: .home)]; private(set) var number = ""; private(set) var lines = 0; var today = Calendar.current.component(.weekday, from: Date()) - 1
    init(_ b: PhoneBook, _ s: PhoneSave) { book = b; save = s; let all = s.messages; save.messages = all.filter { !PhoneBook.advert(word("TM_NAME_\($0.from)")) } }
    var here: Place { stack.last! }
    func word(_ n: String) -> String { book.words[joaat(n)].map(PhoneBook.clean) ?? "" }
    /// Lists whose rows have a second line show half as many.
    var double: Bool { switch here.page { case .texts, .day, .options: true; default: false } }
    var room: Int { double ? (save.small ? 3 : 2) : save.small ? 6 : 4 }
    var rows: [Row] {
        switch here.page {
        case .menu: return [("PBOOK", Page.book), ("MESSAGES", .texts), ("ORGAN", .days), ("CAMERA", .pictures), ("NETWORK", .note(word("NT_HACKED"))), ("OPTIONS", .options)].map { Row(title: word("CP_OPT_" + $0.0), go: $0.1) }
        case .book: return save.contacts.map { c in let n = word("CONT_" + c); return Row(title: n, go: .call(n)) }
        case .texts: return save.messages.enumerated().map { i, m in Row(title: word("TM_NAME_\(m.from)"), detail: body(m).replacingOccurrences(of: "\n", with: " "), unread: !m.read, go: .text(i)) }
        case .days: return (0..<7).map { (today + $0) % 7 }.map { Row(title: word("DOW_DAY_\($0)"), go: .day($0)) }
        case .day(let d): return (0..<4).map { Row(title: word("CP_ORGAN_\($0)"), detail: word("CP_APMNT_\(save.days[d][$0])")) }
        case .pictures: return book.photos.indices.map { Row(title: "\(word("CP_OPT_CAMERA")) \($0 + 1)", go: .picture($0)) }
        case .options: let on = word("CP_NAV_YES"), off = word("CP_NAV_NO")
            return [Row(title: word("CP_OPT_RINGTYPE"), detail: word("CP_RINGTYPE_\(save.type)"), go: .types), Row(title: word("CP_OPT_RINGTONE"), detail: word("CP_RINGTONE_\(save.ring)"), go: .rings), Row(title: word("CP_OPT_THEME"), detail: book.themes[safe: save.theme]?.title.capitalized ?? "", go: .themes), Row(title: word("CP_TEXT_SIZE"), detail: word(save.small ? "CP_TEXT_SMALL" : "CP_TEXT_LARGE")), Row(title: word("CP_KEYPAD_TONE"), detail: save.tones ? on : off), Row(title: word("CP_SLEEP_ON1"), detail: word(save.asleep ? "CP_SLEEP_OFF" : "CP_SLEEP_ON2"))]
        case .types: return Self.types.map { Row(title: word("CP_RINGTYPE_\($0)")) }
        case .rings: return save.rings.map { Row(title: word("CP_RINGTONE_\($0)")) }
        case .themes: return save.themes.map { Row(title: book.themes[safe: $0]?.title.capitalized ?? "") }
        default: return [] }
    }
    private static let types = [4, 0, 3, 1, 2]
    func body(_ m: PhoneSave.Message) -> String { m.pieces.map { word("TM_\(m.from)_\($0)") }.filter { !$0.isEmpty }.joined(separator: " ") }
    /// A page with nothing but words on it.
    var page: String? { switch here.page { case .text(let i): save.messages[safe: i].map(body); case .note(let s): s; case .call(let n): n; case .dial: number; case .texts where save.messages.isEmpty: word("NO_TXT_MESSAGES"); default: nil } }
    var photo: CGImage? { switch here.page { case .picture(let i): book.photos[safe: i]?.image; case .text(let i): save.messages[safe: i].flatMap { m in m.photo < 0 ? nil : book.photos.first { $0.id.hasSuffix("phone_photo_\(m.photo / 5).wtdphoto_\(m.photo % 5)") }?.image }; default: nil } }
    /// The words over the two telephone keys.
    var left: String {
        switch here.page { case .home: word("CP_NAV_MENU"); case .book, .dial: word("CP_NAV_CALL"); case .texts: rows.isEmpty ? "" : word("CP_NAV_READ"); case .day, .text, .note, .call, .picture: ""; case .options: word(here.pick < 3 ? "CP_NAV_SELECT" : "CP_CHANGE")
        case .types: Self.types[safe: here.pick] == save.type ? "" : word("CP_NAV_SELECT"); case .themes: save.themes[safe: here.pick] == save.theme ? "" : word("CP_NAV_SELECT"); default: rows.isEmpty ? "" : word("CP_NAV_SELECT") }
    }
    var right: String { here.page == .home ? "" : word("CP_NAV_BACK") }

    private mutating func open(_ p: Page, _ at: Int = 0) { stack.append(Place(page: p)); if at > 0 { pick(at) } }
    /// Moves the bar to a row and the list along with it.
    mutating func pick(_ i: Int) { let n = rows.count; guard n > 0 else { return }; var h = here; h.pick = min(max(0, i), n - 1); h.top = max(0, min(max(min(h.top, h.pick), h.pick - room + 1), max(0, n - room))); stack[stack.count - 1] = h }
    /// The screen says how many lines the words on it came to.
    mutating func fits(_ n: Int) { lines = n }
    static func page(_ small: Bool) -> Int { small ? 6 : 5 }
    mutating func press(_ k: Key) -> Sound {
        let n = rows.count; func tone(_ i: Int) -> Sound { save.tones ? .key(i) : .none }
        switch k {
        case .up, .down:
            let d = k == .up ? -1 : 1; if here.page == .home { if d < 0 { open(.menu); return tone(1) }; return .none }
            if case .picture(let i) = here.page { let c = book.photos.count; stack[stack.count - 1].page = .picture((i + d + c) % c); return .shutter }
            if n > 0 { pick((here.pick + d + n) % n); return tone(d < 0 ? 1 : 7) }
            if page != nil { stack[stack.count - 1].top = max(0, min(here.top + d, lines - Self.page(save.small))) }; return tone(d < 0 ? 1 : 7)
        case .back:
            if here.page == .home { return .none }; let was = here.page; stack.removeLast(); if was == .dial { number = "" }
            if case .call = was { return .hangUp }; return was == .rings ? .hush : tone(11)
        case .erase: guard here.page == .dial else { return tone(9) }; number.removeLast(); if number.isEmpty { stack.removeLast() }; return tone(9)
        case .digit(let c): guard here.page == .home || here.page == .dial else { return .none }; if here.page == .home { number = ""; open(.dial) }; if number.count < 12 { number += c }; return .key(PhoneBook.keyNames.firstIndex(of: c == "#" ? "hash" : c) ?? 4)
        case .select:
            switch here.page {
            case .home: open(.menu)
            case .dial: let t = number; stack.removeLast(); number = ""; open(.call(t)); return .engaged
            case .types: save.type = Self.types[here.pick]
            case .rings: save.ring = save.rings[here.pick]; return .ring(save.ring)
            case .themes: save.theme = save.themes[here.pick]
            case .options where here.pick == 3: save.small.toggle(); pick(here.pick)
            case .options where here.pick == 4: save.tones.toggle()
            case .options where here.pick == 5: save.asleep.toggle()
            default:
                guard let p = rows[safe: here.pick]?.go else { return .none }; if case .text(let i) = p, let m = save.messages[safe: i] { save.messages[i] = .init(from: m.from, pieces: m.pieces, photo: m.photo, read: true) }
                let at = p == .types ? Self.types.firstIndex(of: save.type) : p == .rings ? save.rings.firstIndex(of: save.ring) : p == .themes ? save.themes.firstIndex(of: save.theme) : 0; open(p, at ?? 0); if case .call = p { return .engaged }; if case .picture = p { return .shutter } }
            return tone(4) }
    }
}
extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

/// The phone as the game draws it. Places are parts of the screen, which is the upper 65% of the phone's face, or of the keys below it, and come from the game's script.
struct PhoneFace: View {
    let phone: Handy, day: Int, clock: (Int, Int), tick: Int; var down: Handy.Key?
    static let shape = 1.8252, screen = 0.65
    private static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 255) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255).opacity(a / 255) }
    /// The game's letters are 1/16 of the picture wide at size 1, and 33 of 488 lines high.
    private struct Letters { let font: CTFont?, w: CGFloat
        func em(_ size: Double) -> CGFloat { size * w / 16 }
        func wide(_ s: String, _ size: Double) -> CGFloat { guard let font else { return 0 }; return CTLineGetTypographicBounds(line(s, font, em(size)), nil, nil, nil) }
        func line(_ s: String, _ f: CTFont, _ e: CGFloat) -> CTLine { CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateCopyWithAttributes(f, e, nil, nil), NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])) }
        func wrap(_ s: String, _ room: Double, _ size: Double) -> [String] {
            var out: [String] = []; for p in s.components(separatedBy: "\n") { var l = ""; for t in p.split(separator: " ") { let n = l.isEmpty ? String(t) : l + " " + t; if !l.isEmpty, wide(n, size) > room * w { out.append(l); l = String(t) } else { l = n } }; out.append(l) }; return out
        }
    }
    private struct Pen { var c: GraphicsContext, h: CGFloat, a: Letters; var w: CGFloat { a.w }
        /// Parts of the screen, from their middle.
        func box(_ x: Double, _ y: Double, _ a: Double, _ b: Double) -> CGRect { CGRect(x: (x - a / 2) * w, y: (y - b / 2) * PhoneFace.screen * h, width: a * w, height: b * PhoneFace.screen * h) }
        func fill(_ x: Double, _ y: Double, _ a: Double, _ b: Double, _ k: Color) { c.fill(Path(box(x, y, a, b)), with: .color(k)) }
        func draw(_ i: CGImage?, _ r: CGRect, _ tint: Color? = nil) { guard let i else { return }; let m = Image(decorative: i, scale: 1).interpolation(.high); guard let tint else { c.draw(m, in: r); return }; c.drawLayer { g in g.draw(m, in: r); g.blendMode = .sourceAtop; g.fill(Path(r), with: .color(tint)) } }
        /// Writes a line whose letters' boxes start at `y`. `side` is 0 for left, 1 for right, 0.5 for the middle.
        func text(_ s: String, _ x: Double, _ y: Double, _ size: Double, _ k: Color, side: Double = 0) {
            guard let font = a.font, !s.isEmpty else { return }; let e = a.em(size), l = a.line(s, font, e), tall = size * PhoneFace.screen * 33 / 488 * h / (e * 1.0493), far = CTLineGetTypographicBounds(l, nil, nil, nil)
            c.withCGContext { g in g.saveGState(); g.translateBy(x: x * w - far * side, y: y * PhoneFace.screen * h + CTFontGetAscent(font) / 100 * e * tall); g.scaleBy(x: 1, y: -tall); g.textMatrix = .identity; g.setFillColor(NSColor(k).cgColor); CTLineDraw(l, g); g.restoreGState() }
        }
    }
    /// How many lines words on a page of their own come to.
    static func lines(_ p: Handy) -> Int { guard let s = p.page else { return 0 }; return Letters(font: p.book.font, w: 1000).wrap(s, 0.84, p.save.small ? 1.55 : 1.9).count }

    var body: some View {
        Canvas { c, z in let p = Pen(c: c, h: z.height, a: Letters(font: phone.book.font, w: z.width)); c.fill(Path(CGRect(origin: .zero, size: z)), with: .color(.black)); var q = p; q.c.clip(to: Path(p.box(0.5, 0.5, 1, 1))); screen(q); keys(p) }
    }
    private func screen(_ p: Pen) {
        let s = phone.save, dark = Self.rgb(0, 0, 0, 140), black = Self.rgb(0, 0, 0, 230), white = Self.rgb(255, 255, 255, 230), look = phone.book.themes[safe: s.theme], big = s.small ? 1.55 : 1.9
        p.draw(look?.back, p.box(0.5, 0.5, 1, 1))
        if phone.here.page == .home {
            if s.asleep { p.text(phone.word("CP_SLEEPMODE"), 0.5, 0.3, 1.9, black, side: 0.5) } else { p.draw(look?.logo, p.box(0.5, 0.5, 0.85, 0.41)) }
            if s.messages.contains(where: { !$0.read }) { p.draw(phone.book.art["alertmsg"], p.box(0.15, 0.8, 0.2, 0.1)) }; if s.days[day].contains(where: { $0 > 1 }) { p.draw(phone.book.art["alertbell"], p.box(0.35, 0.8, 0.1, 0.1)) }
        } else if let i = phone.photo, phone.page == nil { p.fill(0.5, 0.49, 0.9, 0.72, dark); p.draw(i, p.box(0.5, 0.49, 0.85, 0.67)) }
        else if let t = phone.page {
            p.fill(0.5, 0.49, 0.9, 0.72, dark); let l = p.a.wrap(t, 0.84, big), n = Handy.page(s.small), step = 0.67 / Double(n), top = min(phone.here.top, max(0, l.count - n)); var y = 0.14
            if let i = phone.photo { p.draw(i, p.box(0.5, 0.34, 0.5, 0.4)); y = 0.56 }
            for (i, t) in l.dropFirst(top).prefix(Int((0.85 - y) / step + 0.01)).enumerated() { p.text(t, 0.08, y + Double(i) * step, big, white) }; if l.count > n { bar(p, l.count - n + 1, top) }
        } else { list(p, black, white, dark) }
        p.fill(0.5, 0.06, 1, 0.12, dark); if !s.asleep { for i in 0..<4 { let k = Double(i); p.fill(0.08 + 0.04 * k, 0.09 - 0.01 * k, 0.025, 0.02 + 0.02 * k, .white) } }
        p.text(phone.word("DOW_SHORT_DAY_\(day)"), 0.625, 0.01, 1.55, white, side: 1); p.text(String(format: "%02d:%02d", clock.0, clock.1), 0.79, 0.01, 1.55, white, side: 0.5)
        p.fill(0.5, 0.94, 1, 0.12, Self.rgb(0, 0, 0, 205)); p.text(phone.left, 0.05, 0.885, 1.75, Self.rgb(0, 200, 0, 230)); p.text(phone.right, 0.95, 0.885, 1.75, Self.rgb(200, 0, 0, 230), side: 1)
    }
    /// Height of a row, the middle of the first one, and how far above the middle its letters start.
    static func rows(_ p: Handy) -> (high: Double, first: Double, up: Double, second: Double) { p.save.small ? (p.double ? (0.24, 0.25, -0.09, 0.01) : (0.12, 0.19, -0.045, 0)) : p.double ? (0.36, 0.31, -0.145, 0.035) : (0.18, 0.22, -0.055, 0) }
    private func list(_ p: Pen, _ black: Color, _ white: Color, _ dark: Color) {
        let all = phone.rows, m = Self.rows(phone), at = phone.here, room = phone.double && all.contains { $0.unread } ? 0.15 : 0
        for (i, r) in all.enumerated().dropFirst(at.top).prefix(phone.room) { let y = m.first + m.high * Double(i - at.top), on = i == at.pick, k = on ? white : black
            if on { p.fill(0.495, y, 0.93, m.high, dark) }; if r.unread { p.draw(phone.book.art["alertmsg"], p.box(0.12, y, 0.14, 0.07)) }
            row(p, r.title, y + m.up, k, on, room); if let d = r.detail { row(p, d, y + m.second, k, on, room) } }
        if all.count > phone.room { bar(p, all.count, at.pick) }
    }
    /// A row too long for the screen is written smaller; if that isn't enough it is cut off, and under the bar it runs to its end and back.
    private func row(_ p: Pen, _ s: String, _ y: Double, _ k: Color, _ on: Bool, _ x: Double) {
        let big = phone.save.small ? 1.55 : 1.9, less = phone.save.small ? 1.4 : 1.8, room = (0.9 - x) * p.w; if p.a.wide(s, big) <= room { p.text(s, 0.05 + x, y, big, k); return }; if p.a.wide(s, less) <= room { p.text(s, 0.05 + x, y, less, k); return }
        let c = Array(s.prefix(90)); var n = min(c.count, 6); while n < c.count, p.a.wide(String(c[0...n]), big) < room { n += 1 }; let far = max(1, c.count - n), t = tick % (2 * far + 8), at = on ? (t < 4 ? 0 : t < far + 4 ? t - 4 : t < far + 8 ? far : 2 * far + 8 - t) : 0
        p.text(String(c[min(at, c.count - 1)..<min(c.count, at + n)]), 0.05 + x, y, big, k)
    }
    private func bar(_ p: Pen, _ n: Int, _ at: Int) { let k = Color.black, u = 0.72 / Double(n); p.fill(0.97, 0.49, 0.007, 0.72, k); p.fill(0.985, 0.13, 0.03, 0.007, k); p.fill(0.985, 0.85, 0.03, 0.007, k); p.fill(0.985, 0.13 + u * (Double(at) + 0.5), 0.03, u, k) }

    /// Where the keys are, as parts of the whole face. The two telephone keys do what the words above them say.
    static let keys: [(key: Handy.Key, art: String, box: CGRect)] = {
        func box(_ x: Double, _ y: Double, _ a: Double, _ b: Double) -> CGRect { CGRect(x: x - a / 2, y: screen + (y - b / 2) * 0.35, width: a, height: b * 0.35) }
        return PhoneBook.keyNames.enumerated().map { i, n in (n == "star" ? .erase : .digit(n == "hash" ? "#" : n), "keypad" + n, box(0.25 + 0.25 * Double(i % 3), 0.25 + 0.2 * Double(i / 3), 0.245, 0.185)) } + [(.select, "keypadphoneleft", box(0.105, 0.2, 0.1, 0.3)), (.back, "keypadphoneright", box(0.895, 0.2, 0.1, 0.3))]
    }()
    private func keys(_ p: Pen) {
        for k in Self.keys { let r = CGRect(x: k.box.minX * p.w, y: k.box.minY * p.h, width: k.box.width * p.w, height: k.box.height * p.h), on = down == k.key
            p.draw(phone.book.art[k.art], r, k.key == .select ? Self.rgb(0, on ? 255 : 200, 0) : k.key == .back ? Self.rgb(on ? 255 : 200, 0, 0) : on ? Self.rgb(0, 200, 0) : Self.rgb(200, 200, 200)) }
    }
}

struct PhoneView: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var desk: SaveDesk; @State private var slot = ""; @State private var unread = false; @State private var phone: Handy?; @State private var down: Handy.Key?; @State private var speaker = WebSpeaker(); @State private var wheel: CGFloat = 0; @FocusState private var typing: Bool
    /// The game's own view of it: a little from the side.
    static let turn = 24.0
    var body: some View {
        if let b = model.phone, desk.games != nil { VStack(spacing: 6) {
            HStack(spacing: 18) { Pivot(items: slots.map { ($0.url.path, "slot \(SaveShelf.number($0.file) ?? 0)") } + [("", "everything in the game")], pick: $slot); Spacer(minLength: 0) }
            if let p = phone { handset(b, p).frame(maxWidth: .infinity, maxHeight: .infinity) } else { Color.clear }
            Text(unread ? "The phone in this save can't be read, so this is one with everything in it." : slot.isEmpty ? "Every text, person, ringtone and theme the game has." : "The phone as it is in this save. What you change on it here isn't saved.").font(.plain(12)).foregroundStyle(Metro.dim)
        }.foregroundStyle(.white).padding(.horizontal, 28).padding(.bottom, 14).onAppear { if phone == nil { slot = slots.first?.url.path ?? ""; load(b) }; typing = true }.onDisappear { speaker.hush() }.onChange(of: slot) { load(b) } }
        else { Loading(text: "switching on the phone").onAppear { model.readPhone(); desk.read(model.lib) } }
    }
    /// The episodes have no phone of Niko's in their saves.
    private var slots: [SaveShelf.Slot] { (desk.games ?? []).filter { $0.save?.game == 0 } }
    private func load(_ b: PhoneBook) { speaker.hush(); let s = slot.isEmpty ? nil : (try? Data(contentsOf: URL(fileURLWithPath: slot))).flatMap { PhoneSave($0) }; unread = !slot.isEmpty && s == nil; phone = Handy(b, s ?? PhoneSave(everything: b)) }
    private func handset(_ b: PhoneBook, _ p: Handy) -> some View {
        GeometryReader { g in if let i = b.body { let shape = CGFloat(i.image.width) / CGFloat(i.image.height), h = min(g.size.height * 0.97, g.size.width / shape), w = h * shape, f = CGRect(x: i.face.minX * w, y: i.face.minY * h, width: i.face.width * w, height: i.face.height * h)
            ZStack(alignment: .topLeading) {
                Image(decorative: i.image, scale: 1).resizable().interpolation(.high).frame(width: w, height: h).brightness(0.12).overlay(Image(decorative: i.image, scale: 1).resizable().interpolation(.high).blendMode(.plusLighter)).clipShape(RoundedRectangle(cornerRadius: w * 0.02)).overlay(RoundedRectangle(cornerRadius: w * 0.02).strokeBorder(.white.opacity(0.16), lineWidth: 1.5))
                TimelineView(.periodic(from: .now, by: 0.2)) { t in let c = Calendar.current.dateComponents([.weekday, .hour, .minute], from: t.date); PhoneFace(phone: p, day: (c.weekday ?? 1) - 1, clock: (c.hour ?? 0, c.minute ?? 0), tick: Int(t.date.timeIntervalSinceReferenceDate * 5) % 100_000, down: down) }
                    .frame(width: f.width, height: f.height).contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { v in if down == nil { down = key(at: v.startLocation, f.size) } }.onEnded { v in let k = key(at: v.location, f.size); down = nil; if let k { press(k, b) } else { tap(v.location, f.size, b) } }).offset(x: f.minX, y: f.minY)
            }.frame(width: w, height: h).rotation3DEffect(.degrees(-Self.turn), axis: (x: 0, y: 1, z: 0), perspective: 0.35).position(x: g.size.width / 2, y: g.size.height / 2)
        } }
        .focusable().focusEffectDisabled().focused($typing).onKeyPress(phases: [.down, .repeat]) { k in
            switch k.key { case .upArrow: press(.up, b); case .downArrow: press(.down, b); case .return, .rightArrow: press(.select, b); case .escape, .leftArrow: press(.back, b); case .delete: press(p.here.page == .dial ? .erase : .back, b)
            default: guard k.modifiers.isEmpty || k.modifiers == .shift || k.modifiers == .numericPad, let c = k.characters.first, "0123456789#".contains(c) else { return .ignored }; press(.digit(String(c)), b) }; return .handled }
        .background(Wheel { d in wheel += d; while abs(wheel) >= 12 { press(wheel > 0 ? .up : .down, b); wheel -= wheel > 0 ? 12 : -12 } })
        .accessibilityElement().accessibilityLabel("Niko's phone").accessibilityValue(spoken(p)).accessibilityAdjustableAction { press($0 == .increment ? .down : .up, b) }.accessibilityAction { press(.select, b) }.accessibilityAction(.escape) { press(.back, b) }
    }
    private func spoken(_ p: Handy) -> String { var t = p.page ?? ""; if t.isEmpty, let r = p.rows[safe: p.here.pick] { t = r.title + " " + (r.detail ?? "") }; return [t, p.left, p.right].filter { !$0.isEmpty }.joined(separator: ", ") }
    private func key(at q: CGPoint, _ z: CGSize) -> Handy.Key? { PhoneFace.keys.reversed().first { $0.box.insetBy(dx: -0.01, dy: 0).contains(CGPoint(x: q.x / z.width, y: q.y / z.height)) }?.key }
    /// A click on a row picks it, on the picked one opens it. The words at the bottom work like the keys under them.
    private func tap(_ q: CGPoint, _ z: CGSize, _ b: PhoneBook) {
        typing = true; guard let p = phone else { return }; let x = q.x / z.width, y = q.y / z.height / PhoneFace.screen; guard y < 1 else { return }; if y > 0.88 { press(x < 0.5 ? .select : .back, b); return }; if p.here.page == .home { press(.select, b); return }
        let m = PhoneFace.rows(p), i = p.here.top + Int(((y - m.first) / m.high + 0.5).rounded(.down)); if y > m.first - m.high / 2, i < min(p.rows.count, p.here.top + p.room) { if i != p.here.pick { phone?.pick(i) }; press(.select, b) }
    }
    private func press(_ k: Handy.Key, _ b: PhoneBook) {
        guard var p = phone else { return }; let s = b.sounds, was = p.here.page, o = p.press(k); if p.here.page != was { p.fits(PhoneFace.lines(p)) }; phone = p; typing = true
        func ring(_ n: String) { model.radio.pause(true); let at = p.here.page; Task { let d = await Task.detached(priority: .userInitiated) { s.wav(n) }.value; if phone?.here.page == at { speaker.play(d, ring: true, on: s.goesOn(n)) } } }
        switch o { case .none: break; case .key(let i): speaker.play(s.wav(PhoneBook.press, key: i)); case .ring(let i): ring(WebSounds.ring(i)); case .hush: speaker.hush(); case .engaged: ring(PhoneBook.engaged); case .hangUp: speaker.hush(); speaker.play(s.wav(PhoneBook.hangUp)); case .shutter: speaker.play(s.wav(PhoneBook.shutter)) }
    }
}
/// Passes on the mouse wheel over the phone.
private struct Wheel: NSViewRepresentable {
    let turn: (CGFloat) -> Void
    final class Pad: NSView { var turn: ((CGFloat) -> Void)?; private var eye: Any?
        override func viewDidMoveToWindow() { if let e = eye { NSEvent.removeMonitor(e); eye = nil }; guard window != nil else { return }
            eye = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in guard let self, e.window === self.window, self.bounds.contains(self.convert(e.locationInWindow, from: nil)) else { return e }; self.turn?(e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / 2 : e.scrollingDeltaY * 12); return nil } }
    }
    func makeNSView(context: Context) -> Pad { let p = Pad(); p.turn = turn; return p }
    func updateNSView(_ v: Pad, context: Context) { v.turn = turn }
}
extension AppModel { func readPhone() { guard phone == nil, let l = lib else { return }; Task { let p = await Task.detached(priority: .userInitiated) { PhoneBook(l) }.value; if lib === l { phone = p } } } }
