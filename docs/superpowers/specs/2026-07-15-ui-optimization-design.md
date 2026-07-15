# ScreenMac UI 優化 — 設計文件

日期:2026-07-15
狀態:設計已獲使用者逐節核准(面板 §1、設定視窗 §2、架構 §3)
Mockup 存檔:`.superpowers/brainstorm/77902-1784098021/content/`(`final-panel.html`、`settings-window.html`、`icon-style.html`)

## 目標

把 ScreenMac 的介面從「純 NSMenu 選單」升級成 CleanShot X 式的自訂面板,建立自有的視覺識別(實心圓潤自訂 icon),並補上設定視窗與雙語介面。錄影管線(RecordingEngine / ZoomRenderer / ClickLogger)的能力不變,只是把入口和參數搬進更好的 UI。

## 已定案的決策

| 議題 | 決定 |
|------|------|
| 選單方向 | CleanShot 式自訂面板(左鍵開面板,不再有 NSMenu) |
| 快速開錄 | 全域快捷鍵(預設 ⌥⌘R,可自訂),取代原本「左鍵立即錄」 |
| 錄影中行為 | 選單列紅色實心 icon + 計時器;點一下立即停止(不開面板) |
| icon 風格 | 實心圓潤(Solid):全實心塊面、大圓角、負空間刻細節;程式碼繪製,非 emoji、非 SF Symbols |
| 設定範圍 | 錄影參數、Auto-Zoom 參數、快捷鍵自訂、儲存位置 |
| 介面語言 | 雙語(繁中/English)in-app 切換,預設跟隨系統 |
| 實作技術 | 無邊框 NSPanel + SwiftUI 內容(NSHostingView 橋接);設定視窗純 SwiftUI |

## UI 規格

### 主面板(左鍵或右鍵點選單列圖示開啟)

寬約 296pt 的無邊框懸浮卡片,定位在狀態列圖示正下方。圓角 14、毛玻璃(NSVisualEffectView)、跟隨系統深淺色。無 popover 箭頭。

由上而下:

1. **來源按鈕列** — 三顆等寬按鈕:全螢幕 / 視窗 / 區域,實心 icon + 文字,hover 提亮
2. **快捷鍵提示** — 「⌥⌘R 隨時開錄 / 停止全螢幕錄影」小字(顯示當前設定值)
3. **最近錄影區** — 最近一筆錄影:縮圖(AVAssetImageGenerator)、檔名、相對時間與時長、兩顆動作 chip(套用 Auto-Zoom / 在 Finder 顯示)。Auto-Zoom 算圖中改顯示進度條與百分比;失敗顯示錯誤列 + 重試
4. **Footer** — 設定…(開設定視窗)、結束 ScreenMac

行為規則:

- 左鍵、右鍵點圖示一律切換面板開關;點面板外部或按 Esc 關閉
- 點「視窗」→ 關面板 → 系統 SCContentSharingPicker;點「區域」→ 關面板 → 既有框選 overlay(這兩個流程不動)
- 沒有任何錄影時「最近錄影」整區隱藏
- 縮圖點擊 → 以預設播放器開啟(NSWorkspace)
- 錄影中點圖示 = 立即停止,不開面板;停止完成後自動開一次面板展示最近錄影(設定可關)

### 選單列圖示

- **待機**:實心圓潤 record 圖示,template image(自動適應深淺選單列)
- **錄影中**:紅色實心圖示 + 經過時間「0:42」(等寬數字);Timer 只在錄影中運行,每秒更新

### 設定視窗(標準 macOS 工具列分頁式,純 SwiftUI)

| 分頁 | 內容 |
|------|------|
| 一般 | 語言(跟隨系統/中文/English)、儲存位置(資料夾選擇器,預設 `~/Movies/ScreenMac`)、停止錄影後顯示面板(開關,預設開) |
| 錄影 | 影格率(30/60 fps,預設 60)、系統音訊(預設開)、麥克風(預設開) |
| Zoom | 放大倍率 1.2–2.5×(預設 1.6)、停留時間 0.5–4s(預設 1.8)、緩動平滑 0.05–0.4(預設 0.16)、還原預設值按鈕 |
| 快捷鍵 | 開始/停止錄影(預設 ⌥⌘R)、手動縮放(預設 ⌃⌥Z);點欄位後按新組合鍵更換 |

