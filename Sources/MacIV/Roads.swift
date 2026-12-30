import Foundation
import simd

/// The game's own map of its streets: points joined by links that know their lanes and traffic lights.
final class Roads: @unchecked Sendable {
    struct Node { let at: SIMD3<Float>, first: Int, count: Int, boat: Bool }
    /// `out` lanes lead from `from` to `to`, `back` lanes the other way. `light`: 0 none, 1 on a street running north-south, 2 east-west.
    struct Link { let from: Int, to: Int, out: Int, back: Int, light: Int, length: Float; var stops = false }
    struct Way { var at: SIMD3<Float>, light = 0 }
    private(set) var nodes: [Node] = [], links: [Link] = []
    /// Places the game keeps for people who hang around.
    private(set) var spots: [Int] = []
    private var grid: [SIMD2<Int32>: [Int]] = [:]
    static let lane: Float = 5.4, cell: Float = 50

    /// With `boats`, the ways over the water instead of the streets.
    init(_ files: [String: FileEntry], boats: Bool = false) {
        var blobs: [(Int, Blob)] = []; for (n, f) in files where n.hasPrefix("nodes") && n.hasSuffix(".nod") { if let a = Int(n.dropFirst(5).dropLast(4)) { blobs.append((a, Blob(f.load()))) } }
        blobs.sort { $0.0 < $1.0 }; var base: [Int: (Int, Int)] = [:], n = 0
        for (a, b) in blobs { let c = b.int(0), l = b.int(12); guard b.count >= 16 + 32 * c + 8 * l else { continue }; base[a] = (n, c); n += c }
        nodes.reserveCapacity(n)
        for (a, b) in blobs { guard let (first, c) = base[a] else { continue }; let ends = 16 + 32 * c, all = b.int(12)
            for i in 0..<c { let o = 16 + 32 * i, f = b.u32(o + 28), k = Int(f >> 16 & 15), l = b.short(o + 18), at = SIMD3<Float>(Float(b.i16(o + 20)) / 8, Float(b.i16(o + 22)) / 8, Float(b.i16(o + 24)) / 64), boat = f >> 25 & 1 == 1
                let start = links.count
                if boat == boats { for j in l..<max(l, min(l + k, all)) { let q = ends + 8 * j; guard let (f2, c2) = base[b.short(q)], b.short(q + 2) < c2 else { continue }; let w = Int(b.u8(q + 5)); links.append(Link(from: first + i, to: f2 + b.short(q + 2), out: w & 7, back: w >> 3 & 7, light: w >> 6, length: 0)) } }
                nodes.append(Node(at: at, first: start, count: links.count - start, boat: boat)); if k == 0, !boat { spots.append(first + i) } } }
        for i in links.indices { let l = links[i], d = simd_distance(nodes[l.from].at, nodes[l.to].at); links[i] = Link(from: l.from, to: l.to, out: l.out, back: l.back, light: l.light, length: max(0.1, d)) }
        // A light guards the junction it is nearest to, so only cars heading there stop.
        for i in links.indices where links[i].light != 0 { let l = links[i], a = ahead(i), r = back(i).map(ahead) ?? .infinity; links[i].stops = a <= 40 && a <= r; _ = l }
        for i in nodes.indices { grid[key(nodes[i].at), default: []].append(i) }
    }
    private func key(_ p: SIMD3<Float>) -> SIMD2<Int32> { .init(Int32((p.x / Self.cell).rounded(.down)), Int32((p.y / Self.cell).rounded(.down))) }
    func out(_ n: Int) -> Range<Int> { nodes[n].first..<nodes[n].first + nodes[n].count }
    func back(_ l: Int) -> Int? { out(links[l].to).first { links[$0].to == links[l].from } }
    /// How far on until streets cross.
    private func ahead(_ l: Int) -> Float { var i = l, d = links[l].length / 2; for _ in 0..<6 { let n = links[i].to; if nodes[n].count != 2 { return nodes[n].count > 2 ? d : .infinity }; guard let q = out(n).first(where: { links[$0].to != links[i].from }) else { return .infinity }; d += links[q].length; i = q }; return .infinity }

    func near(_ p: SIMD3<Float>, _ r: Float) -> [Int] {
        let k = key(p), m = Int32((r / Self.cell).rounded(.up)); var out: [Int] = []
        for x in -m...m { for y in -m...m { for i in grid[k &+ .init(x, y)] ?? [] where simd_distance(nodes[i].at, p) < r { out.append(i) } } }; return out
    }
    func along(_ l: Int) -> SIMD3<Float> { var d = nodes[links[l].to].at - nodes[links[l].from].at; d.z = 0; let n = simd_length(d); return n > 0.01 ? d / n : [0, 1, 0] }
    /// How far right of the line through the points a lane's middle is.
    func side(_ l: Int, _ lane: Int) -> Float {
        // The outer lanes leave room for cars parked at the kerb, which the game puts about 4.2 m from the middle of a two-lane street.
        let k = links[l], x = Float(lane) + 0.5, last = lane == k.out - 1; if k.back == 0 { let o = (x - Float(k.out) / 2) * Self.lane; return k.out < 2 ? 0 : last ? o - 1.05 : lane == 0 ? o + 1.05 : o }
        return x * Self.lane - (last ? k.out == 1 ? 0.65 : 1.05 : 0) }
    static func right(_ d: SIMD3<Float>) -> SIMD3<Float> { .init(d.y, -d.x, 0) }

