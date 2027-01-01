import SwiftUI
import MetalKit
import simd

struct SceneFrame { var frame: FrameU, lights: [LightU] = [], items: [SceneItem] = [], batches: [StaticBatch] = [], city: CityLook? = nil, focus: Focus? = nil, fx: FxCloud? = nil }

/// What a 3D view shows. `render` is called once per displayed frame.
@MainActor protocol SceneSource: AnyObject {
    func render(aspect: Float, dt: Double) -> SceneFrame?
    func drag(_ dx: Float, _ dy: Float, pan: Bool)
    func scroll(_ d: Float)
    func key(_ code: UInt16, down: Bool, shift: Bool) -> Bool
    /// Pointing, from 0 to 1 across and down the view. `grab` says whether a drag moves something instead of the camera.
    func click(_ x: Float, _ y: Float)
    func grab(_ x: Float, _ y: Float) -> Bool
    func carry(_ x: Float, _ y: Float)
    func letGo()
    func undoLast()
}
extension SceneSource { func click(_ x: Float, _ y: Float) {}; func grab(_ x: Float, _ y: Float) -> Bool { false }; func carry(_ x: Float, _ y: Float) {}; func letGo() {}; func undoLast() {} }

#if os(macOS)
struct SceneView: NSViewRepresentable {
    let source: SceneSource; var clear = (0.07, 0.07, 0.08)
    func makeNSView(context: Context) -> SceneMTKView { let v = SceneMTKView(); v.source = source; apply(v); return v }
    func updateNSView(_ v: SceneMTKView, context: Context) { v.source = source; apply(v) }
    private func apply(_ v: SceneMTKView) { v.clearColor = .init(red: clear.0, green: clear.1, blue: clear.2, alpha: 1) }
}

#else
/// One finger looks or drags, two fingers slide the view, pinching goes nearer, and a tap points.
struct SceneView: UIViewRepresentable {
    let source: SceneSource; var clear = (0.07, 0.07, 0.08), tapped: (() -> Void)?
    func makeUIView(context: Context) -> SceneMTKView { let v = SceneMTKView(); v.source = source; apply(v); return v }
    func updateUIView(_ v: SceneMTKView, context: Context) { v.source = source; apply(v) }
    private func apply(_ v: SceneMTKView) { v.tapped = tapped; v.clearColor = .init(red: clear.0, green: clear.1, blue: clear.2, alpha: 1) }
}
#endif

