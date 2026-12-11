import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Dark theme colour tokens (from the YouMix design file, hi-fi dark mode).
enum Theme {
    static let canvas = Color(hex: 0x0B0C0F)
    static let surface = Color(hex: 0x14161B)
    static let surface2 = Color(hex: 0x1C1F26)
    static let surface3 = Color(hex: 0x2A2E37)
    static let line = Color(hex: 0x262A33)
    static let lineStrong = Color(hex: 0x4A5060)
    static let text = Color(hex: 0xF2F3F5)
    static let muted = Color(hex: 0x8A90A0)
    static let onAccent = Color(hex: 0x0B0C0F)
    static let accentA = Color(hex: 0xFFB020)
    static let accentB = Color(hex: 0x3D8BFF)
    static let live = Color(hex: 0xFF4D4D)
    static let ok = Color(hex: 0x34D399)
    static let meterOK = Color(hex: 0x3DDC84)
    static let meterHot = Color(hex: 0xFFB020)
    static let watched = Color(hex: 0xFF0033)

    static func accent(_ deck: Int) -> Color { deck == 0 ? accentA : accentB }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Small uppercase section label ("HOT CUES", "TRANSITION" …).
struct SectionLabel: View {
    let text: String
    var color: Color = Theme.muted
    init(_ text: String, color: Color = Theme.muted) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .medium))
            .tracking(0.8)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }
}

struct Panel: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
    }
}

extension View {
    func panel(_ padding: CGFloat = 16) -> some View { modifier(Panel(padding: padding)) }
}

/// The amber/blue letter tile used for deck identity.
struct DeckTile: View {
    let deck: Int
    var size: CGFloat = 32
    var body: some View {
        Text(deck == 0 ? "A" : "B")
            .font(.system(size: size * 0.55, weight: .bold))
            .foregroundStyle(Theme.onAccent)
            .frame(width: size, height: size)
            .background(Theme.accent(deck), in: RoundedRectangle(cornerRadius: size * 0.2))
    }
}

/// Pill with a status dot ("Playing", "LIVE", "DJC-4 connected").
struct StatusPill: View {
    let text: String
    let dot: Color
    var fill: Color = Theme.surface2
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(dot).frame(width: 7, height: 7)
            Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(fill, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
    }
}

/// Secondary (outlined) and primary (accent) buttons from the design system.
struct DSButtonStyle: ButtonStyle {
    enum Kind { case secondary, primary(Color), ghost }
    var kind: Kind = .secondary
    var height: CGFloat = 32
    var fontSize: CGFloat = 13
    var hPad: CGFloat = 12

    func makeBody(configuration: Configuration) -> some View {
        let (bg, fg, stroke): (Color, Color, Color) = {
            switch kind {
            case .secondary: return (Theme.canvas, Theme.text, Theme.lineStrong)
            case .primary(let c): return (c, Theme.onAccent, c)
            case .ghost: return (.clear, Theme.muted, .clear)
            }
        }()
        return configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, hPad)
            .frame(height: height)
            .background(bg, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(stroke))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// Small on/off switch matching the design toggle.
struct DSToggle: View {
    @Binding var isOn: Bool
    var accent: Color = Theme.accentA
    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule().fill(isOn ? accent : Theme.surface3).frame(width: 32, height: 18)
            Circle().fill(isOn ? Theme.onAccent : Theme.canvas).frame(width: 14, height: 14).padding(2)
        }
        .frame(width: 32, height: 18)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.12)) { isOn.toggle() } }
    }
}

func formatTime(_ t: Double, tenths: Bool = true) -> String {
    guard t.isFinite, t >= 0 else { return tenths ? "00:00.0" : "0:00" }
    let total = Int(t)
    let m = total / 60, s = total % 60
    if tenths { return String(format: "%02d:%02d.%d", m, s, Int((t - Double(total)) * 10)) }
    if m >= 60 { return String(format: "%d:%02d:%02d", m / 60, m % 60, s) }
    return String(format: "%d:%02d", m, s)
}
