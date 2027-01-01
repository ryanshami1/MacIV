import SwiftUI

/// The look: flat colour, square corners, big light lowercase type.
enum Metro {
    static let back = Color(red: 0.07, green: 0.07, blue: 0.08), panel = Color(red: 0.115, green: 0.115, blue: 0.13), dim = Color.white.opacity(0.55), faint = Color.white.opacity(0.09)
    static let cobalt = Color(red: 0.0, green: 0.31, blue: 0.94), emerald = Color(red: 0, green: 0.54, blue: 0), cyan = Color(red: 0.06, green: 0.55, blue: 0.78), magenta = Color(red: 0.85, green: 0, blue: 0.45)
    static let orange = Color(red: 0.87, green: 0.36, blue: 0), violet = Color(red: 0.55, green: 0.1, blue: 0.85), teal = Color(red: 0, green: 0.5, blue: 0.5), steel = Color(red: 0.32, green: 0.38, blue: 0.47)
    static let accent = cobalt
    static func color(_ k: Kind) -> Color { switch k { case .model: cyan; case .texture: magenta; case .effect: Color(red: 0.85, green: 0.12, blue: 0.1); case .animation: orange; case .audio: emerald; case .cutscene: cobalt; case .script: steel; case .collision: teal; case .text: violet; case .other: steel } }
    static func icon(_ k: Kind) -> String { switch k { case .model: "cube"; case .texture: "photo"; case .effect: "flame"; case .animation: "figure.walk"; case .audio: "speaker.wave.2"; case .cutscene: "film"; case .script: "curlybraces"; case .collision: "square.stack.3d.down.right"; case .text: "text.alignleft"; case .other: "doc" } }
}
extension Font {
    static func light(_ s: CGFloat) -> Font { .system(size: s, weight: .light) }
    static func plain(_ s: CGFloat) -> Font { .system(size: s) }
}
extension Double { var clock: String { let s = Int(self.rounded(.down)); return String(format: "%d:%02d", s / 60, s % 60) } }
extension Int { var bytes: String { ByteCountFormatter.string(fromByteCount: Int64(self), countStyle: .file) } }

/// Presses in slightly, like a live tile.
struct Press: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.contentShape(Rectangle()).scaleEffect(c.isPressed ? 0.97 : 1).animation(.easeOut(duration: 0.1), value: c.isPressed) } }

struct Tile: View {
    let title: String, value: String, icon: String, color: Color; var wide = false; let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: icon).font(.system(size: 34, weight: .light)); Spacer()
                Text(value).font(.light(wide ? 40 : 28)); Text(title).font(.plain(14))
            }.padding(14).frame(width: wide ? 308 : 150, height: 150, alignment: .leading).foregroundStyle(.white).background(color)
                .overlay(Rectangle().stroke(Color.white.opacity(over ? 0.7 : 0), lineWidth: 2))
        }.buttonStyle(Press()).onHover { over = $0 }.accessibilityLabel("\(title), \(value)")
    }
}
/// Row of words; the chosen one is bright.
struct Pivot<T: Hashable>: View {
    let items: [(T, String)]; @Binding var pick: T; var size: CGFloat = 15
    var body: some View {
        HStack(spacing: size * 0.95) { ForEach(items, id: \.0) { v, t in
            Button { pick = v } label: { Text(t).font(.system(size: size, weight: size > 24 ? .thin : .regular)).foregroundStyle(pick == v ? .white : Metro.dim.opacity(0.75)).fixedSize() }.buttonStyle(Press()).accessibilityAddTraits(pick == v ? .isSelected : [])
        } }
    }
}
/// The page names, which slide along when they don't all fit, as on a Windows Phone.
struct Wide<T: Hashable>: View { let pick: T, items: [(T, String)]; @Binding var choose: T
    var body: some View { ScrollViewReader { r in ScrollView(.horizontal) { HStack(spacing: 40) { ForEach(items, id: \.0) { v, t in
        Button { choose = v } label: { Text(t).font(.system(size: 42, weight: .thin)).foregroundStyle(pick == v ? .white : Metro.dim.opacity(0.75)).fixedSize() }.buttonStyle(Press()).accessibilityAddTraits(pick == v ? .isSelected : []).id(v)
    } }.padding(.horizontal, 28) }.scrollIndicators(.never).onChange(of: pick, initial: true) { withAnimation(.timingCurve(0.1, 0.9, 0.2, 1, duration: 0.45)) { r.scrollTo(pick, anchor: .center) } } } }
}
/// Pages and lists slide in a little way and fade up, the title first and the rest just after, as on a Windows Phone.
struct Arrive: ViewModifier {
    var from: CGFloat = 70, after = 0.0
    @State private var here = false
    @Environment(\.accessibilityReduceMotion) private var calm
    func body(content: Content) -> some View {
        content.offset(x: here || calm ? 0 : from).opacity(here ? 1 : 0).onAppear { DispatchQueue.main.async { withAnimation(calm ? .linear(duration: 0.12) : .timingCurve(0.1, 0.9, 0.2, 1, duration: 0.5).delay(after)) { here = true } } }
    }
}
extension View { func arrive(_ from: CGFloat = 70, after: Double = 0) -> some View { modifier(Arrive(from: from, after: after)) } }
struct Flat: View { let title: String; var icon: String?; var color = Metro.accent; let action: () -> Void
    var body: some View { Button(action: action) { HStack(spacing: 8) { if let icon { Image(systemName: icon) }; Text(title).lineLimit(1).fixedSize() }.font(.plain(13)).padding(.horizontal, 14).frame(height: 32).foregroundStyle(.white).background(color) }.buttonStyle(Press()) } }
