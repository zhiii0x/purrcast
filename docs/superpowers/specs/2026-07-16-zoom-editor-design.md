# Zoom 編輯器(錄後 keyframe 編輯)— 設計文件

日期:2026-07-16
狀態:設計已獲使用者核准(C 折衷版 mockup + §1-§3 文字設計)
Mockup:`.superpowers/brainstorm/25768-1784204178/content/zoom-editor-layout.html`(選項 C)

## 目標

錄完影後,讓使用者逐段控制 Auto-Zoom:哪些點擊要 zoom、哪些略過、每段倍率與停留時間,確認後 render。這是「人工控制 zoom」的第一階段(B 案);第二階段(A 案:錄影中即時控制)之後另立 spec,共用本次建立的資料模型。

## 已定案的決策

| 議題 | 決定 |
|------|------|
| 編輯器形態 | C 折衷:獨立編輯視窗 + 每段靜態縮圖(橘框標 zoom 區域),無播放器/時間軸 |
| 編輯範圍 | 只編輯既有 keyframe(點擊 + 手動 zin/zout 段),不支援新增段落 |
| 儲存行為 | 即存(每次修改立即寫回 `.zoom.json`) |
| 手動段呈現 | zin→zout 配對成一列,顯示起訖時間;倍率作用於整段 |
| 相容性 | Keyframe 新欄位全部 optional,新舊 sidecar 雙向相容 |

## UI 規格

### 入口(PanelView)

「最近錄影」的 chips 改為三顆:套用 Auto-Zoom(原樣,一鍵預設值)、**編輯 Zoom…**(開編輯器)、Finder。zoom 進行中/失敗的狀態列行為不變。

### 編輯器視窗

- Singleton window controller(同 SettingsWindowController 模式),標題「Zoom 編輯 — <檔名>」(雙語)
- 內容:keyframe 段落清單(ScrollView),每列:
  - 縮圖 96×54:該段時間點的畫面(AVAssetImageGenerator)+ 橘色圓角框標出 zoom 後的可見區域(中心=focus,尺寸=frame/scale,與 renderer 同一套幾何)
  - 啟用 Toggle(停用的列整體降透明度,滑桿停用)
  - 類型標籤:點擊 / 手動;時間:點擊顯示單點(0:04.5),手動顯示起訖(0:22–0:31)
  - 倍率滑桿 1.0–2.5(預設值 = 目前 Preferences.zoomScale)
  - 停留滑桿 0.5–4s(僅點擊段;手動段長度固定由 zin/zout 決定)
- 底部列:Render 按鈕 + 進度條(ZoomRenderer onProgress)+ 完成後 Finder 選中輸出
- 空狀態:此錄影無 zoom 標記時顯示提示文字
- 全部文字走 L10n(雙語)

## 資料模型

`ClickLogger.Keyframe` 新增 optional 欄位(Codable,舊檔缺欄位 → nil):

```swift
var enabled: Bool?    // nil = true
var scale: Double?    // nil = Preferences.zoomScale(render 時的 tuning)
var hold: Double?     // nil = Preferences.zoomHold;僅對點擊段有意義
```

- 編輯器把「一段」映射回 keyframe:點擊段=該 click keyframe;手動段=zin keyframe 承載 enabled/scale,zout 跟隨 zin 的 enabled
- 寫回 sidecar 時未知欄位會被 JSONDecoder 丟棄——可接受(sidecar 由本 app 獨占,無第三方寫入)

## Renderer 變更(ZoomRenderer)

- `target(at:clicks:tuning:)`:過濾 `enabled == false` 的 keyframe(zout 跟隨其 zin);命中段時倍率 `k.scale ?? tuning.scale`、點擊窗 `k.hold ?? tuning.hold`
- `target` / `buildSamples` 由 private 改 internal(單元測試餵合成 keyframe)
- 其餘算法(平滑、transform)不動

## 架構

| 檔案 | 變更 |
|------|------|
| `ZoomEditor.swift`(新) | `ZoomEditorModel`(載入 sidecar → `[ZoomSegment]`、zin/zout 配對、縮圖非同步載入、即存、render 驅動)+ `ZoomEditorView`(SwiftUI 清單)+ `ZoomEditorWindowController`(singleton,show(recording:)) |
| `ClickLogger.swift` | Keyframe 加三個 optional 欄位 |
| `ZoomRenderer.swift` | 逐段參數、internal 可測 |
| `PanelView.swift` | 編輯 Zoom… chip → 開編輯器 |
| `L10n.swift` | 新 key(editZoom、zoomEditorTitle、segmentClick、segmentManual、renderButton、noKeyframes 等),雙語 |

## 測試

- **單元**:Keyframe 新舊 JSON round-trip(舊檔無新欄位可解;新欄位可存取);`target()` 尊重 enabled=false、逐段 scale/hold(合成 keyframe);zin/zout 配對(含只有 zin 沒 zout 的邊界);編輯器儲存後 sidecar 內容正確
- **視覺**:用既有的 SCREENMAC_OPEN_SETTINGS 同款流程(自錄螢幕+抽格)驗證編輯器視窗版面
- **端對端**:對含點擊的錄影停用其中一段 → render → 輸出檔存在(細部視覺由使用者確認)

## 範圍外

- 新增 zoom 段、拖曳調整 focus 位置、播放器/時間軸(B 完整版)、錄影中即時控制(A 案,另立 spec)
