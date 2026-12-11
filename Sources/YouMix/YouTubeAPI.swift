import Foundation
import Observation
import Security

// MARK: - Keychain

/// Secrets (API key, OAuth client, refresh token) live in the login Keychain, never in files or defaults.
enum KeychainStore {
    enum Item: String {
        case apiKey = "youtube-data-api-key"
        case clientID = "google-oauth-client-id"
        case clientSecret = "google-oauth-client-secret"
        case refreshToken = "google-refresh-token"
    }
    private static let service = "local.youmix.app"

    static func get(_ item: Item) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: item.rawValue, kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func set(_ item: Item, _ value: String?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: item.rawValue]
        SecItemDelete(base as CFDictionary)
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}

// MARK: - Models

struct PlaylistRef: Identifiable, Hashable {
    enum Source: Hashable { case youtube(String), local(UUID) }
    var source: Source
    var title: String
    var channel: String
    var count: Int?
    var thumb: URL?

    var id: String {
        switch source {
        case .youtube(let s): return "yt:" + s
        case .local(let u): return "local:" + u.uuidString
        }
    }
    var isLocal: Bool { if case .local = source { return true }; return false }
}

enum ListEntry: Identifiable, Hashable {
    case video(VideoItem)
    case playlist(PlaylistRef)
    var id: String {
        switch self {
        case .video(let v): return "v:" + v.id
        case .playlist(let p): return p.id
        }
    }
    var video: VideoItem? { if case .video(let v) = self { return v }; return nil }
    var playlist: PlaylistRef? { if case .playlist(let p) = self { return p }; return nil }
}

struct Page<T> {
    var items: [T]
    var next: String?
}

enum APIError: Error {
    case noCredentials
    case http(Int, String)
    case network(String)

    var message: String {
        switch self {
        case .noCredentials: return "Add a YouTube API key or sign in with Google in Settings to search YouTube."
        case .http(403, let m) where m.localizedCaseInsensitiveContains("quota"): return "Today’s YouTube quota is used up; it resets at midnight Pacific time."
        case .http(_, let m): return "YouTube: \(m)"
        case .network(let m): return m
        }
    }
}

// MARK: - Quota

/// The Data API allows 10,000 units a day per project (search = 100, most lists = 1). Counted locally.
@Observable final class Quota {
    static let shared = Quota()
    static let daily = 10_000
    private(set) var used: Int

    private static var dayKey: String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!  // YouTube resets quota at Pacific midnight
        let c = cal.dateComponents([.year, .month, .day], from: Date())
        return "quota-\(c.year!)-\(c.month!)-\(c.day!)"
    }

    private init() { used = UserDefaults.standard.integer(forKey: Quota.dayKey) }

    func add(_ units: Int) {
        let key = Quota.dayKey
        used = UserDefaults.standard.integer(forKey: key) + units
        UserDefaults.standard.set(used, forKey: key)
    }
}

// MARK: - Client

/// YouTube Data API v3. Uses the signed-in Google account when there is one, else the API key.
/// Credentials go in headers, never in the URL.
final class YouTubeAPI {
    static let shared = YouTubeAPI()
    let auth = GoogleAuth.shared

    var apiKey: String? {
        if let env = ProcessInfo.processInfo.environment["YOUTUBE_API_KEY"], !env.isEmpty { return env }
        return KeychainStore.get(.apiKey)
    }
    var canQuery: Bool { apiKey != nil || auth.isSignedIn }

    private func get(_ path: String, _ params: [String: String], cost: Int,
                     _ done: @escaping (Result<[String: Any], APIError>) -> Void) {
        auth.validToken { token in
            var c = URLComponents(string: "https://www.googleapis.com/youtube/v3/\(path)")!
            c.queryItems = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            var r = URLRequest(url: c.url!)
            if let token {
                r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            } else if let key = self.apiKey {
                r.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
            } else {
                done(.failure(.noCredentials)); return
            }
            URLSession.shared.dataTask(with: r) { data, resp, err in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                DispatchQueue.main.async {
                    if code == 200 { Quota.shared.add(cost) }   // rejected calls (bad key, quota exceeded) cost nothing
                    if let err { done(.failure(.network(err.localizedDescription))); return }
                    if let e = json?["error"] as? [String: Any] {
                        done(.failure(.http(code, e["message"] as? String ?? "error \(code)"))); return
                    }
                    guard let json, code == 200 else { done(.failure(.http(code, "unexpected response"))); return }
                    done(.success(json))
                }
            }.resume()
        }
    }

    // MARK: search

