import Foundation
import simd

enum Episode: String, CaseIterable, Identifiable { case iv = "", tlad = "TLAD/", tbogt = "TBoGT/"
    var id: String { rawValue }
    var title: String { switch self { case .iv: "gta iv"; case .tlad: "lost and damned"; case .tbogt: "ballad of gay tony" } }
    var audio: String { switch self { case .iv: "pc/audio/sfx/cutscenes.rpf"; case .tlad: "TLAD/pc/audio/sfx/EP1_SFX.rpf"; case .tbogt: "TBoGT/pc/audio/sfx/EP2_SFX.rpf" } }
}

struct SoundSpan { let entry: FileEntry, name: String; let from: Double, at: Double, length: Double }
struct Cutscene: Identifiable { let id: String; let name: String; let episode: Episode; let file: CutFile
    var sound: [SoundSpan] = []; var parent: String? }

/// Everything known about one GTA IV install. This only reads; `Workshop` makes changes.
final class GameLibrary: @unchecked Sendable {
    let root: URL
    let key: GameKey
    private var img: [String: [String: FileEntry]] = [:]
    private var audio: [Episode: [String: FileEntry]] = [:]
    private(set) var cutscenes: [Cutscene] = []
    private var text: [Episode: GameText] = [:]
    private var txdParents: [String: String] = [:]
    let carColors: [SIMD3<Float>]

