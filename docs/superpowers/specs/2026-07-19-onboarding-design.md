# 首次啟動 Onboarding — 設計文件

日期:2026-07-19
狀態:使用者核准(分頁導覽視窗 + 互動式權限頁 + 關於 tab 重看入口)

## 目標

首次啟動 Purrcast 時顯示六頁功能導覽視窗,介紹全部核心功能,並用互動式權限頁正面解決「螢幕錄製權限給了之後要重啟才生效」這個新手最大卡點。看過即不再自動出現;可從 設定 ▸ 關於 重看。

## 已定案的決策

| 議題 | 決定 |
|------|------|
| 形式 | 獨立分頁導覽視窗(非 coach marks、非單頁總覽) |
| 權限頁 | 互動式:即時授權狀態 + 開啟系統設定 + 一鍵重新啟動 |
| 重看入口 | 設定 ▸ 關於 tab 加「功能導覽」按鈕 |
| 觸發 | 首次啟動(`hasSeenOnboarding` 為 false)自動顯示;既有使用者升級後也會看到一次 |
| 已看標記 | 視窗**關閉**即寫入(跳過與看完一視同仁,不會糾纏) |
| 語言 | 全部字串走 `L10n`,中英雙語,跟隨 app 語言設定 |
| 美術 | 沿用現成素材:`cat-idle-large.png`、`cat-recording-large.png` 複製進 SPM resource bundle;其餘用 `Icons.swift` 既有 glyph,不新增美術 |

## 視窗與導覽

- `OnboardingWindowController`:singleton,mirror `SettingsWindowController` 模式(lazy 建窗、`isReleasedWhenClosed = false`、`show()` 置中並前置)。
- NSWindow:`[.titled, .closable]`,固定 520×420,標題 = `L10n(.onboardingTitle)`。
- SwiftUI `OnboardingView`:`@State currentPage: Int`,內容區 + 底部列(左「上一步」——第一頁隱藏;中間頁點指示;右「下一步」,最後一頁變「開始使用」= 關窗)。
- 隨時可按關閉鈕跳過。`willCloseNotification` → `Preferences.shared.hasSeenOnboarding = true`。

## 六頁內容

頁面用 `enum OnboardingPage: CaseIterable` 定義,每頁提供標題與內文的 L10n key(exhaustive switch,漏翻譯即編譯錯誤)。

| # | 頁 | 插圖 | 內容重點 |
|---|----|------|----------|
| 1 | 歡迎 | `cat-idle-large`(約 160pt 高) | Purrcast 是選單列裡的錄影貓:錄螢幕、自動變焦、全部在本機 |
| 2 | 權限 | 狀態列表(見下) | 螢幕錄製(必要)+ 麥克風(可選);**授權後要重新啟動才生效** |
| 3 | 錄影 | `cat-recording-large` | 面板三來源(全螢幕/視窗/區域)、`⌥⌘R`、3-2-1 倒數、點選單列計時器停止 |
| 4 | 變焦 | Icons glyph 排版 | 錄影中每次點擊=自動 punch-in;`⌃⌥Z` 按一下推近、再按拉遠;原始檔永遠不動 |
| 5 | Studio 與匯出 | Icons glyph 排版 | 時間軸(圓點=點擊、色塊=手動)、逐段 啟用/倍率/停留、Render 出 MOV/MP4/GIF |
| 6 | 完成 | `cat-idle-large`(小) | 熱鍵複習(`⌥⌘R`、`⌃⌥Z`)、使用手冊與 GitHub 連結、「開始使用」 |

熱鍵顯示用 `Preferences` 當下實際值(`recordHotKey.display`),不寫死。

## 權限頁(互動式)

兩列狀態,頁面可見期間每秒輪詢刷新(`onAppear` 起 Timer、`onDisappear` 停):

- **螢幕錄製**:`CGPreflightScreenCaptureAccess()` → ✓ 綠 / ✗ 紅。
- **麥克風**:`AVCaptureDevice.authorizationStatus(for: .audio)` → ✓ / ✗ /(未詢問)。

動作:

- 「前往授權」(螢幕錄製未授權時):`CGRequestScreenCaptureAccess()`(把 app 加進清單並跳系統提示)+ 開啟 `x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture`。
- 「允許麥克風」(僅 `.notDetermined` 時):`AVCaptureDevice.requestAccess(for: .audio)`;已拒絕則改開系統設定 Privacy_Microphone。
- 「重新啟動 Purrcast」:常駐於本頁(授權生效需要重啟)。實作:detached `/bin/sh -c "sleep 0.5; /usr/bin/open -n '<bundlePath>'"` 後 `NSApp.terminate(nil)`(先睡再開,避免新舊實例打架)。指令字串由 pure function 組出,可單元測試。

## 觸發與整合

- `AppMain`:啟動流程尾端(migration、UI 建立之後)`if !Preferences.shared.hasSeenOnboarding { OnboardingWindowController.shared.show() }`。
- Debug hook:`PURRCAST_OPEN_ONBOARDING=1` 啟動即開視窗(無視標記),沿用既有 hook 模式。
- `SettingsView` 關於 tab:更新檢查列附近加「功能導覽」小按鈕 → `OnboardingWindowController.shared.show()`。
- `Preferences`:新增 `hasSeenOnboarding: Bool`(UserDefaults key `"hasSeenOnboarding"`,預設 false;加進 `copyLegacyDefaults` 的 key 清單不需要——ScreenMac 時代沒有這個 key)。

## 檔案

- 新增 `Sources/PurrcastCore/Onboarding.swift`:window controller + `OnboardingView` + `OnboardingPage` + 權限狀態 helper + relaunch 指令 builder。
- 修改:`Preferences.swift`(標記)、`SettingsView.swift`(關於 tab 按鈕)、`AppMain.swift`(觸發 + debug hook)、`L10n.swift`(新 keys)。
- 資源:`Assets/cat-idle-large.png`、`Assets/cat-recording-large.png` 複製到 `Sources/PurrcastCore/Resources/`(與 menubar PNG 同一 bundle 載入路徑)。

## 測試

- 單元:`hasSeenOnboarding` 預設 false、寫入後為 true;`OnboardingPage.allCases.count == 6`;relaunch 指令 builder 輸出含 `sleep`、`open -n` 與 bundle 路徑(含引號跳脫)。
- 編譯期:L10n 新 key 的 zh/en exhaustive switch。
- 視覺驗證(coordinator):`PURRCAST_OPEN_ONBOARDING=1` 啟動,逐頁截圖 onboarding 視窗本身(`screencapture -l <windowid>`,不做全螢幕擷取),Read 檢查排版與雙語。

## 範圍外

Coach marks、影片/動畫教學、權限「已授權但未生效」的精準偵測(以常駐重啟按鈕替代)、onboarding 內直接試錄、多視窗尺寸自適應。
