import Foundation
import Metal
import QuartzCore

/// The picture on the television sets in the game's rooms. The game draws it itself while it runs, so its models only name an empty picture. Here all sets show the same channel, from the player's own films; without those, or in i4, there is snow.
final class Telly: @unchecked Sendable {
    static let shared = Telly(); static let width = 512, height = 384
    /// The game's folder, for the films.
    var root: URL?
    let picture: MTLTexture, dark: MTLTexture
    private let queue = DispatchQueue(label: "telly", qos: .utility), lock = NSLock(); private var last = 0.0, busy = false, started = false, grain: UInt64 = 0x9E3779B97F4A7C15
    #if os(macOS)
    private var feed: TVFeed?
    #endif
    /// How many pictures were shown, for the check, and whether they come from a film.
    private(set) var shown = 0; private(set) var film = false

    private init() {
        func make(_ w: Int, _ h: Int) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false); d.usage = .shaderRead; d.storageMode = .shared; return Renderer.shared.device.makeTexture(descriptor: d)! }
        picture = make(Self.width, Self.height); dark = make(4, 4); let px = [UInt8](repeating: 0, count: 64).enumerated().map { $0.offset % 4 == 3 ? UInt8(255) : UInt8(10) }; dark.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0, withBytes: px, bytesPerRow: 16); snow()
    }
    /// What belongs where a model names an empty picture: the television, or a dark screen on computers, cash machines and the like.
    func screen(_ texture: String, on model: String) -> MTLTexture? {
        let m = model.lowercased(); if m == "cstvyscreen" { return picture }; guard texture.lowercased().contains("script_rt") else { return nil }
        return ["tv", "big_screen", "mcrylng"].contains { m.contains($0) } ? picture : dark
    }
    /// Called whenever a set is drawn. Moves the picture on when it is time.
    func seen() {
        let t = CACurrentMediaTime(); lock.lock(); let go = !busy && t - last > 1.0 / 26; if go { busy = true; last = t }; lock.unlock(); guard go else { return }
        queue.async { [self] in next(); lock.lock(); busy = false; lock.unlock() }
    }
    /// Shows the next picture at once, for the checks.
    func step() { queue.sync { next() } }
    private func next() {
        #if os(macOS)
        if !started { started = true; open() }
        if let f = feed { let p = f.look(); if let i = p.0 { put(i); shown += 1 }; if p.1 { f.seek(0) }; return }
        #endif
        snow(); shown += 1
    }
    #if os(macOS)
    private func open() {
        guard let root, let t = BinkTables(root) else { return }; let test = CommandLine.arguments.count > 1 && CommandLine.arguments[1].hasPrefix("--")
        // Somewhere in a programme, not in the adverts.
        let c = Channel.all.filter { $0.episode == .iv }.flatMap { c in c.shows.filter { $0.title != "adverts" && $0.title != "coming up" }.map { (c, $0) } }; guard let (channel, show) = test ? c.last : c.randomElement(), let f = TVFeed(root.appendingPathComponent(channel.id), t) else { return }
        f.seek(show.at + 20); feed = f; film = true
    }
    #endif
    private func put(_ i: CGImage) {
        guard let c = CGContext(data: nil, width: Self.width, height: Self.height, bitsPerComponent: 8, bytesPerRow: Self.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let p = c.data else { return }; c.interpolationQuality = .low
        c.draw(i, in: CGRect(x: 0, y: 0, width: Self.width, height: Self.height)); picture.replace(region: MTLRegionMake2D(0, 0, Self.width, Self.height), mipmapLevel: 0, withBytes: p, bytesPerRow: Self.width * 4)
    }
    private func snow() {
        var px = [UInt8](repeating: 255, count: Self.width * Self.height * 4); for y in stride(from: 0, to: Self.height, by: 2) { for x in stride(from: 0, to: Self.width, by: 2) { grain ^= grain << 13; grain ^= grain >> 7; grain ^= grain << 17; let v = UInt8(30 + grain & 127); for (a, b) in [(0, 0), (1, 0), (0, 1), (1, 1)] { let p = ((y + b) * Self.width + x + a) * 4; px[p] = v; px[p + 1] = v; px[p + 2] = v } } }
        picture.replace(region: MTLRegionMake2D(0, 0, Self.width, Self.height), mipmapLevel: 0, withBytes: px, bytesPerRow: Self.width * 4)
    }
}