    /// The lane closest to a point, going the way `facing` points if there is a choice.
    func lane(_ p: SIMD3<Float>, facing: SIMD3<Float>? = nil, within: Float = 14) -> (link: Int, lane: Int, along: Float)? {
        var best: (Float, Int, Int, Float)?
        for n in near(p, 130) { for l in out(n) where links[l].out > 0 {
            let a = nodes[n].at, d = along(l), len = links[l].length, s = simd_dot(p - a, d); guard s > -4, s < len + 4, abs(p.z - a.z - (nodes[links[l].to].at.z - a.z) * max(0, min(1, s / len))) < 5 else { continue }
            let q = simd_dot(p - a, Self.right(d)); for k in 0..<links[l].out { var c = abs(q - side(l, k)); if let f = facing { c += (1 - simd_dot(f, d)) * 2.5 }; if c < within, c < best?.0 ?? .infinity { best = (c, l, k, max(0, min(len, s))) } } } }
        return best.map { ($0.1, $0.2, $0.3) }
    }
    /// Every lane passing a point, one for each street and direction.
    func lanes(_ p: SIMD3<Float>, within: Float) -> [(link: Int, lane: Int, along: Float)] {
        near(p, 130).flatMap { n in out(n).compactMap { l -> (Int, Int, Float)? in
            guard links[l].out > 0 else { return nil }; let a = nodes[n].at, d = along(l), len = links[l].length, s = simd_dot(p - a, d); guard s > -3, s < len + 3, abs(p.z - a.z - (nodes[links[l].to].at.z - a.z) * max(0, min(1, s / len))) < 5 else { return nil }
            let q = simd_dot(p - a, Self.right(d)), k = (0..<links[l].out).min { abs(q - side(l, $0)) < abs(q - side(l, $1)) }!; return abs(q - side(l, k)) < within ? (l, k, max(0, min(len, s))) : nil } }
    }
    /// A sensible next street, mostly straight on. nil at the end of the map.
    func next(_ l: Int) -> Int? {
        let d = along(l), o = out(links[l].to).filter { links[$0].out > 0 && links[$0].to != links[l].from }; if o.isEmpty { return back(l).flatMap { links[$0].out > 0 ? $0 : nil } }
        let w = o.map { max(0.05, pow(max(0, simd_dot(along($0), d) + 0.55), 1.6)) }; var r = Float.random(in: 0..<w.reduce(0, +)); for (i, x) in zip(o, w) { r -= x; if r <= 0 { return i } }; return o.last
    }
    /// Which lane to use on the next street: keep to the side the turn goes to.
    func lane(from l: Int, _ lane: Int, to m: Int) -> Int { let n = links[m].out; if n <= 1 { return 0 }; let t = simd_dot(Self.right(along(l)), along(m)); return t > 0.5 ? n - 1 : t < -0.5 ? 0 : min(lane, n - 1) }
    /// Points through a street, leaving room at both ends for the turn.
    func points(_ l: Int, _ lane: Int, from s: Float = 0, trim: (Float, Float)) -> [Way] {
        let k = links[l], a = nodes[k.from].at, b = nodes[k.to].at, r = Self.right(along(l)) * side(l, lane); func at(_ x: Float) -> SIMD3<Float> { a + (b - a) * (x / k.length) + r }
        let lo = min(max(s, trim.0), k.length * 0.5), hi = max(k.length - trim.1, k.length * 0.55); var out = [Way(at: at(max(s, lo)))]
        if k.light != 0, k.stops, s < k.length / 2 { out.append(Way(at: at(max(s, k.length / 2)), light: k.light)) }
        if hi > s { out.append(Way(at: at(hi))) }; return out
    }
    func corner(_ l: Int, _ m: Int) -> Float { let c = simd_dot(along(l), along(m)); return c > 0.93 ? 1 : min(10, 3 + side(m, 0) * 0.5 + (1 - c) * 4) }

