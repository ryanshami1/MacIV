import SwiftUI

/// Puts i4, and Liberty Pro Max if wanted, on an iPhone or iPad, by running the scripts in the i4 folder that comes inside MacIV.
@MainActor final class Installer: ObservableObject {
    struct Device: Identifiable, Hashable, Sendable { let id: String, name: String, model: String, kind: String, ready: Bool }
    enum Phase: Equatable { case idle, working, done, failed(String) }
    @Published private(set) var devices: [Device] = []
    @Published private(set) var looked = false
    @Published var pick: String?
    /// Whether the playable game goes along too.
    @Published var game = false
    @Published private(set) var phase = Phase.idle
    @Published private(set) var step = ""
    /// How far the step is, when it says so.
    @Published private(set) var part: Double?
    @Published private(set) var began = Date()
    /// Whether the apps are renewed by themselves.
    @Published private(set) var renews = Renewal.on
    @Published private(set) var trouble: String?
    func renew(_ on: Bool) { do { try Renewal.set(on); trouble = nil } catch { trouble = error.localizedDescription }; renews = Renewal.on }
    private var job: Process?, turn = 0, awake: NSObjectProtocol?
    /// Closing MacIV ends an installation too, instead of leaving it running unseen.
    init() { NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } } }
    var chosen: Device? { devices.first { $0.id == pick } ?? devices.first }

    /// The scripts and i4's source: inside the app, or next to it when it runs from its own project.
    static let source: URL? = [Bundle.main.resourceURL?.appendingPathComponent("source/i4"), URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("i4")].compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("install.sh").path) }

    func look() async { let d = await Task.detached(priority: .utility) { Self.connected() }.value; if d != devices { devices = d }; looked = true }
    nonisolated private static func connected() -> [Device] {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("maciv-devices-\(UUID().uuidString).json"), p = Process(); defer { try? FileManager.default.removeItem(at: u) }
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun"); p.arguments = ["devicectl", "list", "devices", "--json-output", u.path]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; guard (try? p.run()) != nil else { return [] }; p.waitUntilExit()
        guard let d = try? Data(contentsOf: u) else { return [] }; return read(d)
    }
    /// The real iPhones and iPads in what Xcode's tool tells.
    nonisolated static func read(_ d: Data) -> [Device] {
        guard let all = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["result"] as? [String: Any], let l = all["devices"] as? [[String: Any]] else { return [] }
        return l.compactMap { x in
            guard let h = x["hardwareProperties"] as? [String: Any], h["reality"] as? String == "physical", let id = h["udid"] as? String, let kind = h["deviceType"] as? String, kind == "iPhone" || kind == "iPad" else { return nil }
            let p = x["deviceProperties"] as? [String: Any], c = x["connectionProperties"] as? [String: Any]; guard c?["tunnelState"] as? String != "unavailable" else { return nil }
            return Device(id: id, name: p?["name"] as? String ?? kind, model: h["marketingName"] as? String ?? kind, kind: kind, ready: p?["developerModeStatus"] as? String != "disabled")
        }
    }

    func start(_ root: URL) {
        guard phase != .working, let s = Self.source, let d = chosen else { return }; phase = .working; step = ""; began = Date(); turn += 1; let t = turn, both = game && d.kind == "iPhone"; awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "installing i4")
        Task {
            var wrong = await run(s.appendingPathComponent("install.sh"), [], d.id, t)
            if wrong == nil, both, t == turn { wrong = await run(s.appendingPathComponent("liberty-pro-max/install.sh"), [root.path], d.id, t) }
            guard t == turn else { return }; part = nil; phase = wrong.map { .failed($0) } ?? .done; rest()
        }
    }
    /// Ends the running script and everything it started. What is finished already is kept for the next time.
    func stop() { guard phase == .working else { return }; turn += 1; phase = .idle; part = nil; if let j = job, j.isRunning { let id = j.processIdentifier; Self.end(id) }; job = nil; rest() }
    /// Lets the Mac sleep again.
    private func rest() { if let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil } }
    nonisolated private static func end(_ id: Int32) { for i in family(id) { kill(i, SIGTERM) } }
    /// A program and all that it started.
    nonisolated private static func family(_ id: Int32) -> [Int32] {
        var all = [id], k = 0; while k < all.count { var n = [Int32](repeating: 0, count: 256); let c = proc_listchildpids(all[k], &n, Int32(n.count * 4)); if c > 0 { all += n.prefix(Int(c)).filter { $0 > 0 } }; k += 1 }; return all
    }
    /// Runs one script and follows what it says. Gives back what went wrong, or nil.
    private func run(_ u: URL, _ a: [String], _ device: String, _ t: Int) async -> String? {
        let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = [u.path] + a; p.environment = ProcessInfo.processInfo.environment.merging(["DEVICE": device]) { $1 }; p.standardOutput = pipe; p.standardError = pipe; p.standardInput = FileHandle.nullDevice; p.qualityOfService = .utility
        do { try p.run() } catch { return error.localizedDescription }; job = p; var wrong: String?, last = ""
        do { for try await l in pipe.fileHandleForReading.bytes.lines { guard t == turn else { break }
            if l.hasPrefix("==> ") { step = String(l.dropFirst(4)); part = nil } else if l.hasPrefix("error: ") { wrong = String(l.dropFirst(7)) } else { if let x = Self.share(l) { part = x }; if !l.trimmingCharacters(in: .whitespaces).isEmpty { last = l } } } } catch {}
        guard t == turn else { return nil }; let code = await Task.detached { p.waitUntilExit(); return p.terminationStatus }.value; return code == 0 ? nil : wrong ?? (last.isEmpty ? "It stopped without saying why." : String(last.prefix(300)))
    }
    /// How much is done, from lines like "[12/780] Building" and "ok 8% 1925/22547 MB".
    nonisolated static func share(_ l: String) -> Double? {
        if l.hasPrefix("ok "), let e = l.firstIndex(of: "%"), let n = Double(l[l.index(l.startIndex, offsetBy: 3)..<e]) { return n / 100 }
        guard l.hasPrefix("["), let e = l.firstIndex(of: "]") else { return nil }; let w = l[l.index(after: l.startIndex)..<e].split(separator: "/").compactMap { Double($0) }; return w.count == 2 && w[1] > 0 ? w[0] / w[1] : nil
    }
}

