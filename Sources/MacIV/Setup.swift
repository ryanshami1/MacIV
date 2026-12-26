import AppKit
import CryptoKit
import SwiftUI

/// What MacIV needs before it starts: the player's own copy of the game, and Liberty Pro Max, which is made from version 1.0.8.0 of it.
struct Needs: Equatable {
    var game: URL?, old = false, player: URL?
    var met: Bool { game != nil && player != nil }
    /// `fresh` leaves out folders remembered from before, as on a Mac that has never had MacIV.
    @MainActor static func now(fresh: Bool = false) -> Needs {
        var tries = GameLibrary.guesses(remembered: !fresh); if !fresh, let p = UserDefaults.standard.string(forKey: "gameFolder") { tries.insert(URL(fileURLWithPath: p), at: 0) }
        let g = tries.lazy.compactMap(GameLibrary.locate).first; return Needs(game: g, old: g.map(downgraded) ?? false, player: Play.app.flatMap { $0.path.contains("/.Trash/") ? nil : $0 })
    }
    /// Whether this is the exact 1.0.8.0 program that Liberty Pro Max is built from.
    static func downgraded(_ g: URL) -> Bool {
        let u = g.appendingPathComponent("GTAIV.exe"); guard (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == 15_628_696, let d = try? Data(contentsOf: u, options: .mappedIfSafe) else { return false }
        return SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() == "3d90e7c516fa450ca002e5031e62c0f66b404590f33e6cc9793b0da4fffbfd0f"
    }
}

/// The page shown at first start, until both are there. It looks again by itself every few seconds.
struct SetupView: View {
    @EnvironmentObject var model: AppModel
    let needs: Needs
    @State private var way = 0
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 18) {
            Text("welcome to macIV").font(.system(size: 54, weight: .thin))
            Text("MacIV needs two things on this Mac: your own copy of Grand Theft Auto IV for Windows, and Liberty Pro Max, which runs it. This page goes on by itself when both are there.").font(.light(18)).fixedSize(horizontal: false, vertical: true)
            title(1, "the game files", needs.game != nil)
            if let g = needs.game {
                Text(g.path).font(.plain(12)).foregroundStyle(Metro.dim).textSelection(.enabled)
                HStack { Flat(title: "show in finder", icon: "folder", color: Metro.faint) { NSWorkspace.shared.activateFileViewerSelecting([g]) }; Flat(title: "choose another folder", color: Metro.faint) { model.chooseFolder() } }
            } else {
                Text("You need to own the game, for example on Steam (The Complete Edition). It has no Mac version there, so use one of these to download the Windows files. You don't have to play it there.").font(.plain(13)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
                Pivot(items: [(0, "crossover (free trial)"), (1, "sikarugir (free)")], pick: $way, size: 18)
                if way == 0 {
                    steps(["Download the free 14-day trial of CrossOver and open it. Choose “Try Now”.", "Press Install, search for Steam and install it.", "Sign in to Steam there and install Grand Theft Auto IV.", "When the download is done, quit Steam. The files stay after the trial ends, as long as you don't delete the bottle."])
                    HStack { link("get crossover", "https://www.codeweavers.com/crossover/download-now"); chooser }
                } else {
                    steps(["Install Homebrew, then follow the commands on Sikarugir's page. Only use its GitHub page: sikarugir.com is a fake.", "Open Sikarugir Creator, download an engine and create a new blank wrapper.", "Download Steam for Windows. In the wrapper, choose Install Software and pick SteamSetup.exe.", "Set the wrapper's program to steam.exe, open it, sign in and install Grand Theft Auto IV.", "When the download is done, quit Steam and keep the wrapper: the files are inside it."])
                    HStack { link("sikarugir on github", "https://github.com/Sikarugir-App/Sikarugir"); link("steam for windows", "https://store.steampowered.com/about/"); chooser }
                }
            }
            title(2, "downgrade it to 1.0.8.0", needs.old).padding(.top, 8)
            if !needs.old {
                Text("Steam gives you a newer version that Liberty Pro Max can't use. Zolika's zip puts the right one back.").font(.plain(13)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
                steps(["On Zolika's page, go to “Manual method” and press “Download the downgrade archive”. Not the 1.0.7.0 one further down.", "Open the zip in Finder to unpack it.", "Open the game folder: the one with GTAIV.exe in it." + (needs.game != nil ? " “Show in finder” above takes you there." : ""), "Drag everything from the unpacked folder into the game folder, and choose Replace. You can skip vcredist_x86.exe and running the game: that is only for Windows.", "Don't let Steam update or verify the game afterwards, or do this step again."])
                link("zolika's downgrade page", "https://zolika1351.pages.dev/mods/ivside/downgrading")
            }
            title(3, "liberty pro max", needs.player != nil).padding(.top, 8)
            if needs.player == nil {
                Text("It is a separate, free project that turns your own copy into a Mac app. It needs Apple silicon and macOS 15 or later.").font(.plain(13)).foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
                steps(["Download Liberty Pro Max Builder and open it. If macOS blocks it, go to System Settings, Privacy & Security, and press Open Anyway.", "Drop the downgraded game folder on it. If it asks for Apple's command line tools, install them with its button.", "Press Build Liberty Pro Max and wait 5 to 20 minutes. It ends up in Applications."])
                link("get liberty pro max", "https://github.com/Awis13/liberty-pro-max/releases")
            }
        }.foregroundStyle(.white).padding(.horizontal, 60).padding(.vertical, 50).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading) }
            .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(3)); model.lookAgain() } }
    }
    private var chooser: some View { Flat(title: "i have it: choose folder", icon: "folder", color: Metro.faint) { model.chooseFolder() } }
    private func title(_ n: Int, _ t: String, _ done: Bool) -> some View { HStack(spacing: 12) { Image(systemName: done ? "checkmark" : "\(n).circle").font(.system(size: 22, weight: .light)).frame(width: 30, height: 30).background(done ? Metro.emerald : .clear); Text(t).font(.light(28)); if done { Text("found").font(.plain(13)).foregroundStyle(Metro.dim) } }.accessibilityElement(children: .combine) }
    private func steps(_ s: [String]) -> some View { VStack(alignment: .leading, spacing: 8) { ForEach(Array(s.enumerated()), id: \.offset) { i, t in HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(i + 1)").font(.light(16)).frame(width: 18, alignment: .leading); Text(t).font(.plain(14)).fixedSize(horizontal: false, vertical: true) } } } }
    private func link(_ t: String, _ u: String) -> some View { Flat(title: t, icon: "arrow.up.right") { if let u = URL(string: u) { NSWorkspace.shared.open(u) } } }
}
