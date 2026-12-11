import AppKit
import Observation
import SwiftUI
import WebKit

enum Transition: String, CaseIterable, Identifiable {
    case crossfade = "Crossfade", dip = "Dip to black", cut = "Cut"
    var id: String { rawValue }
}

@Observable final class Engine {
    static let shared = Engine()

    let decks: [Deck]
    let search = SearchModel()
    var crossfader = 0.0 { didSet { applyMix() } }
    var transition: Transition = .crossfade { didSet { applyMix() } }
    var smoothCurve = true { didSet { applyMix() } }
    var master = 0.9 { didSet { applyMix() } }
    var standby = false
    var stinger: String?               // overlay text while a Logo stinger is showing
    var midiName: String?
    var outputLabel = "Window"
    var outputFullScreen = false
    var showSettings = false
    var masterL = 0.0
    var masterR = 0.0

    @ObservationIgnored var output: OutputController!
    @ObservationIgnored let midi = MIDIController()
    @ObservationIgnored private var timers: [Timer] = []
    @ObservationIgnored private var snapping = [false, false]
    @ObservationIgnored private var leds: [Int: Bool] = [:]
    @ObservationIgnored private var lastVU: (UInt8, UInt8) = (255, 255)

    private init() {
        decks = [Deck(index: 0, video: DemoCatalogue.items[0]), Deck(index: 1, video: DemoCatalogue.items[1])]
        decks[0].queue = Array(DemoCatalogue.items[2...4])
        decks[1].queue = Array(DemoCatalogue.items[5...6])
        for d in decks {
            d.engine = self
            d.player.onEvent = { [weak d] t, body in
                guard let d else { return }
                switch t {
                case "state": d.state = body["s"] as? Int ?? d.state; if d.state == 1 { d.errorCode = nil }; Engine.shared.applyMix()
                case "error": d.errorCode = body["code"] as? Int
                case "ready": d.applyFX(); Engine.shared.applyMix()
                default: break
                }
            }
        }
        output = OutputController(a: decks[0].player, b: decks[1].player, overlayView: OutputOverlay(engine: self))
    }