/// Renews the apps before their 7 days are over, as AltStore does: macOS runs the script renew.sh every three hours, also while MacIV is closed.
enum Renewal {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MacIV/i4"), label = "app.maciv.renew"
    static var plist: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(label).plist") }
    static var on: Bool { FileManager.default.fileExists(atPath: plist.path) }
    /// Until when an app on a device opens, as the scripts noted it.
    static func until(_ app: String, _ device: String) -> Date? { (try? String(contentsOf: folder.appendingPathComponent("\(device).\(app)"), encoding: .utf8)).flatMap { TimeInterval($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil } }
    /// The scripts and i4's source in a place of their own, so that MacIV can be moved, and in the newest version.
    static func copy() throws {
        guard let s = Installer.source else { return }; let f = FileManager.default, to = folder.appendingPathComponent("source"), new = folder.appendingPathComponent("source-new"); try f.createDirectory(at: folder, withIntermediateDirectories: true); try? f.removeItem(at: new); try f.createDirectory(at: new.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        let up = s.deletingLastPathComponent(); try f.copyItem(at: s, to: new.appendingPathComponent("i4")); try f.copyItem(at: up.appendingPathComponent("Sources/MacIV"), to: new.appendingPathComponent("Sources/MacIV")); try? f.removeItem(at: to); try f.moveItem(at: new, to: to)
    }
    static func set(_ on: Bool) throws {
        launchctl(["bootout", "gui/\(getuid())/\(label)"]); guard on else { try? FileManager.default.removeItem(at: plist); return }
        try copy(); let log = folder.appendingPathComponent("renew.log").path, p: [String: Any] = ["Label": label, "ProgramArguments": ["/bin/zsh", "-c", "exec /bin/zsh \"$0\" > \"$1\" 2>&1", folder.appendingPathComponent("source/i4/renew.sh").path, log], "StartInterval": 10800, "RunAtLoad": true, "ProcessType": "Background", "LowPriorityIO": true]
        try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true); try PropertyListSerialization.data(fromPropertyList: p, format: .xml, options: 0).write(to: plist)
        if launchctl(["bootstrap", "gui/\(getuid())", plist.path]) != 0 { try? FileManager.default.removeItem(at: plist); throw CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: "macOS didn't accept it. Look in System Settings, General, Login Items."]) }
    }
    @discardableResult private static func launchctl(_ a: [String]) -> Int32 { let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = a; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; guard (try? p.run()) != nil else { return -1 }; p.waitUntilExit(); return p.terminationStatus }
}