行為規則:

- 所有設定即存即生效(無儲存鈕)
- FPS / 音訊開關只影響下一次錄影,錄影中修改不中斷當前錄影
- Zoom 參數在下一次「套用 Auto-Zoom」時讀取
- 快捷鍵註冊失敗(被系統或他人占用)→ 欄位紅框 + 提示,還原為上一組有效鍵
- 語言切換即時套用所有介面文字,不需重啟

### Icon 集(實心圓潤風格,程式碼繪製)

面板五顆:全螢幕、視窗、區域、錄製、設定(sliders);選單列兩態:待機 record、錄影中 stop;設定視窗分頁四顆:一般、錄影、Zoom(放大鏡+號)、快捷鍵(keycap)。全部以 `NSBezierPath` / SwiftUI `Path` 向量繪製,單一 `Icons.swift` 集中管理,選單列用 template image。

## 架構

### 新增檔案

| 檔案 | 職責 |
|------|------|
| `Preferences.swift` | 所有設定的單一來源:UserDefaults 封裝 + `ObservableObject`,含上表所有預設值 |
| `L10n.swift` | 雙語字串表(enum key → 繁中/英文),讀 Preferences 語言設定,切換即時生效 |
| `Icons.swift` | 上述 icon 集的程式碼繪製工廠 |
| `PanelController.swift` | 無邊框 `NSPanel`(`.nonactivatingPanel`)生命週期:定位、顯示/關閉、點外部與 Esc 處理、掛 `NSHostingView` |
| `PanelView.swift` | SwiftUI 面板內容(來源按鈕、提示、最近錄影、footer) |
| `SettingsView.swift` | SwiftUI 設定視窗四分頁 + 快捷鍵錄製欄位(keyDown → Carbon 鍵碼) |

### 修改既有檔案

| 檔案 | 變更 |
|------|------|
| `MenuBarController.swift` | 瘦身為狀態列控制:兩態圖示 + 計時文字;點擊邏輯(待機→切換面板、錄影中→停止);移除整個 NSMenu 與相關 action |
| `RecordingEngine.swift` | 開錄時讀 Preferences(fps、系統音訊、麥克風、輸出資料夾);曝露 `recordingStartDate`;手動縮放 HotKey 維持在錄影期間註冊,但組合鍵改讀 Preferences |
| `ZoomRenderer.swift` | 三顆旋鈕改讀 Preferences;新增 `onProgress` 回呼(輪詢 `AVAssetExportSession.progress`) |
| `main.swift` | 依 Preferences 註冊「開始/停止錄影」全域 HotKey(既有 Carbon `HotKey` 類別直接沿用);設定變更時重新註冊 |

### 資料流

`Preferences` 是唯一設定狀態源,PanelView / SettingsView 直接觀察;錄影狀態由 `RecordingEngine.onStateChange` 廣播給狀態列與面板。單向資料流,不複製狀態。

## 錯誤處理

- 錄影啟動/停止錯誤:維持 NSAlert(原生、明確)
- 快捷鍵註冊失敗:設定欄位紅框提示,自動還原上一組有效鍵
- Auto-Zoom 算圖失敗:面板最近錄影區顯示錯誤列與重試按鈕

## 測試

- **單元**:L10n 兩種語言 key 完整性;Preferences 預設值與持久化 round-trip;Icons 每顆產圖非空;快捷鍵組合編碼/解碼
- **端對端**:沿用 `SCREENMAC_AUTOSTART` 自動錄 8 秒流程,驗證錄影管線未受 UI 重構影響
- **不可退化**:CLI 模式(`--zoom`、`--check-permission`)行為不變

## 範圍外(本次不做)

- 區域框選 overlay 的重新設計(僅維持現狀)
- 錄完的系統通知/浮動預覽視窗(僅面板內呈現)
- Webcam overlay、editor timeline、GIF 匯出等 roadmap 項目
