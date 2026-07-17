# Purrcast User Manual

*[繁體中文](#purrcast-使用手冊) below. New user? Start with the [Quickstart](quickstart.md).*

1. [Installation & first launch](#1-installation--first-launch)
2. [The menu-bar panel](#2-the-menu-bar-panel)
3. [Recording](#3-recording)
4. [Auto-Zoom & manual zoom](#4-auto-zoom--manual-zoom)
5. [Zoom Studio](#5-zoom-studio)
6. [Exporting — MOV / MP4 / GIF](#6-exporting--mov--mp4--gif)
7. [Settings reference](#7-settings-reference)
8. [Files & locations](#8-files--locations)
9. [Troubleshooting](#9-troubleshooting)

## 1. Installation & first launch

Download the latest `.dmg` from the [releases page](https://github.com/zhiii0x/purrcast/releases/latest), open it, and drag **Purrcast** into **Applications**. Release DMGs are signed and notarized, so Gatekeeper opens them without complaint.

Launch Purrcast and it lives in two places:

- **Menu bar** — the pixel tabby. This is the main entry point.
- **Dock** — the app icon appears while Purrcast runs; clicking it opens the panel too.

On your first recording, macOS asks for **Screen Recording** (required) and **Microphone** (optional — only for mic audio). After granting Screen Recording, **quit and relaunch Purrcast**: macOS only applies the permission to a freshly launched app. This is a one-time step.

## 2. The menu-bar panel

Click the cat (or the Dock icon) to open the panel:

- **Three source buttons** — **Screen**, **Window**, **Region**. Each starts a recording of that source.
- **Hotkey hint** — reminds you of the current start/stop shortcut (default `⌥⌘R`).
- **Recent Recording** — appears after your first recording: a thumbnail (click it to play the file), the file name, its age and duration, and three actions:
  - **Auto-Zoom** — render the click punch-ins into a `-zoomed` copy, with a progress bar. Finder reveals the result when done.
  - **Edit Zoom…** — open the recording in [Zoom Studio](#5-zoom-studio).
  - **Reveal in Finder** — jump to the file.
- **Settings…** and **Quit Purrcast** in the footer.

## 3. Recording

**Start** any of these ways:

| Way | What it records |
|---|---|
| Press **`⌥⌘R`** (configurable) | Full screen |
| Panel → **Screen** | Full screen |
| Panel → **Window** | One window, chosen in the macOS window picker |
| Panel → **Region** | An area you drag out on screen |

A **3-2-1 countdown** runs before capture starts (toggle it off in Settings ▸ Recording). Cancel a countdown with **Esc**, by pressing the record hotkey again, or by clicking the menu-bar icon.

**While recording**, the menu-bar cat picks up its camcorder and a red elapsed timer runs beside it. Every mouse click is silently logged as a zoom keyframe — this costs nothing and touches nothing until you choose to render.

**Stop** by clicking the menu-bar timer or pressing **`⌥⌘R`** again. The recording is finalized as a `.mov` (HEVC) in your save folder, and the panel pops up with it (toggle in Settings ▸ General). Quitting the app mid-recording also finalizes the file safely.

Audio: system audio and microphone are captured as **separate tracks** in the same file — no BlackHole or virtual audio driver needed. Toggle either in Settings ▸ Recording.

## 4. Auto-Zoom & manual zoom

Purrcast's signature: **zoom is decided after recording, not during.**

- **Click keyframes** — every click during recording is logged with its position into a `.zoom.json` sidecar next to the recording. **Auto-Zoom** (panel button, or Render in Studio) turns each into a smooth punch-in centered on the click: zoom in, hold, ease back out.
- **Manual zoom** — while recording, tap **`⌃⌥Z`** (configurable) to zoom in on your cursor and *stay* zoomed; tap it again to zoom back out. Use it for a deliberate, sustained close-up rather than a quick punch-in.

Rendering always writes a **new file** (`name-zoomed.mov` etc.) — the original recording is never modified, so you can re-render with different settings any time.

Global zoom feel lives in Settings ▸ Zoom:

| Setting | Range | Default | Meaning |
|---|---|---|---|
| Zoom scale | 1.2–2.5× | 1.6× | How far each punch-in zooms |
| Hold duration | 0.5–4.0 s | 1.8 s | How long it stays zoomed per click |
| Smoothing | 0.05–0.4 | 0.16 | Easing softness — higher = floatier |

## 5. Zoom Studio

Open it with **Edit Zoom…** in the panel. Studio is where you fine-tune zooms per segment before rendering.

**Layout:**

- **Preview player** — plays the recording *with zooms applied live*, so what you see is what renders. **Space** toggles play/pause.
- **Timeline** — the full recording at a glance:
  - **Dots** — individual click keyframes; a tinted **activity band** spans clustered clicks.
  - **Blocks** (separate lane) — manual `⌃⌥Z` zoom segments.
  - Click anywhere on the timeline to **seek**; the playhead tracks playback.
- **Inspector** — click a timeline block/dot to select its segment, then adjust:
  - **Enabled** — turn this zoom off entirely without deleting it.
  - **Scale** — per-segment zoom factor, overriding the global default.
  - **Hold** — per-segment hold duration; the timeline block widens and narrows live as you drag.

Segments are labeled **Click** or **Manual**; a manual zoom that runs to the end of the recording shows *end*. Edits save automatically to the `.zoom.json` sidecar — close the window and come back later, and they're still there.

When it looks right, pick a format and hit **Render**.

## 6. Exporting — MOV / MP4 / GIF

The picker next to **Render** chooses the output:

| Format | Codec / spec | Best for |
|---|---|---|
| **MOV** | HEVC, full quality, keeps audio | Archiving, further editing |
| **MP4** | H.264, keeps audio | Sharing anywhere |
| **GIF** | 12 fps, max 800 px wide, loops forever, **first 60 s** | Chat, PRs, docs |

All three run through the same zoom-aware pipeline, so per-segment edits apply to every format. Output lands next to the original as `name-zoomed.mov` / `.mp4` / `.gif` (re-rendering overwrites the previous copy of that format). The panel's **Auto-Zoom** button always produces MOV.

## 7. Settings reference

Open with **Settings…** in the panel.

**General** — UI language (System / 中文 / English, switches instantly), save location, and whether the panel pops up after each recording.

**Recording** — frame rate (30 / 60 fps, default 60), system audio on/off, microphone on/off, and the 3-second countdown toggle.

**Zoom** — the three global tuning sliders (see [§4](#4-auto-zoom--manual-zoom)) and **Reset Defaults**.

**Shortcuts** — click a field, then press the new combo to rebind **Start / Stop Recording** (default `⌥⌘R`) or **Manual zoom** (default `⌃⌥Z`). **Esc** cancels capture; a combo needs at least one modifier; a combo already used by the other field shows *In use* in red.

**About** — version, update check, and links (GitHub, X, nono.today, Buy Me a Coffee).

## 8. Files & locations

| What | Where |
|---|---|
| Recordings | `~/Movies/Purrcast` (changeable in Settings ▸ General) |
| Zoom keyframes | `<recording>.zoom.json` beside each recording |
| Rendered outputs | `<recording>-zoomed.mov` / `.mp4` / `.gif` beside the original |

Keep the `.zoom.json` sidecar if you want to (re-)edit zooms later — deleting it means that recording has nothing to zoom with. Deleting a recording in Finder is safe; Purrcast holds no hidden library or database.

Upgrading from ScreenMac? On first launch Purrcast automatically moves `~/Movies/ScreenMac` recordings to `~/Movies/Purrcast` and carries your settings over.

## 9. Troubleshooting

**Recording is black / capture fails silently.** Screen Recording permission isn't active. System Settings ▸ Privacy & Security ▸ Screen & System Audio Recording → make sure Purrcast is enabled, then **quit and relaunch** the app.

**Permissions are granted but it still won't record.** Remove Purrcast from the Screen Recording list (−), re-add it (+), relaunch. This resets a stale permission grant, which can happen after the app is reinstalled or updated outside the App Store.

**The hotkey does nothing.** Another app may own that combo (macOS gives it to whoever registered first). Pick a different combo in Settings ▸ Shortcuts.

**No system audio in the file.** Check Settings ▸ Recording ▸ System Audio is on. Note some DRM-protected apps (e.g. streaming video) mute their audio to screen recorders at the OS level.

**"No zoom keyframes in this recording."** No clicks or `⌃⌥Z` presses were logged during that recording, so there's nothing to zoom. The sidecar may also have been deleted.

**GIF cuts off at 60 seconds.** By design — GIFs beyond that get enormous. Export MP4 for longer clips.

**The countdown starts but I changed my mind.** Press **Esc**, press the record hotkey again, or click the menu-bar icon.

---

# Purrcast 使用手冊

*新朋友建議先看[快速上手](quickstart.md)。*

1. [安裝與首次啟動](#1-安裝與首次啟動)
2. [選單列面板](#2-選單列面板)
3. [錄影](#3-錄影)
4. [自動變焦與手動變焦](#4-自動變焦與手動變焦)
5. [Zoom Studio](#5-zoom-studio-1)
6. [匯出——MOV / MP4 / GIF](#6-匯出mov--mp4--gif)
7. [設定總覽](#7-設定總覽)
8. [檔案與位置](#8-檔案與位置)
9. [疑難排解](#9-疑難排解)

## 1. 安裝與首次啟動

從 [releases 頁面](https://github.com/zhiii0x/purrcast/releases/latest)下載最新 `.dmg`,打開後把 **Purrcast** 拖進 **Applications**。正式版 DMG 都經過簽章與公證,Gatekeeper 不會攔。

啟動後 Purrcast 出現在兩個地方:

- **選單列**——像素貓,主要入口。
- **Dock**——執行期間會顯示 app 圖示,點它也能打開面板。

第一次錄影時,macOS 會詢問**螢幕錄製**(必要)與**麥克風**(可選,收音才需要)。同意螢幕錄製後,**結束並重新啟動 Purrcast**——macOS 的這項權限只對重新啟動後的 app 生效,這是一次性的步驟。

## 2. 選單列面板

點貓咪(或 Dock 圖示)打開面板:

- **三個來源按鈕**——**全螢幕**、**視窗**、**區域**,點了就開始錄該來源。
- **熱鍵提示**——顯示目前的開始/停止快捷鍵(預設 `⌥⌘R`)。
- **最近錄影**——第一次錄影後出現:縮圖(點了直接播放)、檔名、時間與長度,以及三個操作:
  - **Auto-Zoom**——把點擊推近特效算成 `-zoomed` 副本,附進度條,完成後 Finder 自動顯示。
  - **編輯 Zoom…**——用 [Zoom Studio](#5-zoom-studio-1) 打開這支錄影。
  - **在 Finder 顯示**——跳到檔案位置。
- 底部是**設定…**與**結束 Purrcast**。

## 3. 錄影

**開始**的方式:

| 方式 | 錄什麼 |
|---|---|
| 按 **`⌥⌘R`**(可自訂) | 全螢幕 |
| 面板 → **全螢幕** | 全螢幕 |
| 面板 → **視窗** | 在 macOS 視窗選擇器裡挑一個視窗 |
| 面板 → **區域** | 拖曳框出的螢幕範圍 |

錄影前會跑 **3-2-1 倒數**(可在設定 ▸ 錄影關閉)。倒數中按 **Esc**、再按一次錄影熱鍵、或點選單列圖示都可取消。

**錄影中**,選單列的貓咪拿起攝影機,旁邊跑紅色計時。你的每一次滑鼠點擊都會被靜默記錄成變焦關鍵影格——不影響錄影本身,要不要用之後再決定。

**停止**:點選單列計時器,或再按一次 **`⌥⌘R`**。錄影以 `.mov`(HEVC)存進儲存資料夾,面板隨即彈出顯示這支錄影(可在設定 ▸ 一般關閉)。錄到一半直接結束 app 也會安全地把檔案收尾。

音訊:系統音訊與麥克風以**個別音軌**存進同一個檔案——不需要 BlackHole 或任何虛擬音訊裝置。兩者都能在設定 ▸ 錄影切換。

## 4. 自動變焦與手動變焦

Purrcast 的招牌:**變焦是錄完才決定的,不是錄的時候。**

- **點擊關鍵影格**——錄影中的每次點擊連同位置記錄在錄影旁的 `.zoom.json` 側車檔。**Auto-Zoom**(面板按鈕或 Studio 的 Render)把每個點擊變成以點擊處為中心的平滑推近:推近、停留、緩緩拉回。
- **手動變焦**——錄影中按一下 **`⌃⌥Z`**(可自訂)推近游標並**保持**推近,再按一下拉遠。適合刻意、持續的特寫,而不是快速的點擊推近。

算圖永遠輸出**新檔案**(`名稱-zoomed.mov` 等)——原始錄影完全不動,隨時可以換設定重算。

全域的變焦手感在設定 ▸ Zoom:

| 設定 | 範圍 | 預設 | 意義 |
|---|---|---|---|
| 放大倍率 | 1.2–2.5× | 1.6× | 每次推近的放大程度 |
| 停留時間 | 0.5–4.0 秒 | 1.8 秒 | 每次點擊停留在推近狀態的時間 |
| 緩動平滑 | 0.05–0.4 | 0.16 | 緩動柔軟度——越高越飄 |

## 5. Zoom Studio

從面板的**編輯 Zoom…**打開。Studio 是算圖前逐段微調變焦的地方。

**版面:**

- **預覽播放器**——**即時套用變焦**播放,看到什麼就會算出什麼。**空白鍵**播放/暫停。
- **時間軸**——整支錄影一目瞭然:
  - **圓點**——個別點擊關鍵影格;密集的點擊上方有淡色**作用帶**。
  - **色塊**(獨立一列)——手動 `⌃⌥Z` 變焦段落。
  - 點時間軸任意處**跳播**;播放頭跟著播放進度走。
- **檢視器**——點時間軸的色塊/圓點選取段落,然後調整:
  - **啟用**——整段關掉但不刪除。
  - **倍率**——逐段覆寫全域預設的放大倍率。
  - **停留**——逐段停留時間;拖曳時時間軸色塊的寬度會即時跟著變。

段落標示為**點擊**或**手動**;跑到錄影結尾的手動變焦顯示*結尾*。編輯會自動存回 `.zoom.json` 側車檔——關掉視窗改天再開,調整都還在。

調到滿意後,選格式按 **Render**。

## 6. 匯出——MOV / MP4 / GIF

**Render** 旁的選單決定輸出格式:

| 格式 | 編碼/規格 | 適合 |
|---|---|---|
| **MOV** | HEVC,完整畫質,保留音訊 | 保存、後續剪輯 |
| **MP4** | H.264,保留音訊 | 到處分享 |
| **GIF** | 12 fps,最寬 800 px,無限循環,**只取前 60 秒** | 聊天室、PR、文件 |

三種格式走同一套變焦算圖流程,逐段編輯對每種格式都生效。輸出存在原始檔旁,命名 `名稱-zoomed.mov` / `.mp4` / `.gif`(重算會覆蓋同格式的舊檔)。面板的 **Auto-Zoom** 按鈕固定輸出 MOV。

## 7. 設定總覽

從面板的**設定…**打開。

**一般**——介面語言(跟隨系統/中文/English,即時切換)、儲存位置、停止錄影後是否顯示面板。

**錄影**——影格率(30/60 fps,預設 60)、系統音訊開關、麥克風開關、3 秒倒數開關。

**Zoom**——三個全域調校滑桿(見 [§4](#4-自動變焦與手動變焦))與**還原預設值**。

**快捷鍵**——點擊欄位後按新組合鍵,即可改綁**開始/停止錄影**(預設 `⌥⌘R`)或**手動縮放**(預設 `⌃⌥Z`)。**Esc** 取消輸入;組合鍵至少要有一個修飾鍵;與另一欄位重複會顯示紅色*已被占用*。

**關於**——版本、檢查更新、連結(GitHub、X、nono.today、Buy Me a Coffee)。

## 8. 檔案與位置

| 項目 | 位置 |
|---|---|
| 錄影 | `~/Movies/Purrcast`(可在設定 ▸ 一般更改) |
| 變焦關鍵影格 | 每支錄影旁的 `<錄影>.zoom.json` |
| 算圖輸出 | 原始檔旁的 `<錄影>-zoomed.mov` / `.mp4` / `.gif` |

想之後(重新)編輯變焦,請保留 `.zoom.json` 側車檔——刪了那支錄影就沒有變焦資料了。在 Finder 直接刪錄影檔完全沒問題;Purrcast 沒有隱藏的資料庫或媒體庫。

從 ScreenMac 升級?首次啟動時 Purrcast 會自動把 `~/Movies/ScreenMac` 的錄影搬到 `~/Movies/Purrcast`,設定也一併帶過來。

## 9. 疑難排解

**錄出來是黑畫面/靜默失敗。** 螢幕錄製權限沒生效。系統設定 ▸ 隱私權與安全性 ▸ 螢幕與系統音訊錄製 → 確認 Purrcast 已開啟,然後**結束並重新啟動** app。

**權限都給了還是不能錄。** 在螢幕錄製清單把 Purrcast 移除(−)再加回(+),重新啟動。app 在 App Store 之外重裝或更新後,舊的授權可能失效,這樣可以重置。

**熱鍵沒反應。** 可能被其他 app 先註冊走了(macOS 先搶先贏)。到設定 ▸ 快捷鍵換一組。

**檔案裡沒有系統音訊。** 確認設定 ▸ 錄影 ▸ 系統音訊有開。另外部分 DRM 保護的 app(如串流影音)會在系統層對螢幕錄影靜音。

**「這支錄影沒有 zoom 標記」。** 那次錄影中沒有點擊也沒按過 `⌃⌥Z`,所以沒東西可變焦;也可能是側車檔被刪了。

**GIF 只有前 60 秒。** 刻意的限制——再長 GIF 檔案會爆炸。長片段請改匯出 MP4。

**倒數開始了但我反悔了。** 按 **Esc**、再按一次錄影熱鍵、或點選單列圖示。