extension Installer {
    /// --installer: reads the lines the scripts write, stops an installation halfway, then does a whole one of i4 on the connected device.
    static func check() async {
        func say(_ ok: Bool, _ s: String) { print(ok ? "ok   " : "WRONG", s) }
        say(share("[390/780] Building CXX object") == 0.5, "half of a build"); say(share("ok 8% 1925/22547 MB") == 0.08, "8% of a copy"); say(share("[x] y") == nil && share("ok") == nil && share("[1/0]") == nil, "other lines")
        let i = Installer(); await i.look(); say(!i.devices.isEmpty, "\(i.devices.count) device(s), \(i.chosen?.model ?? "none")"); guard i.chosen != nil else { return }
        let none = URL(fileURLWithPath: "/"); i.start(none); while i.phase == .working, i.step != "Building i4" { try? await Task.sleep(for: .milliseconds(100)) }; try? await Task.sleep(for: .seconds(1))
        let at = i.step, id = i.job?.processIdentifier ?? 0, all = family(id); i.stop(); try? await Task.sleep(for: .seconds(3))
        say(i.phase == .idle && all.count > 1 && all.allSatisfy { kill($0, 0) != 0 }, "stopped at \(at), with all \(all.count) programs"); i.start(none); var seen: [String] = []
        while i.phase == .working { if seen.last != i.step { seen.append(i.step) }; try? await Task.sleep(for: .milliseconds(100)) }
        say(i.phase == .done, "\(i.phase): \(seen.joined(separator: " > "))")
    }
}

