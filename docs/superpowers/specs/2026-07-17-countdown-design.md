# 錄影倒數 3-2-1 — 設計文件

日期:2026-07-17
狀態:使用者核准(全部啟動方式都倒數、設定可關)

## 目標

任何錄影啟動(面板三顆來源按鈕、⌥⌘R 全域快捷鍵、視窗/區域選取完成後)先顯示 3→2→1 倒數(各 1 秒)再實際開錄,給使用者切換到目標畫面的時間。

## 已定案的決策

| 議題 | 決定 |
|------|------|
| 套用範圍 | 全部啟動方式(面板、快捷鍵、picker 選完後) |
| 設定 | 設定 → 錄影分頁加「開始前倒數 3 秒」Toggle,預設**開** |
| 取消 | 倒數中再按一次錄影快捷鍵、按 Esc、或點選單列圖示 → 取消倒數(不開錄) |
| 顯示位置 | 主螢幕(NSScreen.main)置中——使用者注意力所在;非錄影目標螢幕的對齊問題不處理 |
| 例外 | SCREENMAC_AUTOSTART / debug hooks 跳過倒數(e2e 不變慢) |

## UI 規格

- 無邊框、非激活浮動 panel(level .screenSaver),置中於主螢幕
- 內容:半透明深色圓形底 + 大號等寬數字(約 120pt,白色),每秒遞減 3→2→1,結束即關閉並開錄
- 倒數中選單列圖示維持 idle(未開錄);任何取消路徑都完整清掉 panel 與 timer

## 技術設計

- `Preferences`:`countdownBeforeRecording: Bool`(key "countdownBeforeRecording",預設 true)
- `L10n`:`countdownToggle`(zh「開始前倒數 3 秒」/ en "Count down 3s before starting")
- 新 `CountdownController.swift`(@MainActor):`begin(seconds: Int = 3, onFinish:, onCancel:)`;持有 panel + Timer;`cancel()`;SwiftUI 數字視圖內嵌
- `MenuBarController`:
  - `beginRecording(_ target:, useCountdown: Bool = true)`:useCountdown && prefs 開 → 啟動 CountdownController,完成後才走現有 busy/engine.start 流程;取消 → 回 idle
  - `toggleRecording()`:倒數中 → cancel(而非開/停錄)
  - `statusButtonClicked`:倒數中點擊 → cancel
  - debug hooks(triggerStartForDebug/debugStartRegion)傳 useCountdown: false
  - Esc:CountdownController 自帶 local keyDown monitor(僅在倒數期間,Esc → cancel)
- `SettingsView` 錄影分頁加 Toggle

## 測試

- 單元:Preferences 預設值/round-trip(既有測試模式);CountdownController 的秒數遞減邏輯若抽 pure(`nextCount`)則測,否則以 build 為準
- e2e:SCREENMAC_AUTOSTART 路徑不受影響(跳過倒數)——既有 autostart 驗證即回歸測試
- 手動:面板/快捷鍵啟動看到倒數;倒數中按 ⌥⌘R 取消

## 範圍外

倒數秒數自訂、倒數音效、錄影目標螢幕上的對齊顯示
