import SwiftUI

struct MixerView: View {
    @Bindable var engine: Engine
    var a: Deck { engine.decks[0] }
    var b: Deck { engine.decks[1] }
    private let gap: CGFloat = 24        // minimum space between mixer sections

    var body: some View {
        // Upper section gaps grow with the window; Headphones sits just above Stingers; the faders take the rest (see MixerStack).
        MixerStack(minGap: gap) {
            VStack(spacing: 12) {
                HStack {
                    SectionLabel("Program output")
                    Spacer()
                    StatusPill(text: engine.standby ? "STANDBY" : "LIVE", dot: engine.standby ? Theme.muted : Theme.live)
                }
                ProgramPreview(engine: engine)
            }
            EQSection(a: a, b: b)
            VStack(spacing: 14) {
                transitionRow
                HStack(spacing: 8) {
                    Text("A").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    Crossfader(value: $engine.crossfader)
                    Text("B").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                }
            }
            channelFaders.layoutValue(key: IsFaderSlot.self, value: true)
            headphones
            stingers.layoutValue(key: TightAbove.self, value: true)
        }
        .panel()
    }

    private var transitionRow: some View {
        HStack(spacing: 8) {
            SectionLabel("Transition")
            Menu {
                ForEach(Transition.allCases) { t in Button(t.rawValue) { engine.transition = t } }
            } label: {
                Text(engine.transition.rawValue + " ▾").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.lineStrong))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            Spacer(minLength: 4)
            Button(engine.smoothCurve ? "Curve: smooth" : "Curve: sharp") { engine.smoothCurve.toggle() }
                .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                .help("Crossfader curve (the DJC.4 CROSS FADER CURVE knob)")
        }
    }

    private var channelFaders: some View {
        HStack(alignment: .top, spacing: 16) {
            faderColumn(a, "A · OPACITY + VOL")
            VStack(spacing: 4) { Meter(level: engine.masterL); Text("L").font(.system(size: 10)).foregroundStyle(Theme.muted) }.padding(.vertical, 8)
            VStack(spacing: 4) { Meter(level: engine.masterR); Text("R").font(.system(size: 10)).foregroundStyle(Theme.muted) }.padding(.vertical, 8)
            faderColumn(b, "B · OPACITY + VOL")
        }
        .frame(maxWidth: .infinity)
    }

    private func faderColumn(_ d: Deck, _ label: String) -> some View {
        VStack(spacing: 4) {
            VFader(value: Bindable(d).volume, accent: Theme.accent(d.index))
            Text(label).font(.system(size: 10, weight: .medium)).tracking(0.6).foregroundStyle(Theme.muted).fixedSize()
        }
        .frame(width: 101)
    }

    private var headphones: some View {
        HStack(spacing: 6) {
            SectionLabel("Headphones")
            Pad(title: "CUE A", style: a.pfl ? .active : .set, accent: Theme.accentA, height: 36) { a.pfl.toggle() }.frame(width: 58)
            Pad(title: "CUE B", style: b.pfl ? .active : .set, accent: Theme.accentB, height: 36) { b.pfl.toggle() }.frame(width: 58)
            Spacer(minLength: 0)
            Knob(value: $engine.master, size: 30, defaultValue: 0.9, label: "Master")
        }
        .help("Headphone cue needs a separate audio route — shown here, routing comes in a later build")
    }

    private var stingers: some View {
        VStack(spacing: 8) {
            SectionLabel("Stingers")
            HStack(spacing: 6) {
                ForEach(["Horn", "Logo", "Clap"], id: \.self) { s in
                    Button(s) { engine.fireStinger(s) }
                        .buttonStyle(DSButtonStyle(kind: .secondary, height: 36))
                        .frame(maxWidth: .infinity)
                }
                Pad(title: "+", style: .empty, accent: Theme.text) {}.help("Add a stinger (later build)")
            }
        }
    }
}

