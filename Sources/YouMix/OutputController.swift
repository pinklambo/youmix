import AppKit
import SwiftUI

/// Borderless window that never takes focus or clicks.
final class LayerWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The program output: a frame window with stacked borderless child windows —
/// deck B, deck A on top of it, then a transparent overlay (standby black, logo stinger).
/// Window alphas do the blend, so the window server composites the mix.
final class OutputController: NSObject, NSWindowDelegate {
    let frame: NSWindow
    let windowB: LayerWindow
    let windowA: LayerWindow
    let overlay: LayerWindow
    private(set) var fullScreen: NSScreen?

    init(a: YTPlayer, b: YTPlayer, overlayView: some View) {
        frame = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                         styleMask: [.titled, .resizable, .miniaturizable], backing: .buffered, defer: false)
        frame.title = "YouMix Output"
        frame.backgroundColor = .black
        frame.isReleasedWhenClosed = false
        frame.contentAspectRatio = NSSize(width: 16, height: 9)
        windowB = OutputController.layer(b.webView)
        windowA = OutputController.layer(a.webView)
        let host = NSHostingView(rootView: overlayView)
        overlay = OutputController.layer(host)
        overlay.backgroundColor = .clear
        overlay.isOpaque = false
        super.init()
        frame.delegate = self
        frame.addChildWindow(windowB, ordered: .above)
        windowB.addChildWindow(windowA, ordered: .above)
        windowA.addChildWindow(overlay, ordered: .above)
    }

    private static func layer(_ view: NSView) -> LayerWindow {
        let w = LayerWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        w.contentView = view
        w.backgroundColor = .black
        w.ignoresMouseEvents = true
        w.hasShadow = false
        w.isReleasedWhenClosed = false
        return w
    }

    var screenName: String { (fullScreen ?? frame.screen)?.localizedName ?? "Window" }

    func showWindowed(on screen: NSScreen) {
        fullScreen = nil
        frame.styleMask = [.titled, .resizable, .miniaturizable]
        [frame, windowB, windowA, overlay].forEach { $0.level = .normal }
        let v = screen.visibleFrame
        let w = min(960, v.width * 0.5)
        let size = frame.frameRect(forContentRect: NSRect(x: 0, y: 0, width: w, height: w * 9 / 16)).size
        frame.setFrame(NSRect(x: v.maxX - size.width - 24, y: v.maxY - size.height - 24,
                              width: size.width, height: size.height), display: true)
        frame.orderFrontRegardless()
        sync()
    }

    func showFullScreen(on screen: NSScreen) {
        fullScreen = screen
        frame.styleMask = [.borderless]
        let level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        [frame, windowB, windowA, overlay].forEach { $0.level = level }
        frame.setFrame(screen.frame, display: true)
        frame.orderFrontRegardless()
        sync()
    }

    /// Opacity of each deck layer. A small floor keeps WebKit from treating a faded-out
    /// layer as hidden (it would throttle the player and freeze its preview).
    func setAlphas(a: Double, b: Double, hasA: Bool, hasB: Bool) {
        windowA.alphaValue = CGFloat(hasA ? max(0.01, a) : 0)
        windowB.alphaValue = CGFloat(hasB ? max(0.01, b) : 0)
    }

    private func sync() {
        let r = frame.convertToScreen(frame.contentLayoutRect)
        for w in [windowB, windowA, overlay] { w.setFrame(r, display: true); w.orderFront(nil) }
    }

    func windowDidResize(_ notification: Notification) { sync() }
    func windowDidMove(_ notification: Notification) { sync() }
    func windowDidChangeBackingProperties(_ notification: Notification) { sync() }
}
