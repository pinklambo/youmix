import SwiftUI

struct DeckView: View {
    @Bindable var deck: Deck
    var accent: Color { Theme.accent(deck.index) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            DeckPreviewView(deck: deck)
            Timeline(deck: deck, accent: accent)
            timeRow
            transport
            hotCues
            fxRow
        }
        .panel()
    }

    private var header: some View {
        HStack(spacing: 10) {
            DeckTile(deck: deck.index)
            VStack(alignment: .leading, spacing: 2) {
                Text(deck.video?.title ?? "No video loaded")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            StatusPill(text: deck.statusText, dot: statusColor)
        }
    }

    private var subtitle: String {
        guard let v = deck.video else { return "Pick a result and press LOAD \(deck.letter)" }
        return deck.duration > 0 ? "\(v.channel) · \(formatTime(deck.duration, tenths: false))" : v.channel
    }

    private var statusColor: Color {
        if deck.errorCode != nil { return Theme.live }
        switch deck.state { case 1: return Theme.ok; case 3: return Theme.accentA; case 5, 2: return Theme.ok.opacity(0.6); default: return Theme.muted }
    }

    private var timeRow: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(formatTime(deck.position)).font(Theme.mono(20, .medium)).foregroundStyle(Theme.text)
                .fixedSize().layoutPriority(2)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                SectionLabel("Speed")
                Text(String(format: "%.2f×", deck.rate)).font(Theme.mono(11.5)).foregroundStyle(Theme.text).fixedSize()
                Text("·").foregroundStyle(Theme.muted)
                Button { deck.tap() } label: { SectionLabel("Tap") }.buttonStyle(.plain).help("Tap on the beat to set the tempo (strobe sync)")
                Text("\(Int(deck.bpm)) BPM").font(Theme.mono(11.5)).foregroundStyle(Theme.text).fixedSize()
            }
            .fixedSize().layoutPriority(1)   // never wrap: the readout keeps its width, the spacers give way
            Spacer(minLength: 8)
            Text("-" + formatTime(max(0, deck.duration - deck.position))).font(Theme.mono(20, .medium)).foregroundStyle(Theme.muted)
                .fixedSize().layoutPriority(2)
        }
    }

    private var transport: some View {
        HStack(spacing: 8) {
            Button("CUE") { deck.cue() }.buttonStyle(DSButtonStyle())
            Button { deck.togglePlay() } label: {
                HStack(spacing: 6) {
                    Image(systemName: deck.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 11, weight: .bold))
                    Text(deck.isPlaying ? "PAUSE" : "PLAY")
                }
                .frame(minWidth: 76)
            }
            .buttonStyle(DSButtonStyle(kind: .primary(accent)))
            Spacer(minLength: 4)
            SectionLabel("Loop")
            Button("IN") { deck.loopInPressed() }.buttonStyle(DSButtonStyle())
            Button("OUT") { deck.loopOutPressed() }
                .buttonStyle(DSButtonStyle(kind: deck.loopOn ? .primary(accent) : .secondary))
            Spacer(minLength: 4)
            Button("÷") { deck.scaleLoop(0.5) }.buttonStyle(.plain).foregroundStyle(Theme.muted)
            Text(String(format: "%.1f s", deck.loopLength)).font(Theme.mono(12)).foregroundStyle(Theme.text).frame(minWidth: 44)
            Button("×") { deck.scaleLoop(2) }.buttonStyle(.plain).foregroundStyle(Theme.muted)
        }
    }

    private var hotCues: some View {
        HStack(spacing: 8) {
            SectionLabel("Hot cues").frame(width: 70, alignment: .leading)
            ForEach(0..<4, id: \.self) { i in
                let t = deck.hotCues[i]
                Pad(title: t.map { formatTime($0, tenths: false) } ?? "\(i + 1)",
                    style: t == nil ? .empty : (deck.lastHotCue == i ? .active : .set),
                    accent: accent) {
                    deck.hotCue(i, delete: NSEvent.modifierFlags.contains(.shift))
                }
                .help(t == nil ? "Set hot cue \(i + 1) here" : "Jump to hot cue \(i + 1) · shift-click to clear")
            }
        }
    }

    private var fxRow: some View {
        HStack(spacing: 8) {
            SectionLabel("Video FX").frame(width: 70, alignment: .leading)
            ForEach(0..<3, id: \.self) { i in FXSlotView(slot: $deck.fx[i], accent: accent) }
        }
    }
}

struct FXSlotView: View {
    @Binding var slot: FXSlot
    var accent: Color

