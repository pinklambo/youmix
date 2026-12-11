import SwiftUI

struct SearchPanel: View {
    @Bindable var engine: Engine
    var search: SearchModel { engine.search }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                tabs
                if let p = search.opened {
                    openedHeader(p)
                } else if search.tab == .search {
                    field
                    chips
                }
                HStack {
                    if search.loading { ProgressView().controlSize(.mini) }
                    Text(statusText).font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .help("DJC.4: BROWSER scrolls · LOAD A / B loads (SHIFT queues) · SELECT opens a playlist, SHIFT + SELECT goes back")
            }
            .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 12)
            list
        }
        .frame(width: 400)
        .frame(maxHeight: .infinity)
        .background(Theme.surface)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
    }

    private var statusText: String {
        if search.opened == nil && search.tab == .playlists {
            let n = search.visible.count
            if GoogleAuth.shared.isSignedIn { return search.accountName.map { "Signed in as \($0) · \(n) playlists" } ?? "Loading your playlists…" }
            return n == 0 ? "Save a deck’s queue, or sign in with Google in Settings" : "\(n) playlists"
        }
        return search.status
    }

    // MARK: header pieces

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(PanelTab.allCases) { t in
                let on = search.tab == t && search.opened == nil
                Button {
                    search.tab = t
                    if t == .playlists, GoogleAuth.shared.isSignedIn, search.myPlaylists.isEmpty { search.refreshMyPlaylists() }
                } label: {
                    Text(t.rawValue).font(.system(size: 13, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? Theme.text : Theme.muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 5)
                        .background(on ? Theme.canvas : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 8))
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
            TextField("Search YouTube or paste a link", text: Bindable(search).query)
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.text)
                .onSubmit { search.run() }
            if !search.query.isEmpty {
                Button { search.query = ""; search.run() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 14).frame(height: 40)
        .background(Theme.canvas, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.lineStrong))
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(SearchChip.allCases) { c in
                    let on = search.chip == c
                    Button(c.rawValue) { search.chip = c; if !search.query.isEmpty { search.run() } }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(on ? Theme.canvas : Theme.text)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(on ? Theme.text : Theme.surface3, in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .scrollIndicators(.never)
    }

    private func openedHeader(_ p: PlaylistRef) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button { search.back() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28)
                        .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain).foregroundStyle(Theme.text).help("Back (SHIFT + SELECT on the DJC.4)")
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(p.isLocal ? "Saved in YouMix" : p.channel).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                PlaylistMenu(playlist: p, engine: engine)
            }
            HStack(spacing: 6) {
                Button("Queue all on A") { engine.queuePlaylist(p, on: 0) }
                    .buttonStyle(DSButtonStyle(kind: .primary(Theme.accentA), height: 28, fontSize: 12))
                Button("Queue all on B") { engine.queuePlaylist(p, on: 1) }
                    .buttonStyle(DSButtonStyle(kind: .primary(Theme.accentB), height: 28, fontSize: 12))
                Spacer()
            }
        }
    }

    // MARK: list

    private var list: some View {
        let entries = search.visible
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { i, entry in
                        if let header = sectionHeader(at: i, entries) {
                            SectionLabel(header).padding(.horizontal, 6).padding(.top, i == 0 ? 0 : 10)
                        }
                        row(entry, index: i)
                            .id(entry.id)
                            .onAppear { if i >= entries.count - 4, search.hasMore { search.loadMore() } }
                    }
                    if search.loadingMore {
                        HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }.padding(8)
                    }
                    if entries.isEmpty && !search.loading { emptyState }
                }
                .padding(.horizontal, 6).padding(.bottom, 12)
            }
            .onChange(of: search.selected) { _, i in
                let v = search.visible
                guard v.indices.contains(i) else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(v[i].id, anchor: .center) }
            }
        }
    }

    @ViewBuilder private func row(_ entry: ListEntry, index i: Int) -> some View {
        let selected = i == search.selected
        switch entry {
        case .video(let v):
            ResultCard(item: v, selected: selected, onDeck: engine.decks.first { $0.video?.id == v.id }?.index, engine: engine,
                       removeFromOpened: search.opened?.isLocal == true ? { removeFromOpened(i) } : nil,
                       dragID: entry.id) { clicks in
                search.selected = i
                if clicks == 2 { engine.loadEntry(entry, to: engine.decks[0].isPlaying ? 1 : 0) }
            }
        case .playlist(let p):
            PlaylistCard(playlist: p, selected: selected, engine: engine, dragID: entry.id) { clicks in
                search.selected = i
                if clicks == 2 { search.open(p) }
            }
        }
    }

    private func removeFromOpened(_ i: Int) {
        guard let p = search.opened, case .local(let id) = p.source else { return }
        PlaylistStore.shared.remove(at: i, from: id)
        search.reloadOpenedLocal()
    }

    private func sectionHeader(at i: Int, _ entries: [ListEntry]) -> String? {
        guard search.opened == nil, search.tab == .playlists, let p = entries[i].playlist else { return nil }
        let prevLocal = i > 0 ? entries[i - 1].playlist?.isLocal : nil
        if p.isLocal && prevLocal != true { return "Saved in YouMix" }
        if !p.isLocal && i == 0 { return search.accountName.map { "YouTube · \($0)" } ?? "YouTube" }
        return nil
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: search.opened != nil ? "music.note.list" : "rectangle.stack").font(.system(size: 22)).foregroundStyle(Theme.muted)
            Text(search.opened != nil ? "This playlist is empty." : "No playlists yet.")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            Text("Use ••• on a deck’s Up next to save its queue, or right-click any result → Add to playlist.")
                .font(.system(size: 12)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(24)
    }
}

