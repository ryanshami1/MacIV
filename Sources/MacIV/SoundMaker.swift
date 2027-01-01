import AVFoundation
import Foundation

/// Writes sounds the way the game keeps them: 4 bits a sample, in pieces of 4096 samples whose starting state is stored apart.
enum SoundMaker {
    static let kinds = ["wav", "mp3", "m4a", "aac", "aif", "aiff", "caf", "flac"]

    /// Any sound macOS can read, at the speed the game wants.
    static func read(_ u: URL, rate: Double) throws -> Sound {
        guard let f = try? AVAudioFile(forReading: u), f.length > 0 else { throw ViewerError("\(u.lastPathComponent) isn't a sound MacIV can read.") }
        guard Double(f.length) / f.fileFormat.sampleRate < 1800 else { throw ViewerError("\(u.lastPathComponent) is longer than half an hour.") }
        let from = f.processingFormat, n = min(2, from.channelCount); guard let to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: n, interleaved: false), let c = AVAudioConverter(from: from, to: to), let i = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: 1 << 16), let o = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: 1 << 16) else { throw ViewerError("\(u.lastPathComponent) couldn't be converted.") }
        c.sampleRateConverterQuality = AVAudioQuality.max.rawValue; var l: [Float] = [], r: [Float] = [], done = false, wrong: Error?
        while true {
            var e: NSError?; let s = c.convert(to: o, error: &e) { _, st in
                if done { st.pointee = .endOfStream; return nil }; i.frameLength = 0; do { try f.read(into: i) } catch { if f.framePosition < f.length { wrong = error } }
                if i.frameLength == 0 { done = true; st.pointee = .endOfStream; return nil }; st.pointee = .haveData; return i }
            if let w = wrong ?? e { throw ViewerError("\(u.lastPathComponent) couldn't be read to the end: \(w.localizedDescription)") }
            if let d = o.floatChannelData { l += UnsafeBufferPointer(start: d[0], count: Int(o.frameLength)); if n > 1 { r += UnsafeBufferPointer(start: d[1], count: Int(o.frameLength)) } }
            if s == .endOfStream || s == .error || o.frameLength == 0 { break }
        }
        guard !l.isEmpty else { throw ViewerError("\(u.lastPathComponent) is empty.") }; return Sound(rate: rate, left: l, right: n > 1 ? r : l)
    }

    /// The packed samples and the state before every 4096 of them.
    static func pack(_ x: [Float]) -> (bytes: [UInt8], states: [UInt8]) {
        var s = ADPCM(predictor: Int32(max(-32768, min(32767, (x.first ?? 0) * 32767))), index: 0), out = [UInt8](repeating: 0, count: (x.count + 1) / 2), st: [UInt8] = []
        // Start with a step that suits the first samples.
        let first = zip(x.prefix(32), x.dropFirst().prefix(32)).map { abs($0 - $1) * 32767 }.max() ?? 0; s.index = Int32(SoundTrack.step.firstIndex { Float($0) >= first / 2 } ?? 88)
        for i in 0..<x.count {
            if i & 4095 == 0 { let p = UInt16(bitPattern: Int16(s.predictor)); st += [UInt8(p & 255), UInt8(p >> 8), UInt8(s.index)] }
            let want = Int32(max(-32768, min(32767, (x[i] * 32768).rounded()))), step = SoundTrack.step[Int(s.index)]; var d = want - s.predictor, c: Int32 = 0
            if d < 0 { c = 8; d = -d }; if d >= step { c |= 4; d -= step }; if d >= step >> 1 { c |= 2; d -= step >> 1 }; if d >= step >> 2 { c |= 1 }
            _ = s.next(c); out[i / 2] |= UInt8(c) << UInt8(i & 1 == 0 ? 0 : 4)
        }
        return (out, st)
    }

    private struct Writer { var d = Data()
        mutating func put<T>(_ x: T, at o: Int? = nil) { withUnsafeBytes(of: x) { b in if let o { d.replaceSubrange(o..<o + b.count, with: b) } else { d.append(contentsOf: b) } } }
        mutating func pad(_ n: Int) { while d.count % n != 0 { d.append(0) } } }

    /// Another sound in place of one in a bank. Everything around it stays.
    static func replace(_ file: Data, _ id: Int, with s: Sound) throws -> Data {
        let b = Blob(file), n = b.int(0x10), table = 0x1C + 16 * n, start = b.int(0x18); guard b.int(0) == 0x1C, id < n, table < start else { throw ViewerError("This sound file couldn't be read.") }
        let at = (0..<n).map { table + b.int(0x1C + 16 * $0) }, size = (0..<n).map { b.int(0x1C + 16 * $0 + 12) }, mono = zip(s.left, s.right).map { ($0 + $1) / 2 }, o = at[id]
        guard b.u32(o + 0x1C) != 0x200 || size[id] <= 0x38 else { throw ViewerError("This one is kept in a format MacIV can't write.") }
        var info = Data(b.slice(o, min(size[id], 0x38))), bytes: [UInt8]; func set<T>(_ x: T, _ at: Int) { withUnsafeBytes(of: x) { info.replaceSubrange(info.startIndex + at..<info.startIndex + at + $0.count, with: $0) } }
        if size[id] > 0x38 { let p = pack(mono); bytes = p.bytes; set(UInt32(p.bytes.count), 0xC); set(UInt32(mono.count), 0x28); set(UInt32(p.states.count / 3), 0x34); info += p.states }
        else { bytes = mono.flatMap { let v = UInt16(bitPattern: Int16(max(-32768, min(32767, ($0 * 32767).rounded())))); return [UInt8(v & 255), UInt8(v >> 8)] }; set(UInt32(bytes.count), 0xC) }
        set(UInt32(mono.count), 0x10); if b.u32(o + 0x14) != .max { set(UInt32(min(b.int(o + 0x14), 0)), 0x14) }

        // The sounds lie behind the tables, each starting at a multiple of 2048.
        let places = Set((0..<n).map { b.int(at[$0]) }).sorted(), end = b.count - start; var data = Data(), moved: [Int: Int] = [:]
        func room() -> Int { while data.count % 2048 != 0 { data.append(0) }; return data.count }
        for (k, p) in places.enumerated() where (0..<n).contains(where: { b.int(at[$0]) == p && ($0 != id && at[$0] != o) }) { moved[p] = room(); data += b.slice(start + p, (k + 1 < places.count ? places[k + 1] : end) - p) }
        let mine = room(); data += bytes; _ = room()
        var w = Writer(d: Data(b.slice(0, table))), put: [Int: Int] = [:]
        for i in 0..<n { if put[at[i]] == nil { put[at[i]] = w.d.count - table; var x = at[i] == o ? info : Data(b.slice(at[i], size[i])); let p = UInt64(at[i] == o ? mine : moved[b.int(at[i])]!); withUnsafeBytes(of: p) { x.replaceSubrange(x.startIndex..<x.startIndex + 8, with: $0) }; w.d += x }
            w.put(UInt32(put[at[i]]!), at: 0x1C + 16 * i); if at[i] == o { w.put(UInt32(info.count), at: 0x1C + 16 * i + 12) } }
        w.put(UInt32(w.d.count), at: 8); w.pad(2048); w.put(UInt32(w.d.count), at: 0x18); return w.d + data
    }

    /// The game sets aside a fixed room in memory for every sound file, and stops when one doesn't fit. This makes the room as big as a changed file needs, in the text of `waveslots.xml`. Nothing when it fits already.
    static let rooms = "pc/audio/config/waveslots.xml", most = 24 << 20
    static func room(_ text: String, for name: String, was: Data, now: Data) throws -> String? {
        let head = Blob(now).int(0x18), before = Blob(was).int(0x18); guard Blob(now).int(0) == 0x1C else { return nil } // songs are read bit by bit
        guard now.count <= max(was.count, 2048) + most else { throw ViewerError("This sound is too long for \(name): the game keeps all of it in memory.") }
        var out = text, from = text.startIndex, any = false; let mark = "\\" + name.lowercased() + "<", alone = text.lowercased().contains(mark)
        func number(_ tag: String, _ r: Range<String.Index>) -> (Range<String.Index>, Int)? { guard let a = out.range(of: "<\(tag) value=\"", range: r), let b = out.range(of: "\"", range: a.upperBound..<r.upperBound), let n = Int(out[a.upperBound..<b.lowerBound]) else { return nil }; return (a.upperBound..<b.lowerBound, n) }
        while let a = out.range(of: "<Slot>", range: from..<out.endIndex), let b = out.range(of: "</Slot>", range: a.upperBound..<out.endIndex) {
            let slot = out[a.upperBound..<b.lowerBound], length = out.distance(from: a.upperBound, to: b.lowerBound), start = out.distance(from: out.startIndex, to: a.upperBound); var grown = 0
            // A file with a room of its own only needs that one; the others share rooms, so every one that it fitted in so far has to do.
            let own = slot.lowercased().contains(mark), shared = !alone && slot.contains(">BANK<") && !slot.contains("<StaticBank"), r = a.upperBound..<b.lowerBound
            if own || shared, let size = number("Size", r), let top = number("MaxHeaderSize", r), own || (size.1 >= was.count && top.1 >= before) {
                for (tag, old, need) in [("Size", size.1, now.count), ("MaxHeaderSize", top.1, head)] where old < need { let i = out.index(out.startIndex, offsetBy: start), j = out.index(i, offsetBy: length + grown); if let n = number(tag, i..<j) { let v = String((need + 2047) / 2048 * 2048); grown += v.count - out.distance(from: n.0.lowerBound, to: n.0.upperBound); out.replaceSubrange(n.0, with: v); any = true } } }
            from = out.index(out.startIndex, offsetBy: start + length + grown) }
        return any ? out : nil
    }
    /// The same, ready to go in along with the sound.
    static func room(_ lib: GameLibrary, for name: String, was: Data, now: Data) throws -> [Write] {
        guard let d = lib.now(Write(archive: nil, name: rooms, data: nil)), let t = String(data: d, encoding: .isoLatin1), let n = try room(t, for: name, was: was, now: now), let x = n.data(using: .isoLatin1) else { return [] }; return [Write(archive: nil, name: rooms, data: x)]
    }

    /// Another sound in place of a long one: a song, a scene's sound.
    static func replace(track file: Data, name: String, with s: Sound) throws -> Data {
        let b = Blob(file), n = b.int(0x24), blocks = b.int(8), size = b.int(12), ds = b.int(0x2C), infos = 0x30 + 16 * n; guard n > 0, n < 16, blocks > 0, size > 0, ds + blocks * size <= b.count + size else { throw ViewerError("This sound file couldn't be read.") }
        guard b.u32(infos + b.int(0x30) + 0x1C) != 1 else { throw ViewerError("This recording is kept in a way MacIV can't replace yet.") }
        let hash = (0..<n).map { b.u32(0x30 + 16 * $0 + 8) }, l = hash.firstIndex(of: joaat(name + "_left")) ?? 0, r = hash.firstIndex(of: joaat(name + "_right")) ?? (n > 1 ? l == 1 ? 0 : 1 : 0), total = s.left.count, silent = [Float](repeating: 0, count: total)
        let packed = (0..<n).map { c in pack(n == 1 ? zip(s.left, s.right).map { ($0 + $1) / 2 } : c == l ? s.left : c == r ? s.right : silent) }, parts = (total + 4095) / 4096
        func head(_ m: Int) -> Int { (0x18 + 16 * n + 8 * n * m + 2047) / 2048 * 2048 }
        var most = 1; while head(most + 1) + n * (most + 1) * 2048 <= size { most += 1 }; if n == 2 { most = min(most, 123) }; if blocks > 1 { most = min(most, b.int(ds + b.int(ds) + 4)) }
        let count = (parts + most - 1) / most; guard head(most) + n * most * 2048 <= size else { throw ViewerError("This sound file couldn't be read.") }
        // The table of contents, with whatever the game keeps between the channels and the list of blocks.
        var w = Writer(d: Data(b.slice(0, infos))); for c in 0..<n { let o = infos + b.int(0x30 + 16 * c); w.put(UInt32(w.d.count - infos), at: 0x30 + 16 * c); w.put(UInt32(0x38 + packed[c].states.count), at: 0x30 + 16 * c + 12); let at = w.d.count; w.d += b.slice(o, 0x38); w.put(UInt32(packed[c].bytes.count), at: at + 0xC); w.put(UInt32(total), at: at + 0x10); w.put(UInt32(total), at: at + 0x28); w.put(UInt32(parts), at: at + 0x34); w.d += packed[c].states }
        let extra = b.int(0x1C), list = b.int(0), kept = b.int(0x28) > 0 && extra < list && list < ds ? Data(b.slice(extra, list - extra)) : Data()
        w.put(UInt32(w.d.count), at: 0x1C); w.d += kept; w.put(UInt32(w.d.count), at: 0); for k in 0..<count { w.put(UInt32(k * most * 4096)); w.put(UInt32(s.rate)) }
        w.d += Data(count: 8); w.pad(2048); w.put(UInt32(count), at: 8); w.put(UInt32(w.d.count), at: 0x2C)
        for k in 0..<count { let from = w.d.count, m = min(most, parts - k * most), seek = 0x18 + 16 * n; for x in [0x18, 0, seek, 0, seek, 0] { w.put(UInt32(x)) }
            for c in 0..<n { for x in [c * m, m, 0, min(total, (k * most + m) * 4096) - k * most * 4096] { w.put(UInt32(x)) } }
            for _ in 0..<n { for j in 0..<m { let a = (k * most + j) * 4096; w.put(UInt32(a)); w.put(UInt32(min(total, a + 4096) - 1)) } }
            w.d += Data(count: from + head(most) - w.d.count)
            for c in 0..<n { let a = k * most * 2048, e = min(packed[c].bytes.count, a + m * 2048); w.d += packed[c].bytes[a..<e]; w.d += Data(count: m * 2048 - (e - a)) }
            w.d += Data(count: from + size - w.d.count) }
        return w.d
    }
}
