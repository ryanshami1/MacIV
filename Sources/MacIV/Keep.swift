import SwiftUI
import UniformTypeIdentifiers

/// Where something the user made goes: on the Mac a place they pick, on an iPhone or iPad whatever they choose from the share sheet.
@MainActor enum Keep {
    #if os(macOS)
    static func place(_ name: String, _ type: UTType) -> URL? { let p = NSSavePanel(); p.allowedContentTypes = [type]; p.nameFieldStringValue = name; return p.runModal() == .OK ? p.url : nil }
    static func done(_ u: URL, show: Bool = false) { if show { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
    #else
    static func place(_ name: String, _ type: UTType) -> URL? { let d = FileManager.default.temporaryDirectory.appendingPathComponent("made"); try? FileManager.default.removeItem(at: d); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); return d.appendingPathComponent(name) }
    static func done(_ u: URL, show: Bool = false) {
        guard let s = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first, var top = s.keyWindow?.rootViewController else { return }; while let n = top.presentedViewController { top = n }
        let a = UIActivityViewController(activityItems: [u], applicationActivities: nil); a.popoverPresentationController?.sourceView = top.view; a.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1); top.present(a, animated: true)
    }
    #endif
}
