# YouMix

A native macOS video mixer that turns a **Stanton DJC.4** DJ controller into a two-deck YouTube VJ desk.
Load a video on each deck, cue, loop and add effects, then mix between them with the crossfader. The mix
plays in a separate output window you can put full screen on a projector or second display.

![YouMix main window](docs/screenshot.png)

> **Status:** personal project / working prototype. Built with SwiftUI + AppKit, no third-party dependencies.
> Some features are still to come: see [Not yet implemented](#not-yet-implemented).

> **No controller? No problem.** The DJC.4 is optional. Every deck and mixer control works with the Mac's
> mouse or trackpad (plus a few keyboard shortcuts), so you can use YouMix as a full on-screen video mixer.
> See [Mouse & keyboard control](#mouse--keyboard-control).

---

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [YouTube API setup](#youtube-api-setup)
- [Using it](#using-it)
  - [Mouse & keyboard control](#mouse--keyboard-control)
- [Stanton DJC.4 MIDI map](#stanton-djc4-midi-map)
- [How it works](#how-it-works)
- [Project layout](#project-layout)
- [Development](#development)
- [Not yet implemented](#not-yet-implemented)
- [Known limitations](#known-limitations)
- [Privacy & security](#privacy--security)
- [Disclaimer](#disclaimer)

---

## Features

**Decks A and B**
- Play/pause, CDJ-style **CUE**, 4 **hot cues** (shift-click clears), click-to-seek timeline
- **Loops**: IN / OUT / on-off, halve and double the loop length
- **Tap tempo** (drives the beat-synced strobe)
- **Video FX** per deck: Blur, Hue, Strobe, B&W, Invert, Contrast, Saturation
- **Up next** queue per deck with auto-advance, drag-and-drop reordering, and moving videos between decks

**Mixer**
- Program preview that matches the output exactly
- Crossfader with three transitions (**Crossfade**, **Dip to black**, **Cut**) and smooth or sharp curves
- Channel faders control each deck's **opacity and volume** together
- Gain and 3-band EQ / kill per channel, master level, master meters
- Stingers: Logo overlay and sound effects

**Search & playlists** (right-hand panel)
- YouTube search (YouTube Data API v3) with more results loading as you scroll and filter chips
  (Music videos, Live, Long mixes, Under 10 min, Playlists). Only embeddable videos are shown.
- Paste a video or playlist link to open it directly
- Open any YouTube playlist, queue all of it on a deck, or save a copy in YouMix
- Optional **Google sign-in** (read-only) to browse your own playlists and Liked videos
- **YouMix playlists** stored locally: save a deck's queue, add results from the context menu, rename, delete
- Works without an API key: shows a built-in set of Blender Foundation open movies (Creative Commons)

**Output**
- Separate output window, windowed or full screen on any display, plus a one-key standby (black)
- YouTube's own player UI (title bar, play/pause flashes, spinner, captions) is hidden so only the picture shows

**Controller (optional)**
- Plug-and-play Stanton DJC.4 support over CoreMIDI, with LED and VU-meter feedback
- Not required: the whole mixer can be driven with the mouse or trackpad

---

## Requirements

| | |
|---|---|
| macOS | 14 Sonoma or later (developed on macOS 26) |
| Toolchain | Xcode 16+ or a Swift 5.10+ toolchain (`swift build`) |
| Controller | Stanton DJC.4 (optional; everything also works with mouse and keyboard) |
| YouTube | A YouTube Data API v3 key for search (optional; demo videos work without one) |

---

## Quick start

```bash
git clone https://github.com/pinklambo/youmix.git
cd youmix
./build.sh
open build/YouMix.app
```

`build.sh` builds a release binary with SwiftPM, wraps it in `build/YouMix.app` and code-signs it with your
first *Apple Development* identity, falling back to ad-hoc signing. To choose an identity yourself:

```bash
SIGN_ID="<identity hash>" ./build.sh
```

To open the package in Xcode instead: `open Package.swift`, then run the `YouMix` scheme.

---

## YouTube API setup

Search and playlists use the YouTube Data API v3. You need your own key; it takes about five minutes.

1. In [Google Cloud Console](https://console.cloud.google.com/), create a project (or reuse one) and enable
   **YouTube Data API v3**.
2. **Credentials → Create credentials → API key.** Under *API restrictions* choose **Restrict key** and
   select only YouTube Data API v3. Leave *Application restrictions* at **None** (it's a desktop app).
3. In YouMix open **Settings** and paste the key into **Search API key**. It's stored in your login Keychain.

For development you can also pass the key as an environment variable, which takes priority over the Keychain:

```bash
YOUTUBE_API_KEY=... open build/YouMix.app
```

### Optional: Google sign-in (your playlists)

1. **OAuth consent screen**: choose *External* and add your Google account as a **test user**.
2. **Create credentials → OAuth client ID → Desktop app.**
3. Paste the client ID and secret into YouMix's Settings, then click **Sign in with Google**.

Sign-in uses the installed-app flow: your browser opens Google's consent page, which redirects to a one-time
listener on `127.0.0.1` (PKCE, scope `youtube.readonly`). Only the refresh token is kept, in the Keychain.

### Quota

The Data API allows **10,000 units a day** per project. A search costs ~100 units (search plus a details
lookup); opening a playlist page costs ~2. YouMix counts usage locally and shows it in Settings. Quota resets
at midnight Pacific time.

---

## Using it

### Mouse & keyboard control

YouMix doesn't need the DJC.4. With no controller connected, the top bar shows *DJC-4 not connected* and
everything is driven on screen:

| Control | Mouse / trackpad |
|---|---|
| **Knobs** (gain, EQ, FX amount, master) | Drag up or down; double-click to reset |
| **Channel faders** | Drag the fader cap, or click anywhere on the track |
| **Crossfader** | Drag, or click a point on the track; double-click to centre |
| **Timeline** | Click or drag to seek |
| **Deck preview** | Click to play / pause |
| **PLAY, CUE, loop IN / OUT, ÷ / ×** | Click |
| **Hot cues** | Click to set or jump; shift-click to clear |
| **Video FX** | Click the effect name to choose one, click ON/OFF to toggle, drag AMT for the amount |
| **Transition** | Pick Crossfade / Dip to black / Cut from the menu; click *Curve* to switch smooth / sharp |
| **Headphone cue, stingers** | Click CUE A / CUE B, Horn / Logo / Clap |
| **Search results** | Click to select, then Load A / Load B; or drag onto a deck's Up next |
| **Up next** | Drag rows to reorder or move them to the other deck; hover a row for play-now and remove |

Keyboard shortcuts:

| Action | Mouse / keyboard |
|---|---|
| Load highlighted result to deck A / B | **Load A** / **Load B** on the card, or ⌘1 / ⌘2 |
| Add to a deck's Up next instead | Shift-click Load A / B, or drag the result onto the queue |
| Play / pause deck A / B | ⌥1 / ⌥2, or click the deck preview |
| Move the search highlight | ⌘↑ / ⌘↓ |
| Open highlighted playlist / go back | ⌘→ / ⌘← |
| Crossfader to A / centre / B | ⌘[ / ⌘\ / ⌘] |
| Show output window | ⇧⌘O |
| Standby (black output) | ⌘. |

Other handy bits:

- **Double-click** a result to load it on deck A (or deck B while A is playing); double-click a playlist to open it.
- **Right-click** a result for Load / Queue / Add to Playlist / Open on YouTube.
- Each Up next list has a **•••** menu: *Save Queue as Playlist*, *Shuffle*, *Clear Queue*.
- The **Output** pill in the top bar moves the output between displays, toggles full screen and standby.

---

## Stanton DJC.4 MIDI map

Deck A is MIDI channel 1 and deck B is channel 2. The deck-select C/D channels fold onto A/B. Holding
**SHIFT** adds `0x32` to note numbers.

**Buttons (Note On)**

| Note | Control | Action |
|---|---|---|
| `0x18` | PLAY | Play / pause |
| `0x17` | CUE | CDJ-style cue |
| `0x16` | TAP / SYNC | Tap tempo |
| `0x08`–`0x0B` | Hot cues 1–4 | Set / jump (SHIFT clears) |
| `0x04` / `0x05` / `0x06` | Loop IN / OUT / on-off | Loop control |
| `0x02` / `0x03` | Loop ÷2 / ×2 | Halve / double the loop |
| `0x0C`–`0x0E` | Samplers 1–3 | Stingers: Horn, Logo, Clap |
| `0x19`–`0x1B` | Kill high / mid / low | Kill toggles (all three mute the channel) |
| `0x1C` | PFL | Headphone cue (visual only) |
| `0x1F`–`0x21` | FX 1–3 | Toggle the deck's video FX slots |
| `0x22` (ch 1) / `0x23` (ch 2) | LOAD A / LOAD B | Load the highlighted video, or queue a whole playlist (SHIFT queues) |
| `0x27` | BROWSER push | Open highlighted playlist (SHIFT: back) |
| `0x2D` | SHIFT | Modifier |

**Knobs and faders (CC)**

| CC | Control | Action |
|---|---|---|
| `0x07` | Channel volume fader | Deck opacity + volume |
| `0x03` | Gain | Channel gain |
| `0x04` / `0x05` / `0x06` | High / Mid / Low | EQ (visual only) |
| `0x09`–`0x0B` | FX knobs 1–3 | FX amount |
| `0x10` (ch 1) | Crossfader | Mix A ↔ B |
| `0x0E` (ch 1) | BROWSER knob (relative, 64 ± n) | Move the highlight (`0x2C` with SHIFT: ×5) |
| `0x02` | Jog wheel (relative) | Nudge / scrub |
| `0x01` | Beat multiplier (relative) | Halve / double the loop |

**Feedback:** LEDs are lit by sending Note On with the same note number (velocity `0x7F` on, `0x00` off).
The VU meters take CC `0x03` / `0x04` on channel 1, range `0x00`–`0x54`.

The controller is found automatically: YouMix connects to any MIDI endpoint whose name contains `DJC`.

---

## How it works

```
                      ┌──────────── Main window (SwiftUI) ─────────────┐
 Stanton DJC.4 ─MIDI─▶│  Deck A  │  Mixer  │  Deck B  │  Search panel  │
                      └────┬─────────┬─────────┬───────────────────────┘
                           │      Engine (state, mix maths, MIDI, LEDs)
                           ▼         ▼         ▼
                      ┌────────── Output window (AppKit) ──────────────┐
                      │  overlay  (standby / Logo stinger)             │
                      │  deck A   WKWebView + YouTube IFrame player    │  alpha = mix
                      │  deck B   WKWebView + YouTube IFrame player    │  alpha = mix
                      └────────────────────────────────────────────────┘
```

- **Playback.** Each deck is a `WKWebView` running the official YouTube IFrame Player API, loaded from a local
  HTML page (`YTPlayer.swift`). A small JavaScript bridge (`window.ym`) handles cue/load/play/seek/volume,
  CSS-filter video FX and a black strobe layer.
- **Mixing.** Both players live in the output window as stacked child windows. The crossfader and channel
  faders set each window's alpha, and the same values drive each player's volume:
  - Crossfade: `A = fA·(1−x)`, `B = fB·min(1, 2x)`
  - Dip to black: `A = fA·max(0, 1−2x)`, `B = fB·max(0, 2x−1)`
  - Cut: all A below the centre, all B above it
  - Audio uses an equal-power curve × channel fader × gain × master.
- **Previews.** The deck previews and the Program preview are `WKWebView.takeSnapshot` frames (15 fps at
  480 px), so what you see in the main window is exactly what's on the output. A deck that hasn't started
  yet shows its thumbnail and stays hidden on the output.
- **Clean picture.** A `WKUserScript` injected into the YouTube iframe (cross-origin frames included) hides
  every player layer except the `<video>` element, and captions are switched off per video.
- **Search.** `YouTubeAPI.swift` calls `search.list`, then `videos.list` for durations, views and
  embeddability, then `playlists.list` / `playlistItems.list` for playlists. Credentials go in request headers
  (`X-Goog-Api-Key` or `Authorization: Bearer`), never in URLs.

---

## Project layout

```
Sources/YouMix/
  App.swift              App entry, menus and keyboard shortcuts, launch flags
  Engine.swift           Shared state: decks, mix maths, output, MIDI handling, LED/VU feedback
  Deck.swift             Per-deck model: transport, cues, loops, FX, queue
  YTPlayer.swift         WKWebView + YouTube IFrame player bridge, overlay-hiding script
  OutputController.swift Output window with stacked deck layers and overlay
  MIDIController.swift   CoreMIDI client (finds the DJC.4, parses input, sends LEDs)
  YouTubeAPI.swift       Data API client, Keychain store, quota counter, models
  GoogleAuth.swift       Optional OAuth sign-in (loopback + PKCE)
  Search.swift           Search/playlist panel model, demo catalogue, thumbnail cache
  Library.swift          Local YouMix playlists (JSON in Application Support)
  PerformView.swift      Main window layout, top bar, Settings sheet
  DeckView.swift         Deck column: header, preview, timeline, transport, hot cues, FX, Up next
  MixerView.swift        Mixer column (custom MixerStack layout), EQ, faders, stingers
  SearchPanel.swift      Right-hand panel: tabs, search field, result and playlist cards, menus
  Controls.swift         Knob, fader, meter, crossfader, pad, timeline controls
  Theme.swift            Colour tokens, panel style, buttons, toggle
build.sh                 Release build + .app bundle + code signing
Info.plist               Bundle metadata (bundle id local.youmix.app)
```

Local data:

| What | Where |
|---|---|
| YouMix playlists | `~/Library/Application Support/YouMix/playlists.json` |
| API key, OAuth client, refresh token | Login Keychain, service `local.youmix.app` |
| Daily quota counter | `UserDefaults` (`local.youmix.app`) |

---

## Development

Build and run a debug binary directly (without the app bundle):

```bash
swift build
.build/debug/YouMix
```

Launch flags, useful for testing and screenshots:

| Flag | Effect |
|---|---|
| `--play` | Start deck A a few seconds after launch |
| `--search "<query>"` | Run a search at launch |
| `--chip <name>` | Pick a filter chip first (`all`, `music`, `live`, `long`, `short`, `playlists`) |
| `--open-first` | Open the first playlist in the results |
| `--playlists` | Start on the Playlists tab |
| `--dump <file>` | Append what the search panel shows to a text file (no credentials) |
| `--shot <png> [--delay s] [--quit]` | Write an offscreen render of the main window |

```bash
open build/YouMix.app --args --chip playlists --search "synthwave" --open-first --dump /tmp/panel.txt
```

Notes:

- `@Observable` classes declare one stored property per line (comma-separated declarations break the macro).
- `ImageRenderer` doesn't draw menus, text fields or scroll views, so for real screenshots use
  `screencapture -l <windowID>`.

---

## Not yet implemented

These are visible in the interface but aren't functional yet, or exist only on the controller:

| Feature | Current state |
|---|---|
| **EQ (High / Mid / Low)** | Knobs move but don't change the sound: the YouTube embed doesn't expose its audio stream. The planned route is capturing each player's audio (e.g. Core Audio process taps) and processing it natively. |
| **Headphone cue (PFL)** | CUE A / CUE B buttons toggle, but there's no separate headphone audio route yet. |
| **Level meters** | Deck and master meters (and the DJC.4 VU LEDs) are simulated from the fader and play state, not measured from real audio. |
| **Record** | The *Record (v2)* button is disabled; recording the output is planned for v2. |
| **Library tab** | The *Library* tab in the top bar is a placeholder; playlists currently live in the search panel's *Playlists* tab. |
| **Custom stingers** | The **+** stinger slot is a placeholder; Horn, Logo and Clap are fixed. |
| **Kill switches** | High / Mid / Low kills work from the DJC.4 only; there's no on-screen kill button yet. |
| **Jog wheel nudge** | Controller only; there's no on-screen jog. |
| **Settings** | Only the YouTube settings (API key, Google sign-in, quota) exist; general, controller, output and video settings aren't built yet. |
| **Other controllers / MIDI learn** | Only the Stanton DJC.4 is mapped, and the mapping is fixed in code (`Engine.handleMIDI`). |
| **Remappable shortcuts** | Keyboard shortcuts are fixed. |
| **Tests** | There's no test target yet. |

---

## Known limitations

- **Audio processing.** The YouTube embed doesn't expose its audio stream, so all level changes go through
  the player's volume: gain, kills (all three bands together), channel faders, crossfader and master work;
  EQ, headphone cue and meters don't yet (see above).
- **Embeddable videos only.** Videos whose owners disable embedding can't be played; search filters them out.
- **Quota.** About 100 searches a day on the default Data API quota.
- **YouTube changes.** Hiding the player UI relies on YouTube's internal class names. If an icon reappears
  after a YouTube update, the selector list in `YTPlayer.hideOverlaysJS` needs updating.

---

## Privacy & security

- No analytics and no YouMix servers. The app talks only to Google/YouTube.
- API keys and tokens are kept in the macOS Keychain and sent in request headers, never in URLs or files.
- Google sign-in is optional and read-only (`youtube.readonly`). Sign out from Settings revokes the token.

---

## Disclaimer

YouMix is an independent hobby project. It is not affiliated with, endorsed by or sponsored by Google,
YouTube or Stanton. "YouTube" and "Stanton DJC.4" are trademarks of their respective owners and are used here
only to describe compatibility.

YouMix plays videos through YouTube's official IFrame Player API but hides the player's interface and
mixes picture and volume between two players. Check that your use complies with the
[YouTube Terms of Service](https://www.youtube.com/t/terms) and the
[YouTube API Services Terms](https://developers.google.com/youtube/terms/api-services-terms-of-service)
before using it beyond personal use.

Demo content: Blender Foundation open movies, licensed under Creative Commons (see each film's YouTube page).
