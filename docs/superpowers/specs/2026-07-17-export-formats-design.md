# GIF / MP4 匯出 — 設計文件

日期:2026-07-17
狀態:使用者核准(Studio Render 變格式選單)

## 目標

Studio 的 Render 支援三種輸出格式:MOV(現況,HEVC)、MP4(H.264,相容分享)、GIF(12fps、最寬 800px、無限循環)。全部走同一套 zoom render 管線(含逐段編輯效果),不產生中間檔。

## 已定案的決策

| 議題 | 決定 |
|------|------|
| 入口 | 僅 Studio:Render 按鈕旁加格式選擇(MOV/MP4/GIF);面板「Auto-Zoom」與 CLI `--zoom` 維持 MOV 不變 |
| GIF 參數 | 固定 12fps、最大寬 800px、無限循環(MVP 不加設定) |
| 輸出命名 | `<name>-zoomed.mov` / `.mp4` / `.gif`(同資料夾,覆寫舊檔) |
| 音訊 | MP4 保留音軌;GIF 無音訊(格式天性) |
| 格式記憶 | UI @State,預設 MOV(不持久化,MVP) |

## 技術設計

- `ZoomRenderer`:
  - `enum ExportFormat: String, CaseIterable { case mov, mp4, gif }`
  - `static func outputURL(for recording: URL, format: ExportFormat) -> URL`(pure,-zoomed + 副檔名)
  - `render(recording:tuning:format: ExportFormat = .mov, onProgress:)`:抽出 composition 建構(現有邏輯);.mov 走現有 HEVC preset;.mp4 用 `AVAssetExportPresetHighestQuality` + `.mp4`;.gif 走新 `writeGIF`:`AVAssetImageGenerator`(套 videoComposition、maximumSize 寬 800、zero tolerance)按 1/12s 取格,`CGImageDestination`(UTType.gif)寫入,frame delay 1/12、loop 0(無限),progress = 已寫格數/總格數
- `ZoomEditorModel.render(format:)` 傳遞格式;完成後 Finder 選中輸出
- Studio bottom bar:Render 按鈕前加緊湊 Picker(menu style)綁 @State format;格式字串 "MOV"/"MP4"/"GIF" 為語言中性,不需 L10n key

## 測試

- 單元(TDD):`outputURL` 三種格式命名
- e2e(coordinator):對含 keyframe 的錄影 render MP4(AVAsset 可讀、有視訊軌、時長合理)與 GIF(GIF89a 簽名、ImageIO 讀得到多格、尺寸 ≤800 寬);完成後清理
- 回歸:panel Auto-Zoom / CLI --zoom 仍出 MOV(預設參數,既有測試+e2e 覆蓋)

## 範圍外

GIF 參數設定 UI、格式偏好持久化、面板快速匯出、分享連結
