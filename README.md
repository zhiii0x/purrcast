# Purrcast

> Formerly **ScreenMac** — renamed to Purrcast (bundle id `nono.today.purrcast`).

A menu-bar screen recorder for macOS — the CleanShot X toolbar feel crossed with
Cap's auto-zoom. Native Swift + **ScreenCaptureKit**, so it records **system audio
and the microphone with no BlackHole hack**.

## Status

**v0.1 — working MVP**

- ✅ Menu-bar app (no Dock icon), CleanShot-style panel + global hotkey (⌥⌘R)
- ✅ Screen capture up to 60 fps (HEVC)
- ✅ Native **system audio** + **microphone** (separate tracks, editor-friendly)
- ✅ **Capture source picker**: full screen · single window/app · dragged region
- ✅ Logs click positions during capture as zoom keyframes (`*.zoom.json`)
- ✅ **Auto-zoom render pass** — smooth ease-in punch-in on each click *(verified end-to-end)*
- ✅ **Manual zoom hotkey** (⌃⌥Z) — toggle a sustained zoom on the cursor mid-recording
- ✅ Clean finalize on Quit (no more moov-less/corrupt files)
- ✅ Stable code signature so permission grants survive rebuilds
- ✅ Settings window — fps / audio / zoom tuning / shortcuts / save location / 中文-English UI
- ✅ **Zoom Studio** — live-zoom preview + timeline editing · **GIF / MP4 export** · 3-2-1 countdown
- ⬜ Webcam overlay · cloud share

## Requirements

macOS 15+ (built/tested on macOS 26.1, Swift 6.2, Xcode 26). Apple Silicon.

## Build & run

```bash
./Scripts/run.sh        # build .app bundle, sign, launch
# or
./Scripts/bundle.sh     # just build build/Purrcast.app
```

Look for the **⏺ record icon** in the menu bar.

- **Click** the icon → the main panel: pick Full Screen / Window / Region,
  apply Auto-Zoom to the last recording, open Settings, or quit
- **⌥⌘R** (configurable) → start / stop a full-screen recording from anywhere
- While recording the icon turns red with an elapsed timer — click it to stop

Settings (panel ▸ 設定…) cover frame rate, audio tracks, Auto-Zoom tuning,
shortcuts, save location, and UI language (中文 / English / system).

### Capture sources

| Source | How | Under the hood |
|--------|-----|----------------|
| Full screen | left-click, or menu | `SCContentFilter(display:)` |
| Window / App | menu → system picker | `SCContentSharingPicker` |
| Region | menu → drag a rectangle | full display + `SCStreamConfiguration.sourceRect` crop |

### Zoom

Two ways to drive zoom, both baked into the **`*-zoomed.mov`** at render time:

1. **Automatic** — every click during recording becomes a transient punch-in (~1.8 s).
2. **Manual hotkey `⌃⌥Z`** — press once to zoom into the cursor and *stay* zoomed;
   press again to zoom back out. Great for sustained emphasis while you talk.

### Typical flow

1. Press **⌥⌘R** (or click ⏺ and pick a source from the panel) → record.
   Click things; press **⌃⌥Z** to hold a zoom on something.
2. Left-click the red ⏹ → stops and finalizes the `.mov` (in `~/Movies/Purrcast/`).
3. Click ⏺ → **套用 Auto-Zoom / Apply Auto-Zoom** in the panel (progress shows inline)
   → produces `*-zoomed.mov`. (A ~3-min 4K clip takes a few minutes to render.)

> The **raw** recording never contains zoom — zoom is applied in step 3. Open the
> `*-zoomed.mov` to see the effect.

### First-run permissions

On the first recording macOS will prompt for:

1. **Screen & System Audio Recording** — System Settings ▸ Privacy & Security ▸ Screen Recording
2. **Microphone**

Grant both, then **quit & relaunch** (Screen Recording only takes effect after a
restart). After that it just works.

#### Why grants used to disappear (and why they don't now)

The app is signed with a **stable Apple Development identity**
(`bundle.sh` → `SIGN_ID`, currently team `766AZHGT3J`). macOS TCC keys the grant
on the code-signing **Designated Requirement**, which stays constant across
rebuilds — so the permission survives every `swift build`.

Ad-hoc signing (`codesign -s -`) does **not** do this: every rebuild produces a
new `cdhash`, which macOS treats as a different app, silently invalidating the
grant. If `security find-identity -v -p codesigning` has no usable identity,
`bundle.sh` falls back to ad-hoc and you'll need to re-grant after each rebuild.

> Debugging note: `CGPreflightScreenCaptureAccess()` only reports the true grant
> state when the app is launched via **LaunchServices (`open`)**. Running the
> binary directly from a shell returns a false negative — don't trust it.

### CLI modes

```bash
# Render auto-zoom for a recording without opening the UI
build/Purrcast.app/Contents/MacOS/Purrcast --zoom ~/Movies/Purrcast/Recording-XXXX.mov

# Report whether Screen Recording is granted (launch via `open` for a true result)
open -n build/Purrcast.app --args --check-permission --out /tmp/perm.txt && cat /tmp/perm.txt
```

> Note: on first launch after the rename, the default recordings folder
> `~/Movies/ScreenMac` is moved to `~/Movies/Purrcast` — update any scripts that
> reference pre-rename absolute paths.

## How it works

All source files below live under `Sources/PurrcastCore/`.

| Piece | File | Notes |
|-------|------|-------|
| Menu-bar UI | `MenuBarController.swift` | `NSStatusItem` + SwiftUI panel (`PanelController`/`PanelView`), settings window, global hotkey |
| Capture + mux | `RecordingEngine.swift` | `SCStream` (screen + `.audio` + `.microphone`) → `AVAssetWriter` |
| Click capture | `ClickLogger.swift` | Global `NSEvent` monitor → normalized keyframes |
| Auto-zoom | `ZoomRenderer.swift` | `AVMutableVideoComposition` transform ramps, exp-smoothed easing |

Recordings land in **`~/Movies/Purrcast/`**. "Apply Auto-Zoom to Last Recording"
produces a `*-zoomed.mov` beside the original.

### Zoom tuning

Knobs live in **Settings ▸ Zoom** (backed by `Preferences`; `ZoomRenderer.swift` reads them per render):

- `zoomScale` (1.6×) — punch-in magnification
- `holdWindow` (1.8 s) — how long a click stays zoomed
- `smoothing` (0.16) — lower = slower, floatier easing
- `flipY` — set `true` if a render ever comes out vertically inverted

## Roadmap

1. **Live editor** — scrub the zoom timeline, drag keyframes, hand-place zooms
2. **Webcam overlay** (`AVCaptureSession`) + background/padding presets
3. **Audio mixdown** option (merge system + mic into one track) + noise reduction
4. **Region / window capture** (`SCContentFilter` on a window or rect)
5. **Exports** — ~~GIF, MP4 (H.264)~~ (done — Studio ▸ format picker) shareable links
