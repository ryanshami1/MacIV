import Foundation

/// www.websitebuilder.com: a website in the game's internet that makes websites for the game's internet. It isn't one of the game's own; MacIV writes its pages, and what is built on it goes on the same shelf as the websites from the maker.
@MainActor final class WebBuilder {
    nonisolated static let address = "www.websitebuilder.com"
    /// What the addresses of the websites that are built on it end in. The game has websites like that too, such as bigdog.blogsnobs.org.
    nonisolated static let under = ".websitebuilder.com"
    nonisolated static func owns(_ a: String) -> Bool { let l = a.lowercased(); return l == address || l.hasPrefix(address + "/") }
    enum Step: Int { case front, name, look, words, done }
    struct Look { let name: String, about: String, back: UInt32, ink: UInt32, links: UInt32, bar: UInt32, barInk: UInt32 }
    static let looks: [Look] = [
        .init(name: "Synergy", about: "For businesses that don't do anything", back: 0xFFFFFF, ink: 0x333333, links: 0x0066CC, bar: 0x0066A4, barInk: 0xFFFFFF),
        .init(name: "Divorced Dad", about: "She got the house. You got a website", back: 0x1A1A1A, ink: 0xDDDDDD, links: 0xFF4422, bar: 0x8E0000, barInk: 0xFFFFFF),
        .init(name: "They're Listening", about: "For people who have done their own research", back: 0x000000, ink: 0x44DD44, links: 0xFFFF33, bar: 0x114411, barInk: 0x88FF88),
        .init(name: "Cute Overload", about: "Clinically proven to cause headaches", back: 0xFFD6EC, ink: 0x992266, links: 0x7722CC, bar: 0xFF66B3, barInk: 0xFFFFFF),
        .init(name: "Freedom", about: "It's red, white and blue. Any questions?", back: 0xF5F0E0, ink: 0x1B2A5C, links: 0xB01020, bar: 0xB01020, barInk: 0xFFFFFF),
        .init(name: "Nineties", about: "Nobody updated it. Nobody will", back: 0x008080, ink: 0xFFFF00, links: 0x00FFFF, bar: 0x000080, barInk: 0x00FF00)]
    private static let friends = [("www.eyefind.info", "Eyefind"), ("www.krapea.com", "Krapea"), ("www.burgershot.net", "Burger Shot"), ("www.craplist.net", "Crap List"), ("www.weazelnews.com", "Weazel News"), ("www.myroomonline.net", "MyRoom")]
    enum Piece: Equatable { case headline(String), text(String), friend(Int), counter, line }

    /// What stands in the fields before anything is typed; the first key takes it away.
    private static let starters = ["Welcome to my website", "I have opinions and now you have to read them."]
    private(set) var step = Step.front; private(set) var name = "", look = 0, title = "", pieces: [Piece] = [], made = "", trouble = ""
    let lib: GameLibrary, shelf: SiteShelf
    init(_ l: GameLibrary, _ s: SiteShelf) { lib = l; shelf = s }
    private func fresh() { name = ""; look = 0; title = ""; pieces = [.headline(Self.starters[0]), .text(Self.starters[1])]; trouble = "" }

    var site: String { name + Self.under }
    var wrong: String? {
        if name.isEmpty { return "Type a name. Any name. We don't check." }; if site == Self.address { return "Nice try." }
        if let w = MySite.wrong(site, lib) { return w + "." }; return shelf.list().contains { $0.address == site } ? "You already built that one. Visionaries never look back." : nil
    }
    func made(of n: String) -> MySite {
        let l = Self.looks[look]; var p = MySite.Page(name: "index", title: title.isEmpty ? site : title, back: l.back, ink: l.ink, links: l.links)
        func b(_ k: MySite.Kind, _ t: String, _ f: (inout MySite.Block) -> Void = { _ in }) { var x = MySite.Block(k, t); f(&x); p.blocks.append(x) }
        b(.heading, title.isEmpty ? site : title) { $0.align = 2; $0.size = 30; $0.ink = l.barInk; $0.back = l.bar }
        for q in pieces { switch q {
            case .headline(let t): if !t.isEmpty { b(.heading, t) }; case .text(let t): if !t.isEmpty { b(.text, t) }
            case .friend(let i): b(.link, "My favorite website: " + Self.friends[i].1) { $0.link = Self.friends[i].0; $0.align = 0 }
            case .counter: b(.text, "You are visitor number 0000003") { $0.align = 2; $0.ink = l.barInk; $0.back = l.bar }; case .line: b(.line, "") } }
        b(.gap, ""); b(.link, "Built in minutes at WebsiteBuilder.com") { $0.link = Self.address; $0.size = 12 }; return MySite(address: n, pages: [p])
    }

