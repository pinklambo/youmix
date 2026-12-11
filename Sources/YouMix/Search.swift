import AppKit
import Observation

struct VideoItem: Identifiable, Hashable, Codable {
    var id: String            // YouTube video id
    var title: String
    var channel: String
    var duration: Double?     // seconds
    var views: String?
    var age: String?
    var verified = false
    var isNew = false
    var isLive = false

    var thumbURL: URL { URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg")! }
    var meta: String {
        let parts = [views.map { "▷ \($0)" }, age].compactMap { $0 }
        return parts.isEmpty ? (verified ? "Open movie · CC BY" : "") : parts.joined(separator: " · ")
    }
}

/// Built-in results so YouMix works before a key is added: Blender Foundation open movies
/// (Creative Commons, embeddable; ids checked with YouTube oEmbed).
enum DemoCatalogue {
    static let items: [VideoItem] = [
        .init(id: "aqz-KE-bpKQ", title: "Big Buck Bunny 60fps 4K – Official Blender Foundation Short Film", channel: "Blender", verified: true),
        .init(id: "eRsGyueVLvQ", title: "Sintel – Open Movie by Blender Foundation", channel: "Blender", verified: true),
        .init(id: "R6MlUcmOul8", title: "Tears of Steel – Blender VFX Open Movie", channel: "Blender", verified: true),
        .init(id: "WhWc3b3KhnY", title: "Spring – Blender Open Movie", channel: "Blender Studio", verified: true),
        .init(id: "Y-rmzh0PI3c", title: "Cosmos Laundromat – First Cycle", channel: "Blender", verified: true),
        .init(id: "TLkA0RELQ1g", title: "Elephants Dream", channel: "Blender", verified: true),
        .init(id: "mN0zPOpADL4", title: "Agent 327: Operation Barbershop", channel: "Blender Studio", verified: true),
        .init(id: "pKmSdY56VtY", title: "HERO – Blender Grease Pencil Showcase", channel: "Blender", verified: true),
        .init(id: "_cMxraX_5RE", title: "Sprite Fright – Blender Open Movie", channel: "Blender Studio", verified: true),
        .init(id: "SkVqJ1SGeL0", title: "Caminandes 3: Llamigos", channel: "Blender", verified: true),
        .init(id: "u9lj-c29dxI", title: "WING IT! – Blender Open Movie", channel: "Blender Studio", verified: true),
        .init(id: "UXqq0ZvbOnk", title: "CHARGE – Blender Open Movie", channel: "Blender Studio", verified: true),
    ]
}

/// Loads thumbnails once and keeps them as NSImages (so offscreen renders show them too).
@Observable final class ThumbCache {
    static let shared = ThumbCache()
    private(set) var images: [String: NSImage] = [:]
    @ObservationIgnored private var inflight = Set<String>()

    func image(_ item: VideoItem) -> NSImage? { image(url: item.thumbURL) }

    func image(url: URL?) -> NSImage? {
        guard let url else { return nil }
        let key = url.absoluteString
        if let i = images[key] { return i }
        guard !inflight.contains(key) else { return nil }
        inflight.insert(key)
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let img = NSImage(data: data) else { return }
            DispatchQueue.main.async { self?.images[key] = img }
        }.resume()
        return nil
    }
}

enum PanelTab: String, CaseIterable, Identifiable {
    case search = "Search", playlists = "Playlists"
    var id: String { rawValue }
}

enum SearchChip: String, CaseIterable, Identifiable {
    case all = "All", music = "Music videos", live = "Live", long = "Long mixes", short = "Under 10 min", playlists = "Playlists"
    var id: String { rawValue }
}

/// Everything the right-hand panel shows: search results, playlists, and an opened playlist.
/// `visible` is the list the BROWSER knob scrolls and LOAD A/B acts on.
@Observable final class SearchModel {
    var tab: PanelTab = .search { didSet { if tab != oldValue { opened = nil; selected = 0 } } }
    var query = ""
    var chip: SearchChip = .all
    var searchEntries: [ListEntry] = DemoCatalogue.items.map(ListEntry.video)
    var searchNext: String?
    var isDemo = true
    var opened: PlaylistRef?
    var openedItems: [VideoItem] = []
    var openedNext: String?
    var myPlaylists: [PlaylistRef] = []
    var accountName: String?
    var selected = 0
    var loading = false
    var loadingMore = false
    var status = ""

    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var selectedBeforeOpen = 0
    private let api = YouTubeAPI.shared

    init() { status = defaultStatus }

    private var defaultStatus: String {
        api.canQuery ? "Type to search YouTube · showing Blender open movies" : "Blender open movies · add a YouTube API key in Settings to search"
    }

