import Network
import SwiftUI

/// Gives the game's files to i4 on an iPhone or iPad. Nothing is ever changed through it, and only the files i4 uses can be asked for.
@MainActor final class Share: ObservableObject {
    enum Phase: Equatable { case off, starting, on, failed(String) }
    @Published private(set) var phase = Phase.off
    @Published private(set) var code: String
    @Published private(set) var guests = 0
    private var listener: NWListener?, desk: Desk?, turn = 0
    private static var tests: Bool { CommandLine.arguments.contains("--unsaved") }
    /// Goes on again by itself the next time MacIV opens.
    var wanted: Bool { !Self.tests && UserDefaults.standard.bool(forKey: "i4On") }
    init(code c: String? = nil) { let d = UserDefaults.standard; if let c { code = c } else if let c = d.string(forKey: "i4Code"), c.count == 8 { code = c } else { code = Wire.newCode(); if !Self.tests { d.set(code, forKey: "i4Code") } } }

    func start(_ lib: GameLibrary) {
        stop(keep: true); phase = .starting; if !Self.tests { UserDefaults.standard.set(true, forKey: "i4On") }; turn += 1; let t = turn, code = code, name = Host.current().localizedName ?? "Mac"
        Task { let (d, p) = await Task.detached(priority: .userInitiated) { (Desk(lib, name), Wire.parameters(code)) }.value; guard t == turn else { return }; desk = d; listen(p, t, Wire.port) }
    }
    private func listen(_ p: NWParameters, _ t: Int, _ port: UInt16?) {
        do {
            p.allowLocalEndpointReuse = true; let l = try port.map { try NWListener(using: p, on: NWEndpoint.Port(rawValue: $0)!) } ?? NWListener(using: p); l.service = .init(name: desk?.name, type: Wire.service)
            l.stateUpdateHandler = { [weak self] s in Task { @MainActor in guard let self, t == self.turn else { return }; switch s {
                case .ready: self.phase = .on
                case .failed(let e): l.cancel(); if port != nil { self.listen(p, t, nil) } else { self.phase = .failed(e.localizedDescription) }   // the usual port is taken: any other will do
                default: break } } }
            l.newConnectionHandler = { [weak self, desk] c in guard let desk else { c.cancel(); return }; desk.serve(c) { n in Task { @MainActor in if t == self?.turn { self?.guests = n } } } }
            l.start(queue: .global(qos: .userInitiated)); listener = l
        } catch { phase = .failed(error.localizedDescription) }
    }
    func stop(keep: Bool = false) { turn += 1; listener?.cancel(); listener = nil; desk?.close(); desk = nil; guests = 0; phase = .off; if !keep, !Self.tests { UserDefaults.standard.set(false, forKey: "i4On") } }
    /// Whoever has the old one can't get in any more.
    func renew(_ lib: GameLibrary) { code = Wire.newCode(); if !Self.tests { UserDefaults.standard.set(code, forKey: "i4Code") }; if phase != .off { start(lib) } }
    var port: UInt16? { listener?.port?.rawValue }
    /// This Mac's own addresses, for networks where i4 can't find it by name.
    nonisolated static func addresses() -> [String] {
        var out: [String] = [], first: UnsafeMutablePointer<ifaddrs>?; guard getifaddrs(&first) == 0 else { return [] }; defer { freeifaddrs(first) }
        for p in sequence(first: first, next: { $0?.pointee.ifa_next }) { guard let i = p?.pointee, let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), String(cString: i.ifa_name).hasPrefix("en") else { continue }
            var h = [CChar](repeating: 0, count: Int(NI_MAXHOST)); if getnameinfo(a, socklen_t(a.pointee.sa_len), &h, socklen_t(h.count), nil, 0, NI_NUMERICHOST) == 0 { out.append(String(cString: h)) } }
        return out.filter { !$0.hasPrefix("169.254.") }
    }
}

/// Answers what i4 asks for.
private final class Desk: @unchecked Sendable {
    let name: String; private let live: LiveReader, root: URL, files: [String: Wire.File], listing: Data
    private let lock = NSLock(), work = DispatchQueue(label: "i4 files", qos: .userInitiated, attributes: .concurrent); private var open: [String: (file: ReadFile, stamp: Int)] = [:], lines: [ObjectIdentifier: (NWConnection, String)] = [:], closed = false

