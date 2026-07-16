# Zoom Studio(影片預覽 + 時間軸編輯)— 設計文件

日期:2026-07-17
狀態:設計已獲使用者核准(studio-layout mockup + 補充需求)
Mockup:`.superpowers/brainstorm/91739-1784219676/content/studio-layout.html`
前置:2026-07-16 zoom-editor(已合併)——資料模型、renderer 逐段參數、即存/flush 全部沿用

## 目標

把清單式 Zoom 編輯器升級為 studio 式:大面積影片預覽(**播放時即時套用 zoom 效果**)+ 時間軸色塊 + 選中段 inspector。所見即所得,不用先 render。

## 已定案的決策

| 議題 | 決定 |
|------|------|
| 範圍 | 基本盤 + 即時 zoom 預覽;拖曳調時間、時間軸新增段落=範圍外(下一階段) |
| 版面 | 上:預覽(佔最大面積);中:播放控制列;下:時間軸;底:選中段 inspector + Render |
| 即時預覽 | 與 renderer 同一套定點幾何 + 指數平滑(Tuning.smoothing),右上角顯示目前倍率 badge |
| 反應性 | **停留時間滑桿 → 時間軸色塊寬度即時變**;倍率滑桿 → 暫停中的預覽 zoom 即時變;開關段 → 色塊變灰、預覽即時反映 |
| 取代 | 清單列(SegmentRow 縮圖+橘框)整個移除——即時預覽取代其功能;縮圖載入(loadThumbnails/thumbnails)移除 |
| 視窗 | 720×540 起、可縮放(.resizable);同一個 ZoomEditorWindowController |

## UI 規格

### 預覽區

- 自訂 NSViewRepresentable 掛 AVPlayer/AVPlayerLayer(不用 VideoPlayer,避免系統控制列)
- 播放器 layer 以 aspect-fit 精確貼合(letterbox 由容器計算,videoRect == layer bounds,zoom 數學不需再校正)
- 播放中:每 1/30s tick 以 `ZoomRenderer.target(at:clicks:tuning:)` 取得目標,對 curScale/curFocus 做指數平滑(同 renderer 的 smoothing),套 CGAffineTransform(定點幾何,注意 macOS layer 底左原點的 y 轉換);CATransaction 關閉隱式動畫
- 暫停/跳播:cur 直接 snap 到 target(無平滑延遲);**任何 segment 編輯後暫停狀態立即重算重套**
- 右上角 badge:目前倍率(如「1.6×」),1.0 時隱藏

### 播放控制列

- 播放/暫停按鈕 + 時間碼(現在/總長,等寬數字);空白鍵 = 播放/暫停

### 時間軸

- 刻度尺(依總長取整秒標記)+ 色塊軌:點擊段=藍塊(left=time/duration,**width=hold/duration,隨滑桿即時變**)、手動段=深藍塊(start–end;end nil → 至片尾)、停用段=灰
- 紅色播放頭隨播放移動;點色塊 → 選取 + 跳到段落起點;點空白處 → 跳播該時間
- 選中段 outline 高亮

### Inspector 列

- 僅顯示選中段:啟用 Toggle、類型+時間標籤、倍率滑桿 1.0–2.5、停留滑桿 0.5–4.0(點擊段限定)
- 未選取時顯示提示文字;Render 按鈕 + 進度(沿用現有 renderState 邏輯)

## 技術設計

- `ZoomEditorModel` 增加:`duration: Double`(AVAsset 載入)、`selectedSegmentID: Int?`、`currentTime: Double`(預覽回報)、`effectiveKeyframes: [ClickLogger.Keyframe]`(= apply(segments, keyframes),即時預覽的資料源);移除 thumbnails/loadThumbnails
- 新 `StudioPreviewMath`(pure、可測):`aspectFitRect(video:in:)`、`zoomTransform(scale:focus:layerSize:)`(含 y 翻轉)、`smoothStep(current:target:smoothing:)`
- 新 `PlayerPreviewView`(NSViewRepresentable):player 生命週期、time observer、transform 套用、seek/play 指令(經 model 或 binding);視窗關閉/model 換掉時 pause + 移除 observer
- `ZoomEditorView` 重寫為 studio 版面;`ZoomEditorWindowController` 視窗加 .resizable、min size 720×540
- 即存/flush(render 前、關窗、換 model、pendingEdit)機制不變
- L10n 新 key:播放提示、未選取提示(雙語)

## 測試

- 單元:StudioPreviewMath(aspect-fit 各長寬比、zoom transform 定點性質:focus 像素不動、y 翻轉正確性、smoothStep 收斂)、effectiveKeyframes 反映編輯、時間軸佈局換算(start%/width%,含 end nil)
- 視覺:SCREENMAC_OPEN_ZOOM_EDITOR + 自錄抽格:靜止畫面、播放中 zoom 生效畫面、選中段 inspector
- e2e:編輯 → Render 迴路沿用(已驗證的管線不動)

## 範圍外

拖曳調整段落時間/長度、時間軸新增段落、filmstrip 縮圖軌、匯出設定
