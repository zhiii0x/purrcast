<a id="english"></a>

<p align="center">
  <img src="Assets/logo.png" width="150" alt="Purrcast logo">
</p>

<h1 align="center">Purrcast</h1>

<p align="center">
  A macOS menu-bar screen recorder — a pixel orange tabby that picks up a<br>
  camcorder the moment you hit record, with <strong>auto-zoom</strong> punch-ins baked in<br>
  at render, the way Cap and Screen Studio do it.
</p>

<p align="center">
  <strong>English</strong> · <a href="#traditional-chinese">繁體中文</a>
</p>

<p align="center">
  <a href="https://github.com/zhiii0x/purrcast/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/zhiii0x/purrcast?color=f97316"></a>
  <a href="https://github.com/zhiii0x/purrcast/releases/latest"><img alt="Requires macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-f97316"></a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/nono.today"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" height="44" alt="Buy Me a Coffee"></a>
</p>

<p align="center">
  <img src="Assets/states.png" width="640" alt="The pixel tabby idle, and recording with its camcorder and a red elapsed timer">
</p>

Click the menu-bar cat, pick **Full Screen**, **Window**, or a dragged **Region**, and
record. Every click you make while recording is logged as a keyframe; apply
**Auto-Zoom** afterward and each one becomes a smooth punch-in on the rendered
copy — the original stays untouched. Prefer a sustained zoom instead? Tap
**`⌃⌥Z`** mid-recording to zoom in on your cursor, tap again to zoom back out.
Everything — capture, zoom render, exports — runs **natively with
ScreenCaptureKit**, entirely on your Mac.

<p align="center"><sub>Formerly <strong>ScreenMac</strong> — renamed to Purrcast (bundle id <code>nono.today.purrcast</code>).
Existing <code>~/Movies/ScreenMac</code> recordings move to <code>~/Movies/Purrcast</code> automatically on first launch.</sub></p>

---

## Quickstart

