import AppKit
import Observation

struct SavedPlaylist: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var items: [VideoItem]
    var created = Date()

    var ref: PlaylistRef {
        PlaylistRef(source: .local(id), title: name, channel: "Saved in YouMix", count: items.count, thumb: items.first?.thumbURL)
    }
}

/// Playlists kept by YouMix itself: ~/Library/Application Support/YouMix/playlists.json.
@Observable final class PlaylistStore {
    static let shared = PlaylistStore()
    private(set) var playlists: [SavedPlaylist] = []

    private let file: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("YouMix", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("playlists.json")
    }()

    private init() {
        if let d = try? Data(contentsOf: file), let p = try? JSONDecoder().decode([SavedPlaylist].self, from: d) { playlists = p }
    }

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? enc.encode(playlists) { try? d.write(to: file, options: .atomic) }
    }

    func playlist(_ id: UUID) -> SavedPlaylist? { playlists.first { $0.id == id } }

    @discardableResult
    func create(_ name: String, items: [VideoItem] = []) -> SavedPlaylist {
        let p = SavedPlaylist(name: name, items: items)
        playlists.insert(p, at: 0)
        save()
        return p
    }

    func add(_ items: [VideoItem], to id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        let existing = Set(playlists[i].items.map(\.id))
        playlists[i].items += items.filter { !existing.contains($0.id) }
        save()
    }

    func remove(at offset: Int, from id: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == id }), playlists[i].items.indices.contains(offset) else { return }
        playlists[i].items.remove(at: offset)
        save()
    }

    func rename(_ id: UUID, to name: String) {
        guard let i = playlists.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        playlists[i].name = name
        save()
    }

    func delete(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        save()
    }

    /// Keeps learnt durations so saved playlists show them next time.
    func learn(duration: Double, for videoID: String) {
        var changed = false
        for p in playlists.indices {
            for v in playlists[p].items.indices where playlists[p].items[v].id == videoID && playlists[p].items[v].duration == nil {
                playlists[p].items[v].duration = duration; changed = true
            }
        }
        if changed { save() }
    }
}

/// Asks for a playlist name in a small sheet-style alert.
func promptForName(title: String, defaultName: String, confirm: String = "Save") -> String? {
    let alert = NSAlert()
    alert.messageText = title
    alert.addButton(withTitle: confirm)
    alert.addButton(withTitle: "Cancel")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
    field.stringValue = defaultName
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    return name.isEmpty ? nil : name
}
