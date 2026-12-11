import SwiftUI

private func clamp01(_ v: Double) -> Double { min(1, max(0, v)) }

/// Rotary knob: drag up/down to turn, double-click to reset. 270° sweep from 7 to 5 o'clock.
struct Knob: View {
    @Binding var value: Double
    var size: CGFloat = 30
    var accent: Color = Theme.text
    var defaultValue = 0.5
    var bipolar = false
    var label: String?
    @State private var dragStart: Double?

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().fill(Theme.canvas)
                Circle().strokeBorder(Theme.lineStrong, lineWidth: 1.5)
                Circle()
                    .trim(from: arc.0, to: arc.1)
                    .stroke(accent.opacity(0.85), style: StrokeStyle(lineWidth: max(2, size * 0.07), lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .padding(max(2, size * 0.07) / 2)
                Capsule()
                    .fill(accent)
                    .frame(width: max(2, size * 0.06), height: size * 0.3)
                    .offset(y: -size * 0.2)
                    .rotationEffect(.degrees(-135 + 270 * value))
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { g in
                        if dragStart == nil { dragStart = value }
                        value = clamp01((dragStart ?? value) - g.translation.height / 160)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = defaultValue })
            if let label { SectionLabel(label) }
        }
    }

    private var arc: (CGFloat, CGFloat) {
        if bipolar {
            let a = 0.375, b = 0.375 + 0.75 * (value - 0.5)
            return (CGFloat(min(a, b)), CGFloat(max(a, b)))
        }
        return (0, CGFloat(0.75 * value))
    }
}

/// Vertical channel fader with deck-coloured fill and a white cap.
struct VFader: View {
    @Binding var value: Double
    var accent: Color

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height - 12
            let y = 6 + h * (1 - value)
            ZStack(alignment: .top) {
                Capsule().fill(Theme.surface3).frame(width: 4).frame(maxHeight: .infinity).padding(.vertical, 6)
                Capsule().fill(accent).frame(width: 4, height: max(0, geo.size.height - 6 - y)).offset(y: y)
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(colors: [Color(hex: 0xF4F5F7), Color(hex: 0xC9CCD2)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 30, height: 12)
                    .overlay(Rectangle().fill(Theme.canvas.opacity(0.5)).frame(height: 1))
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .offset(y: y - 6)
            }
            .frame(width: geo.size.width)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in value = clamp01(1 - (g.location.y - 6) / h) })
        }
        .frame(width: 36)
    }
}

/// Level meter: green, amber over 75%.
struct Meter: View {
    var level: Double
    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2).fill(Theme.surface3)
                VStack(spacing: 0) {
                    Rectangle().fill(Theme.meterHot).frame(height: max(0, h * (level - 0.75)))
                    Rectangle().fill(Theme.meterOK).frame(height: h * min(level, 0.75))
                }
                .clipShape(RoundedRectangle(cornerRadius: 2))
            }
        }
        .frame(width: 10)
        .animation(.linear(duration: 0.1), value: level)
    }
}

/// Horizontal crossfader.
struct Crossfader: View {
    @Binding var value: Double
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - 20
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surface3).frame(height: 4).padding(.horizontal, 10)
                Rectangle().fill(Theme.lineStrong).frame(width: 1, height: 12).offset(x: geo.size.width / 2)
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(colors: [Color(hex: 0xF4F5F7), Color(hex: 0xC9CCD2)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 14, height: 30)
                    .overlay(Rectangle().fill(Theme.canvas.opacity(0.5)).frame(width: 1))
                    .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .offset(x: 3 + w * value)
            }
            .frame(height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in value = clamp01((g.location.x - 10) / w) })
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = 0.5 })
        }
        .frame(height: 32)
    }
}

/// Square pad used for hot cues, headphone cue and stingers.
struct Pad: View {
    enum Style { case empty, set, active }
    let title: String
    var style: Style
    var accent: Color
    var height: CGFloat = 36
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(bg, in: RoundedRectangle(cornerRadius: 6))
                .overlay(border)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var fg: Color {
        switch style { case .empty: Theme.muted; case .set: accent; case .active: Theme.onAccent }
    }
    private var bg: Color {
        switch style { case .empty: .clear; case .set: accent.opacity(0.14); case .active: accent }
    }
    @ViewBuilder private var border: some View {
        switch style {
        case .empty: RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        case .set: RoundedRectangle(cornerRadius: 6).strokeBorder(accent.opacity(0.75))
        case .active: RoundedRectangle(cornerRadius: 6).strokeBorder(accent)
        }
    }
}

/// Deck timeline: played bar, numbered hot-cue markers, loop region and playhead. Click or drag to seek.
struct Timeline: View {
    let deck: Deck
    var accent: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let d = max(deck.duration, 0.001)
            let x = { (t: Double) in CGFloat(min(1, max(0, t / d))) * w }
            ZStack(alignment: .topLeading) {
                Capsule().fill(Theme.surface3).frame(width: w, height: 6).offset(y: 16)
                Capsule().fill(accent).frame(width: x(deck.position), height: 6).offset(y: 16)
                if let i = deck.loopIn, let o = deck.loopOut {
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(accent, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        .background(accent.opacity(deck.loopOn ? 0.25 : 0.08))
                        .frame(width: max(4, x(o) - x(i)), height: 14)
                        .offset(x: x(i), y: 12)
                }
                ForEach(0..<4, id: \.self) { i in
                    if let t = deck.hotCues[i] {
                        Text("\(i + 1)")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Theme.onAccent)
                            .frame(width: 11, height: 11)
                            .background(accent, in: RoundedRectangle(cornerRadius: 2))
                            .offset(x: x(t) - 5.5, y: 0)
                    }
                }
                Rectangle().fill(Theme.text).frame(width: 2, height: 22).offset(x: x(deck.position) - 1, y: 8)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { g in
                guard deck.duration > 0 else { return }
                deck.seek(Double(min(1, max(0, g.location.x / w))) * deck.duration)
            })
        }
        .frame(height: 30)
    }
}
