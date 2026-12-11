import AppKit
import WebKit

/// Breaks the retain cycle between WKUserContentController and the player.
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: YTPlayer?
    init(_ target: YTPlayer) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.receive(message)
    }
}

/// One official YouTube IFrame player in a native WKWebView. It lives in the output window;
/// the main window shows snapshots of it (see "How it works" in README.md).
final class YTPlayer: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    private(set) var ready = false
    private var queued: [String] = []
    var onEvent: ((String, [String: Any]) -> Void)?

    static let hideOverlaysJS = """
    (function(){
      if (!/(^|\\.)youtube(-nocookie)?\\.com$/.test(location.hostname)) return;
      // Show only the <video>: hide every other layer of the player (controls, title bar, bezel, spinner, poster
      // and play button, end screens, captions). Covers both the classic (.ytp-*) and the newer (ytm*/ytw*) embed UI.
      var css =
        '.html5-video-player > :not(.html5-video-container),' +
        '.ytPlayerControlsContainerHost,.ytmCustomControlHost,.ytmCuedOverlayHost,.player-controls-content,' +
        '.player-controls-background-container,.ytwPlayerTopControlsHost,.ytwPlayerMiddleControlsHost,' +
        '.ytwPlayerFullscreenControlsHost,.ytwPlayerUserEduTooltipHost,.fullscreen-controls,.ytFullscreenVideoRecommendationsHost,' +
        '.watch-on-youtube-button-wrapper,.ytp-bezel,.ytp-spinner,.ytp-large-play-button,.ytp-chrome-top,.ytp-chrome-bottom,' +
        '.ytp-gradient-top,.ytp-gradient-bottom,.ytp-watermark,.ytp-pause-overlay,.ytp-ce-element,.html5-endscreen,' +
        '.ytp-caption-window-container,.ytp-player-content,.ytp-timely-actions-content,' +
        '[class*="pinner"],[class*="Bezel"],[class*="bezel"],[class*="Endscreen"],[class*="endscreen"]' +
        '{display:none!important}' +
        '.html5-video-player,.html5-video-container{background:#000!important;cursor:default!important}';
      var st = document.createElement('style'); st.textContent = css;
      (document.head || document.documentElement).appendChild(st);
    })();
    """

    init(videoID: String?) {
        let cfg = WKWebViewConfiguration()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.applicationNameForUserAgent = "Version/26.0 Safari/605.1.15"
        // The embed draws its own UI over the picture (play/pause bezel on every state change, spinner, big play
        // button, title bar, watermark, end screens, captions). It's a cross-origin iframe, so the page can't style
        // it, but WebKit user scripts can run in subframes: hide all of it there.
        cfg.userContentController.addUserScript(WKUserScript(source: YTPlayer.hideOverlaysJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 360), configuration: cfg)
        super.init()
        webView.configuration.userContentController.add(WeakScriptHandler(self), name: "ym")
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        // Keep rendering when the deck's layer window is covered or faded out (WebKit SPI; ignored if absent).
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        // KVC finds the "_set…:" form of the setter and unboxes the Bool correctly.
        if webView.responds(to: occlusion) { webView.setValue(false, forKey: "windowOcclusionDetectionEnabled") }
        if #available(macOS 13.3, *) { webView.isInspectable = true }
        let html = YTPlayer.html.replacingOccurrences(of: "__VID__", with: videoID.flatMap(YTPlayer.sanitize) ?? "")
        // A real https origin gives the embed a referrer; without one YouTube refuses to play (error 152/153).
        webView.loadHTMLString(html, baseURL: URL(string: "https://youmix.local/"))
    }

    func receive(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let t = body["t"] as? String else { return }
        if t == "ready" {
            ready = true
            let pending = queued; queued.removeAll()
            pending.forEach { webView.evaluateJavaScript($0) }
        }
        onEvent?(t, body)
    }

    func call(_ js: String) {
        if ready { webView.evaluateJavaScript(js) } else { queued.append(js) }
    }

    func cue(_ id: String) { if let id = YTPlayer.sanitize(id) { call("ym.cue('\(id)')") } }
    func loadAndPlay(_ id: String) { if let id = YTPlayer.sanitize(id) { call("ym.load('\(id)')") } }
    func play() { call("ym.play()") }
    func pause() { call("ym.pause()") }
    func seek(_ t: Double) { call("ym.seek(\(max(0, t)))") }
    func volume(_ v: Int) { call("ym.vol(\(min(100, max(0, v))))") }
    func filter(_ css: String) { call("ym.fx('\(css)')") }
    func strobe(periodMs: Int) { call("ym.strobe(\(max(0, periodMs)))") }

    struct Info {
        let time, duration, rate: Double
        let state: Int
        let quality, title, author: String
    }

    func info(_ done: @escaping (Info?) -> Void) {
        guard ready else { done(nil); return }
        webView.evaluateJavaScript("ym.info()") { r, _ in
            guard let d = r as? [String: Any] else { done(nil); return }
            done(Info(time: d["t"] as? Double ?? 0, duration: d["d"] as? Double ?? 0, rate: d["r"] as? Double ?? 1,
                      state: d["s"] as? Int ?? -1, quality: d["q"] as? String ?? "",
                      title: d["title"] as? String ?? "", author: d["author"] as? String ?? ""))
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        onEvent?("error", ["code": -2])
    }

    /// Accepts a bare 11-character id or any common YouTube URL form.
    static func sanitize(_ input: String) -> String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let idPattern = "[A-Za-z0-9_-]{11}"
        if s.range(of: "^\(idPattern)$", options: .regularExpression) != nil { return s }
        for p in ["v=(\(idPattern))", "youtu\\.be/(\(idPattern))", "embed/(\(idPattern))", "shorts/(\(idPattern))", "live/(\(idPattern))"] {
            if let re = try? NSRegularExpression(pattern: p),
               let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
               let r = Range(m.range(at: 1), in: s) { return String(s[r]) }
        }
        return nil
    }

    private static let html = """
    <!doctype html><html><head><meta charset="utf-8">
    <meta name="referrer" content="strict-origin-when-cross-origin">
    <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}
    #p{position:absolute;inset:0;width:100%;height:100%}
    #k{position:absolute;inset:0;background:#000;display:none;pointer-events:none}</style>
    </head><body><div id="p"></div><div id="k"></div><script>
    const post=(t,d)=>webkit.messageHandlers.ym.postMessage(Object.assign({t},d||{}));
    let player, strobeTimer=null;
    const tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';
    tag.onerror=()=>post('error',{code:-1});document.head.appendChild(tag);
    // Captions off: YouTube can switch them on per video (account or uploader default), so unload the module each time.
    function noCC(){try{player.setOption('captions','track',{});player.unloadModule('captions');player.unloadModule('cc');}catch(e){}}
    function onYouTubeIframeAPIReady(){
      player=new YT.Player('p',{width:'100%',height:'100%',videoId:'__VID__',
        playerVars:{playsinline:1,controls:0,rel:0,iv_load_policy:3,cc_load_policy:0,disablekb:1,fs:0,origin:location.origin},
        events:{onReady:()=>{noCC();post('ready');},onStateChange:e=>{if(e.data===1||e.data===3||e.data===5)noCC();post('state',{s:e.data});},
                onError:e=>post('error',{code:e.data})}});
    }
    window.ym={cue:id=>player.cueVideoById(id),load:id=>player.loadVideoById(id),
      play:()=>player.playVideo(),pause:()=>player.pauseVideo(),
      seek:t=>player.seekTo(t,true),vol:v=>player.setVolume(v),
      fx:css=>{const f=document.getElementById('p');if(f)f.style.filter=css;},
      strobe:ms=>{const k=document.getElementById('k');clearInterval(strobeTimer);k.style.display='none';
        if(ms>0){let on=false;strobeTimer=setInterval(()=>{on=!on;k.style.display=on?'block':'none';},ms/2);}},
      info:()=>{const v=player.getVideoData?player.getVideoData():{};
        return {t:player.getCurrentTime()||0,d:player.getDuration()||0,s:player.getPlayerState(),
          r:player.getPlaybackRate?player.getPlaybackRate():1,q:player.getPlaybackQuality()||'',
          title:v.title||'',author:v.author||''};}};
    </script></body></html>
    """
}