1. **[Download the latest `.dmg`](https://github.com/zhiii0x/purrcast/releases/latest)** → open it → drag **Purrcast** into Applications. Don't run it straight from the disk image: macOS then runs downloaded apps from a randomly-named temporary copy, and a Screen Recording grant made there is thrown away on the next launch. (Purrcast notices and offers to move itself.)
2. Launch **Purrcast** — it lives in your menu bar. Click the cat icon to open the panel, or press **`⌥⌘R`** from anywhere to start recording the full screen.
3. On your first recording, macOS asks for **Screen Recording** and **Microphone**. Grant both, then **quit and relaunch Purrcast** — Screen Recording permission only takes effect after a restart.

> Tip: the global hotkey defaults to **`⌥⌘R`** but is fully configurable in Settings ▸ Shortcuts, alongside the manual-zoom hotkey (default **`⌃⌥Z`**).

**Docs:** [Quickstart guide](docs/quickstart.md) · [User Manual](docs/manual.md)

Release DMGs built via `Scripts/package.sh` with a Developer ID identity and a notary profile are signed and notarized, so Gatekeeper doesn't complain.

---

## Why Purrcast

- **Auto-zoom, the signature move.** Every click during recording becomes a smooth punch-in — baked in when you render, never touching the raw file. For a longer, deliberate zoom instead, tap **`⌃⌥Z`** to zoom into the cursor and stay there; tap again to zoom back out.
- **Zoom Studio.** A live-zoom preview player with a timeline — click dots plus a merged activity band and manual zoom blocks — with per-segment enable/scale/hold editing, then render with a progress bar.
- **Full Screen, Window, or Region.** Pick a source from the menu-bar panel; your most recent recording shows up right there with Auto-Zoom / Edit / Finder actions.
- **A global hotkey (`⌥⌘R`, configurable)**, an optional 3-2-1 countdown, and a live recording timer right in the menu bar.
- **Native ScreenCaptureKit.** System audio and microphone are captured as separate tracks — no BlackHole, no virtual audio driver.
- **Export MOV (HEVC), MP4 (H.264), or a looping GIF** (≤60 s) — all through the same zoom-aware render pipeline.
- **中文 / English UI**, switchable in Settings, plus fps/audio toggles, zoom tuning, shortcuts, and save location.
- **Fully local.** No cloud, no account, no telemetry — recordings land in `~/Movies/Purrcast`.

---

## Screenshots

<table>
<tr>
<td width="50%" valign="top">
  <img src="Assets/logo.png" alt="Purrcast app icon — a pixel tabby holding a camcorder">
  <p align="center"><em>The app icon — a pixel tabby with its camcorder</em></p>
</td>
<td width="50%" valign="top">
  <img src="Assets/states.png" alt="Idle vs. recording states">
  <p align="center"><em>Idle vs. recording (real UI screenshots coming soon)</em></p>
</td>
</tr>
</table>

---

## How it works

```
SCStream (screen + system audio + mic)  ──▶  AVAssetWriter  ──▶  Recording.mov
        │
        ├─ ClickLogger (global NSEvent monitor) ──▶ Recording.zoom.json
        │
        └─ ZoomRenderer (AVMutableVideoComposition,
                          exp-smoothed transform ramps) ──▶ Recording-zoomed.mov
```

- **Capture** — `SCStream` with a screen filter plus `.audio` and `.microphone` streams, muxed straight into an `AVAssetWriter`-backed `.mov`.
- **Click logging** — a global `NSEvent` monitor timestamps every click as a normalized keyframe in a `*.zoom.json` sidecar next to the recording.
- **Auto-zoom render** — `ZoomRenderer` reads that sidecar and builds an `AVMutableVideoComposition` with exponentially-smoothed transform ramps at each keyframe, producing a separate `*-zoomed.mov`.

> **The raw recording never contains zoom.** Auto-Zoom is a separate render pass you trigger afterward — open the `*-zoomed.mov` to see the effect, and the original is always there if you don't like it.

---

## Build from source

```sh
git clone https://github.com/zhiii0x/purrcast.git
cd purrcast
swift test              # run the unit tests (43 green)
./Scripts/bundle.sh      # dev build → build/Purrcast.app
open build/Purrcast.app
```

`Scripts/bundle.sh` signs the dev build with a **stable Apple Development identity**
so Screen Recording / Microphone grants survive every rebuild (see the developer
notes below).

### Package a release

```sh
# ad-hoc, local:
Scripts/package.sh                             # -> dist/Purrcast.app

# Developer-ID signed + notarized + stapled, styled DMG:
SIGN_IDENTITY="Developer ID Application: ..." NOTARY_PROFILE=... \
MAKE_DMG=1 VERSION=0.1.0 Scripts/package.sh    # -> dist/Purrcast-0.1.0.dmg
```

`Scripts/make-icons.py` builds the app icon, `Scripts/make-dmg.sh` the styled
install DMG, and `Scripts/make-readme-assets.swift` renders the images above.

<details>
<summary><strong>Developer notes: TCC-stable signing &amp; CLI debug flags</strong></summary>

**Why permission grants used to disappear (and why they don't now).** macOS TCC
keys a Screen Recording / Microphone grant on the app's code-signing
**Designated Requirement** — not on the bundle id. Two consequences:

1. Ad-hoc signing (`codesign -s -`) produces a new `cdhash` on every rebuild,
   which macOS treats as a different app and silently invalidates the grant.
   `bundle.sh` only falls back to ad-hoc if no usable identity is in the keychain.
2. **Dev and release builds must be signed with the same identity.** Signing dev
   builds with an Apple Development certificate and release builds with
   Developer ID creates *two* TCC identities that both display as "Purrcast" in
   System Settings. The switch looks enabled while the build you're actually
   running has no grant at all — and asks for permission on every launch, no
   matter how many times you grant it. `bundle.sh` and `package.sh` therefore
   both sign with `Developer ID Application`, with the same hardened-runtime
   flags and entitlements, so a dev build is TCC-identical to a shipping one.

To inspect what a grant is actually bound to:

```bash
sqlite3 ~/Library/Application\ Support/com.apple.TCC/TCC.db \
  "select service, hex(csreq) from access where client like '%purrcast%';"
# decode the blob → it names the exact certificate the grant was issued to
codesign -d -r- /Applications/Purrcast.app   # compare against the app's own DR
```

> `CGPreflightScreenCaptureAccess()` only reports the true grant state when the
> app is launched via **LaunchServices (`open`)** — running the binary directly
> from a shell returns a false negative, so don't trust it while debugging.

**CLI modes**, useful when iterating on the render pipeline without opening the UI:

```bash
# Render auto-zoom for a recording without opening the UI
build/Purrcast.app/Contents/MacOS/Purrcast --zoom ~/Movies/Purrcast/Recording-XXXX.mov

# Report whether Screen Recording is granted (launch via `open` for a true result)
open -n build/Purrcast.app --args --check-permission --out /tmp/perm.txt && cat /tmp/perm.txt
```

</details>

---

## Roadmap

1. **Webcam overlay** (`AVCaptureSession`) with background/padding presets
2. **Shareable links** for finished recordings
3. **Audio mixdown** — merge system + mic into a single track, with noise reduction
4. **Timeline drag-editing** — hand-place and drag zoom keyframes directly on the Zoom Studio timeline

---

<a id="traditional-chinese"></a>

<p align="center">
  <img src="Assets/logo.png" width="150" alt="Purrcast 圖示">
</p>

<h1 align="center">Purrcast</h1>

<p align="center">
  一款 macOS 選單列螢幕錄影工具——一隻像素橘貓，一按下錄影就拿起攝影機，<br>
  還有像 Cap、Screen Studio 那樣、於算圖時就烘進畫面的<strong>自動變焦</strong>。
</p>

<p align="center">
  <a href="#english">English</a> · <strong>繁體中文</strong>
</p>

<p align="center">
  <a href="https://github.com/zhiii0x/purrcast/releases/latest"><img alt="最新版本" src="https://img.shields.io/github/v/release/zhiii0x/purrcast?color=f97316"></a>
  <a href="https://github.com/zhiii0x/purrcast/releases/latest"><img alt="需要 macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-f97316"></a>
</p>

<p align="center">
  <a href="https://buymeacoffee.com/nono.today"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" height="44" alt="Buy Me a Coffee"></a>
</p>

<p align="center">
  <img src="Assets/states.png" width="640" alt="像素貓咪：閒置、以及拿著攝影機錄影中並顯示紅色計時">
</p>

點選選單列的貓咪圖示，選擇**全螢幕**、**視窗**或拖曳出的**區域**，開始錄影。錄影過程中的每一次點擊都會被記錄成關鍵影格；事後套用**自動變焦（Auto-Zoom）**，每個點擊就會在算圖後的版本上變成平滑的推近特效——原始檔案完全不受影響。想要更長、更刻意的變焦？錄影中按一下 **`⌃⌥Z`** 推近游標，再按一下拉遠。從擷取、變焦算圖到匯出，全都用 **ScreenCaptureKit** 原生執行，完全在你的 Mac 上完成。

<p align="center"><sub>前身是 <strong>ScreenMac</strong>——已更名為 Purrcast（bundle id <code>nono.today.purrcast</code>）。
首次啟動時，既有的 <code>~/Movies/ScreenMac</code> 錄影會自動搬移到 <code>~/Movies/Purrcast</code>。</sub></p>

---

## 快速開始

1. **[下載最新的 `.dmg`](https://github.com/zhiii0x/purrcast/releases/latest)** → 打開 → 把 **Purrcast** 拖進 Applications。請不要直接從磁碟映像檔執行：macOS 會把下載來的 app 放到一個每次都不同的臨時位置執行,在那裡給的螢幕錄影授權下次開啟就會失效。(Purrcast 偵測到這個狀況時會主動提醒並幫你搬家。)
2. 啟動 **Purrcast**——它住在選單列。點選貓咪圖示打開面板，或在任何地方按下 **`⌥⌘R`** 直接開始錄製全螢幕。
3. 第一次錄影時，macOS 會要求**螢幕錄製**與**麥克風**權限。兩個都同意後，**結束並重新啟動 Purrcast**——螢幕錄製權限要重新啟動後才會生效。

> 小技巧：全域熱鍵預設為 **`⌥⌘R`**，可在設定 ▸ 快捷鍵中自訂，手動變焦熱鍵（預設 **`⌃⌥Z`**）也一樣可調整。

**文件：**[快速上手](docs/quickstart.md) · [使用手冊](docs/manual.md)

透過 `Scripts/package.sh` 搭配 Developer ID 身分與公證設定檔打包出的正式版 DMG，會經過簽章與公證，Gatekeeper 不會跳警告。

---

## 為什麼用 Purrcast

- **自動變焦，招牌功能。** 錄影中的每一次點擊都會變成平滑的推近特效——在你按下算圖時才烘進畫面，完全不動到原始檔案。想要更長、更刻意的變焦，按一下 **`⌃⌥Z`** 讓畫面推近游標並停留，再按一下拉遠。
- **Zoom Studio（變焦工作室）。** 即時變焦預覽播放器搭配時間軸——點擊圓點加上合併的活動區段、手動變焦區塊——可逐段開關/調整倍率/調整停留時間，再帶著進度條算圖輸出。
- **全螢幕、視窗或區域。** 從選單列面板選擇來源；最近一次錄影就顯示在那裡，附上自動變焦／編輯／在 Finder 顯示等操作。
- **全域熱鍵（`⌥⌘R`，可自訂）**、可選擇開啟的 3-2-1 倒數計時，以及選單列上即時顯示的錄影計時器。
- **原生 ScreenCaptureKit。** 系統音訊與麥克風以個別音軌擷取——不需要 BlackHole，也不需要虛擬音訊裝置。
- **匯出 MOV（HEVC）、MP4（H.264），或是循環播放的 GIF**（≤60 秒）——全部透過同一套支援變焦的算圖流程。
- **中文／English 介面**，可在設定切換，另外還有影格率／音訊開關、變焦調校、快捷鍵、儲存位置。
- **完全本機。** 無雲端、無帳號、無遙測——錄影檔案存放在 `~/Movies/Purrcast`。

---

## 螢幕截圖

<table>
<tr>
<td width="50%" valign="top">
  <img src="Assets/logo.png" alt="Purrcast app 圖示——拿著攝影機的像素貓咪">
  <p align="center"><em>App 圖示——拿著攝影機的像素貓咪</em></p>
</td>
<td width="50%" valign="top">
  <img src="Assets/states.png" alt="閒置與錄影中狀態">
  <p align="center"><em>閒置與錄影中（實際介面截圖即將補上）</em></p>
</td>
</tr>
</table>

---

## 運作方式

```
SCStream（畫面 + 系統音訊 + 麥克風）  ──▶  AVAssetWriter  ──▶  Recording.mov
        │
        ├─ ClickLogger（全域 NSEvent 監聽） ──▶ Recording.zoom.json
        │
        └─ ZoomRenderer（AVMutableVideoComposition，
                          指數平滑的 transform 漸變） ──▶ Recording-zoomed.mov
```

- **擷取** — `SCStream` 搭配畫面過濾器，以及 `.audio`、`.microphone` 串流，直接混流進以 `AVAssetWriter` 寫出的 `.mov`。
- **點擊紀錄** — 全域 `NSEvent` 監聽器，把每一次點擊記錄成正規化的關鍵影格，寫進錄影檔旁的 `*.zoom.json`。
- **自動變焦算圖** — `ZoomRenderer` 讀取這份 sidecar，在每個關鍵影格建立指數平滑的 transform 漸變，組成 `AVMutableVideoComposition`，輸出成獨立的 `*-zoomed.mov`。

> **原始錄影檔案永遠不含變焦。** 自動變焦是事後另外觸發的一次算圖——打開 `*-zoomed.mov` 就能看到效果，若不滿意，原始檔案永遠都在。

---

## 從原始碼建置

```sh
git clone https://github.com/zhiii0x/purrcast.git
cd purrcast
swift test              # 跑單元測試（43 個全綠）
./Scripts/bundle.sh      # 開發版建置 → build/Purrcast.app
open build/Purrcast.app
```

`Scripts/bundle.sh` 會用**穩定的 Apple Development 身分**簽署開發版建置，讓螢幕錄製／麥克風權限在每次重新建置後都能保留（細節見下方開發者筆記）。

### 打包發行

```sh
# 本機 ad-hoc 簽章：
Scripts/package.sh                             # -> dist/Purrcast.app

# Developer-ID 簽章 + 公證 + staple、含美化的 DMG：
SIGN_IDENTITY="Developer ID Application: ..." NOTARY_PROFILE=... \
MAKE_DMG=1 VERSION=0.1.0 Scripts/package.sh    # -> dist/Purrcast-0.1.0.dmg
```

`Scripts/make-icons.py` 產生 app 圖示、`Scripts/make-dmg.sh` 產生美化的安裝 DMG、`Scripts/make-readme-assets.swift` 算出上面這些圖片。

<details>
<summary><strong>開發者筆記：TCC 穩定簽章與 CLI 除錯旗標</strong></summary>

**為什麼權限授權以前會消失（現在為什麼不會）。** macOS TCC 是把螢幕錄製／麥克風的授權綁在 app 簽章的 **Designated Requirement** 上，**不是綁 bundle id**。這帶來兩個後果：

1. Ad-hoc 簽章（`codesign -s -`）每次重新建置都會產生新的 `cdhash`，macOS 視為不同的 app，授權就悄悄失效。只有在 keychain 找不到可用身分時 `bundle.sh` 才會退回 ad-hoc。
2. **開發版和發佈版必須用同一個身分簽。** 開發版用 Apple Development、發佈版用 Developer ID 的話，TCC 裡會存在**兩個**身分，而系統設定裡兩個都顯示成「Purrcast」。於是開關看起來是開的，但你實際在跑的那一份根本沒有授權——每次開都要求授權，授權幾次都沒用。所以 `bundle.sh` 和 `package.sh` 現在都用 `Developer ID Application` 簽，連 hardened runtime 旗標和 entitlements 都一致，開發版在 TCC 眼中和出貨版是同一個 app。

要查一筆授權到底綁在誰身上：

```bash
sqlite3 ~/Library/Application\ Support/com.apple.TCC/TCC.db \
  "select service, hex(csreq) from access where client like '%purrcast%';"
# 把 blob 解出來，裡面直接寫著這筆授權是發給哪張憑證的
codesign -d -r- /Applications/Purrcast.app   # 和 app 自己的 DR 比對
```

> `CGPreflightScreenCaptureAccess()` 只有在 app 透過 **LaunchServices（`open`）** 啟動時，才會回報真實的授權狀態——直接從 shell 執行執行檔會得到錯誤的否定結果，除錯時不要輕信它。

**CLI 模式**，適合在不開 UI 的情況下反覆調整算圖流程：

```bash
# 在不打開 UI 的情況下，為某段錄影套用自動變焦
build/Purrcast.app/Contents/MacOS/Purrcast --zoom ~/Movies/Purrcast/Recording-XXXX.mov

# 回報是否已取得螢幕錄製權限（需用 `open` 啟動才會得到正確結果）
open -n build/Purrcast.app --args --check-permission --out /tmp/perm.txt && cat /tmp/perm.txt
```

</details>

---

## 路線圖

1. **Webcam 疊加**（`AVCaptureSession`），含背景／留白預設樣式
2. 錄影完成後的**分享連結**
3. **音訊混音**——把系統音訊與麥克風合併成單一音軌，並加上降噪
4. **時間軸拖曳編輯**——直接在 Zoom Studio 的時間軸上手動放置、拖曳變焦關鍵影格
