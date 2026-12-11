import AppKit
import Observation

enum FXKind: String, CaseIterable, Identifiable, Codable {
    case blur = "Blur", hue = "Hue", strobe = "Strobe", mono = "B&W", invert = "Invert", contrast = "Contrast", saturate = "Saturation"
    var id: String { rawValue }
}

struct FXSlot: Equatable {
    var kind: FXKind
    var on = false
    var amount = 0.5

    /// CSS filter applied to the player iframe (strobe is handled separately).
    var css: String? {
        guard on else { return nil }
        switch kind {
        case .blur: return "blur(\(Int(amount * 40))px)"
        case .hue: return "hue-rotate(\(Int(amount * 360))deg)"
        case .mono: return "grayscale(\(String(format: "%.2f", amount)))"
        case .invert: return "invert(\(String(format: "%.2f", amount)))"
        case .contrast: return "contrast(\(String(format: "%.2f", 1 + amount * 2)))"
        case .saturate: return "saturate(\(String(format: "%.2f", 1 + amount * 3)))"
        case .strobe: return nil
        }
    }
}

@Observable final class Deck {
    let index: Int
    let player: YTPlayer
    @ObservationIgnored weak var engine: Engine?

    var video: VideoItem?
    var position = 0.0
    var duration = 0.0
    var rate = 1.0
    var state = -1          // YouTube: -1 unstarted, 0 ended, 1 playing, 2 paused, 3 buffering, 5 cued
    var errorCode: Int?
    var preview: NSImage?

    var cuePoint = 0.0
    var hotCues: [Double?] = [nil, nil, nil, nil]
    var lastHotCue: Int?
    var loopIn: Double?
    var loopOut: Double?
    var loopOn = false
    var loopLength = 4.0
    var bpm = 124.0
    @ObservationIgnored private var taps: [Date] = []

    var fx: [FXSlot] = [FXSlot(kind: .blur), FXSlot(kind: .hue), FXSlot(kind: .strobe)] { didSet { applyFX() } }

    // Mixer channel (knobs 0…1; EQ centre 0.5 = flat)
    var volume = 0.85 { didSet { engine?.applyMix() } }
    var gain = 0.75 { didSet { engine?.applyMix() } }
    var high = 0.5
    var mid = 0.5
    var low = 0.5
    var kills = [false, false, false] { didSet { engine?.applyMix() } }
    var pfl = false
    var meterL = 0.0
    var meterR = 0.0

    var queue: [VideoItem] = []
    var autoAdvance = true
    var shift = false
    @ObservationIgnored var jogAccum = 0.0

    init(index: Int, video: VideoItem?) {
        self.index = index
        self.video = video
        player = YTPlayer(videoID: video?.id)
    }

    var letter: String { index == 0 ? "A" : "B" }
    var isPlaying: Bool { state == 1 || state == 3 }
    var hasVideo: Bool { video != nil && errorCode == nil }
    /// Started at least once (playing, paused or buffering): before that the embed shows YouTube's poster
    /// and play button, which must never reach the output.
    var hasPicture: Bool { hasVideo && (state == 1 || state == 2 || state == 3) }

    var statusText: String {
        if let e = errorCode {
            switch e {
            case 101, 150: return "Not embeddable"
            case 100: return "Not found"
            default: return "Error \(e)"
            }
        }
        guard video != nil else { return "Empty" }
        switch state {
        case 1: return "Playing"
        case 2: return "Paused"
        case 3: return "Buffering"
        case 0: return "Ended"
        case 5: return "Cued"
        default: return "Loading"
        }
    }

    // MARK: transport

    func load(_ item: VideoItem, autoplay: Bool = false) {
        video = item
        errorCode = nil
        position = 0; duration = item.duration ?? 0; state = -1
        cuePoint = 0; hotCues = [nil, nil, nil, nil]; lastHotCue = nil
        loopIn = nil; loopOut = nil; loopOn = false
        preview = nil
        if autoplay { player.loadAndPlay(item.id) } else { player.cue(item.id) }
        engine?.applyMix()
    }

