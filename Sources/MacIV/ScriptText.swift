import Foundation

/// Turns a compiled mission script into text that can be read. The game keeps no names for variables and parts, so those are numbered.
/// The game's compiler moved pieces of one part all over the file, so a part is what can be reached from its start, not what stands there.
final class ScriptText {
    private struct Step { let at: Int, op: Int, a: Int, b: Int, size: Int; var text = "", cases: [(Int, Int)] = [] }
    private enum End { case leave, go(Int), test(String, yes: Int, no: Int), pick(String, [(Int, Int)], Int) }
    /// A stretch without jumps in or out.
    private struct Block { var lines: [String] = [], end = End.leave, next: [Int] = [] }
    private var steps: [Step] = [], byAt: [Int: Int] = [:], heads: [Int: (takes: Int, gives: Int)] = [:], order: [Int] = [], out: [String] = []
    /// How often the values on the stack didn't add up. Only for the check.
    private(set) var lost = 0
    private(set) var unknown = Set<UInt32>(), jumps = 0
    private let model: (UInt32) -> String?, words: (String) -> String?

    /// `model` names a model by its number, `words` gives the game's text for a short name.
    static func read(_ s: Script, model: @escaping (UInt32) -> String? = { _ in nil }, words: @escaping (String) -> String? = { _ in nil }) -> ScriptText {
        // Parts go deep into each other, so this needs more room than a usual thread has.
        final class Box: @unchecked Sendable { var r: ScriptText!; let c: [UInt8], m: (UInt32) -> String?, w: (String) -> String?; init(_ c: [UInt8], _ m: @escaping (UInt32) -> String?, _ w: @escaping (String) -> String?) { self.c = c; self.m = m; self.w = w } }
        let b = Box(s.bytes, model, words), done = DispatchSemaphore(value: 0), t = Thread { b.r = ScriptText(b.c, b.m, b.w); done.signal() }; t.stackSize = 256 << 20; t.start(); done.wait(); return b.r
    }
    var text: String { out.joined(separator: "\n") }

