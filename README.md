# YouMix — Perform prototype

Native macOS (SwiftUI + AppKit) build of Figma frame **H2.2 Perform — mixing (hi-fi)**.

```
./build.sh && open build/YouMix.app
```

- **Decks A/B**: official YouTube IFrame players live in the output window; the decks show 15 fps snapshots of them (approach proven in `../YouMixSpike`). Play/pause, CDJ-style CUE, 4 hot cues (shift-click clears), loop IN/OUT/÷/×, tap tempo, click-to-seek timeline.
- **Video FX**: Blur, Hue, Strobe (beat-synced to TAP), B&W, Invert, Contrast, Saturation — CSS filters inside the player, so the output and previews both show them.
- **Mixer**: Program preview, crossfader (Crossfade / Dip to black / Cut, smooth or sharp curve), channel faders drive opacity *and* volume, gain, master, Logo/Horn/Clap stingers.
- **Up next** queues per deck with auto-advance; drag a search result onto a queue, or Shift + Load.
- **Search**: YouTube Data API search with paging as you scroll, filter chips (Music videos, Live, Long mixes, Under 10 min, Playlists), embeddable videos only. Paste a video or playlist link to open it directly. Without a key it shows Blender open movies.
- **Playlists**: open any YouTube playlist (from search, a pasted link, or your account), queue all of it on a deck, or save a copy in YouMix. YouMix playlists live in `~/Library/Application Support/YouMix/playlists.json`: save a deck's Up next (••• menu), add any result via right-click → Add to Playlist, rename, delete, remove items.
- **Google sign-in (optional)**: read-only access to your playlists and liked videos. Needs a Desktop OAuth client from your own Google Cloud project (steps in Settings). API key, client and refresh token are kept in the Keychain; the key goes in a request header, never the URL.
- **Output**: windowed on a second display at launch; the Output pill switches to full screen on any display or standby.
- **Stanton DJC.4**: full map from `../djc4.html` — transport, hot cues, loops, EQ/gain/kill, PFL, volume, crossfader, FX buttons and knobs, samplers → stingers, BROWSER + LOAD A/B, jog nudge — with LED and VU feedback.

Prototype limits: the YouTube embed doesn't expose its audio, so EQ knobs, headphone cue and meters are visual (gain, kill-all, faders and master do change the level).

Flags: `--play` starts deck A after launch; `--search "<q>"` runs a search; `--playlists` opens the Playlists tab; `--shot <png> [--delay s] [--quit]` writes an offscreen render.