// MARK: - Cards

/// YouTube-style video result (Figma component "Result card").
struct ResultCard: View {
    let item: VideoItem
    let selected: Bool
    let onDeck: Int?
    let engine: Engine
    var removeFromOpened: (() -> Void)?
    var dragID = ""
    var onTap: (Int) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            thumbnail.modifier(CardTapArea(dragID: dragID, title: item.title, onTap: onTap))
            VStack(alignment: .leading, spacing: 4) {
              VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    Text(item.channel).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                    if item.verified { Image(systemName: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(Theme.muted) }
                }
                HStack(spacing: 6) {
                    if !item.meta.isEmpty { Text(item.meta).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1) }
                    if item.isLive {
                        Text("LIVE").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(Theme.watched, in: RoundedRectangle(cornerRadius: 4))
                    }
                    if let d = onDeck {
                        Text("ON \(d == 0 ? "A" : "B")").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(Theme.accent(d), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .modifier(CardTapArea(dragID: dragID, title: item.title, onTap: onTap))
                if selected {
                    HStack(spacing: 6) {
                        Button("Load A") { engine.loadEntry(.video(item), to: 0, queue: NSEvent.modifierFlags.contains(.shift)) }
                            .buttonStyle(DSButtonStyle(kind: .primary(Theme.accentA), height: 26, fontSize: 11.5))
                        Button("Load B") { engine.loadEntry(.video(item), to: 1, queue: NSEvent.modifierFlags.contains(.shift)) }
                            .buttonStyle(DSButtonStyle(kind: .primary(Theme.accentB), height: 26, fontSize: 11.5))
                        VideoMenu(item: item, engine: engine, removeFromOpened: removeFromOpened)
                    }
                    .padding(.top, 4)
                    .help("Shift-click to add to the deck’s Up next queue")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(selected ? Theme.surface2 : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.lineStrong : .clear))
        .contentShape(Rectangle())
        .contextMenu { VideoMenuItems(item: item, engine: engine, removeFromOpened: removeFromOpened) }
    }

    private var thumbnail: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Theme.canvas
                if let img = ThumbCache.shared.image(item) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
            }
            .frame(width: 168, height: 94).clipped()
            if let d = item.duration {
                Text(formatTime(d, tenths: false)).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 4).padding(.vertical, 2).background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
                    .padding(6)
            }
            if item.isNew {
                Text("New").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color(hex: 0x0F0F0F))
                    .padding(.horizontal, 5).padding(.vertical, 2).background(.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 4))
                    .padding(6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if let d = onDeck, engine.decks[d].duration > 0 {
                let deck = engine.decks[d]
                GeometryReader { g in
                    Rectangle().fill(Theme.watched).frame(width: g.size.width * min(1, deck.position / deck.duration), height: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .frame(width: 168, height: 94)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// Playlist result: thumbnail with YouTube's side band showing the video count.
struct PlaylistCard: View {
    let playlist: PlaylistRef
    let selected: Bool
    let engine: Engine
    var dragID = ""
    var onTap: (Int) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
          ZStack(alignment: .trailing) {
                ZStack {
                    Theme.surface3
                    if let img = ThumbCache.shared.image(url: playlist.thumb) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                    else { Image(systemName: playlist.isLocal ? "music.note.list" : "heart").font(.system(size: 22)).foregroundStyle(Theme.muted) }
                }
                .frame(width: 168, height: 94).clipped()
                VStack(spacing: 4) {
                    Image(systemName: "list.bullet").font(.system(size: 14, weight: .semibold))
                    Text(playlist.count.map(String.init) ?? "–").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(width: 60, height: 94)
                .background(.black.opacity(0.72))
            }
            .frame(width: 168, height: 94)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .modifier(CardTapArea(dragID: dragID, title: playlist.title, onTap: onTap))
            VStack(alignment: .leading, spacing: 4) {
              VStack(alignment: .leading, spacing: 4) {
                Text(playlist.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text(playlist.channel).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                Text(playlist.count.map { "Playlist · \($0) video\($0 == 1 ? "" : "s")" } ?? "Playlist")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .modifier(CardTapArea(dragID: dragID, title: playlist.title, onTap: onTap))
                if selected {
                    HStack(spacing: 6) {
                        Button("Open") { engine.search.open(playlist) }.buttonStyle(DSButtonStyle(height: 26, fontSize: 11.5, hPad: 8))
                        Button("Queue A") { engine.queuePlaylist(playlist, on: 0) }
                            .buttonStyle(DSButtonStyle(kind: .primary(Theme.accentA), height: 26, fontSize: 11.5, hPad: 8))
                        Button("Queue B") { engine.queuePlaylist(playlist, on: 1) }
                            .buttonStyle(DSButtonStyle(kind: .primary(Theme.accentB), height: 26, fontSize: 11.5, hPad: 8))
                    }
                    .fixedSize()
                    .padding(.top, 4)
                    .help("SELECT on the DJC.4 opens it; LOAD A/B queues every video")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(selected ? Theme.surface2 : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.lineStrong : .clear))
        .contentShape(Rectangle())
        .contextMenu { PlaylistMenuItems(playlist: playlist, engine: engine) }
    }
}

/// Click/drag target for a card's thumbnail and text (not its buttons). Reads the click count from the event,
/// so a single click selects immediately and a double click acts, without the delay a count: 2 gesture adds
/// (that delay also swallowed the first click on the card's Load buttons).
struct CardTapArea: ViewModifier {
    let dragID: String
    let title: String
    let onTap: (Int) -> Void
    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture { onTap(NSApp.currentEvent?.clickCount ?? 1) }
            .draggable(dragID) {
                Text(title).font(.system(size: 12, weight: .semibold)).padding(8)
                    .background(Theme.surface2, in: RoundedRectangle(cornerRadius: 6))
            }
    }
}

// MARK: - Menus

struct VideoMenuItems: View {
    let item: VideoItem
    let engine: Engine
    var removeFromOpened: (() -> Void)?

    var body: some View {
        Button("Load on Deck A") { engine.loadEntry(.video(item), to: 0) }
        Button("Load on Deck B") { engine.loadEntry(.video(item), to: 1) }
        Button("Queue on Deck A") { engine.loadEntry(.video(item), to: 0, queue: true) }
        Button("Queue on Deck B") { engine.loadEntry(.video(item), to: 1, queue: true) }
        Divider()
        Menu("Add to Playlist") {
            ForEach(PlaylistStore.shared.playlists) { p in Button(p.name) { PlaylistStore.shared.add([item], to: p.id) } }
            if !PlaylistStore.shared.playlists.isEmpty { Divider() }
            Button("New Playlist…") {
                if let name = promptForName(title: "New playlist", defaultName: "New playlist") { PlaylistStore.shared.create(name, items: [item]) }
            }
        }
        if let removeFromOpened { Button("Remove from This Playlist", role: .destructive, action: removeFromOpened) }
        Divider()
        Button("Open on YouTube") { NSWorkspace.shared.open(URL(string: "https://www.youtube.com/watch?v=\(item.id)")!) }
    }
}

struct VideoMenu: View {
    let item: VideoItem
    let engine: Engine
    var removeFromOpened: (() -> Void)?
    var body: some View {
        Menu { VideoMenuItems(item: item, engine: engine, removeFromOpened: removeFromOpened) } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.text)
                .frame(width: 28, height: 26).background(Theme.canvas, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.lineStrong))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
}

struct PlaylistMenuItems: View {
    let playlist: PlaylistRef
    let engine: Engine

    var body: some View {
        Button("Open") { engine.search.open(playlist) }
        Button("Queue All on Deck A") { engine.queuePlaylist(playlist, on: 0) }
        Button("Queue All on Deck B") { engine.queuePlaylist(playlist, on: 1) }
        Divider()
        switch playlist.source {
        case .youtube(let id):
            Button("Save a Copy in YouMix") { engine.copyToYouMix(playlist) }
            Button("Open on YouTube") { NSWorkspace.shared.open(URL(string: "https://www.youtube.com/playlist?list=\(id)")!) }
        case .local(let id):
            Button("Rename…") {
                if let name = promptForName(title: "Rename playlist", defaultName: playlist.title, confirm: "Rename") {
                    PlaylistStore.shared.rename(id, to: name)
                    if engine.search.opened?.id == playlist.id { engine.search.opened?.title = name }
                }
            }
            Button("Delete Playlist", role: .destructive) {
                let a = NSAlert()
                a.messageText = "Delete “\(playlist.title)”?"
                a.informativeText = "This removes the playlist from YouMix. The videos stay on YouTube."
                a.addButton(withTitle: "Delete"); a.addButton(withTitle: "Cancel")
                if a.runModal() == .alertFirstButtonReturn {
                    if engine.search.opened?.id == playlist.id { engine.search.back() }
                    PlaylistStore.shared.delete(id)
                }
            }
        }
    }
}

struct PlaylistMenu: View {
    let playlist: PlaylistRef
    let engine: Engine
    var body: some View {
        Menu { PlaylistMenuItems(playlist: playlist, engine: engine) } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.text)
                .frame(width: 28, height: 28).background(Theme.surface2, in: RoundedRectangle(cornerRadius: 6))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
}