    func start() {
        let main = NSScreen.main ?? NSScreen.screens[0]
        output.showWindowed(on: NSScreen.screens.first { $0 != main } ?? main)
        outputLabel = output.screenName
        applyMix()
        midi.onMessage = { [weak self] s, a, b in self?.handleMIDI(s, a, b) }
        midi.onConnectionChange = { [weak self] name in self?.midiName = name; self?.leds.removeAll() }
        midi.start()
        GoogleAuth.shared.refreshAccount()
        timers.append(Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in self?.snapshot() })
        timers.forEach { RunLoop.main.add($0, forMode: .common) }
    }

    func shutdown() {
        for (key, on) in leds where on { midi.send(0x90 | UInt8(key >> 8), UInt8(key & 0xFF), 0) }
        midi.send(0xB0, 0x03, 0); midi.send(0xB0, 0x04, 0)
    }

    // MARK: mix

    /// Layer opacities for the output (and the Program preview): deck A is drawn over deck B.
    func alphas() -> (a: Double, b: Double) {
        var x = crossfader
        if !smoothCurve { x = min(1, max(0, (x - 0.5) * 3 + 0.5)) }
        let fa = decks[0].hasPicture ? decks[0].volume : 0
        let fb = decks[1].hasPicture ? decks[1].volume : 0
        switch transition {
        case .crossfade: return (fa * (1 - x), fb * min(1, 2 * x))
        case .dip: return (fa * max(0, 1 - 2 * x), fb * max(0, 2 * x - 1))
        case .cut: return x < 0.5 ? (fa, 0) : (0, fb)
        }
    }

    /// Audio follows the faders: equal-power crossfade × channel fader × gain × master.
    func audioLevel(_ d: Deck) -> Double {
        var x = crossfader
        if !smoothCurve { x = min(1, max(0, (x - 0.5) * 3 + 0.5)) }
        let xf: Double
        switch transition {
        case .cut: xf = (d.index == 0) == (x < 0.5) ? 1 : 0
        default: xf = d.index == 0 ? cos(x * .pi / 2) : sin(x * .pi / 2)
        }
        let killed = d.kills.allSatisfy { $0 } ? 0.0 : 1.0
        return min(1, d.volume * xf * min(1, d.gain / 0.75) * master * killed)
    }

    func applyMix() {
        guard output != nil else { return }
        let (a, b) = alphas()
        output.setAlphas(a: a, b: b, hasA: decks[0].hasPicture, hasB: decks[1].hasPicture)
        for d in decks { d.player.volume(Int((audioLevel(d) * 100).rounded())) }
    }

    // MARK: output

    func showOutputWindowed() {
        let main = NSApp.mainWindow?.screen ?? NSScreen.main ?? NSScreen.screens[0]
        output.showWindowed(on: NSScreen.screens.first { $0 != main } ?? main)
        outputFullScreen = false; outputLabel = output.screenName
    }

    func showOutputFullScreen(_ screen: NSScreen) {
        output.showFullScreen(on: screen)
        outputFullScreen = true; outputLabel = screen.localizedName
    }

    func fireStinger(_ name: String) {
        switch name {
        case "Logo":
            withAnimation(.easeOut(duration: 0.25)) { stinger = "YouMix" }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { withAnimation(.easeIn(duration: 0.4)) { self.stinger = nil } }
        case "Horn": NSSound(named: "Submarine")?.play()
        case "Clap": NSSound(named: "Pop")?.play()
        default: break
        }
    }

    // MARK: loading

    func load(_ item: VideoItem?, to deck: Int, queue: Bool = false) {
        guard let item else { return }
        if queue { decks[deck].enqueue(item) } else { decks[deck].load(item) }
    }

    /// LOAD A/B on whatever is highlighted: a video loads (or queues); a playlist queues all its videos.
    func loadEntry(_ entry: ListEntry?, to deck: Int, queue: Bool = false) {
        switch entry {
        case .video(let v)?: load(v, to: deck, queue: queue)
        case .playlist(let p)?: queuePlaylist(p, on: deck)
        case nil: break
        }
    }

    func loadSelected(to deck: Int, queue: Bool = false) { loadEntry(search.selectedEntry, to: deck, queue: queue) }

    /// Adds every video of a playlist to a deck's Up next; an empty deck also loads the first one.
    func queuePlaylist(_ p: PlaylistRef, on index: Int) {
        search.items(of: p) { [weak self] items in
            guard let self, !items.isEmpty else { return }
            let d = self.decks[index]
            var rest = items
            if d.video == nil || d.state == 0 { d.load(rest.removeFirst()) }
            d.queue += rest
            self.search.status = "Queued \(items.count) video\(items.count == 1 ? "" : "s") from “\(p.title)” on deck \(d.letter)"
        }
    }

    /// Saves a YouTube playlist as a YouMix playlist (works offline afterwards, editable).
    func copyToYouMix(_ p: PlaylistRef) {
        search.items(of: p) { [weak self] items in
            guard !items.isEmpty else { return }
            PlaylistStore.shared.create(p.title, items: items)
            self?.search.status = "Saved “\(p.title)” in YouMix · \(items.count) videos"
        }
    }

    // MARK: timers

    private func tick() {
        for d in decks {
            d.poll {}
            // The YouTube embed gives no access to its audio, so meters are simulated from level and state.
            let lvl = d.isPlaying ? audioLevel(d) : 0
            d.meterL = max(lvl * Double.random(in: 0.55...0.95), d.meterL * 0.8)
            d.meterR = max(lvl * Double.random(in: 0.55...0.95), d.meterR * 0.8)
        }
        masterL = min(1, decks.map(\.meterL).reduce(0, +))
        masterR = min(1, decks.map(\.meterR).reduce(0, +))
        updateLEDs()
    }

    private func snapshot() {
        for d in decks where d.video != nil && !snapping[d.index] {
            snapping[d.index] = true
            let cfg = WKSnapshotConfiguration()
            cfg.snapshotWidth = 480
            d.player.webView.takeSnapshot(with: cfg) { [weak self, weak d] img, _ in
                self?.snapping[d?.index ?? 0] = false
                if let img, let d, d.hasPicture { d.preview = img }
            }
        }
    }

    // MARK: MIDI (Stanton DJC.4 map — see "Stanton DJC.4 MIDI map" in README.md)

    private func handleMIDI(_ status: UInt8, _ d1: UInt8, _ d2: UInt8) {
        let kind = status >> 4, ch = Int(status & 0x0F)
        let deck = decks[ch & 1]   // DECK SELECT C/D channels fold onto A/B
        if kind == 0x9 || kind == 0x8 {
            let pressed = kind == 0x9 && d2 > 0
            let shifted = d1 >= 0x32
            let note = shifted ? d1 - 0x32 : d1
            if note == 0x2D { deck.shift = pressed; return }
            guard pressed else { return }
            switch note {
            case 0x18: deck.togglePlay()
            case 0x17: deck.cue()
            case 0x16: deck.tap()
            case 0x08...0x0B: deck.hotCue(Int(note - 0x08), delete: shifted)
            case 0x04: deck.loopInPressed()
            case 0x05: deck.loopOutPressed()
            case 0x06: deck.toggleLoop()
            case 0x02: deck.scaleLoop(0.5)
            case 0x03: deck.scaleLoop(2)
            case 0x0C...0x0F: fireStinger(["Horn", "Logo", "Clap", ""][Int(note - 0x0C)])
            case 0x19...0x1B: deck.kills[Int(note - 0x19)].toggle()
            case 0x1C: deck.pfl.toggle()
            case 0x1F...0x21: deck.fx[Int(note - 0x1F)].on.toggle()
            case 0x22, 0x23: loadSelected(to: deck.index, queue: shifted)
            case 0x27:   // BROWSER SELECT: open the highlighted playlist; with SHIFT, go back
                if shifted { search.back() } else if let p = search.selectedEntry?.playlist { search.open(p) }
            default: break
            }
        } else if kind == 0xB {
            let v = Double(d2) / 127
            let rel = Int(d2) - 64
            switch d1 {
            case 0x07: deck.volume = v
            case 0x03: deck.gain = v
            case 0x04: deck.high = v
            case 0x05: deck.mid = v
            case 0x06: deck.low = v
            case 0x09...0x0B: deck.fx[Int(d1 - 0x09)].amount = v
            case 0x10 where ch == 0: crossfader = v
            case 0x0E where ch == 0: search.move(rel)
            case 0x2C where ch == 0: search.move(rel * 5)
            case 0x02: deck.jogAccum += Double(rel) * (deck.isPlaying ? 0.02 : 0.05)
            case 0x01: deck.scaleLoop(rel > 0 ? 2 : 0.5)
            default: break
            }
        }
    }

    private func updateLEDs() {
        guard midiName != nil else { return }
        var want: [Int: Bool] = [:]
        for d in decks {
            let ch = d.index << 8
            want[ch | 0x18] = d.isPlaying
            want[ch | 0x17] = !d.isPlaying && d.video != nil && abs(d.position - d.cuePoint) < 0.25
            for i in 0..<4 { want[ch | (0x08 + i)] = d.hotCues[i] != nil }
            want[ch | 0x06] = d.loopOn
            want[ch | 0x1C] = d.pfl
            for i in 0..<3 { want[ch | (0x19 + i)] = d.kills[i]; want[ch | (0x1F + i)] = d.fx[i].on }
        }
        for (key, on) in want where leds[key] != on {
            midi.send(0x90 | UInt8(key >> 8), UInt8(key & 0xFF), on ? 0x7F : 0)
            leds[key] = on
        }
        let vu = (UInt8(masterL * 0x54), UInt8(masterR * 0x54))
        if vu != lastVU { midi.send(0xB0, 0x03, vu.0); midi.send(0xB0, 0x04, vu.1); lastVU = vu }
    }
}

/// Drawn above both decks in the output: standby black and the Logo stinger.
struct OutputOverlay: View {
    let engine: Engine
    var body: some View {
        ZStack {
            if engine.standby { Color.black }
            if let s = engine.stinger {
                Text(s)
                    .font(.system(size: 96, weight: .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 20)
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