    /// What a click on one of its links does. The answer is an address to go to.
    func click(_ n: Int) -> String? {
        trouble = ""
        switch n {
        case 2000: step = .front; case 2001: fresh(); step = .name; case 2002: if wrong == nil { step = .look }; case 2003: step = .words; case 2004: step = .name
        case 2010..<2010 + Self.looks.count: look = n - 2010
        case 2020: pieces.append(.headline("")); case 2021: pieces.append(.text("")); case 2022: pieces.append(.friend(0)); case 2023: pieces.append(.counter); case 2024: pieces.append(.line)
        case 2100..<2200: if pieces.indices.contains(n - 2100) { pieces.remove(at: n - 2100) }
        case 2200..<2300: if pieces.indices.contains(n - 2200), case .friend(let i) = pieces[n - 2200] { pieces[n - 2200] = .friend((i + 1) % Self.friends.count) }
        case 2030: guard wrong == nil else { step = .name; return nil }; do { let s = try made(of: site).checked(); try shelf.save(s); made = s.address; step = .done } catch { trouble = error.localizedDescription }
        case 2031: return made
        default: break }
        if pieces.count > 20 { pieces.removeLast(); trouble = "Twenty is the limit. Nobody scrolls that far." }; return nil
    }
    /// What was typed into one of its fields.
    func put(_ field: String, _ t: String) {
        if field == "name" { name = String(t.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }.prefix(21)) } else if field == "title" { title = String(t.prefix(60)) }
        else if let i = Int(field), pieces.indices.contains(i) { if case .headline = pieces[i] { pieces[i] = .headline(String(t.prefix(80))) } else if case .text = pieces[i] { pieces[i] = .text(String(t.prefix(1000))) } }
    }
    /// The places that follow the typing.
    var live: [String: String] { ["verdict": verdict, "shown": Self.safe(title.isEmpty ? site : title)] }
    private var verdict: String { wrong.map { "<span class=\"bad\">\(Self.safe($0))</span>" } ?? "<span class=\"good\">\(site) is free! Somebody call the bank.</span>" }

    // MARK: the pages

    nonisolated static let css = """
    #page .big { font-size: 26px; color: #fff } #page .mid { font-size: 18px; color: #1c5d00 } #page .sm { font-size: 12px; color: #666 } #page .wh { font-size: 14px; color: #fff } #page .bad { color: #c00000 } #page .good { color: #2a8a00 } #page .go { font-size: 18px; color: #fff; text-decoration: none } #page .field { display: block; background: #fff; border: 1px solid #888; padding: 5px; font-size: 14px; color: #000; white-space: pre-wrap; overflow-wrap: anywhere; min-height: 16px } #page .in { font-size: 14px; color: #333 }
    """
    private static func safe(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: "\"", with: "&quot;") }
    private static func hex(_ c: UInt32) -> String { String(format: "#%06x", c) }
    private func field(_ n: String, _ v: String, long: Bool = false, most: Int) -> String { "<span class=\"field\" data-field=\"\(n)\" data-most=\"\(most)\"\(long ? " data-long=\"1\"" : "")\(Self.starters.contains(v) ? " data-new=\"1\"" : "")>\(Self.safe(v))</span>" }
    private func press(_ n: Int, _ t: String, _ c: String = "#e8590c", _ w: Int = 220) -> String { "<table width=\"\(w)\" cellpadding=\"9\" cellspacing=\"0\"><tr><td align=\"center\" bgcolor=\"\(c)\"><a class=\"go\" data-href=\"\(n)\">\(t)</a></td></tr></table>" }
    private func trail() -> String {
        let l = ["1. Pick a name", "2. Pick a look", "3. Say something"]; return "<table width=\"544\" cellpadding=\"6\" cellspacing=\"2\"><tr>" + l.enumerated().map { "<td align=\"center\" bgcolor=\"\($0 + 1 == step.rawValue ? "#2f8f00" : "#c9dfb8")\"><span class=\"\($0 + 1 == step.rawValue ? "wh" : "in")\">\($1)</span></td>" }.joined() + "</tr></table><br>"
    }
    func html() -> String {
        let top = "<table width=\"640\" cellpadding=\"0\" cellspacing=\"0\"><tr><td width=\"48\" bgcolor=\"#2f8f00\"></td><td height=\"84\" bgcolor=\"#2f8f00\"><a data-href=\"2000\" style=\"text-decoration:none\"><span class=\"big\">Website<span style=\"color:#ffd400\">Builder</span>.com</span></a><br><span class=\"wh\">Everybody deserves a website. Even you.</span></td><td width=\"48\" bgcolor=\"#2f8f00\"></td></tr><tr><td colspan=\"3\" height=\"6\" bgcolor=\"#ffd400\"></td></tr></table>"
        let foot = "<table width=\"640\" cellpadding=\"10\" cellspacing=\"0\"><tr><td align=\"center\" bgcolor=\"#dfe8d6\"><span class=\"sm\">WebsiteBuilder.com is not liable for lost friends, lost jobs or lost dignity.<br>Everything you type belongs to us. So does the typing.</span></td></tr></table>"
        let warn = trouble.isEmpty ? "" : "<span class=\"bad\">\(Self.safe(trouble))</span><br><br>"; return top + "<table width=\"640\" cellpadding=\"0\" cellspacing=\"0\"><tr><td width=\"48\"></td><td valign=\"top\"><br>" + warn + middle() + "<br></td><td width=\"48\"></td></tr></table>" + foot
    }
    private func middle() -> String {
        switch step {
        case .front:
            let l = shelf.list(); let mine = l.isEmpty ? "<span class=\"in\">Nothing yet. The silence is deafening.</span>" : l.prefix(12).map { "<a class=\"in\" data-href=\"\(Self.safe($0.address))\" style=\"color:#0a58ca\">\(Self.safe($0.address))</a><br>" }.joined()
            func said(_ t: String, _ w: String) -> String { "<tr><td bgcolor=\"#eef5e8\"><span class=\"in\">\"\(t)\"</span><br><span class=\"sm\">\(w)</span></td></tr>" }
            return "<table width=\"544\" cellpadding=\"0\" cellspacing=\"0\"><tr><td width=\"320\" valign=\"top\"><span class=\"mid\">Got something to say? No? Perfect.</span><br><br><span class=\"in\">Last year Americans wasted nine billion hours talking to each other in person. Stop that. With WebsiteBuilder.com you can shout into the void in three easy steps, with no talent, no training and no spell check.</span><br><br>\(press(2001, "BUILD MY WEBSITE", "#e8590c", 260))<br><span class=\"mid\">Your websites</span><br><br>\(mine)</td><td width=\"24\"></td><td width=\"200\" valign=\"top\"><table width=\"200\" cellpadding=\"8\" cellspacing=\"4\">"
                + said("My wife left me, but my hit counter went up by one.", "Gary, Alderney") + said("I built a site about my cat. The cat is suing.", "Denise, Broker") + said("I don't have a product, a plan or an office. Three investors called.", "Todd, Algonquin") + "</table></td></tr></table>"
        case .name:
            return trail() + "<span class=\"mid\">What's it called?</span><br><br><table width=\"544\" cellpadding=\"4\" cellspacing=\"0\"><tr><td width=\"300\">\(field("name", name, most: 21))</td><td class=\"in\">.websitebuilder.com</td></tr></table><br><span class=\"in\" data-obj=\"verdict\">\(verdict)</span><br><br><span class=\"sm\">Click the box and type. All the good names were taken in 1997 by a man in Carcer City who won't answer his phone.</span><br><br>\(press(2002, "NEXT"))"
        case .look:
            var o = trail() + "<span class=\"mid\">How bad should it look?</span><br><br><table width=\"544\" cellpadding=\"0\" cellspacing=\"6\">"
            for r in 0..<Self.looks.count / 2 { o += "<tr>"; for i in [2 * r, 2 * r + 1] { let l = Self.looks[i], on = look == i; o += "<td width=\"263\" bgcolor=\"\(on ? "#e8590c" : "#cccccc")\"><a data-href=\"\(2010 + i)\" style=\"text-decoration:none\"><table width=\"263\" cellpadding=\"6\" cellspacing=\"3\"><tr><td bgcolor=\"\(Self.hex(l.bar))\"><span style=\"font-size:16px;color:\(Self.hex(l.barInk))\">\(l.name)</span></td></tr><tr><td height=\"44\" valign=\"top\" bgcolor=\"\(Self.hex(l.back))\"><span style=\"font-size:12px;color:\(Self.hex(l.ink))\">\(l.about)</span></td></tr></table></a></td>" }; o += "</tr>" }
            return o + "</table><br><table width=\"544\"><tr><td>\(press(2004, "BACK", "#888888", 120))</td><td align=\"right\">\(press(2003, "NEXT"))</td></tr></table>"
        case .words:
            let l = Self.looks[look]; var o = trail() + "<span class=\"mid\">Say something. Anything.</span><br><br><span class=\"in\">Big letters at the top</span><br>\(field("title", title, most: 60))<br><table width=\"544\" cellpadding=\"10\" cellspacing=\"0\"><tr><td align=\"center\" bgcolor=\"\(Self.hex(l.bar))\"><span style=\"font-size:26px;color:\(Self.hex(l.barInk))\" data-obj=\"shown\">\(Self.safe(title.isEmpty ? site : title))</span></td></tr></table><br><table width=\"544\" cellpadding=\"5\" cellspacing=\"0\">"
            for (i, p) in pieces.enumerated() {
                let (a, b): (String, String) = switch p { case .headline(let t): ("headline", field("\(i)", t, most: 80)); case .text(let t): ("words", field("\(i)", t, long: true, most: 1000)); case .friend(let k): ("link", "<a class=\"in\" style=\"color:#0a58ca\" data-href=\"\(2200 + i)\">My favorite website: \(Self.friends[k].1)</a> <span class=\"sm\">(click for another)</span>"); case .counter: ("counter", "<span class=\"in\">You are visitor number 0000003</span>"); case .line: ("line", "<table width=\"370\"><tr><td height=\"2\" bgcolor=\"#333333\"></td></tr></table>") }
                o += "<tr><td width=\"70\" valign=\"top\" class=\"sm\">\(a)</td><td>\(b)</td><td width=\"54\" align=\"right\" valign=\"top\"><a class=\"sm\" data-href=\"\(2100 + i)\">remove</a></td></tr>"
            }
            o += "</table><br><table width=\"544\" cellpadding=\"7\" cellspacing=\"3\"><tr>" + [(2020, "+ headline"), (2021, "+ words"), (2022, "+ link"), (2023, "+ counter"), (2024, "+ line")].map { "<td align=\"center\" bgcolor=\"#c9dfb8\"><a class=\"in\" data-href=\"\($0.0)\" style=\"text-decoration:none\">\($0.1)</a></td>" }.joined()
            return o + "</tr></table><br><table width=\"544\"><tr><td>\(press(2002, "BACK", "#888888", 120))</td><td align=\"right\">\(press(2030, "PUT IT ONLINE", "#e8590c", 240))</td></tr></table>"
        case .done:
            return "<span class=\"mid\">Congratulations! You're a webmaster.</span><br><br><span class=\"in\">\(Self.safe(made)) is online. Tell your mother. She'll pretend to look at it.</span><br><br>\(press(2031, "VISIT MY WEBSITE", "#2f8f00", 260))<br>\(press(2001, "BUILD ANOTHER ONE", "#e8590c", 260))<br><span class=\"sm\">Want pictures, more pages, or to visit it from a caf\u{e9} in the game itself? Press \"make a website\" below the screen. Your new site is in the list there.</span>"
        }
    }
}