    func search(_ q: String, chip: SearchChip, page: String?, _ done: @escaping (Result<Page<ListEntry>, APIError>) -> Void) {
        var p = ["part": "snippet", "maxResults": "20", "q": q, "safeSearch": "moderate"]
        if let page { p["pageToken"] = page }
        if chip == .playlists {
            p["type"] = "playlist"
        } else {
            p["type"] = "video"; p["videoEmbeddable"] = "true"
            switch chip {
            case .music: p["videoCategoryId"] = "10"
            case .live: p["eventType"] = "live"
            case .long: p["videoDuration"] = "long"
            default: break
            }
        }
        get("search", p, cost: 100) { r in
            switch r {
            case .failure(let e): done(.failure(e))
            case .success(let json):
                let next = json["nextPageToken"] as? String
                let items = (json["items"] as? [[String: Any]]) ?? []
                if chip == .playlists {
                    let refs: [PlaylistRef] = items.compactMap { it in
                        guard let id = (it["id"] as? [String: Any])?["playlistId"] as? String, let sn = it["snippet"] as? [String: Any] else { return nil }
                        return PlaylistRef(source: .youtube(id), title: (sn["title"] as? String ?? "").htmlDecoded,
                                           channel: (sn["channelTitle"] as? String ?? "").htmlDecoded, thumb: Self.thumb(sn))
                    }
                    self.playlistCounts(refs) { done(.success(Page(items: $0.map(ListEntry.playlist), next: next))) }
                } else {
                    let vids: [VideoItem] = items.compactMap { it in
                        guard let id = (it["id"] as? [String: Any])?["videoId"] as? String, let sn = it["snippet"] as? [String: Any] else { return nil }
                        var v = VideoItem(id: id, title: (sn["title"] as? String ?? "").htmlDecoded,
                                          channel: (sn["channelTitle"] as? String ?? "").htmlDecoded,
                                          age: (sn["publishedAt"] as? String).flatMap(relativeAge))
                        v.isLive = (sn["liveBroadcastContent"] as? String) == "live"
                        v.isNew = (sn["publishedAt"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }.map { Date().timeIntervalSince($0) < 3 * 86400 } ?? false
                        return v
                    }
                    self.enrich(vids) { vs in
                        let filtered = chip == .short ? vs.filter { ($0.duration ?? 0) > 0 && ($0.duration ?? 0) < 600 } : vs
                        done(.success(Page(items: filtered.map(ListEntry.video), next: next)))
                    }
                }
            }
        }
    }

    /// Durations, view counts and embeddability (search and playlistItems don't return them). Drops unplayable videos.
    func enrich(_ vids: [VideoItem], _ done: @escaping ([VideoItem]) -> Void) {
        guard !vids.isEmpty else { done([]); return }
        get("videos", ["part": "contentDetails,statistics,status", "id": vids.map(\.id).joined(separator: ","), "maxResults": "50"], cost: 1) { r in
            guard case .success(let json) = r else { done(vids); return }
            var info: [String: [String: Any]] = [:]
            for it in (json["items"] as? [[String: Any]]) ?? [] { if let id = it["id"] as? String { info[id] = it } }
            done(vids.compactMap { v in
                guard let it = info[v.id] else { return nil }   // private or deleted
                if ((it["status"] as? [String: Any])?["embeddable"] as? Bool) == false { return nil }
                var v = v
                v.duration = ((it["contentDetails"] as? [String: Any])?["duration"] as? String).flatMap(parseISODuration).flatMap { $0 > 0 ? $0 : nil }
                v.views = ((it["statistics"] as? [String: Any])?["viewCount"] as? String).flatMap(Double.init).map(compactCount)
                return v
            })
        }
    }

    private func playlistCounts(_ refs: [PlaylistRef], _ done: @escaping ([PlaylistRef]) -> Void) {
        let ids = refs.compactMap { r -> String? in if case .youtube(let id) = r.source { return id }; return nil }
        guard !ids.isEmpty else { done(refs); return }
        get("playlists", ["part": "contentDetails", "id": ids.joined(separator: ","), "maxResults": "50"], cost: 1) { r in
            guard case .success(let json) = r else { done(refs); return }
            var counts: [String: Int] = [:]
            for it in (json["items"] as? [[String: Any]]) ?? [] {
                if let id = it["id"] as? String { counts[id] = (it["contentDetails"] as? [String: Any])?["itemCount"] as? Int }
            }
            done(refs.map { r in
                var r = r
                if case .youtube(let id) = r.source { r.count = counts[id] }
                return r
            })
        }
    }

    // MARK: playlists

    func playlistItems(_ id: String, page: String?, _ done: @escaping (Result<Page<VideoItem>, APIError>) -> Void) {
        var p = ["part": "snippet,contentDetails", "playlistId": id, "maxResults": "50"]
        if let page { p["pageToken"] = page }
        get("playlistItems", p, cost: 1) { r in
            switch r {
            case .failure(let e): done(.failure(e))
            case .success(let json):
                let vids: [VideoItem] = ((json["items"] as? [[String: Any]]) ?? []).compactMap { it in
                    guard let vid = (it["contentDetails"] as? [String: Any])?["videoId"] as? String,
                          let sn = it["snippet"] as? [String: Any] else { return nil }
                    let title = (sn["title"] as? String ?? "").htmlDecoded
                    if title == "Deleted video" || title == "Private video" { return nil }
                    return VideoItem(id: vid, title: title, channel: (sn["videoOwnerChannelTitle"] as? String ?? "").htmlDecoded)
                }
                let next = json["nextPageToken"] as? String
                self.enrich(vids) { done(.success(Page(items: $0, next: next))) }
            }
        }
    }

    /// Every video in a playlist (follows pages, capped at 500 to protect the quota).
    func allPlaylistItems(_ id: String, _ done: @escaping (Result<[VideoItem], APIError>) -> Void) {
        var acc: [VideoItem] = []
        func step(_ page: String?) {
            playlistItems(id, page: page) { r in
                switch r {
                case .failure(let e): acc.isEmpty ? done(.failure(e)) : done(.success(acc))
                case .success(let p):
                    acc += p.items
                    if let n = p.next, acc.count < 500 { step(n) } else { done(.success(acc)) }
                }
            }
        }
        step(nil)
    }

    /// The signed-in account's playlists, with Liked videos first.
    func myPlaylists(_ done: @escaping (Result<(channel: String, playlists: [PlaylistRef]), APIError>) -> Void) {
        get("channels", ["part": "snippet,contentDetails", "mine": "true"], cost: 1) { r in
            switch r {
            case .failure(let e): done(.failure(e))
            case .success(let json):
                let ch = (json["items"] as? [[String: Any]])?.first
                let name = ((ch?["snippet"] as? [String: Any])?["title"] as? String) ?? "Your channel"
                let likes = (((ch?["contentDetails"] as? [String: Any])?["relatedPlaylists"] as? [String: Any])?["likes"] as? String) ?? "LL"
                var out = [PlaylistRef(source: .youtube(likes), title: "Liked videos", channel: name)]
                self.get("playlists", ["part": "snippet,contentDetails", "mine": "true", "maxResults": "50"], cost: 1) { r in
                    if case .success(let json) = r {
                        for it in (json["items"] as? [[String: Any]]) ?? [] {
                            guard let id = it["id"] as? String, let sn = it["snippet"] as? [String: Any] else { continue }
                            out.append(PlaylistRef(source: .youtube(id), title: (sn["title"] as? String ?? "").htmlDecoded, channel: name,
                                                   count: (it["contentDetails"] as? [String: Any])?["itemCount"] as? Int, thumb: Self.thumb(sn)))
                        }
                    }
                    done(.success((name, out)))
                }
            }
        }
    }

    /// Title and channel of one playlist (for pasted links).
    func playlistInfo(_ id: String, _ done: @escaping (PlaylistRef?) -> Void) {
        get("playlists", ["part": "snippet,contentDetails", "id": id], cost: 1) { r in
            guard case .success(let json) = r, let it = (json["items"] as? [[String: Any]])?.first,
                  let sn = it["snippet"] as? [String: Any] else { done(nil); return }
            done(PlaylistRef(source: .youtube(id), title: (sn["title"] as? String ?? "").htmlDecoded,
                             channel: (sn["channelTitle"] as? String ?? "").htmlDecoded,
                             count: (it["contentDetails"] as? [String: Any])?["itemCount"] as? Int, thumb: Self.thumb(sn)))
        }
    }

    private static func thumb(_ snippet: [String: Any]) -> URL? {
        let t = snippet["thumbnails"] as? [String: Any]
        let pick = (t?["medium"] ?? t?["high"] ?? t?["default"]) as? [String: Any]
        return (pick?["url"] as? String).flatMap(URL.init)
    }

    /// Extracts the playlist id from a YouTube link (`list=…`).
    static func playlistID(in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: "[?&]list=([A-Za-z0-9_-]{10,})"),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }
}