    func togglePlay() {
        guard video != nil else { return }
        if isPlaying { player.pause(); state = 2 } else { player.play() }
    }

    /// CDJ-style cue: while playing, return to the cue point and pause; while paused, set it here.
    func cue() {
        guard video != nil else { return }
        if isPlaying { player.pause(); seek(cuePoint); state = 2 } else { cuePoint = position }
    }

    func seek(_ t: Double) {
        let t = max(0, duration > 0 ? min(t, duration - 0.1) : t)
        position = t
        player.seek(t)
    }

    func hotCue(_ i: Int, delete: Bool = false) {
        guard video != nil else { return }
        if delete { hotCues[i] = nil; if lastHotCue == i { lastHotCue = nil }; return }
        if let t = hotCues[i] {
            seek(t); lastHotCue = i
            if !isPlaying { player.play() }
        } else {
            hotCues[i] = position; lastHotCue = i
        }
    }

    func loopInPressed() { loopIn = position; loopOut = nil; loopOn = false }

    func loopOutPressed() {
        if loopOn { loopOn = false; return }
        let start = loopIn ?? max(0, position - loopLength)
        loopIn = start
        loopOut = max(start + 0.2, position)
        loopLength = (loopOut ?? start) - start
        loopOn = true
    }

    func toggleLoop() {
        if loopOn { loopOn = false; return }
        let start = position
        loopIn = start; loopOut = start + loopLength; loopOn = true
    }

    func scaleLoop(_ f: Double) {
        loopLength = min(64, max(0.25, loopLength * f))
        if loopOn, let i = loopIn { loopOut = i + loopLength }
    }

    func tap() {
        let now = Date()
        taps = taps.filter { now.timeIntervalSince($0) < 2.5 } + [now]
        guard taps.count >= 2 else { return }
        let gaps = zip(taps.dropFirst(), taps).map { $0.timeIntervalSince($1) }
        let avg = gaps.reduce(0, +) / Double(gaps.count)
        if avg > 0.2 { bpm = (60 / avg).rounded() }
        applyFX()
    }

    // MARK: video FX

    func applyFX() {
        player.filter(fx.compactMap(\.css).joined(separator: " "))
        if let s = fx.first(where: { $0.kind == .strobe && $0.on }) {
            // Amount picks the beat division: 1, 1/2, 1/4, 1/8 of a beat.
            let division = pow(2.0, (s.amount * 3).rounded())
            player.strobe(periodMs: Int(60_000 / bpm / division))
        } else {
            player.strobe(periodMs: 0)
        }
    }

    // MARK: queue

    func enqueue(_ item: VideoItem) { queue.append(item) }

    func playNextFromQueue() {
        guard !queue.isEmpty else { return }
        load(queue.removeFirst(), autoplay: true)
    }

    // MARK: polling

    func poll(_ done: @escaping () -> Void) {
        player.info { [weak self] info in
            guard let self, let info else { done(); return }
            self.position = info.time
            if info.duration > 0 { self.duration = info.duration }
            let ended = info.state == 0 && self.state != 0
            if self.state != info.state { self.state = info.state; self.engine?.applyMix() }
            self.rate = info.rate
            if var v = self.video {
                var changed = false
                if v.duration == nil, info.duration > 0 { v.duration = info.duration; changed = true; self.engine?.search.learn(duration: info.duration, for: v.id) }
                if v.title.isEmpty || v.title == v.id, !info.title.isEmpty { v.title = info.title; v.channel = info.author; changed = true }
                if changed { self.video = v }
            }
            if self.loopOn, let i = self.loopIn, let o = self.loopOut, self.position >= o - 0.05 { self.seek(i) }
            if ended, self.autoAdvance { self.playNextFromQueue() }
            if self.jogAccum != 0 {
                self.seek(self.position + self.jogAccum)
                self.jogAccum = 0
            }
            done()
        }
    }
}
