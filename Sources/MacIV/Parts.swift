import Foundation
import simd

/// Someone else who plays a part in a cutscene.
struct Actor: Hashable { var model: String, episode: Episode
    var text: String { episode.rawValue + model }
    init(_ m: String, _ e: Episode) { model = m; episode = e }
    init?(_ t: String) { let e = Episode.allCases.last { !$0.rawValue.isEmpty && t.hasPrefix($0.rawValue) } ?? .iv; model = String(t.dropFirst(e.rawValue.count)); episode = e; if model.isEmpty { return nil } }
}
/// Who plays whom, by the usual one's model in small letters.
typealias Parts = [String: Actor]
struct Candidate: Identifiable { var id: String { who.text }; let title: String, detail: String, who: Actor, talks: Bool }

enum Casting {
    /// Who can play a part: the main characters first, whose faces move, then everyone from the street.
    static func all(_ lib: GameLibrary) -> [Candidate] {
        var main: [Candidate] = [], cut: [Candidate] = [], street: [Candidate] = [], seen = Set<String>()
        for e in Episode.allCases where !lib.archive(e.rawValue + "pc/models/cdimages/playerped.rpf").isEmpty { main.append(.init(title: People.name("player", e), detail: "player", who: Actor("player", e), talks: true)) }
        for e in Episode.allCases { for talks in [true, false] { for k in lib.archive(e.rawValue + (talks ? "pc/anim/cutsprops.img" : "pc/models/cdimages/componentpeds.img")).keys where k.hasSuffix(".wdd") && !k.hasSuffix("_p.wdd") {
            let n = String(k.dropLast(4)); guard lib.find(n + ".wft", e) != nil, seen.insert(n).inserted else { continue }
            let c = Candidate(title: SandboxStage.person(n), detail: [n, e == .iv ? "" : e.title].filter { !$0.isEmpty }.joined(separator: "   "), who: Actor(n, e), talks: talks); if talks { cut.append(c) } else { street.append(c) } } } }
        return main + cut.sorted { ($0.title, $0.id) < ($1.title, $1.id) } + street.sorted { ($0.title, $0.id) < ($1.title, $1.id) }
    }
    /// The people in a scene, in the order they come in.
    static func people(_ c: Cutscene, _ lib: GameLibrary) -> [String] { var seen = Set<String>(); return c.file.sections.flatMap(\.models).filter { lib.kind($0, c.episode) == .character }.map { $0.model.lowercased() }.filter { seen.insert($0).inserted } }
}

/// How each bone of a face has to be moved and turned for an animation that was made for another face.
struct FaceFit { let of: Skeleton, moves: [(by: SIMD3<Float>, turn: simd_quatf)], face: [Bool]
    /// Each piece makes the same move away from where it rests as on the face it was made for.
    init?(_ c: AnimClip, from: Skeleton, to: Skeleton) {
        guard let h = Self.bone(to, "Char_Head"), let g = Self.bone(from, "Char_Head") else { return nil }; of = to; face = Self.under(to, h); let theirs = Self.under(from, g); var m = [(by: SIMD3<Float>, turn: simd_quatf)](repeating: (.zero, noRotation), count: to.bones.count)
        for (i, b) in to.bones.enumerated() where face[i] { guard let k = from.bones.indices.first(where: { theirs[$0] && from.bones[$0].id == b.id }) else { continue }; let a = from.bones[k]
            if c.vector(0, Track.position, b.id) != nil { m[i].by = b.pos - a.pos }; if c.rotation(0, Track.rotation, b.id) != nil { m[i].turn = a.rot.inverse * b.rot } }
        moves = m
    }
    static func bone(_ s: Skeleton, _ n: String) -> Int? { s.bones.firstIndex { $0.name == n } }
    /// Everything that hangs off a bone, without the bone itself.
    static func under(_ s: Skeleton, _ top: Int) -> [Bool] { var o = [Bool](repeating: false, count: s.bones.count); for (i, b) in s.bones.enumerated() where b.parent >= 0 { o[i] = b.parent == top || o[b.parent] }; return o }
    func apply(_ g: inout [simd_float4x4]) { let was = g; for (i, b) in of.bones.enumerated() where face[i] { g[i] = g[b.parent] * trs(moves[i].by, noRotation) * (was[b.parent].inverse * was[i]) * trs(.zero, moves[i].turn) } }
}
extension Skeleton {
    /// This body, moving the way another one was meant to. The back of people made for cutscenes hangs from their hips, and everyone else's from the ground they stand on, so the same animation would fold one of them in half.
    func pose(inPlaceOf u: Skeleton, _ clips: [AnimClip], _ f: Float) -> [simd_float4x4] {
        var g = pose(clips, f); guard let a = FaceFit.bone(self, "Char_Spine"), let b = FaceFit.bone(u, "Char_Spine"), bones[a].parent >= 0, u.bones[b].parent >= 0, bones[bones[a].parent].name != u.bones[u.bones[b].parent].name else { return g }
        let move = u.pose(clips, f)[b] * g[a].inverse, below = FaceFit.under(self, a); for i in g.indices where i == a || below[i] { g[i] = move * g[i] }; return g
    }
}
