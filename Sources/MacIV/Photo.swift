import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Photo mode, for cutscenes and the sandbox: the scene stands still, the buttons go away, and the camera gets zoom and focus.
@MainActor final class PhotoMode: ObservableObject {
    @Published var on = false { didSet { if oldValue, !on { left?(before) } } }
    /// Puts the zoom back the way it was when photo mode ends.
    var left: ((Float) -> Void)?; private var before: Float = 50
    @Published var fov: Float = 50
    @Published var focus = Focus()
    @Published var wide = 3840
    @Published var bare = false
    @Published private(set) var note = ""
    var take: ((Int) -> CGImage?)?, name: () -> String = { "MacIV" }, guardFolder: ((URL) throws -> Void)?
    private var quiet: Task<Void, Never>?
    func say(_ s: String) { note = s; quiet?.cancel(); quiet = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { note = "" } } }
    func open(_ zoom: Float) { fov = zoom; before = zoom; bare = false; note = ""; on = true }
    /// Focuses on whatever is under a point.
    func look(_ x: Float, _ y: Float) { Lens.shared.probe = (x, y, { [weak self] m in Task { @MainActor in guard let self, m.isFinite else { return }; self.focus.at = min(200, m); if self.focus.blur == 0 { self.focus.blur = 0.4 } } }) }
    func save() {
        let p = NSSavePanel(); p.allowedContentTypes = [.png]; p.nameFieldStringValue = Exporter.safe(name()) + ".png"; guard p.runModal() == .OK, let u = p.url else { return }
        do { try write(u); say("saved \(u.lastPathComponent)") } catch { say(error.localizedDescription) }
    }
    func write(_ u: URL) throws {
        try guardFolder?(u); guard let i = take?(wide) else { throw ViewerError("The picture couldn't be drawn.") }
        guard let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw ViewerError("The picture couldn't be saved there.") }; CGImageDestinationAddImage(d, i, nil); if !CGImageDestinationFinalize(d) { throw ViewerError("The picture couldn't be saved there.") }
    }
}

/// The only thing on the picture in photo mode. H hides it too.
struct PhotoBar: View {
    @ObservedObject var photo: PhotoMode
    var body: some View {
        VStack(spacing: 8) {
            if !photo.bare {
                Text(photo.note.isEmpty ? "drag to look   W A S D to move   Q E down and up   click something to focus on it   H hides this" : photo.note).font(.plain(12)).padding(8).background(Color.black.opacity(0.65)).allowsHitTesting(false)
                HStack(spacing: 14) {
                    Text("zoom"); Scrub(value: Double(75 - photo.fov), total: 67) { photo.fov = 75 - Float($0) }.frame(width: 130).accessibilityLabel("zoom")
                    Text("blur"); Scrub(value: Double(photo.focus.blur), total: 1) { photo.focus.blur = Float($0) }.frame(width: 130).accessibilityLabel("blur")
                    Text(photo.focus.blur > 0 ? String(format: photo.focus.at < 10 ? "sharp at %.1f m" : "sharp at %.0f m", photo.focus.at) : "all sharp").foregroundStyle(Metro.dim).monospacedDigit().frame(width: 100, alignment: .leading)
                    Pivot(items: [(3840, "4K"), (7680, "8K")], pick: $photo.wide)
                    Flat(title: "save picture", icon: "camera") { photo.save() }; Round(icon: "xmark", help: "leave photo mode (esc)") { photo.on = false }
                }.font(.plain(13)).padding(.horizontal, 16).frame(height: 54).background(Metro.panel)
            }
        }.foregroundStyle(.white).padding(.bottom, 18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}
