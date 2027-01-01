import Foundation

struct CutModel: Identifiable { let id: Int; let model: String; let anim: String; let faceAnim: String?
    var isPlayer: Bool { model.lowercased() == "player" } }
/// An effect in a cutscene: what plays, when, and on whose body. The place and turn are from that bone.
struct CutEffect { let name: String, model: Int, bone: Int, start: Double, end: Double, at: SIMD3<Float>, turn: SIMD3<Float> }
struct Subtitle { let start: Double, length: Double; let key: String }

struct CutSection {
    var models: [CutModel] = [], lights: [String] = [], effects: [CutEffect] = []
    var orient: Float = 0, offset = SIMD3<Float>(), duration = 0.0
    var audio: String?, anim = "", camera = "camera_0"
    var vehicleColors: [Int: [Int]] = [:], removedBones: [Int: [Int]] = [:]
    var removed: [(SIMD3<Float>, String)] = []
    var start = 0.0
    var variations: [Int: [(slot: Int, drawable: Int, texture: Int)]] = [:], pedProps: [Int: [(slot: Int, index: Int)]] = [:]
}

/// A parsed .cut file (plain text inside the archive).
struct CutFile {
    var textBlock = "", subtitles: [Subtitle] = [], sections: [CutSection] = [], flags: [String] = []
    var duration: Double { sections.last.map { $0.start + $0.duration } ?? 0 }

    init(_ d: Data) {
        var bytes = [UInt8](d)
        if let e = bytes.firstIndex(where: { $0 == 0 || $0 == 0xCD }) { bytes.removeSubrange(e...) }   // padding after the text
        let text = String(decoding: bytes, as: UTF8.self)
        var tag = "", sec: CutSection?
        // A long cutscene is several files joined together: each part has its own header, numbers its cast afresh and counts time from its own start.
        var base = 0.0, blank = CutSection()
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces); if line.isEmpty { continue }
            if line.hasPrefix("[") {
                let t = line.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                if t == "CUTSCENE_HEADER" { base = duration; blank = CutSection() }
                else if t == "SECTION_START" { sec = blank }
                else if t == "SECTION_END" { if var s = sec { s.start = duration; sections.append(s) }; sec = nil }
                tag = t.hasPrefix("/") ? "" : t; continue
            }
            let w = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init), f = w.map { v in Double(v).flatMap { abs($0) < 1e12 ? $0 : nil } ?? 0 }, n = f.map { Int($0) }
            switch tag {
            case "MISSION_TEXT_NAME": if textBlock.isEmpty { textBlock = w[0] }
            case "FLAGS": flags.append(w[0])
            case "TEXT": if w.count >= 3 { subtitles.append(.init(start: base + f[0] / 1000, length: f[1] / 1000, key: w[2])) }
            case "VARIATION": if n.count >= 4 { blank.variations[n[0], default: []].append((n[1], n[2], n[3])) }
            case "PROPS": if n.count >= 3 { blank.pedProps[n[0], default: []].append((slot: n[2], index: n[1])) }
            case "MODELS": if w.count >= 3 { sec?.models.append(.init(id: n[0], model: w[1], anim: w[2], faceAnim: w.count > 3 && Int(w[3]) == nil ? w[3] : nil)) }
            case "LIGHTS": sec?.lights.append(w[0])
            case "EFFECTS": if w.count >= 11 { func v(_ i: Int) -> SIMD3<Float> { .init(Float(f[i]), Float(f[i + 1]), Float(f[i + 2])) }; var k = w[0].split(separator: ":").first.map(String.init) ?? w[0]; if k.uppercased().hasPrefix("FX_") { k.removeFirst(3) }
                sec?.effects.append(.init(name: k, model: n[1], bone: n[2], start: base + f[3] / 1000, end: base + f[4] / 1000, at: v(5), turn: v(8))) }
            case "VEHICLE_DETAILS": sec?.vehicleColors[n[0]] = Array(n.dropFirst(2))
            case "VEHICLE_REMOVAL": if n.count > 1 { sec?.removedBones[n[0], default: []].append(n[1]) }
            case "ORIENT": sec?.orient = Float(f[0])
            case "REMOVE": if w.count >= 4 { sec?.removed.append((.init(Float(f[0]), Float(f[1]), Float(f[2])), w[3])) }
            case "OFFSET": if f.count >= 3 { sec?.offset = .init(Float(f[0]), Float(f[1]), Float(f[2])) }
            case "DURATION": sec?.duration = min(3600, max(0, f[0] / 1000))
            case "AUDIO": sec?.audio = w[0]
            case "ANIM": sec?.anim = w[0]
            case "CAMERA": sec?.camera = w[0]
            default: break }
        }
    }
}

/// Subtitle text (GXT, version 4).
final class GameText {
    private let b: Blob; private var tables: [String: Int] = [:]
    init?(_ u: URL) {
        guard let d = try? Data(contentsOf: u) else { return nil }
        b = Blob(d); guard b.u32(4) == 0x4C424154 else { return nil }
        for i in 0..<b.int(8) / 12 { tables[b.cstr(12 + 12 * i, max: 8).uppercased()] = b.int(20 + 12 * i) }
    }
    private let lock = NSLock()
    private lazy var everything: [UInt32: String] = tables.keys.reduce(into: [:]) { a, t in a.merge(lines(t)) { x, _ in x } }
    /// Some cutscenes don't name their text table, so fall back to searching all of them.
    func find(_ key: UInt32) -> String? { lock.lock(); defer { lock.unlock() }; return everything[key] }
    var tableNames: [String] { tables.keys.sorted() }
    func lines(_ table: String) -> [UInt32: String] {
        guard var o = tables[table.uppercased()] else { return [:] }
        if b.u32(o) != 0x59454B54 { o += 8 }
        let n = b.int(o + 4) / 8, t = o + 8 + n * 8 + 8; var out: [UInt32: String] = [:]
        for i in 0..<n {
            var p = t + b.int(o + 8 + 8 * i), s: [UInt16] = []
            while case let c = b.u16(p), c != 0 { s.append(c); p += 2 }
            out[b.u32(o + 12 + 8 * i)] = String(decoding: s, as: UTF16.self)
                .replacingOccurrences(of: "~n~", with: "\n").replacingOccurrences(of: "~[^~]*~", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return out
    }
}