final class SceneMTKView: MTKView, MTKViewDelegate {
    weak var source: SceneSource?
    private var last = CACurrentMediaTime()
    init() {
        super.init(frame: .zero, device: Renderer.shared.device)
        colorPixelFormat = Renderer.colorFormat; depthStencilPixelFormat = .depth32Float; clearDepth = 0; sampleCount = Renderer.samples; preferredFramesPerSecond = 60; delegate = self
        #if os(iOS)
        feel()
        #endif
    }
    required init(coder: NSCoder) { fatalError() }
    func mtkView(_ v: MTKView, drawableSizeWillChange s: CGSize) {}
    func draw(in v: MTKView) {
        let now = CACurrentMediaTime(), dt = min(0.25, now - last); last = now
        let s = drawableSize; guard s.width > 1, s.height > 1, let f = source?.render(aspect: Float(s.width / s.height), dt: dt) else { return }
        if f.city != nil { if let d = currentDrawable, let cb = Renderer.shared.queue.makeCommandBuffer() { CityRenderer.shared.draw(cb, f, to: d.texture, dt: Float(dt)); cb.present(d); cb.commit() }; return }
        if f.focus != nil { if let d = currentDrawable, let cb = Renderer.shared.queue.makeCommandBuffer() { f.draw(cb, to: d.texture, dt: Float(dt), clear: (clearColor.red, clearColor.green, clearColor.blue)); cb.present(d); cb.commit() }; return }
        guard              let p = currentRenderPassDescriptor, let d = currentDrawable, let cb = Renderer.shared.queue.makeCommandBuffer(), let e = cb.makeRenderCommandEncoder(descriptor: p) else { return }
        Renderer.shared.draw(e, frame: f.frame, lights: f.lights, items: f.items, batches: f.batches, fx: f.fx); e.endEncoding(); cb.present(d); cb.commit()
    }
    #if os(macOS)
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); DispatchQueue.main.async { [weak self] in guard let self, let w = self.window else { return }; w.makeFirstResponder(self) } }
    private var held = false, travelled: CGFloat = 0
    private func spot(_ e: NSEvent) -> (Float, Float) { let p = convert(e.locationInWindow, from: nil); return (Float(p.x / max(1, bounds.width)), Float(1 - p.y / max(1, bounds.height))) }
    override func mouseDown(with e: NSEvent) { window?.makeFirstResponder(self); travelled = 0; let p = spot(e); held = source?.grab(p.0, p.1) ?? false }
    override func mouseUp(with e: NSEvent) { let p = spot(e); if held { source?.letGo() }; if travelled < 4 { source?.click(p.0, p.1) }; held = false }
    @objc func undo(_ s: Any?) { source?.undoLast() }
    override func mouseDragged(with e: NSEvent) { travelled += abs(e.deltaX) + abs(e.deltaY); if held { if travelled >= 4 { let p = spot(e); source?.carry(p.0, p.1) }; return }; source?.drag(Float(e.deltaX), Float(e.deltaY), pan: e.modifierFlags.contains(.shift)) }
    override func rightMouseDragged(with e: NSEvent) { source?.drag(Float(e.deltaX), Float(e.deltaY), pan: true) }
    override func scrollWheel(with e: NSEvent) { source?.scroll(Float(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 1 : 10)) }
    override func magnify(with e: NSEvent) { source?.scroll(Float(e.magnification) * 200) }
    override func keyDown(with e: NSEvent) { if e.modifierFlags.contains(.command) || source?.key(e.keyCode, down: true, shift: e.modifierFlags.contains(.shift)) != true { super.keyDown(with: e) } }
    override func keyUp(with e: NSEvent) { _ = source?.key(e.keyCode, down: false, shift: e.modifierFlags.contains(.shift)) }
    #else
    var tapped: (() -> Void)?; private var held = false
    private func spot(_ g: UIGestureRecognizer) -> (Float, Float) { let p = g.location(in: self); return (Float(p.x / max(1, bounds.width)), Float(p.y / max(1, bounds.height))) }
    private func feel() {
        isMultipleTouchEnabled = true; let one = UIPanGestureRecognizer(target: self, action: #selector(drag)), two = UIPanGestureRecognizer(target: self, action: #selector(slide)); one.maximumNumberOfTouches = 1; two.minimumNumberOfTouches = 2; two.maximumNumberOfTouches = 2
        for g in [one, two, UIPinchGestureRecognizer(target: self, action: #selector(pinch)), UITapGestureRecognizer(target: self, action: #selector(tap))] { addGestureRecognizer(g) }
    }
    @objc private func drag(_ g: UIPanGestureRecognizer) {
        let d = g.translation(in: self), p = spot(g); if g.state == .began { let x = Float((g.location(in: self).x - d.x) / max(1, bounds.width)), y = Float((g.location(in: self).y - d.y) / max(1, bounds.height)); held = source?.grab(x, y) ?? false }
        if held { if g.state == .changed { source?.carry(p.0, p.1) } else if g.state == .ended || g.state == .cancelled { source?.letGo(); held = false } } else { source?.drag(Float(d.x), Float(d.y), pan: false) }; g.setTranslation(.zero, in: self)
    }
    @objc private func slide(_ g: UIPanGestureRecognizer) { let d = g.translation(in: self); source?.drag(Float(d.x), Float(d.y), pan: true); g.setTranslation(.zero, in: self) }
    @objc private func pinch(_ g: UIPinchGestureRecognizer) { source?.scroll(Float(g.scale - 1) * 200); g.scale = 1 }
    @objc private func tap(_ g: UITapGestureRecognizer) { let p = spot(g); source?.click(p.0, p.1); tapped?() }
    #endif
}

/// Fly-through camera: drag to look, WASD to move, Q/E down/up, shift for fast.
struct FreeCamera {
    var eye = SIMD3<Float>(), yaw: Float = 0, pitch: Float = 0, fov: Float = 50, pace: Float = 4, keys = Set<UInt16>(), fast = false
    static let codes: Set<UInt16> = [13, 0, 1, 2, 12, 14]
    var rotation: simd_quatf { simd_quatf(angle: yaw, axis: [0, 0, 1]) * simd_quatf(angle: pitch, axis: [1, 0, 0]) }
    mutating func start(from c: ViewCamera) {
        eye = c.eye; let f = c.rotation.act([0, 1, 0]); yaw = atan2(-f.x, f.y); pitch = asin(max(-1, min(1, f.z))); fov = max(25, min(75, c.fov)); keys = []
    }
    mutating func look(_ dx: Float, _ dy: Float) { yaw -= dx * 0.004; pitch = max(-1.55, min(1.55, pitch - dy * 0.004)) }
    mutating func move(_ dt: Float) {
        var v = SIMD3<Float>(); func on(_ k: UInt16) -> Float { keys.contains(k) ? 1 : 0 }
        v.y = on(13) - on(1); v.x = on(2) - on(0); v.z = on(14) - on(12); if v == .zero { return }
        eye += rotation.act(simd_normalize(v)) * pace * (fast ? 4 : 1) * dt
    }
    var view: ViewCamera { ViewCamera(eye: eye, rotation: rotation, fov: fov) }
}

/// Turntable camera for looking at one model.
struct OrbitCamera {
    var target = SIMD3<Float>(), distance: Float = 3, yaw: Float = 0.6, pitch: Float = -0.2, base: Float = 1
    mutating func frame(center: SIMD3<Float>, radius: Float) { target = center; base = max(0.05, radius); distance = base * 2.9 }
    mutating func drag(_ dx: Float, _ dy: Float, pan: Bool) {
        if pan { target -= rotation.act([dx, 0, -dy]) * distance * 0.0015 } else { yaw -= dx * 0.008; pitch = max(-1.5, min(1.5, pitch - dy * 0.008)) }
    }
    mutating func zoom(_ d: Float) { distance = max(base * 0.3, min(base * 12, distance * exp(-d * 0.008))) }
    var rotation: simd_quatf { simd_quatf(angle: yaw, axis: [0, 0, 1]) * simd_quatf(angle: pitch, axis: [1, 0, 0]) }
    var view: ViewCamera { ViewCamera(eye: target - rotation.act([0, distance, 0]), rotation: rotation, fov: 40) }
}