    private init(_ c: [UInt8], _ m: @escaping (UInt32) -> String?, _ w: @escaping (String) -> String?) {
        model = m; words = w; let long: [Int: Int] = [69: 1, 70: 1, 71: 1, 72: 1]
        func u(_ i: Int) -> Int { i < c.count ? Int(c[i]) : 0 }; func four(_ i: Int) -> Int { u(i) | u(i + 1) << 8 | u(i + 2) << 16 | u(i + 3) << 24 }
        var i = 0; while i < c.count { let o = u(i); var s: Step
            switch o {
            case 34, 35, 36, 46: s = Step(at: i, op: o, a: four(i + 1), b: 0, size: 5)
            case 40: s = Step(at: i, op: 41, a: Int(Int16(truncatingIfNeeded: u(i + 1) | u(i + 2) << 8)), b: 0, size: 3)
            case 41: s = Step(at: i, op: 41, a: Int(Int32(truncatingIfNeeded: four(i + 1))), b: 0, size: 5)
            case 42: s = Step(at: i, op: 42, a: four(i + 1), b: 0, size: 5)
            case 45: s = Step(at: i, op: 45, a: four(i + 3), b: u(i + 1) << 8 | u(i + 2), size: 7)
            case 47: s = Step(at: i, op: 47, a: u(i + 1), b: u(i + 2) | u(i + 3) << 8, size: 4)
            case 48: s = Step(at: i, op: 48, a: u(i + 1), b: u(i + 2), size: 3)
            case 66: let n = u(i + 1); s = Step(at: i, op: 66, a: n, b: 0, size: 2 + 8 * n); s.cases = (0..<n).map { (Int(Int32(truncatingIfNeeded: four(i + 2 + 8 * $0))), four(i + 6 + 8 * $0)) }
            case 67: let n = u(i + 1), e = min(c.count, i + 2 + n); s = Step(at: i, op: 67, a: 0, b: 0, size: 2 + n); s.text = String(decoding: c[min(i + 2, e)..<e].prefix { $0 != 0 }, as: UTF8.self)
            case 80...: s = Step(at: i, op: 41, a: o - 96, b: 0, size: 1)
            default: s = Step(at: i, op: o, a: u(i + 1), b: 0, size: 1 + (long[o] ?? 0)) }
            byAt[i] = steps.count; steps.append(s); i += s.size }
        for s in steps where s.op == 47 { order.append(s.at); heads[s.at] = (s.a, 0) }
        for a in order { heads[a]!.gives = gives(byAt[a]!) }
        for (k, a) in order.enumerated() { let h = heads[a]!; if k > 0 { out.append("") }
            out.append("\(name(a))(\((0..<h.takes).map { "arg\($0)" }.joined(separator: ", ")))\(h.gives > 0 ? "  // gives back \(h.gives == 1 ? "a value" : "\(h.gives) values")" : "") {"); part(byAt[a]!, h.takes); out.append("}") }
    }
    private func follow(_ i: Int) -> [Int] {
        let s = steps[i], n = i + 1 < steps.count ? [i + 1] : []
        switch s.op { case 48, 79: return []; case 34: return byAt[s.a].map { [$0] } ?? []; case 35, 36: return n + (byAt[s.a].map { [$0] } ?? []); case 66: return n + s.cases.compactMap { byAt[$0.1] }; default: return n }
    }
    /// How many values a part gives back: what its first way out says.
    private func gives(_ i: Int) -> Int { var seen = Set([i]), todo = [i]; while let k = todo.popLast() { if steps[k].op == 48 { return steps[k].b }; for n in follow(k) where seen.insert(n).inserted { todo.append(n) } }; return 0 }

    // MARK: values

    private var takes = 0
    private func name(_ a: Int) -> String { a == order.first ? "main" : "part_\(a)" }
    private func local(_ n: Int) -> String { n < takes ? "arg\(n)" : "v\(n - takes - 2 < 0 ? n : n - takes - 2)" }
    /// The thing an address points at.
    private func at(_ a: String) -> String { a.hasPrefix("&") ? String(a.dropFirst()) : a.contains(" ") ? "*(\(a))" : "*\(a)" }
    private func plain(_ s: String) -> String { s.contains(" ") && !(s.hasSuffix(")") && !s.hasPrefix("(") && balanced(s)) && !s.hasPrefix("\"") ? "(\(s))" : s }
    private func balanced(_ s: String) -> Bool { var d = 0; for c in s.utf8 { if c == 40 || c == 91 { d += 1 } else if c == 41 || c == 93 { d -= 1 } else if c == 32, d == 0 { return false } }; return true }
    private static let signs: [Int: String] = [1: "+", 2: "-", 3: "*", 4: "/", 5: "%", 8: "==", 9: "!=", 10: ">", 11: ">=", 12: "<", 13: "<=", 14: "+", 15: "-", 16: "*", 17: "/", 18: "%", 20: "==", 21: "!=", 22: ">", 23: ">=", 24: "<", 25: "<=", 31: "&&", 32: "||", 33: "^"]
    private static func number(_ f: Float) -> String { f == f.rounded() && abs(f) < 1e7 ? String(format: "%.1f", f) : "\(f)" }
    private static func not(_ s: String) -> String {
        if !s.contains("&&"), !s.contains("||") { for (a, b) in [(" == ", " != "), (" != ", " == ")] where s.components(separatedBy: a).count == 2 { return s.replacingOccurrences(of: a, with: b) } }
        return s.hasPrefix("!") && !s.contains(" ") ? String(s.dropFirst()) : s.contains(" ") ? "!(\(s))" : "!\(s)"
    }

    /// Runs one stretch with names instead of values.
    private func run(_ from: Int, _ stops: Set<Int>, _ start: [String]) -> (Block, [String]) {
        var st = start, i = from, b = Block(); func say(_ s: String) { b.lines.append(s) }
        func pop() -> String { if let l = st.popLast() { return l }; lost += 1; return "?" }
        func pop(_ n: Int) -> [String] { let g = max(0, n - st.count); lost += g; let r = Array(repeating: "?", count: g) + st.suffix(n - g); st.removeLast(n - g); return r }
        func field(_ a: String, _ n: Int) -> String { n == 0 ? a : "\(a).\(n)" }
        func called(_ c: String, _ g: Int, _ note: String = "") { if g == 0 { say(c + note) } else if g == 1 { st.append(c) } else { say("r = \(c)"); for k in 0..<g { st.append(field("r", k)) } } }
        while i < steps.count { let s = steps[i]
            switch s.op {
            case 0: break
            case 1...5, 8...18, 20...25, 31...33:
                let y = pop(), a = pop(); if s.op == 1, a.hasPrefix("&") || a.hasPrefix("arg"), !a.contains(" "), let n = Int(y), n >= 0, n % 4 == 0 { st.append(field(a, n / 4)) } else { st.append("\(plain(a)) \(Self.signs[s.op]!) \(plain(y))") }
            case 6: st.append(Self.not(pop()))
            case 7, 19: let a = pop(); st.append(a.contains(" ") ? "-(\(a))" : "-\(a)")
            case 26...29: let y = pop(3), a = pop(3), g = [" + ", " - ", " * ", " / "][s.op - 26]; for k in 0..<3 { st.append(plain(a[k]) + g + plain(y[k])) }
            case 30: let a = pop(3); st += a.map { "-" + plain($0) }
            case 37: st.append("float(\(pop()))"); case 38: st.append("int(\(pop()))"); case 39: let a = pop(); st += [a, a, a]
            case 41: st.append(abs(s.a) > 65535 ? model(UInt32(truncatingIfNeeded: s.a)).map { "`\($0)`" } ?? "\(s.a)" : "\(s.a)")
            case 42: st.append(Self.number(Float(bitPattern: UInt32(truncatingIfNeeded: s.a))))
            case 43: let a = pop(); st += [a, a]
            case 44: let a = pop(); if a.hasSuffix(")") { say(a) }
            case 45:
                let h = UInt32(truncatingIfNeeded: s.a), t = Natives.names[h]; if t == nil { unknown.insert(h) }; let args = pop(s.b >> 8)
                called("\(t ?? String(format: "command_%08X", h))(\(args.joined(separator: ", ")))", s.b & 255, args.lazy.compactMap { a in a.hasPrefix("\"") && a.utf8.count > 3 ? self.words(String(a.dropFirst().dropLast())) : nil }.first.map { "  // " + $0.replacingOccurrences(of: "\n", with: " ").prefix(120) } ?? "")
            case 46: let p = heads[s.a]; if p == nil { lost += 1 }; called("\(name(s.a))(\(pop(p?.takes ?? 0).joined(separator: ", ")))", p?.gives ?? 0)
            case 48: let r = pop(s.b); lost += st.count; say(r.isEmpty ? "return" : "return " + r.joined(separator: ", ")); b.end = .leave; return (b, [])
            case 49, 76: st.append(at(pop()))
            case 50, 77: let a = pop(), v = pop(); say("\(at(a)) = \(v)")
            case 51: let v = pop(), a = pop(); say("\(at(a)) = \(v)"); st.append(a)
            case 52: let a = pop(), n = Int(pop()) ?? 0; if n <= 0 || n > 512 { lost += 1 } else { for k in 0..<n { st.append(field(at(a), k)) } }
            case 53: let a = pop(), n = Int(pop()) ?? 0; if n <= 0 || n > 512 { lost += 1 } else { let v = pop(n); say("\(at(a)) = \(n == 1 ? v[0] : "{\(v.joined(separator: ", "))}")") }
            case 54...61: st.append("&" + local(s.op - 54))
            case 62: let n = pop(); st.append("&" + (Int(n).map(local) ?? "v[\(n)]")); case 63: let n = pop(); st.append("&s\(Int(n) == nil ? "[\(n)]" : n)"); case 64: let n = pop(); st.append("&g\(Int(n) == nil ? "[\(n)]" : n)")
            case 65: let a = pop(); _ = pop(); let n = pop(); st.append("\(a)[\(n)]")
            case 67: st.append("\"\(s.text)\""); case 68: st.append("&NOTHING")
            case 69...72: let a = pop(), v = pop(); say(s.op == 69 ? "\(at(a)) = \(v)" : s.op == 70 ? "\(at(a)) = text(\(v))" : s.op == 71 ? "\(at(a)) += \(v)" : "\(at(a)) += text(\(v))")
            case 75: let a = pop(); _ = pop(); let n = Int(pop()) ?? 0; if n <= 0 || n > 512 { lost += 1 } else { say("\(at(a)) = {\(pop(n).joined(separator: ", "))}") }
            case 78: _ = pop(); _ = pop(); st.append(pop())
            case 73: st.append("-1"); case 74: say("throw \(pop())"); case 79: say("abort"); return (b, [])
            case 34: if let t = byAt[s.a] { b.end = .go(t); b.next = [t] } else { lost += 1 }; return (b, st)
            case 35, 36: let c = pop(); guard let t = byAt[s.a], i + 1 < steps.count else { lost += 1; return (b, st) }; b.end = s.op == 35 ? .test(c, yes: i + 1, no: t) : .test(c, yes: t, no: i + 1); b.next = t == i + 1 ? [t] : [i + 1, t]; if t == i + 1 { b.end = .go(t) }; return (b, st)
            case 66: let v = pop(), l = s.cases.compactMap { c in byAt[c.1].map { (c.0, $0) } }; b.end = .pick(v, l, i + 1); var n: [Int] = []; for t in l.map(\.1) + [i + 1] where !n.contains(t) { n.append(t) }; b.next = n; return (b, st)
            default: say("step_\(s.op)"); lost += 1 }
            i += 1; if stops.contains(i) { b.end = .go(i); b.next = [i]; return (b, st) } }
        return (b, st)
    }

    // MARK: shape

    private var blocks: [Int: Block] = [:], after: [Int: Int] = [:], loops: [Int: (body: Set<Int>, exit: Int?)] = [:], done = Set<Int>(), wanted = Set<Int>(), rank: [Int: Int] = [:]

    private func part(_ head: Int, _ n: Int) {
        takes = n; let first = head + 1; guard first < steps.count else { return }
        // Where stretches begin.
        var seen = Set([first]), todo = [first], starts = Set([first]), from: [Int: Int] = [:]
        while let k = todo.popLast() { let f = follow(k), s = steps[k].op; for t in f { if s == 34 || s == 35 || s == 36 || s == 66 { starts.insert(t) }; from[t, default: 0] += 1; if seen.insert(t).inserted { todo.append(t) } } }
        // Values that wait on the stack while the ways part and meet again get a name, unless every way brings the same.
        blocks = [:]; var given: [Int: [String]] = [first: []], queue = [first], meets: [Int: [(Int, [String])]] = [:], q = 0
        while q < queue.count { let k = queue[q]; q += 1; let (b, st) = run(k, starts, given[k]!); blocks[k] = b
            for t in b.next { if !st.isEmpty { meets[t, default: []].append((k, st)) }; if given[t] == nil { given[t] = from[t]! > 1 && !st.isEmpty ? st.indices.map { "t\($0)" } : st; queue.append(t) } else if given[t]!.count != st.count { lost += 1 } } }
        for (t, l) in meets where from[t]! > 1 { for (k, st) in l { blocks[k]!.lines += st.enumerated().filter { $1 != "t\($0)" }.map { "t\($0) = \($1)" } } }

        // The order to visit them, what always comes before, and what always comes after.
        var list: [Int] = [], state: [Int: Int] = [first: 0], path = [first]
        while let k = path.last { let i = state[k]!; if i < blocks[k]!.next.count { state[k] = i + 1; let t = blocks[k]!.next[i]; if state[t] == nil { state[t] = 0; path.append(t) } } else { path.removeLast(); list.append(k) } }
        let post = list; list.reverse(); rank = Dictionary(uniqueKeysWithValues: list.enumerated().map { ($1, $0) }); var before: [Int: [Int]] = [:]; for k in list { for t in blocks[k]!.next { before[t, default: []].append(k) } }
        func tree(_ order: [Int], _ up: (Int) -> [Int], _ roots: Set<Int>) -> [Int: Int] {      // -1 stands above everything
            var d: [Int: Int] = [:]; let r = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) }); for k in roots { d[k] = -1 }
            func meet(_ a: Int, _ b: Int) -> Int { var a = a, b = b; while a != b { if a == -1 || b == -1 { return -1 }; if r[a]! > r[b]! { a = d[a]! } else { b = d[b]! } }; return a }
            var more = true; while more { more = false; for k in order where !roots.contains(k) { var n: Int?; for p in up(k) where d[p] != nil { n = n.map { meet($0, p) } ?? p }; if let n, d[k] != n { d[k] = n; more = true } } }; return d
        }
        let above = tree(list, { before[$0] ?? [] }, [first]); func rules(_ a: Int, _ b: Int) -> Bool { var k = b; while k != -1 { if k == a { return true }; k = above[k] ?? -1 }; return false }
        loops = [:]; var ends = Set(list.filter { blocks[$0]!.next.isEmpty })
        for k in list { for h in blocks[k]!.next where rules(h, k) { var b = loops[h]?.body ?? [h], w = [k]; while let x = w.popLast() { if b.insert(x).inserted { w += before[x] ?? [] } }; loops[h] = (b, nil) } }
        // Loops that never end count as an end themselves.
        var out0 = ends, w = Array(ends); while let x = w.popLast() { for p in before[x] ?? [] where out0.insert(p).inserted { w.append(p) } }
        for k in list where !out0.contains(k) && blocks[k]!.next.contains(where: { loops[$0] != nil && rules($0, k) }) { ends.insert(k); w = [k]; while let x = w.popLast() { if out0.insert(x).inserted || x == k { w += (before[x] ?? []).filter { !out0.contains($0) } } } }
        after = tree(post, { blocks[$0]!.next }, ends)
        for (h, l) in loops { let e = l.body.flatMap { blocks[$0]!.next }.filter { !l.body.contains($0) }; if case .test(_, let y, let n) = blocks[h]!.end, let x = [y, n].first(where: { !l.body.contains($0) }) { loops[h]!.exit = x } else { loops[h]!.exit = e.min { rank[$0]! < rank[$1]! } } }