struct Round: View { let icon: String; var size: CGFloat = 34; var on = false; let help: String; let action: () -> Void
    var body: some View { Button(action: action) { Image(systemName: icon).font(.system(size: size * 0.38)).frame(width: size, height: size).foregroundStyle(on ? .black : .white).background(Circle().fill(on ? .white : .clear)).overlay(Circle().stroke(.white, lineWidth: 1.6)) }.buttonStyle(Press()).help(help).accessibilityLabel(help) } }
struct Search: View { let hint: String; @Binding var text: String
    var body: some View { HStack(spacing: 6) { TextField(hint, text: $text).textFieldStyle(.plain).font(.plain(14)).foregroundStyle(.black).accessibilityLabel(hint)
        if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark").foregroundStyle(.black.opacity(0.6)) }.buttonStyle(.plain).accessibilityLabel("clear search") } else { Image(systemName: "magnifyingglass").foregroundStyle(.black.opacity(0.5)) } }
        .padding(.horizontal, 10).frame(height: 32).background(Color.white.opacity(0.92)).environment(\.colorScheme, .light) } }
struct Heading: View { let t: String; init(_ t: String) { self.t = t }; var body: some View { Text(t).font(.light(20)).foregroundStyle(.white).padding(.top, 10) } }
/// Draggable flat bar.
struct Scrub: View { let value: Double, total: Double; var marked: (Double, Double)?; let set: (Double) -> Void
    var body: some View { GeometryReader { g in ZStack(alignment: .leading) {
        Rectangle().fill(Color.white.opacity(0.22)).frame(height: 4); Rectangle().fill(Metro.accent).frame(width: g.size.width * min(1, value / max(total, 0.001)), height: 4)
        if let m = marked { Rectangle().fill(Metro.orange).frame(width: max(3, g.size.width * (m.1 - m.0) / max(total, 0.001)), height: 8).offset(x: g.size.width * m.0 / max(total, 0.001)) }
        Rectangle().fill(.white).frame(width: 10, height: 18).offset(x: (g.size.width - 10) * min(1, value / max(total, 0.001)))
    }.frame(maxHeight: .infinity).contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged { set(max(0, min(1, $0.location.x / g.size.width)) * total) }) }.frame(height: 24)
        .accessibilityElement().accessibilityLabel("position").accessibilityValue(value.clock).accessibilityAdjustableAction { set(max(0, min(total, value + ($0 == .increment ? 5 : -5)))) } } }
