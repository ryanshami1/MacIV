import SwiftUI
import Metal
import simd

/// Shows one effect again and again.
@MainActor final class FxStage: ObservableObject, SceneSource {
    private var orbit = OrbitCamera(); private(set) var run: FxRun?; @Published var playing = true
    func show(_ f: (FxEffect, FxBook), _ l: FxLibrary) {
        let b = FxRun(f, l, at: matrix_identity_float4x4).reach(min(6, f.0.length)); orbit.frame(center: (b.0 + b.1) / 2, radius: max(0.15, simd_distance(b.0, b.1) / 2 * 0.75)); orbit.pitch = -0.12
        run = FxRun(f, l, at: matrix_identity_float4x4, again: true); playing = true
    }
    func render(aspect: Float, dt: Double) -> SceneFrame? {
        let cam = orbit.view; var f = FrameU(); f.viewProj = cam.viewProj(aspect: aspect, near: max(0.005, orbit.distance * 0.01), far: orbit.distance * 60); f.eye = .init(cam.eye, 1); if playing { run?.step(Float(dt)) }
        return SceneFrame(frame: f, fx: run.flatMap { FxCloud([$0], from: cam.eye) })
    }
    func drag(_ dx: Float, _ dy: Float, pan: Bool) { orbit.drag(dx, dy, pan: pan) }
    func scroll(_ d: Float) { orbit.zoom(d) }
    func key(_ k: UInt16, down: Bool, shift: Bool) -> Bool { if k == 49 { if down { playing.toggle() }; return true }; return false }
}

#if os(macOS)
struct EffectPreview: View {
    @EnvironmentObject var model: AppModel
    let book: FxBook, library: FxLibrary; @StateObject private var stage = FxStage(); @State private var pick = ""; @State private var search = ""
    var body: some View {
        let names = book.effects.values.map(\.name).sorted { $0.lowercased() < $1.lowercased() }.filter { search.isEmpty || $0.lowercased().contains(search.lowercased()) }
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                SceneView(source: stage, clear: (0.2, 0.22, 0.25))
                HStack { Round(icon: stage.playing ? "pause.fill" : "play.fill", help: "play or pause (space)") { stage.playing.toggle() }
                    if let e = book.effects[pick.lowercased()] { Text(e.loops ? "goes on until the game stops it" : String(format: "%.1f s", e.length)).font(.plain(12)).foregroundStyle(Metro.dim) }; Spacer() }
            }
            VStack(alignment: .leading) { Search(hint: "effect", text: $search); ScrollView { LazyVStack(spacing: 0) { ForEach(names, id: \.self) { n in Row(title: n.replacingOccurrences(of: "_", with: " "), detail: "", on: pick == n) { show(n) } } } }; Text("\(names.count) effects").font(.plain(11)).foregroundStyle(Metro.dim) }.frame(width: 220)
        }.task { if pick.isEmpty, let n = names.first { show(n) } }
    }
    private func show(_ n: String) { guard let e = book.effects[n.lowercased()] else { return }; pick = n; stage.show((e, book), library) }
}
#endif

/// Rain around the camera. It never reaches the ground under a roof.
final class Rain {
    private struct Drop { let at: SIMD3<Float>, wide: Float, long: Float, pace: Float }
    private static let reach: Float = 15, high: Float = 18, cell: Float = 2
    private let drops: [Drop] = (0..<5200).map { _ in Drop(at: .random(in: 0...1), wide: .random(in: 0.012...0.03), long: .random(in: 0.7...1.5), pace: .random(in: 21...28)) }
    private var roofs: [SIMD2<Int32>: Float] = [:], ground: ObjectIdentifier?
    /// The picture of one streak: soft at its edges and ends.
    static let streak: MTLTexture = { let w = 8, h = 32, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false); d.usage = .shaderRead; d.storageMode = .shared; let t = Renderer.shared.device.makeTexture(descriptor: d)!
        var p = [UInt8](repeating: 255, count: w * h * 4); for y in 0..<h { for x in 0..<w { let a = sin((Float(x) + 0.5) / Float(w) * .pi) * sin((Float(y) + 0.5) / Float(h) * .pi); p[(y * w + x) * 4 + 3] = UInt8(a * 255) } }; t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: p, bytesPerRow: w * 4); return t }()
    static func amount(_ w: Weather) -> Float { w == .rain ? 0.75 : w == .lightning ? 1 : w == .drizzle ? 0.3 : 0 }
    /// The streaks at a moment. `time` only ever goes forward, so drops fall smoothly while the camera moves through them.
    func dots(_ eye: SIMD3<Float>, time: Double, _ w: Weather, over g: Ground?) -> [FxDot] {
        let n = Int(Self.amount(w) * Float(drops.count)); if n == 0 { return [] }; let id = g.map(ObjectIdentifier.init); if id != ground || roofs.count > 6000 { roofs = [:]; ground = id }
        let box = SIMD3<Float>(2 * Self.reach, 2 * Self.reach, Self.high), low = eye - SIMD3(Self.reach, Self.reach, Self.high * 0.45), slant = SIMD3<Float>(0.06, 0.03, -1); var out: [FxDot] = []; out.reserveCapacity(n)
        for d in drops.prefix(n) {
            let fallen = Float((time * Double(d.pace)).truncatingRemainder(dividingBy: Double(Self.high))) , p = d.at * box + SIMD3(0, 0, -fallen); var q = p - low; q -= box * (q / box).rounded(.down); let at = low + q
            if let g { let c = SIMD2<Int32>(Int32((at.x / Self.cell).rounded(.down)), Int32((at.y / Self.cell).rounded(.down))); let top: Float; if let r = roofs[c] { top = r } else { top = g.below([(Float(c.x) + 0.5) * Self.cell, (Float(c.y) + 0.5) * Self.cell, eye.z + 90], 200) ?? -1e9; roofs[c] = top }; if at.z < top + d.long * 0.5 { continue } }
            out.append(FxDot(at: .init(at, 0), size: .init(d.wide, d.long, 0, -4), way: .init(slant, 1), color: .init(0.85, 0.88, 0.92, 0.42), cell: .init(0, 0, 1, 1)))
        }
        return out
    }
}