    #if os(macOS)
    /// Where the game usually is: Steam's folder, CrossOver bottles and Sikarugir wrappers.
    static func guesses(remembered: Bool = true) -> [URL] {
        var out: [URL] = []
        if remembered, let p = UserDefaults(suiteName: "io.github.awis13.liberty-pro-max")?.string(forKey: "GameFolder") { out.append(URL(fileURLWithPath: p)) }
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let steam = "steamapps/common/Grand Theft Auto IV/GTAIV"
        out.append(support.appendingPathComponent("Steam/" + steam))
        let bottles = support.appendingPathComponent("CrossOver/Bottles")
        for b in (try? FileManager.default.contentsOfDirectory(at: bottles, includingPropertiesForKeys: nil)) ?? [] {
            out.append(b.appendingPathComponent("drive_c/Program Files (x86)/Steam/" + steam))
        }
        for home in [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Sikarugir"), URL(fileURLWithPath: "/Applications/Sikarugir")] {
            for w in (try? FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: nil)) ?? [] where w.pathExtension == "app" {
                out.append(w.appendingPathComponent("Contents/drive_c/Program Files (x86)/Steam/" + steam))
            }
        }
        return out
    }
    #endif
    static func looksRight(_ u: URL) -> Bool {
        ["GTAIV.exe", "pc/anim/cuts.img"].allSatisfy { FileManager.default.fileExists(atPath: u.appendingPathComponent($0).path) }
    }
    static func locate(_ u: URL) -> URL? { [u, u.appendingPathComponent("GTAIV")].first(where: looksRight) }

    init(root: URL) throws {
        guard let root = Self.locate(root) else { throw ViewerError("That folder doesn't contain GTAIV.exe and pc/anim/cuts.img.") }
        self.root = root
        key = try GameKey.find(exe: root.appendingPathComponent("GTAIV.exe"), sample: root.appendingPathComponent("pc/anim/cuts.img"))
        // Paint colours
        var cols: [SIMD3<Float>] = [], inCol = false
        for l in (try? String(contentsOf: root.appendingPathComponent("common/data/carcols.dat"), encoding: .isoLatin1))?.split(whereSeparator: \.isNewline) ?? [] {
            let t = l.split(separator: "#").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if t == "col" { inCol = true; continue }; if t == "end" { if inCol { break } }
            let n = t.split(whereSeparator: { ", \t".contains($0) }).prefix(3).compactMap { Float($0) }
            if inCol, n.count == 3 { cols.append(.init(n[0], n[1], n[2]) / 255) }
        }
        carColors = cols
        for e in Episode.allCases {
            let cuts = archive(e.rawValue + "pc/anim/cuts.img"); if cuts.isEmpty { continue }
            audio[e] = (try? Archives.rpf(root.appendingPathComponent(e.audio), key)) ?? [:]
            text[e] = GameText(root.appendingPathComponent(e.rawValue + "common/text/american.gxt"))
            for (n, f) in cuts where n.hasSuffix(".cut") {
                let name = String(n.dropLast(4)), c = CutFile(f.load())
                if !c.sections.isEmpty { cutscenes.append(.init(id: e.rawValue + name, name: name, episode: e, file: c)) }
            }
        }
        cutscenes.sort { ($0.episode.rawValue.count == 0 ? "" : $0.episode == .tlad ? "1" : "2", $0.name) < ($1.episode.rawValue.count == 0 ? "" : $1.episode == .tlad ? "1" : "2", $1.name) }
        linkSound()
        for f in ["common/data/vehicles.ide", "TLAD/common/data/vehicles.ide", "TBoGT/common/data/vehicles.ide"] {
            var on = false
            for l in (try? String(contentsOf: root.appendingPathComponent(f), encoding: .isoLatin1))?.lowercased().split(whereSeparator: \.isNewline) ?? [] {
                let t = l.trimmingCharacters(in: .whitespaces); if t == "txdp" { on = true; continue }; if t == "end" { on = false }
                let w = t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }; if on, w.count == 2 { txdParents[w[0]] = w[1] }
            }
        }
    }

    private let lock = NSRecursiveLock()
    func archive(_ path: String) -> [String: FileEntry] {
        lock.lock(); defer { lock.unlock() }
        if let a = img[path] { return a }
        let u = root.appendingPathComponent(path), before = ReadFile.misses
        let a = (try? path.hasSuffix(".rpf") ? Archives.rpf(u, key) : Archives.img(u, key)) ?? [:]
        if ReadFile.misses == before { img[path] = a }; return a
    }
    /// Like `archive`, but without holding the lock while reading, so many can be read at once.
    func table(_ path: String) -> [String: FileEntry] {
        lock.lock(); if let a = img[path] { lock.unlock(); return a }; lock.unlock()
        let u = root.appendingPathComponent(path), before = ReadFile.misses
        let a = (try? path.lowercased().hasSuffix(".rpf") ? Archives.rpf(u, key) : Archives.img(u, key)) ?? [:]
        if ReadFile.misses == before { lock.lock(); img[path] = a; lock.unlock() }; return a
    }
    /// True for anything inside the game folder.
    func contains(_ u: URL) -> Bool {
        let a = root.resolvingSymlinksInPath().path.lowercased(), b = u.resolvingSymlinksInPath().path.lowercased(); return b == a || b.hasPrefix(a + "/")
    }

    // MARK: sound

    private func soundEntry(_ name: String, _ e: Episode) -> FileEntry? {
        let h = "#\(joaat(name))"; return ([e] + Episode.allCases).lazy.compactMap { self.audio[$0]?[h] }.first
    }
    /// Most scenes have a track of their own. The episodes also contain fragments of longer scenes; those use the
    /// matching stretch of the full scene's track, found by comparing section lengths and casts.
    private func linkSound() {
        var direct: [Int] = []
        for i in cutscenes.indices {
            let c = cutscenes[i]
            if let e = soundEntry(c.name, c.episode) {
                cutscenes[i].sound = [.init(entry: e, name: c.name, from: 0, at: 0, length: 1e9)]; direct.append(i)
            }
        }
        func same(_ a: CutSection, _ b: CutSection) -> Bool {
            guard abs(a.duration - b.duration) < 0.002 else { return false }
            let x = Set(a.models.map { $0.model.lowercased() }), y = Set(b.models.map { $0.model.lowercased() })
            return Double(x.intersection(y).count) >= 0.5 * Double(x.union(y).count)
        }
        var pass2: [Int] = []
        for i in cutscenes.indices where cutscenes[i].sound.isEmpty {
            let c = cutscenes[i], s = c.file.sections
            search: for d in direct {
                let p = cutscenes[d], ps = p.file.sections; guard ps.count >= s.count else { continue }
                for k in 0...(ps.count - s.count) where zip(s, ps[k...]).allSatisfy({ same($0, $1) }) {
                    cutscenes[i].sound = [.init(entry: p.sound[0].entry, name: p.name, from: ps[k].start, at: 0, length: c.file.duration)]
                    cutscenes[i].parent = p.name; break search
                }
            }
            if cutscenes[i].sound.isEmpty { pass2.append(i) }
        }
        for i in pass2 {      // named directly in the file, or put together section by section
            let c = cutscenes[i]
            if let n = c.file.sections[0].audio, let e = soundEntry(n, c.episode) { cutscenes[i].sound = [.init(entry: e, name: n, from: 0, at: 0, length: 1e9)]; continue }
            for s in c.file.sections {
                find: for d in direct { for q in cutscenes[d].file.sections where same(s, q) {
                    let x = cutscenes[d].sound[0]
                    cutscenes[i].sound.append(.init(entry: x.entry, name: x.name, from: q.start, at: s.start, length: s.duration)); break find
                } }
            }
        }
    }

    func subtitles(_ c: Cutscene) -> [(Subtitle, String)] {
        let t = text[c.episode]?.lines(c.file.textBlock) ?? [:], b = text[.iv]?.lines(c.file.textBlock) ?? [:]
        return c.file.subtitles.compactMap { s in (t[joaat(s.key)] ?? b[joaat(s.key)] ?? text[c.episode]?.find(joaat(s.key)) ?? text[.iv]?.find(joaat(s.key))).map { (s, $0) } }
    }

    /// A line of the game's own text by its label.
    /// Cars, people and weapons by the number scripts use for them.
    private(set) lazy var modelNames: [UInt32: String] = {
        var o: [UInt32: String] = [:]; for e in Episode.allCases { for a in ["pc/models/cdimages/vehicles.img", "pc/models/cdimages/componentpeds.img", "pc/models/cdimages/pedprops.img", "pc/models/cdimages/weapons.img"] { for k in archive(e.rawValue + a).keys { let n = (k as NSString).deletingPathExtension; o[joaat(n)] = n } } }; return o
    }()
    func modelName(_ h: UInt32, _ e: Episode) -> String? { modelNames[h] }
    func words(_ label: String, _ e: Episode = .iv) -> String? { let h = joaat(label); return text[e]?.find(h) ?? text[.iv]?.find(h) }

    // MARK: animation

    func clips(_ c: Cutscene, section i: Int) -> [String: AnimClip] {
        guard let f = archive(c.episode.rawValue + "pc/anim/cuts.img")[c.file.sections[i].anim.lowercased() + ".wad"], let r = Resource(f.load()) else { return [:] }
        var out: [String: AnimClip] = [:]
        for (_, o) in r.dictionary { let a = AnimClip(r, o); out[a.name.lowercased()] = a }
        return out
    }

    // MARK: models

    private func modelArchives(_ e: Episode) -> [String] {
        (e == .iv ? [e] : [e, .iv]).flatMap { x in ["pc/anim/cutsprops.img", "pc/models/cdimages/componentpeds.img", "pc/models/cdimages/vehicles.img", "pc/models/cdimages/pedprops.img", "pc/models/cdimages/" + (x == .iv ? "weapons.img" : x == .tlad ? "weapons_e1.img" : "weapons_e2.img")].map { x.rawValue + $0 } }
    }
    func find(_ file: String, _ e: Episode) -> FileEntry? { for a in modelArchives(e) { if let f = archive(a)[file] { return f } }; return nil }
    func playerFile(_ file: String, _ e: Episode) -> FileEntry? { archive(e.rawValue + "pc/models/cdimages/playerped.rpf")[file] }
    func txdParent(_ s: String) -> String? { txdParents[s] }

    enum ModelKind: String { case character, vehicle, prop, missing }
    func kind(_ m: CutModel, _ e: Episode) -> ModelKind {
        let n = m.model.lowercased(); if n == "player" { return .character }
        if find(n + ".wdd", e) != nil { return .character }; if find(n + ".wft", e) != nil { return .vehicle }
        return find(n + ".wdr", e) != nil ? .prop : .missing
    }
}