        wanted = []; let keep = out.count, was = jumps
        for _ in 0..<2 { out.removeLast(out.count - keep); jumps = was; done = []; write(first, nil, [], nil, 1); for k in list where !done.contains(k) && wanted.contains(k) { write(k, nil, [], nil, 1) } }
        if out.last == "    return" { out.removeLast() }
    }

    /// Writes from one stretch on until `end`. `pending` are the places that others will still write.
    private func write(_ from: Int, _ end: Int?, _ pending: Set<Int>, _ loop: Int?, _ deep: Int) {
        var k = from, end = end, first = true; let pad = String(repeating: "    ", count: min(deep, 30)); func say(_ s: String) { out.append(pad + s) }
        _ = end; while true {
            if k == end { return }
            if let l = loop, !first || k != l { if k == l { say("continue"); return }; if k == loops[l]!.exit { say("break"); return } }
            if let b = blocks[k], b.next.isEmpty, b.lines.count == 1, done.contains(k) || pending.contains(k) { say(b.lines[0]); return }
            if done.contains(k) || pending.contains(k) { wanted.insert(k); jumps += 1; say("goto at_\(steps[k].at)"); return }
            let b = blocks[k]!; if wanted.contains(k) { out.append(String(pad.dropLast(2)) + "at_\(steps[k].at):") }
            if let l = loops[k], loop != k || !first {
                let next = l.exit, more = pending.union(end.map { [$0] } ?? [])
                if b.lines.isEmpty, case .test(let c, let y, let n) = b.end, l.body.contains(y) != l.body.contains(n) { done.insert(k); let stay = l.body.contains(y); say("while (\(stay ? c : Self.not(c))) {"); write(stay ? y : n, k, more, k, deep + 1) } else { say("while (true) {"); write(k, nil, more, k, deep + 1); if out.last?.trimmingCharacters(in: .whitespaces) == "continue" { out.removeLast() } }
                say("}"); guard let next else { return }; k = next; first = false; continue
            }
            first = false; done.insert(k); for l in b.lines { say(l) }
            switch b.end {
            case .leave: return
            case .go(let t): k = t
            case .test(let c, let y, let n):
                var f = after[k].flatMap { $0 == -1 ? nil : $0 }; if let l = loop, let x = f, x != l, x != loops[l]!.exit, !loops[l]!.body.contains(x) { f = nil }; if let x = f, done.contains(x) || pending.contains(x) || x == end { if x != end, x != loop { f = nil } }
                let more = pending.union(end.map { [$0] } ?? [])
                func side(_ a: Int) -> [String] { let s = out.count; if a != f { write(a, f, more, loop, deep + 1) }; let r = Array(out[s...]); out.removeLast(out.count - s); return r }
                let yes = side(y), no = f == nil ? [] : side(n)
                if yes.isEmpty, !no.isEmpty { say("if (\(Self.not(c))) {"); out += no; say("}") }
                else { say("if (\(c)) {"); out += yes; if no.isEmpty { say("}") } else if no.count > 1, no[0].hasPrefix(pad + "    if ("), no.last == pad + "    }", !no.dropFirst().dropLast().contains(where: { $0.hasPrefix(pad + "    ") && !$0.hasPrefix(pad + "     ") && !$0.hasPrefix(pad + "    } else") }) { say("} else " + no[0].trimmingCharacters(in: .whitespaces)); out += no.dropFirst().map { String($0.dropFirst(4)) } } else { say("} else {"); out += no; say("}") } }
                guard let f else { k = n; continue }; if f == end { return }; k = f
            case .pick(let v, let cases, let other):
                var f = after[k].flatMap { $0 == -1 ? nil : $0 }; if let x = f, x != end, done.contains(x) || pending.contains(x) || (loop.map { !loops[$0]!.body.contains(x) } ?? false) { f = nil }
                let more = pending.union(end.map { [$0] } ?? []); say("switch (\(v)) {"); var told = Set<Int>()
                for (_, t) in cases where told.insert(t).inserted { say("case " + cases.filter { $0.1 == t }.map { c in abs(c.0) > 65535 ? model(UInt32(truncatingIfNeeded: c.0)).map { "`\($0)`" } ?? "\(c.0)" : "\(c.0)" }.joined(separator: ", ") + ":"); if t != f { write(t, f, more, loop, deep + 1) } }
                if other != f, !told.contains(other) { say("default:"); write(other, f, more, loop, deep + 1) }
                say("}"); guard let f else { return }; k = f
            }
            if let e = end, k == e { return }; end = end.flatMap { $0 }
        }
    }

    /// The short names the scripts use, by the number the text files know them by.
    static func words(_ lib: GameLibrary, _ e: Episode) -> [UInt32: String] {
        var out: [UInt32: String] = [:]; for f in lib.archive(e.rawValue + "common/data/cdimages/script.img") where f.key.hasSuffix(".sco") { if let s = Script(f.value.load(), lib.key) { for w in s.words() where w.text.count > 1 && w.text.count < 24 { out[joaat(w.text)] = w.text } } }; return out
    }
}