struct Row: View { let title: String, detail: String; var icon: String?; var color = Metro.accent; var spoken = false; let on: Bool; let action: () -> Void
    @State private var over = false
    var body: some View { Button(action: action) { HStack(spacing: 10) {
        if let icon { Image(systemName: icon).font(.system(size: 13)).frame(width: 30, height: 30).foregroundStyle(.white).background(color) }
        VStack(alignment: .leading, spacing: 1) { Text(title).font(.plain(15)).lineLimit(1).truncationMode(spoken ? .tail : .middle); if !detail.isEmpty { Text(detail).font(.plain(11)).foregroundStyle(on ? .white.opacity(0.85) : Metro.dim).lineLimit(1) } }; Spacer(minLength: 0)
    }.foregroundStyle(.white).padding(.horizontal, 10).frame(height: 44).background(on ? Metro.accent : over ? Metro.faint : .clear) }.buttonStyle(Press()).onHover { over = $0 } } }
/// A list with what was picked next to it. Where there is no room for both, as on an iPhone, the picked one covers the list.
struct Split<L: View, D: View>: View {
    let open: Bool, close: () -> Void; @ViewBuilder let list: () -> L; @ViewBuilder let detail: () -> D
    #if os(macOS)
    static var edge: CGFloat { 34 }; static var panelTop: CGFloat { 38 }
    var body: some View { HStack(spacing: 0) { list().frame(width: 300).padding(.leading, 28).padding(.bottom, 14); detail() } }
    #else
    static var edge: CGFloat { 20 }; static var panelTop: CGFloat { 20 }
    @Environment(\.horizontalSizeClass) private var size
    var body: some View {
        if size == .regular { HStack(spacing: 0) { list().frame(width: 300).padding(.leading, 28).padding(.bottom, 14); detail() } }
        else if open { VStack(alignment: .leading, spacing: 8) { Round(icon: "arrow.left", help: "back to the list", action: close).padding(.leading, 20); detail() } }
        else { list().padding(.horizontal, 20) }
    }
    #endif
}
/// Buttons with a 3D view next to them, or under it on an iPhone held upright.
struct Beside<L: View, D: View>: View {
    @ViewBuilder let side: () -> L; @ViewBuilder let view: () -> D
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var wide; @Environment(\.verticalSizeClass) private var tall
    #endif
    var body: some View {
        #if os(iOS)
        if wide == .compact, tall != .compact { VStack(spacing: 12) { view().frame(maxHeight: .infinity); side().frame(maxHeight: 330) }.padding(.horizontal, 20).padding(.bottom, 8) } else { across }
        #else
        across
        #endif
    }
    private var across: some View { HStack(spacing: 0) { side().frame(width: 300).padding(.leading, 28).padding(.bottom, 14); view().padding(.horizontal, 28).padding(.bottom, 14) } }
}
/// Readable names for the game's model names.
enum People {
    static let known = ["player": "niko", "cs_philb": "phil bell", "cs_rayb": "ray boccino", "cs_jimmyp": "jimmy pegorino"]
    static func name(_ m: String, _ e: Episode) -> String {
        let n = m.lowercased(); if n == "player" { return e == .iv ? "niko" : e == .tlad ? "johnny" : "luis" }
        if let k = known[n] { return k }
        for p in ["ig_", "cs_", "csb_"] where n.hasPrefix(p) { return n.dropFirst(p.count).replacingOccurrences(of: "_", with: " ") }
        return n.replacingOccurrences(of: "_", with: " ")
    }
}
/// The row of sliding dots.
struct Loading: View { let text: String; @State private var go = false
    var body: some View { VStack(spacing: 22) { ZStack { ForEach(0..<5) { i in Rectangle().fill(.white).frame(width: 6, height: 6).offset(x: go ? 160 : -160).opacity(go ? 0.2 : 1).animation(.timingCurve(0.1, 0.8, 0.9, 0.2, duration: 2).repeatForever(autoreverses: false).delay(Double(i) * 0.16), value: go) } }.frame(width: 340, height: 6)
        Text(text).font(.light(20)).foregroundStyle(.white) }.frame(maxWidth: .infinity, maxHeight: .infinity).onAppear { go = true } } }