    var body: some View {
        HStack(spacing: 8) {
            Knob(value: $slot.amount, size: 26, accent: slot.on ? accent : Theme.text, label: "AMT")
            VStack(alignment: .leading, spacing: 3) {
                Menu {
                    ForEach(FXKind.allCases) { k in Button(k.rawValue) { slot.kind = k } }
                } label: {
                    Text(slot.kind.rawValue + " ▾").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.text)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Button { slot.on.toggle() } label: {
                    Text(slot.on ? "ON · \(Int(slot.amount * 100))%" : "OFF")
                        .font(.system(size: 11)).foregroundStyle(slot.on ? Theme.text : Theme.muted)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(slot.on ? accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(slot.on ? accent : Theme.line))
    }
}

/// The deck's live preview: snapshots of the player in the output window, or its thumbnail before playback.
struct DeckPreviewView: View {
    let deck: Deck
    var body: some View {
        ZStack {
            Theme.canvas
            if deck.hasPicture, let img = deck.preview {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
            } else if let v = deck.video, let thumb = ThumbCache.shared.image(v) {
                // Not started yet: show the video's thumbnail ourselves (YouTube's own poster is hidden with its UI).
                Image(nsImage: thumb).resizable().aspectRatio(contentMode: .fill).opacity(deck.state == 5 ? 1 : 0.55)
            } else {
                Text("Load a video").font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            if deck.errorCode != nil {
                Text(deck.statusText + " — try another video").font(.system(size: 13, weight: .semibold))
                    .padding(8).background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 6)).foregroundStyle(.white)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture { deck.togglePlay() }
    }
}

struct QueueView: View {
    @Bindable var deck: Deck
    let engine: Engine
    @State private var hovering: Int?
    @State private var targeted = false
    @State private var dropBefore: Int?     // row the insertion line is shown above while dragging
    @State private var rowFrames: [Int: CGRect] = [:]
    private var space: String { "queue-\(deck.index)" }
    var accent: Color { Theme.accent(deck.index) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                DeckTile(deck: deck.index, size: 20)
                SectionLabel("Up next")
                Text("\(deck.queue.count)").font(.system(size: 11)).foregroundStyle(Theme.muted)
                Spacer()
                Text("Auto-advance").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                DSToggle(isOn: $deck.autoAdvance, accent: accent)
                Menu {
                    Button("Save Queue as Playlist…") {
                        if let name = promptForName(title: "Save Up next \(deck.letter) as a playlist", defaultName: deck.video?.title ?? "Deck \(deck.letter) set") {
                            let items = (deck.video.map { [$0] } ?? []) + deck.queue
                            PlaylistStore.shared.create(name, items: items)
                            engine.search.tab = .playlists
                        }
                    }
                    .disabled(deck.queue.isEmpty && deck.video == nil)
                    Button("Shuffle") { deck.queue.shuffle() }.disabled(deck.queue.count < 2)
                    Divider()
                    Button("Clear Queue", role: .destructive) { deck.queue.removeAll() }.disabled(deck.queue.isEmpty)
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted).frame(width: 22, height: 18)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Save this deck’s video and queue as a YouMix playlist")
            }
            ScrollView {
                VStack(spacing: 4) {
                    if deck.queue.isEmpty {
                        Text("Drag videos here from Search, or SHIFT + LOAD \(deck.letter)")
                            .font(.system(size: 12)).foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(.vertical, 10)
                    }
                    ForEach(Array(deck.queue.enumerated()), id: \.offset) { i, item in
                        row(i, item)
                            .overlay(alignment: .top) {
                                if dropBefore == i { Capsule().fill(accent).frame(height: 3).offset(y: -3.5).allowsHitTesting(false) }
                            }
                            .overlay(alignment: .bottom) {
                                if dropBefore == deck.queue.count && i == deck.queue.count - 1 {
                                    Capsule().fill(accent).frame(height: 3).offset(y: 3.5).allowsHitTesting(false)
                                }
                            }
                            .background(GeometryReader { g in
                                Color.clear.preference(key: RowFrames.self, value: [i: g.frame(in: .named(space))])
                            })
                    }
                }
                .coordinateSpace(name: space)
                .onPreferenceChange(RowFrames.self) { rowFrames = $0 }
                .onDrop(of: [.utf8PlainText, .plainText], delegate: QueueDropDelegate(
                    frames: { rowFrames }, dropBefore: $dropBefore, perform: { ids, at in drop(ids, at: at) }))
                .padding(.top, 2)
            }
            .scrollIndicators(.never)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .panel()
        .overlay {   // whole panel is the drop target: highlight it while something is dragged over
            if targeted || dropBefore != nil {
                RoundedRectangle(cornerRadius: 12).fill(accent.opacity(0.05))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(accent.opacity(0.8), lineWidth: 1.5))
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: String.self) { ids, _ in
            drop(ids, at: deck.queue.count); return !ids.isEmpty
        } isTargeted: { targeted = $0 }
    }

    /// Drag payload for a queue row: "q:<deck>:<index>".
    private func queueID(_ i: Int) -> String { "q:\(deck.index):\(i)" }

    /// Drops at a queue position: a row from this queue moves, a row from the other deck's queue moves across,
    /// a search result is inserted, a playlist is appended.
    private func drop(_ ids: [String], at target: Int) {
        var at = min(target, deck.queue.count)
        for id in ids {
            let parts = id.split(separator: ":")
            if parts.count == 3, parts[0] == "q", let d = Int(parts[1]), let j = Int(parts[2]), engine.decks.indices.contains(d) {
                let src = engine.decks[d]
                guard src.queue.indices.contains(j) else { continue }
                if d == deck.index {
                    guard j != at && j + 1 != at else { continue }   // dropped onto itself
                    let item = deck.queue.remove(at: j)
                    if j < at { at -= 1 }
                    deck.queue.insert(item, at: at)
                    at += 1
                } else {
                    deck.queue.insert(src.queue.remove(at: j), at: at)
                    at += 1
                }
                continue
            }
            switch engine.search.entry(forDragID: id) {
            case .video(let v)?: deck.queue.insert(v, at: at); at += 1
            case .playlist(let p)?: engine.queuePlaylist(p, on: deck.index)
            case nil: break
            }
        }
    }

    private func row(_ i: Int, _ item: VideoItem) -> some View {
        HStack(spacing: 10) {
          HStack(spacing: 10) {   // drag handle area (buttons stay outside it so their clicks aren't delayed)
            Image(systemName: "line.3.horizontal").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering == i ? Theme.muted : Theme.lineStrong)
            ZStack {
                Theme.canvas
                if let img = ThumbCache.shared.image(item) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
            }
            .frame(width: 80, height: 45).clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text([item.channel, item.duration.map { formatTime($0, tenths: false) }].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 4)
          }
          .contentShape(Rectangle())
          .draggable(queueID(i)) {
              HStack(spacing: 8) {
                  if let img = ThumbCache.shared.image(item) {
                      Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).frame(width: 48, height: 27).clipShape(RoundedRectangle(cornerRadius: 4))
                  }
                  Text(item.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
              }
              .padding(6).frame(maxWidth: 300).background(Theme.surface2, in: RoundedRectangle(cornerRadius: 6))
          }
            if hovering == i {
                Button { deck.load(item, autoplay: true); deck.queue.remove(at: i) } label: { Image(systemName: "play.fill") }
                    .buttonStyle(.plain).foregroundStyle(Theme.text).help("Play now on deck \(deck.letter)")
                Button { deck.queue.remove(at: i) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted).help("Remove from queue")
            } else if i == 0 {
                Text("NEXT").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(accent, in: RoundedRectangle(cornerRadius: 4))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(i == 0 ? accent.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hovering = $0 ? i : (hovering == i ? nil : hovering) }
    }
}

private struct RowFrames: PreferenceKey {
    static var defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) { value.merge(nextValue()) { $1 } }
}

/// One drop target for the whole Up next list: the insertion point follows the cursor
/// (above a row's middle inserts before it, below inserts after), shown live as a line.
private struct QueueDropDelegate: DropDelegate {
    let frames: () -> [Int: CGRect]
    @Binding var dropBefore: Int?
    let perform: ([String], Int) -> Void

    private func index(_ info: DropInfo) -> Int {
        let rows = frames().sorted { $0.key < $1.key }
        return rows.first { info.location.y < $0.value.midY }?.key ?? rows.count
    }

    func dropEntered(info: DropInfo) { dropBefore = index(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { dropBefore = index(info); return DropProposal(operation: .move) }
    func dropExited(info: DropInfo) { dropBefore = nil }

    func performDrop(info: DropInfo) -> Bool {
        let at = index(info)
        dropBefore = nil
        let providers = info.itemProviders(for: [.utf8PlainText, .plainText])
        guard !providers.isEmpty else { return false }
        var ids: [String?] = Array(repeating: nil, count: providers.count)
        let group = DispatchGroup()
        for (n, p) in providers.enumerated() {
            group.enter()
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                DispatchQueue.main.async { ids[n] = obj as? String; group.leave() }
            }
        }
        group.notify(queue: .main) { perform(ids.compactMap { $0 }, at) }
        return true
    }
}
