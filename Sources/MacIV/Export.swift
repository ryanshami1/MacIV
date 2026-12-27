import SwiftUI
import UniformTypeIdentifiers
import simd

/// Writes files out of the archives. Refuses to write anywhere inside the game folder.
enum Exporter {
    static func check(_ u: URL, _ lib: GameLibrary) throws { if lib.contains(u) { throw ViewerError("That's inside the game folder. MacIV never writes there, so pick another place.") } }
    static func safe(_ s: String) -> String { let x = s.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_"); return x.hasPrefix(".") ? "_" + x : x }

    static func raw(_ items: [GameItem], to dir: URL, _ lib: GameLibrary) throws -> Int {
        try check(dir, lib); var used = Set<String>(), n = 0
        for i in items { try autoreleasepool {
            var name = safe(i.file); if !used.insert(name.lowercased()).inserted { name = safe(i.archive) + "_" + name; used.insert(name.lowercased()) }
            try i.load().write(to: dir.appendingPathComponent(name)); n += 1
        } }
        return n
    }
    static func png(_ t: TextureData, to u: URL) throws { guard let i = t.image() else { throw ViewerError("\(t.name) is in a format MacIV can't read.") }; i.write(u) }
    static func textures(_ list: [TextureData], to dir: URL, _ lib: GameLibrary) throws -> Int {
        try check(dir, lib); for t in list { try png(t, to: dir.appendingPathComponent(safe(t.name) + ".png")) }; return list.count
    }

    /// Wavefront OBJ with a material file and PNG textures, Y up.
    static func obj(_ b: ModelBundle, parts: Set<Int>?, name: String, to dir: URL, _ lib: GameLibrary) throws {
        try check(dir, lib)
        var o = "# exported by MacIV\nmtllib \(safe(name)).mtl\n", mtl = "", base = 1, mats = Set<String>(), group = 0
        func add(_ m: Mesh, _ t: simd_float4x4?, _ own: [UInt32: TextureData], _ part: String) throws {
            let tex = m.material.textures[Material.diffuse] ?? "", mat = safe(tex.isEmpty ? "plain" : tex)
            if mats.insert(mat).inserted {
                mtl += "newmtl \(mat)\nKd 1 1 1\n"
                if let d = b.texture(tex, own), let i = d.image() { i.write(dir.appendingPathComponent(mat + ".png")); mtl += "map_Kd \(mat).png\n"; if m.material.bucket != 0 { mtl += "map_d \(mat).png\n" } }
            }
            group += 1; o += "g \(part)_\(group)\nusemtl \(mat)\n"; var v = "", vt = "", vn = ""
            for x in m.vertices {
                var p = SIMD4<Float>(x.px, x.py, x.pz, 1), n = SIMD4<Float>(x.nx, x.ny, x.nz, 0); if let t { p = t * p; n = t * n }
                v += "v \(p.x) \(p.z) \(-p.y)\n"; vt += "vt \(x.u) \(1 - x.v)\n"; vn += "vn \(n.x) \(n.z) \(-n.y)\n"
            }
            o += v + vt + vn
            for i in stride(from: 0, to: m.indices.count - 2, by: 3) { let q = (0..<3).map { Int(m.indices[i + $0]) + base }; o += "f \(q[0])/\(q[0])/\(q[0]) \(q[1])/\(q[1])/\(q[1]) \(q[2])/\(q[2])/\(q[2])\n" }
            base += m.vertices.count
        }
        for p in b.parts where parts?.contains(p.id) ?? true { for m in p.meshes { try add(m, m.skinned ? nil : b.skeleton.flatMap { m.bone < $0.bind.count ? $0.bind[m.bone] : nil }, p.own, safe(p.name)) } }
        for h in b.hung { for k in h.bones { for m in h.meshes { try add(m, b.skeleton?.bind[k], [:], "wheel") } } }
        try o.write(to: dir.appendingPathComponent(safe(name) + ".obj"), atomically: true, encoding: .utf8)
        try mtl.write(to: dir.appendingPathComponent(safe(name) + ".mtl"), atomically: true, encoding: .utf8)
    }

    #if os(macOS)
    @MainActor static func pickFolder() -> URL? {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.prompt = "Export here"; p.message = "Choose a folder to export to"
        return p.runModal() == .OK ? p.url : nil
    }
    #endif
}
extension CGImage {
    /// Saves it as a PNG.
    func write(_ u: URL) { if let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.png.identifier as CFString, 1, nil) { CGImageDestinationAddImage(d, self, nil); CGImageDestinationFinalize(d) } }
}