    init(_ g: GameLibrary, _ n: String) {
        let r = g.root; root = r; name = n; live = LiveReader(g); let l = Self.list(r); files = Dictionary(l.map { ($0.path, $0) }) { a, _ in a }; listing = (try? JSONEncoder().encode(Wire.Listing(name: n, files: l))) ?? Data()
    }
    static func look(_ u: URL) -> (size: Int, stamp: Int)? { var s = stat(); guard lstat(u.path, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { return nil }; return (Int(s.st_size), Int(s.st_mtimespec.tv_sec)) }
    /// The archives, and the loose files i4 reads. Films, manuals and programs stay out, except GTAIV.exe, which i4 needs to open the archives, as MacIV does.
    static func list(_ root: URL) -> [Wire.File] {
        let loose: Set<String> = ["ide", "ipl", "wpl", "dat", "dat15", "dat16", "zon"]; var out: [Wire.File] = []
        for p in FileManager.default.enumerator(atPath: root.path)?.compactMap({ $0 as? String }) ?? [] {
            let l = p.lowercased(), e = (l as NSString).pathExtension; guard e == "img" || e == "rpf" || l == "gtaiv.exe" || l.hasSuffix("common/text/american.gxt") || l.hasSuffix("textures/radio_hud_colored.wtd") || ["blips", "loadingscreens", "pdbstory", "policecomputer", "policedb", "pdbmostwantedeast", "pdbmostwantedmh", "pdbmostwantednj"].contains(where: { l == "pc/textures/\($0).wtd" }) || l.hasSuffix("textures/radio_hud_colored_eflc.wtd") || (loose.contains(e) && (l.contains("common/") || l.contains("pc/"))) else { continue }
            if l.hasPrefix(".maciv-") || l.hasPrefix("movies/") || l.contains("/movies/") { continue }; if let s = look(root.appendingPathComponent(p)) { out.append(.init(path: p, size: s.size, stamp: s.stamp)) }
        }
        return out.sorted { $0.path < $1.path }
    }
    func serve(_ c: NWConnection, _ told: @escaping @Sendable (Int) -> Void) {
        let id = ObjectIdentifier(c); func count() -> Int { Set(lines.values.map(\.1)).count }
        c.stateUpdateHandler = { [self] s in switch s {
            case .ready: var who = "?"; if case .hostPort(let h, _) = c.endpoint { who = "\(h)" }; lock.lock(); let shut = closed; if !shut { lines[id] = (c, who) }; let n = count(); lock.unlock(); if shut { c.cancel() } else { told(n); next(c) }
            case .failed, .cancelled: lock.lock(); lines[id] = nil; let n = count(); lock.unlock(); c.stateUpdateHandler = nil; c.cancel(); told(n)
            default: break } }
        c.start(queue: work)
    }
    func close() { lock.lock(); closed = true; let l = lines.values.map(\.0); open = [:]; lock.unlock(); for c in l { c.cancel() } }
    private func next(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 4, maximumLength: 4) { [self] d, _, _, e in guard let d, d.count == 4, e == nil, case let n = Int(Wire.number(d)), n > 0, n < 4096 else { c.cancel(); return }
            c.receive(minimumIncompleteLength: n, maximumLength: n) { [self] d, _, _, e in guard let d, d.count == n, e == nil, let a = try? JSONDecoder().decode(Wire.Ask.self, from: d) else { c.cancel(); return }
                let r = answer(a); c.send(content: r.map { Wire.number(UInt32($0.count)) + $0 } ?? Wire.number(Wire.refused), completion: .contentProcessed { [self] e in if e == nil { next(c) } else { c.cancel() } }) } }
    }
    private func answer(_ a: Wire.Ask) -> Data? {
        guard let p = a.path else { return listing }; if p == Wire.live { return try? JSONEncoder().encode(live.now()) }
        // Only names from the list are looked up, so a made-up path leads nowhere.
        guard let f = files[p], a.stamp == f.stamp, a.at >= 0, a.size > 0, a.size <= Wire.most, a.at <= f.size - a.size else { return nil }; let u = root.appendingPathComponent(p); guard let now = Self.look(u), now.size == f.size, now.stamp == f.stamp else { return nil }
        lock.lock(); var r = open[p]?.file; if r == nil { r = try? ReadFile(u); if let r { open[p] = (r, f.stamp) } }; lock.unlock(); guard let d = r?.read(a.at, a.size), d.count == a.size else { return nil }; return d
    }
}

