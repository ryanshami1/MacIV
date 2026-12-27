import Network
import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel; @Environment(\.accessibilityReduceMotion) private var calm; @Environment(\.verticalSizeClass) private var tall
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Metro.back.ignoresSafeArea()
            switch model.phase {
            case .idle: Color.clear
            case .connect: ConnectPage(finder: model.finder)
            case .loading(let t, let p): VStack(spacing: 18) { Loading(text: t).frame(height: 80); if let p { ZStack(alignment: .leading) { Rectangle().fill(Metro.faint); Rectangle().fill(Metro.accent).frame(width: 260 * p) }.frame(width: 260, height: 4) } }.frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready:
                if let p = model.player { TouchPlayer(player: p, photo: p.photo).id(ObjectIdentifier(p)).transition(.opacity) } else if let s = model.sandbox { TouchSandbox(stage: s).id(ObjectIdentifier(s)).transition(.opacity) } else if model.page == .feed { FeedPage(feed: model.feed).transition(.opacity) } else { pages }
            }
            if let n = model.notice { Text(n).font(.plain(14)).foregroundStyle(.white).padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Metro.accent) }
        }.foregroundStyle(.white)
    }
    private var pages: some View {
        VStack(alignment: .leading, spacing: tall == .compact ? 6 : 14) {
            Wide(pick: model.page, items: [(Page.start, "start"), (.companion, "companion"), (.feed, "feed"), (.story, "story"), (.cutscenes, "cutscenes"), (.missions, "missions"), (.sandbox, "sandbox"), (.wardrobe, "wardrobe"), (.radio, "radio"), (.offline, "offline")], choose: Binding { model.page } set: { if $0 == .sandbox { model.enterSandbox() } else { model.page = $0 } }).padding(.top, tall == .compact ? 4 : 10)
            Group { switch model.page { case .start, .feed, .sandbox: StartPage(offline: model.offline); case .companion: CompanionPage(follower: model.follower, offline: model.offline); case .story: StoryPage(); case .cutscenes: CutscenesView(); case .missions: MissionsView(); case .wardrobe: WardrobeView(); case .radio: RadioView(radio: model.radio).onAppear { model.radio.read(model.lib) }; case .offline: OfflinePage(offline: model.offline) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).id(model.page).transition(.asymmetric(insertion: (calm ? AnyTransition.opacity : .offset(x: model.back ? -110 : 110).combined(with: .opacity)).animation(.timingCurve(0.1, 0.9, 0.2, 1, duration: 0.45).delay(0.06)), removal: .opacity.animation(.easeOut(duration: 0.08)))).animation(.default, value: model.page)
            RadioBar(radio: model.radio)
        }
    }
}

struct ConnectPage: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var finder: Finder; @State private var pick: NWEndpoint?; @State private var code = ""; @State private var address = ""; @State private var byHand = false; @FocusState private var typing: Bool
    private var target: NWEndpoint? { byHand ? (address.isEmpty ? nil : AppModel.endpoint(address.trimmingCharacters(in: .whitespaces))) : pick ?? (finder.found.count == 1 ? finder.found[0] : nil) }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 18) {
            Text("i4").font(.system(size: 72, weight: .thin)); Text("Your GTA IV, from MacIV on your Mac.").font(.light(22)).fixedSize(horizontal: false, vertical: true)
            Text("On the Mac, open MacIV, go to the page i4 and turn it on. Both need to be on the same Wi-Fi.").foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true)
            if !model.problem.isEmpty { Text(model.problem).foregroundStyle(Metro.orange).fixedSize(horizontal: false, vertical: true) }
            if byHand { field("address, such as 192.168.1.20", $address).keyboardType(.numbersAndPunctuation) }
            else if finder.found.isEmpty { HStack(spacing: 10) { ProgressView().tint(.white); Text(finder.blocked ? "i4 can't look around in your network. Allow it in Settings, under Privacy, Local Network." : "looking for your Mac").foregroundStyle(Metro.dim).fixedSize(horizontal: false, vertical: true) } }
            else { VStack(spacing: 2) { ForEach(finder.found, id: \.self) { e in Row(title: Finder.name(e), detail: "", icon: "desktopcomputer", on: target == e) { pick = e } } } }
            field("the code MacIV shows", $code).textInputAutocapitalization(.characters).focused($typing).font(.system(size: 24, weight: .regular, design: .monospaced))
            HStack(spacing: 8) { Flat(title: "connect", icon: "arrow.right", color: Metro.emerald) { if let t = target { typing = false; model.connect(t, code) } }.disabled(target == nil || Wire.clean(code).count != 8).opacity(target == nil || Wire.clean(code).count != 8 ? 0.4 : 1); Flat(title: byHand ? "look for it" : "type its address", color: Metro.faint) { byHand.toggle() } }
        }.font(.plain(15)).padding(24).frame(maxWidth: 520, alignment: .leading).frame(maxWidth: .infinity) }.scrollDismissesKeyboard(.interactively).onAppear { finder.start() }
    }
    private func field(_ hint: String, _ t: Binding<String>) -> some View { TextField("", text: t, prompt: Text(hint).font(.plain(15)).foregroundStyle(.black.opacity(0.5))).autocorrectionDisabled().foregroundStyle(.black).padding(.horizontal, 12).frame(height: 46).background(.white).environment(\.colorScheme, .light).accessibilityLabel(hint) }
}

struct StartPage: View {
    @EnvironmentObject var model: AppModel; @ObservedObject var offline: Offline
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 16) {
            Flow(gap: 8) {
                Tile(title: "live map and stats while you play", value: "companion", icon: "location", color: Metro.emerald, wide: true) { model.page = .companion }
                Tile(title: "watch it from the start, or go on", value: "story", icon: "book", color: Metro.accent, wide: true) { model.page = .story }
                Tile(title: "swipe through cutscenes", value: "feed", icon: "rectangle.portrait.on.rectangle.portrait", color: Metro.magenta, wide: true) { model.page = .feed }
                Tile(title: "cutscenes", value: "\(model.scenes.count)", icon: "play", color: Metro.cobalt, wide: true) { model.page = .cutscenes }
                Tile(title: "sandbox", value: "liberty city", icon: "map", color: Metro.violet, wide: true) { model.enterSandbox() }
                Tile(title: "missions", value: "\(model.missions.count)", icon: "flag", color: Metro.steel) { model.page = .missions }
                Tile(title: "wardrobe", value: "niko", icon: "tshirt", color: Metro.cyan) { model.page = .wardrobe }
                Tile(title: "listen while you look around", value: "radio", icon: "radio", color: Metro.orange, wide: true) { model.page = .radio }
                Tile(title: offline.on ? "only what is on this device" : "keep things for a trip", value: offline.on ? "offline mode" : "offline", icon: offline.on ? "airplane" : "arrow.down.to.line", color: Metro.emerald, wide: true) { model.page = .offline }
            }
            HStack(spacing: 8) { Rectangle().fill(offline.on ? Metro.steel : model.reach ? .green : Metro.orange).frame(width: 8, height: 8); Text(offline.on ? "offline mode is on" : model.reach ? "connected to " + model.mac : "MacIV on \(model.mac) doesn't answer").font(.plain(13)).foregroundStyle(Metro.dim) }
        }.padding(.horizontal, 20).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading) }
    }
}
