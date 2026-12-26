import SwiftUI

/// The look: flat colour, square corners, big light lowercase type.
enum Metro {
    static let back = Color(red: 0.07, green: 0.07, blue: 0.08), panel = Color(red: 0.115, green: 0.115, blue: 0.13), dim = Color.white.opacity(0.55), faint = Color.white.opacity(0.09)
    static let cobalt = Color(red: 0.0, green: 0.31, blue: 0.94), emerald = Color(red: 0, green: 0.54, blue: 0), cyan = Color(red: 0.06, green: 0.55, blue: 0.78), magenta = Color(red: 0.85, green: 0, blue: 0.45)
    static let orange = Color(red: 0.87, green: 0.36, blue: 0), violet = Color(red: 0.55, green: 0.1, blue: 0.85), teal = Color(red: 0, green: 0.5, blue: 0.5), steel = Color(red: 0.32, green: 0.38, blue: 0.47)
    static let accent = cobalt
    static func color(_ k: Kind) -> Color { switch k { case .model: cyan; case .texture: magenta; case .animation: orange; case .audio: emerald; case .cutscene: cobalt; case .text: violet; case .other: steel } }
    static func icon(_ k: Kind) -> String { switch k { case .model: "cube"; case .texture: "photo"; case .animation: "figure.walk"; case .audio: "speaker.wave.2"; case .cutscene: "film"; case .text: "text.alignleft"; case .other: "doc" } }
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
