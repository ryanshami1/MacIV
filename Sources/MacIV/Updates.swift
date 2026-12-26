import Foundation

/// Looks on GitHub for a newer MacIV, once a day at most. Nothing is sent but the question itself, and nothing is downloaded or installed: the button opens the page in the browser.
enum Updates {
    static let page = URL(string: "https://github.com/ryanshami1/MacIV/releases/latest")!
    private static let list = URL(string: "https://api.github.com/repos/ryanshami1/MacIV/releases/latest")!
    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    private static var d: UserDefaults { .standard }
    static var wanted: Bool { get { d.object(forKey: "lookForUpdates") as? Bool ?? true } set { d.set(newValue, forKey: "lookForUpdates") } }

    /// "v0.10" is newer than "0.9". Nil when it isn't a plain version number.
    static func numbers(_ s: String) -> [Int]? { let p = (s.lowercased().hasPrefix("v") ? String(s.dropFirst()) : s).split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }; return p.isEmpty || p.count > 4 || p.contains { $0 == nil || $0! < 0 } ? nil : p.map { $0! } }
    static func newer(_ a: String, than b: String) -> Bool { guard let x = numbers(a), let y = numbers(b) else { return false }; for i in 0..<max(x.count, y.count) { let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0; if p != q { return p > q } }; return false }
    static func version(in d: Data) -> String? { guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let t = o["tag_name"] as? String, let n = numbers(t) else { return nil }; return n.map(String.init).joined(separator: ".") }

    /// The newest version if it is newer than this one, or nil. Asks GitHub only when a day has passed or `now` is set.
    static func look(now: Bool = false) async throws -> String? {
        if !now { guard wanted else { return nil }; if abs(d.double(forKey: "updateLooked") - Date().timeIntervalSince1970) < 86400 { return d.string(forKey: "updateFound").flatMap { newer($0, than: current) ? $0 : nil } } }
        var r = URLRequest(url: list, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15); r.setValue("MacIV", forHTTPHeaderField: "User-Agent"); r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let s = URLSession(configuration: .ephemeral); defer { s.finishTasksAndInvalidate() }; let (x, a) = try await s.data(for: r); guard (a as? HTTPURLResponse)?.statusCode == 200, x.count < 1 << 20, let v = version(in: x) else { throw ViewerError("GitHub didn't say which version is the newest. Try again later.") }
        d.set(Date().timeIntervalSince1970, forKey: "updateLooked"); d.set(v, forKey: "updateFound"); return newer(v, than: current) ? v : nil
    }

    /// `--updates`: checks the comparing, then asks GitHub for real.
    static func check() async {
        var bad = 0; func say(_ ok: Bool, _ s: String) { print(ok ? "ok  " : "BAD ", s); if !ok { bad += 1 } }
        for (a, b, w) in [("v0.3", "0.2", true), ("v0.10", "0.9", true), ("0.2.1", "0.2", true), ("v0.2", "0.2", false), ("0.2.0", "0.2", false), ("v0.1", "0.2", false), ("1", "0.9.9", true), ("nightly", "0.2", false), ("v0.3-beta", "0.2", false), ("", "0.2", false)] { say(newer(a, than: b) == w, "\(a.isEmpty ? "nothing" : a) newer than \(b): \(w)") }
        say(version(in: Data(#"{"tag_name":"v0.3","html_url":"https://example.com"}"#.utf8)) == "0.3" && version(in: Data("<html>".utf8)) == nil && version(in: Data(#"{"tag_name":"../../x"}"#.utf8)) == nil, "reads only a version number from the answer")
        do { let v = try await look(now: true); say(true, "GitHub answered; newer than \(current): \(v ?? "none")") } catch { say(false, "GitHub: \(error.localizedDescription)") }; print(bad == 0 ? "all good" : "\(bad) PROBLEMS")
    }
}