    var visible: [ListEntry] {
        if opened != nil { return openedItems.map(ListEntry.video) }
        switch tab {
        case .search: return searchEntries
        case .playlists: return myPlaylists.map(ListEntry.playlist) + PlaylistStore.shared.playlists.map { .playlist($0.ref) }
        }
    }
    var selectedEntry: ListEntry? { let v = visible; return v.indices.contains(selected) ? v[selected] : nil }
    var selectedItem: VideoItem? { selectedEntry?.video }
    var hasMore: Bool { opened != nil ? openedNext != nil : (tab == .search && searchNext != nil) }

    func move(_ delta: Int) {
        let n = visible.count
        guard n > 0 else { return }
        selected = min(n - 1, max(0, selected + delta))
        if selected >= n - 3, hasMore { loadMore() }
    }

    // MARK: search

    func run() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        generation += 1
        let gen = generation
        tab = .search
        opened = nil
        searchNext = nil
        if let listID = YouTubeAPI.playlistID(in: q) {
            openPastedPlaylist(listID, gen: gen)
        } else if let id = YTPlayer.sanitize(q), q.contains("youtu") || q.rangeOfCharacter(from: CharacterSet(charactersIn: "0123456789_-")) != nil {
            lookup(id: id, gen: gen)
        } else if q.isEmpty {
            searchEntries = filteredDemo(""); isDemo = true; selected = 0; status = defaultStatus; loading = false
        } else if api.canQuery {
            loading = true
            status = chip == .playlists ? "Searching playlists…" : "Searching…"
            api.search(q, chip: chip, page: nil) { [weak self] r in
                guard let self, gen == self.generation else { return }
                self.loading = false
                switch r {
                case .success(let page):
                    self.searchEntries = page.items; self.searchNext = page.next; self.isDemo = false; self.selected = 0
                    self.status = page.items.isEmpty ? "No results for “\(q)”" : (chip == .playlists ? "Playlists for “\(q)”" : "Results for “\(q)” · embeddable only")
                case .failure(let e):
                    self.status = e.message
                }
            }
        } else {
            let r = filteredDemo(q)
            searchEntries = r.isEmpty ? filteredDemo("") : r
            isDemo = true; selected = 0
            status = r.isEmpty ? "No demo match · add a YouTube API key in Settings to search YouTube" : "\(r.count) demo results"
        }
    }

    private func filteredDemo(_ q: String) -> [ListEntry] {
        let words = q.lowercased().split(separator: " ")
        return DemoCatalogue.items
            .filter { v in words.allSatisfy { v.title.lowercased().contains($0) || v.channel.lowercased().contains($0) } }
            .map { v in var v = v; v.duration = learnt[v.id] ?? v.duration; return ListEntry.video(v) }
    }

    @ObservationIgnored private var learnt: [String: Double] = [:]

    func loadMore() {
        guard !loadingMore, hasMore else { return }
        let gen = generation
        loadingMore = true
        if let p = opened, case .youtube(let id) = p.source {
            api.playlistItems(id, page: openedNext) { [weak self] r in
                guard let self, gen == self.generation, self.opened == p else { return }
                self.loadingMore = false
                if case .success(let page) = r { self.openedItems += page.items; self.openedNext = page.next } else { self.openedNext = nil }
            }
        } else if tab == .search, let next = searchNext {
            let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            api.search(q, chip: chip, page: next) { [weak self] r in
                guard let self, gen == self.generation else { return }
                self.loadingMore = false
                if case .success(let page) = r {
                    let have = Set(self.searchEntries.map(\.id))
                    self.searchEntries += page.items.filter { !have.contains($0.id) }
                    self.searchNext = page.next
                } else { self.searchNext = nil }
            }
        } else {
            loadingMore = false
        }
    }

    /// A pasted video link or id: confirm it via oEmbed (no key needed).
    private func lookup(id: String, gen: Int) {
        loading = true
        let url = URL(string: "https://www.youtube.com/oembed?format=json&url=https://www.youtube.com/watch?v=\(id)")!
        URLSession.shared.dataTask(with: url) { [weak self] data, resp, _ in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async {
                guard let self, gen == self.generation else { return }
                self.loading = false
                if code == 200, let json {
                    self.searchEntries = [.video(VideoItem(id: id, title: json["title"] as? String ?? id, channel: json["author_name"] as? String ?? ""))]
                    self.selected = 0; self.isDemo = false
                    self.status = "Pasted link · press LOAD A or LOAD B"
                } else {
                    self.status = code == 401 ? "That video’s owner doesn’t allow playing it outside YouTube." : "Couldn’t find that video."
                }
            }
        }.resume()
    }

    private func openPastedPlaylist(_ id: String, gen: Int) {
        guard api.canQuery else { status = "Opening playlists needs a YouTube API key or Google sign-in (Settings)."; return }
        loading = true
        api.playlistInfo(id) { [weak self] ref in
            guard let self, gen == self.generation else { return }
            self.loading = false
            let ref = ref ?? PlaylistRef(source: .youtube(id), title: "Playlist", channel: "")
            self.searchEntries = [.playlist(ref)]; self.isDemo = false; self.selected = 0
            self.open(ref)
        }
    }

    // MARK: playlists

    func open(_ p: PlaylistRef) {
        selectedBeforeOpen = selected
        opened = p
        openedItems = []; openedNext = nil; selected = 0
        switch p.source {
        case .local(let id):
            openedItems = PlaylistStore.shared.playlist(id)?.items ?? []
            status = "\(openedItems.count) videos saved in YouMix"
        case .youtube(let id):
            let gen = generation
            loading = true
            status = "Loading playlist…"
            api.playlistItems(id, page: nil) { [weak self] r in
                guard let self, gen == self.generation, self.opened == p else { return }
                self.loading = false
                switch r {
                case .success(let page):
                    self.openedItems = page.items; self.openedNext = page.next
                    self.status = p.count.map { "\($0) videos · unplayable ones are hidden" } ?? "Playlist"
                case .failure(let e): self.status = e.message
                }
            }
        }
    }

    func back() {
        guard opened != nil else { return }
        opened = nil
        selected = min(selectedBeforeOpen, max(0, visible.count - 1))
        status = tab == .search ? (isDemo ? defaultStatus : status) : ""
    }

    /// Re-reads a saved playlist after an edit while it's open.
    func reloadOpenedLocal() {
        if let p = opened, case .local(let id) = p.source {
            openedItems = PlaylistStore.shared.playlist(id)?.items ?? []
            selected = min(selected, max(0, openedItems.count - 1))
        }
    }

    /// All videos of a playlist (local immediately; YouTube follows pages).
    func items(of p: PlaylistRef, _ done: @escaping ([VideoItem]) -> Void) {
        switch p.source {
        case .local(let id): done(PlaylistStore.shared.playlist(id)?.items ?? [])
        case .youtube(let id):
            if opened == p, openedNext == nil { done(openedItems); return }
            status = "Fetching “\(p.title)”…"
            api.allPlaylistItems(id) { [weak self] r in
                switch r {
                case .success(let items): done(items)
                case .failure(let e): self?.status = e.message; done([])
                }
            }
        }
    }

    func refreshMyPlaylists() {
        guard GoogleAuth.shared.isSignedIn else { myPlaylists = []; accountName = nil; return }
        api.myPlaylists { [weak self] r in
            guard let self else { return }
            switch r {
            case .success(let v):
                self.accountName = v.channel; GoogleAuth.shared.accountName = v.channel
                self.myPlaylists = v.playlists
            case .failure(let e): GoogleAuth.shared.lastError = e.message
            }
        }
    }

    /// Remembers durations learnt from the player so cards and saved playlists show them.
    func learn(duration: Double, for id: String) {
        learnt[id] = duration
        for i in searchEntries.indices {
            if case .video(var v) = searchEntries[i], v.id == id, v.duration == nil { v.duration = duration; searchEntries[i] = .video(v) }
        }
        for i in openedItems.indices where openedItems[i].id == id && openedItems[i].duration == nil { openedItems[i].duration = duration }
        PlaylistStore.shared.learn(duration: duration, for: id)
    }

    /// Finds a video or playlist by the drag payload id.
    func entry(forDragID id: String) -> ListEntry? {
        (visible + searchEntries).first { $0.id == id } ?? DemoCatalogue.items.first { "v:" + $0.id == id }.map(ListEntry.video)
    }
}

