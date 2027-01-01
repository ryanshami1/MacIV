import Foundation

/// A cutscene sound track: block-interleaved 32 kHz IMA ADPCM with left/right/centre channels.
final class SoundTrack: @unchecked Sendable {
    let rate: Double, frames: Int, left: [Float], right: [Float], channels: Int
    /// Number of chunks whose decoded end state differs from the state the game stored for the next chunk (0 = perfect decode).
    let mismatches: Int
    var duration: Double { Double(frames) / rate }

    static func info(_ e: FileEntry) -> (rate: Double, duration: Double, channels: Int)? {
        let b = Blob(e.archive.read(e.offset, 0x400)), n = b.int(0x24)
        guard n > 0, n < 16 else { return nil }
        let i = 0x30 + 16 * n, r = b.short(i + 24); return r > 0 ? (Double(r), Double(b.int(i + 16)) / Double(r), n) : nil
    }

    static let step: [Int32] = [7,8,9,10,11,12,13,14,16,17,19,21,23,25,28,31,34,37,41,45,50,55,60,66,73,80,88,97,107,118,130,143,157,173,190,209,230,253,279,307,337,371,408,449,494,544,598,658,724,796,876,963,1060,1166,1282,1411,1552,1707,1878,2066,2272,2499,2749,3024,3327,3660,4026,4428,4871,5358,5894,6484,7132,7845,8630,9493,10442,11487,12635,13899,15289,16818,18500,20350,22385,24623,27086,29794,32767]
    static let shift: [Int32] = [-1, -1, -1, -1, 2, 4, 6, 8]

    init?(_ e: FileEntry, name: String) {
        guard let i = Self.info(e) else { return nil }
        let b = Blob(e.load()), n = i.channels, blocks = b.int(8), blockSize = b.int(12), dataStart = b.int(0x2C)
        let info = 0x30 + 16 * n, total = b.int(info + 16)
        guard blocks > 0, blocks < 1 << 16, blockSize > 0, total > 0, total < 1 << 28 else { return nil }
        var L = [Float](repeating: 0, count: total + 8192), R = L, bad = 0
        let names = [joaat(name + "_left"), joaat(name + "_right"), joaat(name + "_centre")]
        // Every block reserves the same header space, sized for a full block; the last one just holds fewer chunks.
        var fullChunks = 0; for q in 0..<n { fullChunks += b.int(dataStart + b.int(dataStart) + 16 * q + 4) }
        let pcmOffset = (b.int(dataStart + 8) + 8 * fullChunks + 2047) / 2048 * 2048
        for c in 0..<n {
            let ch = info + b.int(0x30 + 16 * c), stateCount = b.int(ch + 0x34)
            let st = ch + 0x38, plain = b.u32(ch + 0x1C) == 1
            // Left and right go to their own side; the centre (speech) goes to both, 3 dB down.
            let h = b.u32(0x30 + 16 * c + 8); var gl: Float = 0.707, gr: Float = 0.707
            if h == names[0] || (n == 2 && !names.contains(h) && c == 0) { gl = 1; gr = 0 }
            if h == names[1] || (n == 2 && !names.contains(h) && c == 1) { gl = 0; gr = 1 }
            if n == 1 { gl = 1; gr = 1 }
            for k in 0..<blocks {
                let base = dataStart + k * blockSize, chans = base + b.int(base), seek = base + b.int(base + 8)
                let pcm = base + pcmOffset
                let first = b.int(chans + 16 * c), chunks = b.int(chans + 16 * c + 4)
                for j in 0..<chunks {
                    let start = b.int(seek + 8 * (first + j)), si = start / 4096
                    // A few recordings are kept as they are, 1,024 samples in a piece.
                    if plain { let src = pcm + (first + j) * 2048; for q in 0..<1024 where start + q < total && src + 2 * q + 2 <= b.count { let f = Float(b.i16(src + 2 * q)) / 32768; L[start + q] += f * gl; R[start + q] += f * gr }; continue }
                    guard si < stateCount, start < total else { continue }
                    var p = Int32(b.i16(st + 3 * si)), x = Int32(min(88, b.u8(st + 3 * si + 2))), w = start
                    let src = pcm + (first + j) * 2048; guard src + 2048 <= b.count else { bad += 1; continue }
                    for q in 0..<2048 {
                        let byte = Int32(b.u8(src + q))
                        for code in [byte & 15, byte >> 4] {
                            let s = Self.step[Int(x)]; var d = s >> 3
                            if code & 1 != 0 { d += s >> 2 }; if code & 2 != 0 { d += s >> 1 }; if code & 4 != 0 { d += s }
                            p = min(32767, max(-32768, code & 8 != 0 ? p - d : p + d)); x = min(88, max(0, x + Self.shift[Int(code & 7)]))
                            let f = Float(p) / 32768
                            if w < L.count { L[w] += f * gl; R[w] += f * gr }
                            w += 1
                        }
                    }
                    if si + 1 < stateCount, j + 1 < chunks, Int32(b.i16(st + 3 * si + 3)) != p { bad += 1 }
                }
            }
        }
        left = L; right = R; rate = i.rate; frames = total; channels = n; mismatches = bad
    }
}
