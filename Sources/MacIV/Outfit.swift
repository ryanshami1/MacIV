import Foundation

/// What Niko, Johnny and Luis wear, picked from the clothes in the game's own files.
enum Outfit {
    /// Slot, piece and colour, numbered as the game does.
    typealias Piece = (slot: Int, drawable: Int, texture: Int)
    struct Option: Hashable { let piece: Int, colours: Int }
    static func name(_ slot: Int, _ e: Episode) -> String { slot == 8 && e == .tbogt ? "parachute" : ["head", "top", "trousers", "bags and vests", "hands", "shoes", "jacket", "hair", "mask", "teeth", "face"][slot] }
    /// Every piece there is for each slot, with how many colours it comes in.
    static func options(_ lib: GameLibrary, _ e: Episode) -> [Int: [Option]] {
        let files = Set(lib.archive(e.rawValue + "pc/models/cdimages/playerped.rpf").keys.map { $0.lowercased() }); var out: [Int: [Option]] = [:]
        for (i, s) in Assets.slots.enumerated() { for n in 0..<40 { let p = String(format: "%@_%03d_", s, n); guard ["u", "r", "m"].contains(where: { files.contains(p + $0 + ".wdr") }) else { continue }
            let c = (0..<26).prefix { k in let q = String(format: "%@_diff_%03d_", s, n) + String(UnicodeScalar(UInt8(97 + k))) + "_"; return files.contains { $0.hasPrefix(q) && $0.hasSuffix(".wtd") } }.count; out[i, default: []].append(Option(piece: n, colours: max(1, c))) } }
        return out
    }
    private static let lock = NSLock(); nonisolated(unsafe) private static var worn: [Episode: [Int: [Int]]] = [:]
    /// Pieces that differ from what the player starts out in.
    static func get(_ e: Episode) -> [Int: [Int]] { lock.lock(); defer { lock.unlock() }; if let w = worn[e] { return w }
        let d = CommandLine.arguments.contains("--unsaved") ? nil : UserDefaults.standard.dictionary(forKey: "outfit-" + e.title), w = (d ?? [:]).reduce(into: [Int: [Int]]()) { if let k = Int($1.key), let v = $1.value as? [Int], v.count == 2, Assets.slots.indices.contains(k), v.allSatisfy({ (0..<40).contains($0) }) { $0[k] = v } }; worn[e] = w; return w }
    static func set(_ w: [Int: [Int]], _ e: Episode) { let w = w.filter { $0.value != [0, 0] }; lock.lock(); worn[e] = w; lock.unlock(); if !CommandLine.arguments.contains("--unsaved") { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: w.map { (String($0.key), $0.value) }), forKey: "outfit-" + e.title) } }
    static func pieces(_ w: [Int: [Int]]) -> [Piece] { w.sorted { $0.key < $1.key }.map { ($0.key, $0.value[0], $0.value[1]) } }
    static func pieces(_ e: Episode) -> [Piece] { pieces(get(e)) }
}
