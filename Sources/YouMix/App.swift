import AppKit
import SwiftUI

@main
struct YouMixApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let engine = Engine.shared

    var body: some Scene {
        Window("YouMix", id: "perform") {
            PerformView(engine: engine)
                .frame(minWidth: 1500, minHeight: 900)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1728, height: 1080)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Deck") {
                Button("Load Highlighted Video to Deck A") { engine.loadSelected(to: 0) }.keyboardShortcut("1")
                Button("Load Highlighted Video to Deck B") { engine.loadSelected(to: 1) }.keyboardShortcut("2")
                Divider()
                Button("Play / Pause Deck A") { engine.decks[0].togglePlay() }.keyboardShortcut("1", modifiers: .option)
                Button("Play / Pause Deck B") { engine.decks[1].togglePlay() }.keyboardShortcut("2", modifiers: .option)
                Divider()
                Button("Highlight Previous Result") { engine.search.move(-1) }.keyboardShortcut(.upArrow, modifiers: .command)
                Button("Highlight Next Result") { engine.search.move(1) }.keyboardShortcut(.downArrow, modifiers: .command)
                Button("Open Highlighted Playlist") { if let p = engine.search.selectedEntry?.playlist { engine.search.open(p) } }.keyboardShortcut(.rightArrow, modifiers: .command)
                Button("Back") { engine.search.back() }.keyboardShortcut(.leftArrow, modifiers: .command)
            }
            CommandMenu("Mix") {
                Button("Crossfade to A") { engine.crossfader = 0 }.keyboardShortcut("[")
                Button("Crossfade to B") { engine.crossfader = 1 }.keyboardShortcut("]")
                Button("Centre Crossfader") { engine.crossfader = 0.5 }.keyboardShortcut("\\")
            }
            CommandMenu("Output") {
                Button("Show Output Window") { engine.showOutputWindowed() }.keyboardShortcut("o", modifiers: [.command, .shift])
                Button(engine.standby ? "Leave Standby" : "Go to Standby") { engine.standby.toggle() }.keyboardShortcut(".")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Engine.shared.start()
        // After SwiftUI has created (and possibly restored) the window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            for w in NSApp.windows where w.title == "YouMix" {
                w.isMovableByWindowBackground = false
                w.backgroundColor = NSColor(red: 0.043, green: 0.047, blue: 0.059, alpha: 1)
                if let v = w.screen?.visibleFrame {
                    // Design size (MacBook Pro 16" built-in display), shrunk to fit smaller screens.
                    let size = NSSize(width: min(1728, v.width), height: min(1117, v.height))
                    w.setFrame(NSRect(x: v.midX - size.width / 2, y: v.midY - size.height / 2, width: size.width, height: size.height), display: true)
                }
            }
        }
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--shot"), args.count > i + 1 {
            let delay = args.firstIndex(of: "--delay").flatMap { Double(args[$0 + 1]) } ?? 12
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                Self.renderShot(to: args[i + 1])
                if args.contains("--quit") { NSApp.terminate(nil) }
            }
        }
        if let i = args.firstIndex(of: "--chip"), args.count > i + 1 {   // debug: pick a filter chip (case name, e.g. playlists)
            Engine.shared.search.chip = SearchChip.allCases.first { "\($0)" == args[i + 1] } ?? .all
        }
        if let i = args.firstIndex(of: "--search"), args.count > i + 1 {   // debug: run a search at launch
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Engine.shared.search.query = args[i + 1]; Engine.shared.search.run() }
        }
        if args.contains("--open-first") {   // debug: open the first playlist in the list
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) {
                if let p = Engine.shared.search.visible.compactMap(\.playlist).first { Engine.shared.search.open(p) }
            }
        }
        if let i = args.firstIndex(of: "--dump"), args.count > i + 1 {   // debug: write what the panel shows (no credentials)
            let path = args[i + 1]
            for t in [6.0, 12.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                    let m = Engine.shared.search
                    var lines = ["t=\(t) status: \(m.status)", "opened: \(m.opened?.title ?? "-")  hasMore: \(m.hasMore)  quota used: \(Quota.shared.used)"]
                    for e in m.visible {
                        switch e {
                        case .video(let v): lines.append("V \(v.id) | \(v.title) | \(v.channel) | \(v.duration.map { formatTime($0, tenths: false) } ?? "-") | \(v.meta)")
                        case .playlist(let p): lines.append("P \(p.id) | \(p.title) | \(p.channel) | \(p.count.map(String.init) ?? "-") videos")
                        }
                    }
                    let prior = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
                    try? (prior + lines.joined(separator: "\n") + "\n\n").write(toFile: path, atomically: true, encoding: .utf8)
                }
            }
        }
        if args.contains("--playlists") {   // debug: start on the Playlists tab
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Engine.shared.search.tab = .playlists }
        }
        if args.contains("--play") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { Engine.shared.decks[0].togglePlay() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { Engine.shared.shutdown() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Renders the Perform screen offscreen at 2× to a PNG (for design checks; no screen-recording permission needed).
    @MainActor static func renderShot(to path: String) {
        let size = NSApp.windows.first { $0.title == "YouMix" }?.contentLayoutRect.size ?? CGSize(width: 1728, height: 1080)
        let r = ImageRenderer(content: PerformView(engine: Engine.shared).frame(width: size.width, height: size.height))
        r.scale = 2
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