/// The page for i4: turn sharing on, and read out the code.
/// For tests: `--companion <part>` shows here what i4 would show, so that it can be checked on a Mac.
private struct CompanionCheck: View {
    let part: CompanionView.Part, reader: LiveReader; @StateObject private var map: RadarMap; @State private var live = Live(); @State private var came = Date()
    init(_ p: String, _ lib: GameLibrary) { part = .init(rawValue: p) ?? .map; reader = LiveReader(lib); _map = StateObject(wrappedValue: RadarMap(lib)) }
    var body: some View { CompanionView(live: live, came: came, map: map, part: part).padding(.horizontal, 20).task { while !Task.isCancelled { let l = reader.now(); if l != live { live = l; came = Date() }; try? await Task.sleep(for: .seconds(1)) } } }
}

struct I4Page: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var share: Share
    var body: some View {
        if let i = CommandLine.arguments.firstIndex(of: "--companion"), i + 1 < CommandLine.arguments.count { CompanionCheck(CommandLine.arguments[i + 1], model.lib) } else { page }
    }
    private var page: some View {
        ScrollView { VStack(alignment: .leading, spacing: 18) {
            Text("MacIV on your iPhone and iPad").font(.light(30))
            Text("i4 plays the cutscenes and opens the city on an iPhone or iPad, with the game files from this Mac. Turn this on, open i4 on the same Wi-Fi, pick this Mac and type the code. While you play in Liberty Pro Max, its companion page shows a live map and your stats.").foregroundStyle(Metro.dim).frame(maxWidth: 620, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                switch share.phase {
                case .off, .failed: Flat(title: "turn on", icon: "antenna.radiowaves.left.and.right", color: Metro.emerald) { share.start(model.lib) }
                case .starting: Text("starting").foregroundStyle(Metro.dim)
                case .on: Flat(title: "turn off", icon: "stop.fill", color: Metro.faint) { share.stop() } }
                Flat(title: "new code", icon: "arrow.clockwise", color: Metro.faint) { share.renew(model.lib) }.help("devices with the old code have to type the new one")
            }
            if case .failed(let w) = share.phase { Text("That didn't work: \(w)").foregroundStyle(Metro.orange) }
            if share.phase == .on {
                VStack(alignment: .leading, spacing: 4) { Text(Wire.shown(share.code)).font(.system(size: 58, weight: .thin)).monospaced().textSelection(.enabled).accessibilityLabel("code " + share.code.map(String.init).joined(separator: " ")); Text(share.guests == 0 ? "waiting for i4" : share.guests == 1 ? "1 device is connected" : "\(share.guests) devices are connected").foregroundStyle(Metro.dim) }.padding(20).frame(maxWidth: 620, alignment: .leading).background(Metro.cobalt)
                let a = Share.addresses(); if !a.isEmpty { Text("If i4 can't find this Mac, type its address: " + a.map { $0 + (share.port.map { $0 == Wire.port ? "" : ":\($0)" } ?? "") }.joined(separator: " or ")).font(.plain(12)).foregroundStyle(Metro.dim).textSelection(.enabled) }
            }
            InstallerView(installer: model.installer).padding(.top, 14)
            Text("Only on your own network, only with the code, and i4 can't change anything on this Mac. MacIV has to stay open while i4 gets files; what i4 has kept works without it.").font(.plain(12)).foregroundStyle(Metro.dim).frame(maxWidth: 620, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }.font(.plain(14)).foregroundStyle(.white).padding(.horizontal, 28).padding(.bottom, 30).frame(maxWidth: .infinity, alignment: .leading) }
    }
}