/// The program mix, composed from the two deck snapshots with the same opacities as the output window.
struct ProgramPreview: View {
    let engine: Engine
    var body: some View {
        let (aa, ab) = engine.alphas()
        ZStack {
            Color.black
            if let img = engine.decks[1].preview { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).opacity(ab) }
            if let img = engine.decks[0].preview { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).opacity(aa) }
            if let s = engine.stinger { Text(s).font(.system(size: 28, weight: .heavy)).foregroundStyle(.white) }
            if engine.standby { Color.black; SectionLabel("Standby") }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// Gain + 3-band EQ per channel, columns aligned over the channel faders.
struct EQSection: View {
    @Bindable var a: Deck
    @Bindable var b: Deck

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                DeckTile(deck: 0, size: 18).frame(width: 101)
                SectionLabel("EQ + Gain").frame(maxWidth: .infinity)
                DeckTile(deck: 1, size: 18).frame(width: 101)
            }
            Spacer().frame(height: 14)
            row("Gain", $a.gain, $b.gain, defaultValue: 0.75, bipolar: false, emphasised: true)
            Spacer().frame(height: 16)
            row("High", $a.high, $b.high, kill: 0)
            Spacer().frame(height: 16)
            row("Mid", $a.mid, $b.mid, kill: 1)
            Spacer().frame(height: 16)
            row("Low", $a.low, $b.low, kill: 2)
        }
        .padding(.horizontal, 4)
        .help("The YouTube embed doesn't expose its audio, so EQ is visual in this prototype; GAIN and KILL (all three bands) do change the level")
    }

    private func row(_ name: String, _ va: Binding<Double>, _ vb: Binding<Double>, defaultValue: Double = 0.5,
                     bipolar: Bool = true, emphasised: Bool = false, kill: Int? = nil) -> some View {
        HStack {
            Knob(value: va, size: 42, accent: Theme.accentA, defaultValue: defaultValue, bipolar: bipolar).frame(width: 101)
            Text(name.uppercased())
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(emphasised ? Theme.text : Theme.muted)
                .frame(maxWidth: .infinity)
            Knob(value: vb, size: 42, accent: Theme.accentB, defaultValue: defaultValue, bipolar: bipolar).frame(width: 101)
        }
    }
}

private struct IsFaderSlot: LayoutValueKey { static let defaultValue = false }
private struct TightAbove: LayoutValueKey { static let defaultValue = false }

/// Vertical stack for the mixer panel. Every section keeps its natural height except the channel faders.
/// The ordinary gaps grow with the window, each getting an even share of the spare height (worked out as if the
/// faders were `faderBase` tall, never less than `minGap`). The gaps beside the faders and above a `TightAbove`
/// section stay small and fixed, and the faders take all the remaining height.
struct MixerStack: Layout {
    var minGap: CGFloat = 24
    var besideFader: CGFloat = 12
    var tightGap: CGFloat = 14
    var faderBase: CGFloat = 230
    var faderMin: CGFloat = 150

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 312
        let fixed = fixedHeights(subviews, width: w)
        let minimum = fixed.reduce(0, +) + gapKinds(subviews).reduce(0) { $0 + fixedGap($1, flexible: minGap) } + faderMin
        return CGSize(width: w, height: max(minimum, proposal.height ?? minimum))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let fixed = fixedHeights(subviews, width: bounds.width)
        let kinds = gapKinds(subviews)
        let avail = bounds.height - fixed.reduce(0, +)                // room for the gaps and the faders
        let g = max(minGap, (avail - faderBase) / CGFloat(max(1, kinds.count)))
        let gapsTotal = kinds.reduce(0) { $0 + fixedGap($1, flexible: g) }
        let faderH = max(faderMin, avail - gapsTotal)
        var y = bounds.minY
        for (i, v) in subviews.enumerated() {
            if i > 0 { y += fixedGap(kinds[i - 1], flexible: g) }
            let h = v[IsFaderSlot.self] ? faderH : fixed[i]
            v.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: h))
            y += h
        }
    }

    private enum Gap { case flexible, beside, tight }

    /// The kind of gap before each subview after the first.
    private func gapKinds(_ subviews: Subviews) -> [Gap] {
        subviews.indices.dropFirst().map { i in
            if subviews[i][IsFaderSlot.self] || subviews[i - 1][IsFaderSlot.self] { return .beside }
            return subviews[i][TightAbove.self] ? .tight : .flexible
        }
    }

    private func fixedGap(_ k: Gap, flexible: CGFloat) -> CGFloat {
        switch k { case .flexible: return flexible; case .beside: return besideFader; case .tight: return tightGap }
    }

    private func fixedHeights(_ subviews: Subviews, width: CGFloat) -> [CGFloat] {
        subviews.map { $0[IsFaderSlot.self] ? 0 : $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }
}