/// The part of the i4 page that installs it.
struct InstallerView: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var installer: Installer
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("put i4 on your device").font(.light(26))
            if Installer.source == nil { hint("This copy of MacIV came without i4's files. Get the newest one from GitHub.") }
            else if case .working = installer.phase { working }
            else {
                if installer.devices.isEmpty { hint(installer.looked ? "Connect your iPhone or iPad with a cable, unlock it and tap Trust. This needs Xcode, with your Apple account signed in." : "looking for your iPhone or iPad") }
                else {
                    HStack(spacing: 8) { ForEach(installer.devices) { d in let on = installer.chosen == d
                        Button { installer.pick = d.id } label: { HStack(spacing: 10) { Image(systemName: d.kind == "iPad" ? "ipad" : "iphone").font(.system(size: 26, weight: .light)); VStack(alignment: .leading, spacing: 1) { Text(d.name).font(.plain(15)); Text(d.model).font(.plain(12)).opacity(0.75) } }.padding(.horizontal, 14).frame(height: 58).background(on ? Metro.cobalt : Metro.faint) }.buttonStyle(Press()).accessibilityAddTraits(on ? .isSelected : []) } }
                    if let d = installer.chosen {
                        if !d.ready { hint("Turn on Developer Mode on it first: Settings, Privacy & Security, Developer Mode.") }
                        if d.kind == "iPhone" { Button { installer.game.toggle() } label: { HStack(alignment: .top, spacing: 12) {
                            ZStack { Rectangle().stroke(.white, lineWidth: 1.5); if installer.game { Rectangle().fill(Metro.accent).padding(4) } }.frame(width: 22, height: 22)
                            VStack(alignment: .leading, spacing: 3) { Text("also install Liberty Pro Max, to play the real game").font(.plain(15)); Text("Optional and experimental. It needs the Liberty Pro Max Builder, GTA IV 1.0.8.0, about 22 GB on the iPhone and on this Mac, and the first time around half an hour. Tried on an iPhone 17e.").font(.plain(12)).foregroundStyle(Metro.dim).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: 560, alignment: .leading) }.frame(minHeight: 30) }.buttonStyle(Press()).accessibilityAddTraits(installer.game ? .isSelected : []) }
                        Flat(title: installer.phase == .done ? "install again" : "install", icon: "arrow.down.to.line", color: Metro.emerald) { installer.start(model.lib.root) }.disabled(!d.ready).opacity(d.ready ? 1 : 0.4)
                    }
                }
                if installer.devices.isEmpty == false || installer.renews { renewal }
                if installer.phase == .done { Text("It's on your device. The first time, allow your own account there: Settings, General, VPN & Device Management. With a free Apple account it opens for 7 days, then it has to be renewed.").foregroundStyle(.white).frame(maxWidth: 620, alignment: .leading).fixedSize(horizontal: false, vertical: true) }
                if case .failed(let w) = installer.phase { Text("That didn't work: \(w)").foregroundStyle(Metro.orange).frame(maxWidth: 620, alignment: .leading).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            }
        }.task { while !Task.isCancelled { if installer.phase != .working, Installer.source != nil { await installer.look() }; try? await Task.sleep(for: .seconds(5)) } }
    }
    private func hint(_ s: String) -> some View { Text(s).foregroundStyle(Metro.dim).frame(maxWidth: 620, alignment: .leading).fixedSize(horizontal: false, vertical: true) }
    /// The switch for renewing, and until when each app opens.
    private var renewal: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { installer.renew(!installer.renews) } label: { HStack(alignment: .top, spacing: 12) {
                ZStack { Rectangle().stroke(.white, lineWidth: 1.5); if installer.renews { Rectangle().fill(Metro.accent).padding(4) } }.frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 3) { Text("renew automatically").font(.plain(15)); Text("With a free Apple account the apps open for 7 days. This Mac then gives them new days in time, over Wi-Fi and also while MacIV is closed. It has to be on, and your device near and unlocked now and then.").font(.plain(12)).foregroundStyle(Metro.dim).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }.frame(maxWidth: 560, alignment: .leading) }.frame(minHeight: 30) }.buttonStyle(Press()).accessibilityAddTraits(installer.renews ? .isSelected : [])
            if let d = installer.chosen { ForEach([("i4", "i4"), ("liberty-pro-max", "Liberty Pro Max")], id: \.0) { a, n in if let u = Renewal.until(a, d.id) { Text(u > Date() ? "\(n) opens until \(u.formatted(date: .complete, time: .shortened))" : "\(n) has to be renewed").font(.plain(12)).foregroundStyle(u.timeIntervalSinceNow > 86400 ? Metro.dim : Metro.orange) } } }
            if let t = installer.trouble { Text("That didn't work: \(t)").foregroundStyle(Metro.orange).fixedSize(horizontal: false, vertical: true) }
        }
    }
    private var working: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) { Text(installer.step.isEmpty ? "starting" : installer.step).font(.light(20)); Spacer(); if let p = installer.part { Text("\(Int(p * 100))%").font(.light(20)).monospacedDigit() } }
            GeometryReader { g in ZStack(alignment: .leading) { Rectangle().fill(.white.opacity(0.22)); Rectangle().fill(.white).frame(width: g.size.width * (installer.part ?? 0)) } }.frame(height: 4)
            HStack { TimelineView(.periodic(from: installer.began, by: 1)) { c in Text(max(0, c.date.timeIntervalSince(installer.began)).clock).monospacedDigit() }; Text("keep it connected and unlocked"); Spacer(); Flat(title: "stop", icon: "stop.fill", color: Metro.faint) { installer.stop() } }.font(.plain(12))
        }.padding(20).frame(maxWidth: 620).background(Metro.cobalt)
    }
}