func parseISODuration(_ s: String) -> Double? {
    guard let re = try? NSRegularExpression(pattern: "P(?:(\\d+)D)?T?(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?"),
          let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
    func g(_ i: Int) -> Double { Range(m.range(at: i), in: s).flatMap { Double(s[$0]) } ?? 0 }
    return g(1) * 86400 + g(2) * 3600 + g(3) * 60 + g(4)
}

func compactCount(_ n: Double) -> String {
    switch n {
    case 1e9...: return String(format: "%.1fB", n / 1e9).replacingOccurrences(of: ".0", with: "")
    case 1e6...: return String(format: "%.1fM", n / 1e6).replacingOccurrences(of: ".0", with: "")
    case 1e3...: return String(format: "%.0fK", n / 1e3)
    default: return String(Int(n))
    }
}

func relativeAge(_ iso: String) -> String? {
    guard let d = ISO8601DateFormatter().date(from: iso) else { return nil }
    let days = Date().timeIntervalSince(d) / 86400
    switch days {
    case ..<1: return "today"
    case ..<7: return "\(Int(days))d ago"
    case ..<30: return "\(Int(days / 7))w ago"
    case ..<365: return "\(Int(days / 30))mo ago"
    default: return "\(Int(days / 365))y ago"
    }
}

extension String {
    var htmlDecoded: String {
        replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
    }
}
