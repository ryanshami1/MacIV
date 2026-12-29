import Foundation

/// How cars drive, from the game's handling table. A change is kept as a factor of the game's own number, and everything else in the table stays letter for letter.
struct Tuning: Codable, Equatable {
    enum Knob: String, Codable, CaseIterable, Identifiable { case speed, power, brakes, grip, weight, steering, springs, height, dents, bullets, engine
        var id: String { rawValue }
        /// Columns of the table, counted from the name.
        var columns: [Int] { switch self { case .speed: [11]; case .power: [9]; case .brakes: [12]; case .grip: [16, 17]; case .weight: [1]; case .steering: [15]; case .springs: [21]; case .height: [26]; case .dents: [28, 30]; case .bullets: [29]; case .engine: [31] } }
        var title: String { switch self { case .speed: "top speed"; case .power: "power"; case .brakes: "brakes"; case .grip: "grip"; case .weight: "weight"; case .steering: "steering"; case .springs: "springs"; case .height: "ride height"; case .dents: "crash damage"; case .bullets: "gun damage"; case .engine: "engine damage" } }
        var hint: String { switch self { case .speed: "Needs more power to get there."; case .power: "How hard the engine pulls."; case .brakes: "How quickly it stops."; case .grip: "Less makes it slide."; case .weight: "Heavy cars push others aside."; case .steering: "How far the wheels turn."; case .springs: "Stiff or soft."; case .height: "Low rider or monster truck."; case .dents: "Low, and it hardly gets a dent."; case .bullets: "How much shots hurt it."; case .engine: "How soon the engine gives up." } }
        /// Ride height is added in metres; the others multiply.
        var adds: Bool { self == .height }
        var range: ClosedRange<Double> { switch self { case .height: -0.15...0.3; case .steering: 0.5...1.7; case .springs: 0.4...2.5; case .speed: 0.3...3; case .dents, .bullets, .engine: 0.05...5; default: 0.2...5 } }
        var usual: Double { adds ? 0 : 1 }
        func words(_ v: Double, _ own: Double) -> String { switch self { case .speed: "\(Int((v * own).rounded())) km/h"; case .weight: "\(Int((v * own).rounded()).formatted()) kg"; case .steering: "\(Int((v * own).rounded()))°"; case .height: v == 0 ? "standard" : String(format: "%+.0f cm", v * 100); default: "\(Int((v * 100).rounded())) %" } }
    }
    var knobs: [String: Double] = [:]
    /// 0 drives the rear wheels, 1 the front ones and 0.5 all four.
    var drive: Double?
    subscript(_ k: Knob) -> Double { get { knobs[k.rawValue] ?? k.usual } set { let v = newValue.isFinite ? min(k.range.upperBound, max(k.range.lowerBound, newValue)) : k.usual; knobs[k.rawValue] = abs(v - k.usual) < 0.004 ? nil : v } }
    var isEmpty: Bool { knobs.isEmpty && drive == nil }
    static let presets: [(String, Tuning)] = [("race", .init(knobs: ["speed": 1.35, "power": 1.6, "brakes": 1.7, "grip": 1.35, "height": -0.04])), ("drift", .init(knobs: ["power": 1.7, "grip": 0.72, "steering": 1.45], drive: 0)), ("truck", .init(knobs: ["weight": 2.5, "power": 1.5, "height": 0.2, "springs": 1.5])), ("rocket", .init(knobs: ["speed": 3, "power": 4.5, "grip": 2, "brakes": 3])), ("tank", .init(knobs: ["weight": 3, "power": 2.2, "dents": 0.05, "bullets": 0.05, "engine": 0.05]))]
}