    /// The way by road between two lanes, for paths the player draws.
    func route(_ a: (link: Int, lane: Int, along: Float), _ ends: [(link: Int, lane: Int, along: Float)]) -> [Way]? {
        guard var b = ends.first else { return nil }; if let e = ends.first(where: { $0.link == a.link && $0.along >= a.along }) { b = e }; let goals = Dictionary(ends.map { ($0.link, $0) }, uniquingKeysWith: { x, _ in x })
        if a.link == b.link, b.along >= a.along { return points(a.link, a.lane, from: a.along, trim: (0, 0)).filter { simd_dot($0.at - nodes[links[a.link].from].at, along(a.link)) <= b.along + 0.1 } }
        let goal = nodes[links[b.link].from].at; var heap: [(Float, Int)] = [(0, a.link)], cost: [Int: Float] = [a.link: links[a.link].length - a.along], came: [Int: Int] = [:], steps = 0
        func push(_ x: (Float, Int)) { heap.append(x); var i = heap.count - 1; while i > 0, heap[(i - 1) / 2].0 > heap[i].0 { heap.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 } }
        func pop() -> (Float, Int) { let t = heap[0], e = heap.removeLast(); if !heap.isEmpty { heap[0] = e; var i = 0; while true { var s = i; for c in [2 * i + 1, 2 * i + 2] where c < heap.count && heap[c].0 < heap[s].0 { s = c }; if s == i { break }; heap.swapAt(i, s); i = s } }; return t }
        while !heap.isEmpty, steps < 40000 { let (_, l) = pop(); steps += 1; if steps > 1, let g = goals[l] { b = g; break }
            for m in out(links[l].to) where links[m].out > 0 && (links[m].to != links[l].from || nodes[links[l].to].count == 1) { let c = cost[l]! + links[m].length; if c < cost[m] ?? .infinity { cost[m] = c; came[m] = l; push((c + simd_distance(nodes[links[m].from].at, goal), m)) } } }
        guard came[b.link] != nil else { return nil }; var chain = [b.link]; while let p = came[chain.last!], chain.count < 5000 { chain.append(p); if p == a.link { break } }; chain.reverse()
        var out: [Way] = [], lane = a.lane
        for (i, l) in chain.enumerated() { if i > 0 { lane = self.lane(from: chain[i - 1], lane, to: l) }; let t0 = i > 0 ? corner(chain[i - 1], l) : 0, t1 = i + 1 < chain.count ? corner(l, chain[i + 1]) : 0
            var p = points(l, lane, from: i == 0 ? a.along : 0, trim: (t0, t1)); if i == chain.count - 1 { p = p.filter { simd_dot($0.at - nodes[links[l].from].at, along(l)) < b.along } }; out += p }
        return out
    }
}

/// Traffic lights take turns: north-south, then east-west.
enum Signals { static let round: Float = 24
    /// 0 red, 1 yellow, 2 green.
    static func colour(_ light: Int, _ time: Float) -> Int { let t = (time + (light == 2 ? round / 2 : 0)).truncatingRemainder(dividingBy: round); return t < 9 ? 2 : t < 11 ? 1 : 0 } }

/// Who lives where: the game's tables of how busy each neighbourhood is and which people and cars belong there.
struct Population {
    struct Mix { var people = 20, cars = 14, groups: [(Int, Int)] = [] }
    private var zones: [String: [[Int]]] = [:]; private(set) var people: [[String]] = [], cars: [[String]] = []
    init(_ root: URL) {
        func text(_ n: String) -> String { (try? String(contentsOf: root.appendingPathComponent("common/data/" + n), encoding: .isoLatin1)) ?? "" }; var zone = ""
        for l in text("popcycle.dat").split(whereSeparator: \.isNewline) { if let r = l.range(of: "POPCYCLE_ZONE_") { zone = l[r.upperBound...].trimmingCharacters(in: .whitespaces); continue }; let n = l.split(whereSeparator: { $0 == " " || $0 == "\t" }).compactMap { Int($0) }; if n.count >= 30, !zone.isEmpty { zones[zone, default: []].append(n) } }
        for l in text("pedgrp.dat").split(whereSeparator: \.isNewline) { let s = l.trimmingCharacters(in: .whitespaces).lowercased(); if s.contains("popcycle_group_") { people.append([]) } else if !s.isEmpty, !s.hasPrefix("#"), !people.isEmpty { people[people.count - 1].append(s) } }
        for l in text("cargrp.dat").split(whereSeparator: \.isNewline) { guard let r = l.range(of: "# POPCYCLE_GROUP_") else { continue }; cars.append(l[..<r.lowerBound].lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }) }
    }
    func mix(_ place: String, _ hour: Double) -> Mix {
        let k = place.uppercased().replacingOccurrences(of: "'", with: "").replacingOccurrences(of: " ", with: "_"); guard let z = zones[k] ?? zones["THE_" + k] ?? zones["DOWNTOWN"], z.count >= 12 else { return Mix() }; let r = z[max(0, min(11, Int(hour / 2)))]
        return Mix(people: r[0], cars: r[2], groups: (0..<24).compactMap { r[6 + $0] > 0 ? ($0, r[6 + $0]) : nil })
    }
    static func pick(_ m: Mix, _ lists: [[String]]) -> String? { let g = m.groups.filter { $0.0 < lists.count && !lists[$0.0].isEmpty }, all = g.reduce(0) { $0 + $1.1 }; guard all > 0 else { return nil }; var r = Int.random(in: 0..<all); for (i, w) in g { r -= w; if r < 0 { return lists[i].randomElement() } }; return nil }
}