/// One handling table of the game, read so that single numbers can be changed.
struct HandlingTable {
    let episode: Episode; private var lines: [String], at: [String: Int] = [:]
    static func place(_ e: Episode) -> String { e.rawValue + "common/data/handling.dat" }
    init?(_ root: URL, _ e: Episode) { guard let d = try? Data(contentsOf: root.appendingPathComponent(Self.place(e))), let s = String(data: d, encoding: .isoLatin1) else { return nil }; self.init(s, e) }
    init(_ s: String, _ e: Episode) {
        episode = e; lines = s.components(separatedBy: "\n")
        for (i, l) in lines.enumerated() { guard let f = l.unicodeScalars.first, CharacterSet.alphanumerics.contains(f) else { continue }; let w = Self.spots(l); if w.count >= 32, Double(l[w[1]]) != nil { at[l[w[0]].lowercased()] = i } }
    }
    private static func spots(_ l: String) -> [Range<String.Index>] { var out: [Range<String.Index>] = [], from: String.Index?; for i in l.indices { if l[i].isWhitespace { if let f = from { out.append(f..<i); from = nil } } else if from == nil { from = i } }; if let f = from { out.append(f..<l.endIndex) }; return out }
    var names: [String] { at.keys.sorted() }
    func number(_ car: String, _ column: Int) -> Double? { at[car.lowercased()].flatMap { let l = lines[$0], w = Self.spots(l); return column < w.count ? Double(l[w[column]]) : nil } }
    mutating func apply(_ t: Tuning, to car: String) {
        guard let i = at[car.lowercased()] else { return }; var new: [Int: Double] = [:]
        for k in Tuning.Knob.allCases where t[k] != k.usual { for c in k.columns { if let v = number(car, c) { new[c] = k.adds ? v + t[k] : v * t[k] } } }; if let d = t.drive { new[7] = d }
        for (c, v) in new.sorted(by: { $0.key > $1.key }) { let w = Self.spots(lines[i]); var s = String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), v); while s.hasSuffix("0"), !s.hasSuffix(".0") { s.removeLast() }; lines[i].replaceSubrange(w[c], with: s) }
    }
    var data: Data { lines.joined(separator: "\n").data(using: .isoLatin1)! }
}

/// The cars, with the changes made to them.
struct Garage {
    static let title = "MacIV car tuning", file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/tuning.json")
    struct Car: Identifiable, Hashable { let choice: Choice, handling: String, table: Episode; var id: String { choice.id }; var key: String { table.rawValue + handling } }
    let tables: [Episode: HandlingTable], cars: [Car]
    init(_ lib: GameLibrary, _ choices: [Choice]) {
        let t = Dictionary(uniqueKeysWithValues: Episode.allCases.compactMap { e in HandlingTable(lib.root, e).map { (e, $0) } }); tables = t; var id: [String: String] = [:]
        for e in Episode.allCases { for l in (try? String(contentsOf: lib.root.appendingPathComponent(e.rawValue + "common/data/vehicles.ide"), encoding: .isoLatin1))?.split(whereSeparator: \.isNewline) ?? [] where !l.hasPrefix("#") { let w = l.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }; if w.count > 8, id[e.rawValue + w[0]] == nil { id[e.rawValue + w[0]] = w[3] } } }
        cars = choices.compactMap { c in let e = Episode(rawValue: c.episode) ?? .iv; guard let h = id[e.rawValue + c.model.lowercased()], let from = [e, .iv].first(where: { t[$0]?.number(h, 1) != nil }) else { return nil }; return Car(choice: c, handling: h, table: from) }
    }
    static func saved(_ u: URL = file) -> [String: Tuning] { (try? Data(contentsOf: u)).flatMap { try? JSONDecoder().decode([String: Tuning].self, from: $0) } ?? [:] }
    static func save(_ t: [String: Tuning], _ u: URL = file) { try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? JSONEncoder().encode(t.filter { !$0.value.isEmpty }).write(to: u, options: .atomic) }
    /// The changed tables, by their place in the game folder. Tables without a change are left out.
    func files(_ tunes: [String: Tuning]) -> [String: Data] {
        var out: [String: Data] = [:]; for (e, t) in tables { var t = t, any = false; for n in t.names { if let q = tunes[e.rawValue + n], !q.isEmpty { t.apply(q, to: n); any = true } }; if any { out[HandlingTable.place(e)] = t.data } }; return out
    }
}
