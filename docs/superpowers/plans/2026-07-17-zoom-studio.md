# Zoom Studio Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 清單式 Zoom 編輯器升級為 studio 式:AVPlayer 即時 zoom 預覽 + 時間軸色塊 + 選中段 inspector。

**Architecture:** 幾何/佈局全部抽成 pure `StudioPreviewMath`/`StudioTimelineMath`(可測);`PreviewEngine`(@MainActor ObservableObject)持有 AVPlayer + 平滑狀態,30Hz tick 用 `ZoomRenderer.target()` 算目標、指數平滑後把 CGAffineTransform 餵給掛 AVPlayerLayer 的 NSViewRepresentable;`ZoomEditorModel` 增 duration/selectedSegmentID/effectiveKeyframes、移除縮圖;`ZoomEditorView` 重寫為 studio 版面。

**Tech Stack:** SwiftUI + AppKit + AVFoundation(AVPlayer/AVPlayerLayer)、swift-testing。

**Spec:** `docs/superpowers/specs/2026-07-17-zoom-studio-design.md`

---

## File Structure

```
Sources/ScreenMacCore/
  StudioMath.swift      # 新:StudioPreviewMath + StudioTimelineMath(pure)
  PreviewEngine.swift   # 新:PreviewEngine + PlayerPreviewView(NSViewRepresentable)
  ZoomEditor.swift      # 改:model 增欄位/移除縮圖;View 重寫 studio 版面;window resizable
  L10n.swift            # 改:playPauseHint / noSelection
Tests/ScreenMacCoreTests/
  StudioMathTests.swift # 新
  ZoomEditingTests.swift# 追加 effectiveKeyframes 測試
```

---

### Task 1: 分支 + docs 提交

- [ ] **Step 1:**

```bash
cd /path/to/Purrcast
git checkout -b feat/zoom-studio
git add docs/superpowers/specs/2026-07-17-zoom-studio-design.md docs/superpowers/plans/2026-07-17-zoom-studio.md
git commit -m "docs: zoom studio spec + implementation plan

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 2: StudioMath(TDD)

**Files:**
- Create: `Sources/ScreenMacCore/StudioMath.swift`
- Test: `Tests/ScreenMacCoreTests/StudioMathTests.swift`(新)

- [ ] **Step 1: 失敗測試**

```swift
import Testing
import CoreGraphics
@testable import ScreenMacCore

// MARK: - StudioPreviewMath

@Test func aspectFitCentersWideVideoInTallContainer() {
    let r = StudioPreviewMath.aspectFitRect(video: CGSize(width: 1920, height: 1080),
                                            in: CGSize(width: 800, height: 800))
    #expect(r.width == 800 && abs(r.height - 450) < 0.001)
    #expect(r.minX == 0 && abs(r.minY - 175) < 0.001)
}

@Test func aspectFitHandlesDegenerateSizes() {
    #expect(StudioPreviewMath.aspectFitRect(video: .zero, in: CGSize(width: 10, height: 10)) == .zero)
    #expect(StudioPreviewMath.aspectFitRect(video: CGSize(width: 16, height: 9), in: .zero) == .zero)
}

@Test func zoomTransformKeepsFocusPixelFixed() {
    let size = CGSize(width: 1000, height: 600)
    let focus = CGPoint(x: 0.3, y: 0.4)                 // top-left normalized
    let t = StudioPreviewMath.zoomTransform(scale: 2.0, focus: focus, layerSize: size)
    // Layer coords are bottom-left: the focus pixel sits at (300, 360).
    let p = CGPoint(x: 300, y: 360).applying(t)
    #expect(abs(p.x - 300) < 0.001 && abs(p.y - 360) < 0.001)
}

@Test func zoomTransformAtScaleOneIsIdentity() {
    let t = StudioPreviewMath.zoomTransform(scale: 1.0, focus: CGPoint(x: 0.8, y: 0.2),
                                            layerSize: CGSize(width: 500, height: 500))
    #expect(t == .identity)
}

@Test func smoothStepConverges() {
    var v: CGFloat = 1.0
    for _ in 0..<200 { v = StudioPreviewMath.smoothStep(current: v, target: 2.0, smoothing: 0.16) }
    #expect(abs(v - 2.0) < 0.001)
}

// MARK: - StudioTimelineMath

@Test func clickBlockFractionUsesHold() {
    let f = StudioTimelineMath.blockFraction(start: 10, end: nil, hold: 2.0,
                                             kind: .click, duration: 100)
    #expect(abs(f.x - 0.1) < 0.0001 && abs(f.w - 0.02) < 0.0001)
}

@Test func manualBlockFractionRunsToEndWhenUnclosed() {
    let f = StudioTimelineMath.blockFraction(start: 60, end: nil, hold: 1.8,
                                             kind: .manual, duration: 100)
    #expect(abs(f.x - 0.6) < 0.0001 && abs(f.w - 0.4) < 0.0001)
}

@Test func blockFractionClampsAndKeepsTinyBlocksVisible() {
    let f = StudioTimelineMath.blockFraction(start: 99.9, end: nil, hold: 5,
                                             kind: .click, duration: 100)
    #expect(f.x <= 1 && f.x + f.w <= 1.0001 && f.w >= 0.001)
    let zero = StudioTimelineMath.blockFraction(start: 1, end: nil, hold: 1,
                                                kind: .click, duration: 0)
    #expect(zero.x == 0 && zero.w == 0)
}

@Test func rulerStepTargetsFewMarks() {
    #expect(StudioTimelineMath.rulerStep(duration: 8) == 1)
    #expect(StudioTimelineMath.rulerStep(duration: 64) == 10)
    #expect(StudioTimelineMath.rulerStep(duration: 600) == 120)
}
```

- [ ] **Step 2:** `swift test --filter Studio` → 編譯失敗。確認。

- [ ] **Step 3: 實作** `Sources/ScreenMacCore/StudioMath.swift`:

```swift
import CoreGraphics

/// Pure geometry for the studio's live zoom preview. Focus coordinates are
/// normalized with a TOP-LEFT origin (matching keyframes / ZoomRenderer).
enum StudioPreviewMath {
    /// Aspect-fit rect of `video` centred inside `container` (points).
    static func aspectFitRect(video: CGSize, in container: CGSize) -> CGRect {
        guard video.width > 0, video.height > 0,
              container.width > 0, container.height > 0 else { return .zero }
        let scale = min(container.width / video.width, container.height / video.height)
        let size = CGSize(width: video.width * scale, height: video.height * scale)
        return CGRect(x: (container.width - size.width) / 2,
                      y: (container.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    /// Fixed-point zoom transform for a BOTTOM-LEFT-origin layer of `layerSize`:
    /// keeps the focus pixel fixed while scaling — the same geometry
    /// ZoomRenderer bakes into the export (which works in top-left coords;
    /// the y flip here converts).
    static func zoomTransform(scale: CGFloat, focus: CGPoint,
                              layerSize: CGSize) -> CGAffineTransform {
        guard scale != 1.0 else { return .identity }
        let px = focus.x * layerSize.width
        let py = (1 - focus.y) * layerSize.height
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                 tx: (1 - scale) * px, ty: (1 - scale) * py)
    }

    /// One exponential-smoothing step toward the target — the renderer's
    /// per-sample lerp, reused so the live preview eases identically.
    static func smoothStep(current: CGFloat, target: CGFloat,
                           smoothing: CGFloat) -> CGFloat {
        current + (target - current) * smoothing
    }
}

/// Pure layout for the studio timeline.
enum StudioTimelineMath {
    /// (offset, width) of a segment as fractions of the total duration.
    /// Click blocks span their hold window; manual blocks run start→end
    /// (or to the end of the clip when unclosed). Tiny blocks get a floor
    /// so they stay visible and clickable.
    static func blockFraction(start: Double, end: Double?, hold: Double,
                              kind: ZoomSegment.Kind,
                              duration: Double) -> (x: Double, w: Double) {
        guard duration > 0 else { return (0, 0) }
        let s = max(0, min(start, duration))
        let e: Double
        switch kind {
        case .click:  e = min(s + max(hold, 0.15), duration)
        case .manual: e = min(end ?? duration, duration)
        }
        let x = s / duration
        let w = min(max((e - s) / duration, 0.008), 1 - x)
        return (x, max(w, 0.001))
    }

    /// Ruler mark spacing (seconds) aiming for ~5–8 marks.
    static func rulerStep(duration: Double) -> Double {
        let candidates: [Double] = [1, 2, 5, 10, 15, 30, 60, 120, 300]
        for c in candidates where duration / c <= 8 { return c }
        return 600
    }
}
```

- [ ] **Step 4:** `swift test` → 全綠(36)。
- [ ] **Step 5:**

```bash
git add Sources/ScreenMacCore/StudioMath.swift Tests/ScreenMacCoreTests/StudioMathTests.swift
git commit -m "feat: pure studio math — aspect fit, fixed-point zoom transform, timeline layout

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 3: Model 擴充(TDD)

**Files:**
- Modify: `Sources/ScreenMacCore/ZoomEditor.swift`(model 部分)
- Test: `Tests/ScreenMacCoreTests/ZoomEditingTests.swift`(追加)

- [ ] **Step 1: 失敗測試**(追加;檔案已有 @MainActor 測試先例與 temp-dir 手法)

```swift
@Test @MainActor func effectiveKeyframesReflectUnsavedEdits() throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ze-eff-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let mov = dir.appendingPathComponent("r.mov")
    let sidecar = dir.appendingPathComponent("r.zoom.json")
    try Data(#"[{"time":1.0,"x":0.5,"y":0.5,"kind":"click"}]"#.utf8).write(to: sidecar)
    let model = ZoomEditorModel(recording: mov)
    model.load()
    model.segments[0].enabled = false
    model.segments[0].scale = 2.2
    // 立即(不等 debounce)反映在 effectiveKeyframes — 即時預覽的資料源。
    #expect(model.effectiveKeyframes[0].enabled == false)
    #expect(model.effectiveKeyframes[0].scale == 2.2)
}
```

- [ ] **Step 2:** `swift test --filter effective` → 編譯失敗。

- [ ] **Step 3: 實作** — ZoomEditor.swift model 修改:
- `@Published var thumbnails` 與整個 `loadThumbnails()`(含 load() 裡的呼叫)刪除
- 加 `@Published var duration: Double = 0`、`@Published var selectedSegmentID: Int?`、`@Published var currentTime: Double = 0`
- 加:

```swift
    /// Live-preview data source: the sidecar keyframes with all CURRENT
    /// (possibly not-yet-debounced-saved) segment edits applied.
    var effectiveKeyframes: [ClickLogger.Keyframe] {
        Self.apply(segments: segments, to: keyframes)
    }
```

- load() 尾端加 duration 載入:

```swift
        Task { [weak self] in
            guard let self else { return }
            let d = (try? await AVURLAsset(url: recording).load(.duration).seconds) ?? 0
            self.duration = d.isFinite ? d : 0
        }
```

- [ ] **Step 4:** `swift test` → 全綠(37)。編譯會因 ZoomEditorView 仍引用 thumbnails 而壞 → 本 task 同步把 `SegmentRow(segment:thumbnail:)` 呼叫改為 `SegmentRow(segment: $seg, thumbnail: nil)`?不——直接在本 task 把 ZoomEditorView 的 `thumbnail: model.thumbnails[seg.id]` 改成 `thumbnail: nil`(過渡;Task 5 整個重寫 View)。
- [ ] **Step 5:**

```bash
git add Sources/ScreenMacCore/ZoomEditor.swift Tests/ScreenMacCoreTests/ZoomEditingTests.swift
git commit -m "feat: editor model exposes duration/selection/effective keyframes; drop thumbnails

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 4: PreviewEngine + PlayerPreviewView

**Files:**
- Create: `Sources/ScreenMacCore/PreviewEngine.swift`

- [ ] **Step 1: 建立檔案**(UI/AVPlayer 膠水,無單元測試;數學已在 Task 2 覆蓋)

```swift
import SwiftUI
import AVFoundation
import AppKit

/// Owns the preview AVPlayer and the live zoom state: a 30Hz observer computes
/// the renderer's target for the current time, eases toward it with the same
/// exponential smoothing, and hands the resulting transform to the hosting view.
@MainActor
final class PreviewEngine: ObservableObject {
    let player: AVPlayer
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var zoomLevel: CGFloat = 1.0

    private weak var model: ZoomEditorModel?
    private var timeObserver: Any?
    private var curScale: CGFloat = 1
    private var curFocus = CGPoint(x: 0.5, y: 0.5)
    /// Set by the hosting view; called with the transform to apply.
    var applyTransform: ((CGAffineTransform) -> Void)?
    /// Set by the hosting view; the aspect-fit video layer's current size.
    var layerSize: CGSize = .zero

    init(model: ZoomEditorModel) {
        self.model = model
        self.player = AVPlayer(url: model.recording)
        player.actionAtItemEnd = .pause
        let interval = CMTime(value: 1, timescale: 30)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
    }

    func shutdown() {
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        isPlaying = false
    }

    func togglePlay() {
        if isPlaying { player.pause() } else {
            // Replay from the top when at the end.
            if let d = player.currentItem?.duration.seconds, d.isFinite,
               player.currentTime().seconds >= d - 0.05 {
                player.seek(to: .zero)
            }
            player.play()
        }
        isPlaying.toggle()
    }

    func seek(to seconds: Double) {
        let t = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        snap(at: seconds)
    }

    /// Recompute the paused frame immediately — called when segment edits
    /// change the zoom parameters while not playing.
    func refreshPaused() {
        guard !isPlaying else { return }
        snap(at: currentTime)
    }

    /// Playback tick: ease toward the target like the renderer does per sample.
    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        currentTime = seconds
        guard let model else { return }
        let tuning = ZoomRenderer.Tuning.fromPreferences()
        let (ts, tf) = ZoomRenderer.target(at: seconds, clicks: model.effectiveKeyframes,
                                           tuning: tuning)
        curScale = StudioPreviewMath.smoothStep(current: curScale, target: ts,
                                                smoothing: tuning.smoothing)
        curFocus.x = StudioPreviewMath.smoothStep(current: curFocus.x, target: tf.x,
                                                  smoothing: tuning.smoothing)
        curFocus.y = StudioPreviewMath.smoothStep(current: curFocus.y, target: tf.y,
                                                  smoothing: tuning.smoothing)
        push()
    }

    /// Seek/pause path: no easing lag — land exactly on the target state.
    private func snap(at seconds: Double) {
        currentTime = seconds
        guard let model else { return }
        let tuning = ZoomRenderer.Tuning.fromPreferences()
        let (ts, tf) = ZoomRenderer.target(at: seconds, clicks: model.effectiveKeyframes,
                                           tuning: tuning)
        curScale = ts
        curFocus = tf
        push()
    }

    private func push() {
        zoomLevel = curScale
        guard layerSize != .zero else { return }
        applyTransform?(StudioPreviewMath.zoomTransform(scale: curScale, focus: curFocus,
                                                        layerSize: layerSize))
    }
}

/// Hosts the AVPlayerLayer, keeps it aspect-fit on resize, and applies the
/// engine's zoom transforms without implicit animation.
struct PlayerPreviewView: NSViewRepresentable {
    let engine: PreviewEngine

    func makeNSView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView(engine: engine)
        return view
    }

    func updateNSView(_ nsView: PreviewContainerView, context: Context) {}

    final class PreviewContainerView: NSView {
        private let playerLayer: AVPlayerLayer
        private let engine: PreviewEngine

        init(engine: PreviewEngine) {
            self.engine = engine
            self.playerLayer = AVPlayerLayer(player: engine.player)
            super.init(frame: .zero)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.cgColor
            playerLayer.videoGravity = .resize   // frame IS the aspect-fit rect
            playerLayer.anchorPoint = .zero
            layer?.addSublayer(playerLayer)
            layer?.masksToBounds = true
            engine.applyTransform = { [weak self] transform in
                guard let self else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.playerLayer.setAffineTransform(transform)
                CATransaction.commit()
            }
        }
        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            let videoSize = engine.player.currentItem?.presentationSize ?? .zero
            let fallback = videoSize == .zero ? CGSize(width: 16, height: 9) : videoSize
            let fit = StudioPreviewMath.aspectFitRect(video: fallback, in: bounds.size)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.setAffineTransform(.identity)
            playerLayer.frame = fit
            CATransaction.commit()
            engine.layerSize = fit.size
            engine.refreshPaused()
        }
    }
}
```

註:`presentationSize` 在 item 尚未 ready 時為 .zero — fallback 16:9,item ready 後的下一次 layout/refresh 會修正(引擎 snap 亦會重推 transform)。若編譯器對 `MainActor.assumeIsolated` 或 anchorPoint 需微調,最小化處理並回報。

- [ ] **Step 2:** `swift build && swift test` → 綠(37)。
- [ ] **Step 3:**

```bash
git add Sources/ScreenMacCore/PreviewEngine.swift
git commit -m "feat: live-zoom preview engine + AVPlayerLayer host view

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 5: Studio 版面(View 重寫)+ L10n

**Files:**
- Modify: `Sources/ScreenMacCore/ZoomEditor.swift`(ZoomEditorView 整段重寫、SegmentRow 刪除、WindowController resizable)
- Modify: `Sources/ScreenMacCore/L10n.swift`

- [ ] **Step 1: L10n** — Key enum(segmentToEnd 之後)加 `case playPauseHint, noSelection`;zh:`case .playPauseHint: return "空白鍵 播放/暫停 · 點時間軸跳播"`、`case .noSelection: return "點時間軸色塊選取段落"`;en:`"Space to play/pause · click the timeline to seek"`、`"Click a timeline block to select a segment"`。

- [ ] **Step 2: WindowController** — `w.styleMask = [.titled, .closable, .resizable]`,建立後加 `w.setContentSize(NSSize(width: 720, height: 540))`。

- [ ] **Step 3: ZoomEditorView 重寫**(SegmentRow 整個刪除):

```swift
struct ZoomEditorView: View {
    @ObservedObject var model: ZoomEditorModel
    @StateObject private var engine: PreviewEngine

    init(model: ZoomEditorModel) {
        self.model = model
        _engine = StateObject(wrappedValue: PreviewEngine(model: model))
    }

    var body: some View {
        VStack(spacing: 0) {
            PlayerPreviewView(engine: engine)
                .frame(minHeight: 280, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) { zoomBadge }

            controls
            TimelineView(model: model,
                         currentTime: engine.currentTime,
                         onSeek: { engine.seek(to: $0) })
                .frame(height: 64)
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
            Divider()
            inspectorBar
        }
        .frame(minWidth: 720, minHeight: 540)
        .onReceive(model.$segments) { _ in engine.refreshPaused() }
        .onDisappear { engine.shutdown() }
    }

    @ViewBuilder private var zoomBadge: some View {
        if engine.zoomLevel > 1.01 {
            Text(String(format: "%.1f×", engine.zoomLevel))
                .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(.orange)
                .padding(8)
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button(action: { engine.togglePlay() }) {
                Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.space, modifiers: [])
            Text("\(Self.mmss(engine.currentTime)) / \(Self.mmss(model.duration))")
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Text(L10n.t(.playPauseHint))
                .font(.system(size: 10.5)).foregroundStyle(.tertiary)
        }
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
    }

    // MARK: - Inspector

    private var selectedIndex: Int? {
        guard let id = model.selectedSegmentID else { return nil }
        return model.segments.firstIndex { $0.id == id }
    }

    @ViewBuilder private var inspectorBar: some View {
        HStack(spacing: 12) {
            if let idx = selectedIndex {
                let binding = $model.segments[idx]
                Toggle("", isOn: binding.enabled)
                    .toggleStyle(.checkbox).labelsHidden()
                Text(L10n.t(model.segments[idx].kind == .click ? .segmentClick : .segmentManual))
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(model.segments[idx].kind == .click
                                ? AnyShapeStyle(.quaternary)
                                : AnyShapeStyle(.tint.opacity(0.3)),
                                in: RoundedRectangle(cornerRadius: 4))
                Text(timeLabel(model.segments[idx]))
                    .font(.system(size: 11)).monospacedDigit()
                inspectorSlider(binding.scale, 1.0...2.5,
                                display: String(format: "%.1f×", model.segments[idx].scale),
                                enabled: model.segments[idx].enabled)
                if model.segments[idx].kind == .click {
                    inspectorSlider(binding.hold, 0.5...4.0,
                                    display: String(format: "%.1fs", model.segments[idx].hold),
                                    enabled: model.segments[idx].enabled)
                }
            } else {
                Text(model.segments.isEmpty ? L10n.t(.noKeyframes) : L10n.t(.noSelection))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            switch model.renderState {
            case .idle: EmptyView()
            case .rendering(let fraction):
                ProgressView(value: fraction).controlSize(.small).frame(width: 90)
                Text("\(Int(fraction * 100))%")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            case .failed(let message):
                Text("\(L10n.t(.zoomFailed)): \(message)")
                    .font(.caption).foregroundStyle(.red).lineLimit(1)
            }
            Button(L10n.t(.renderButton)) { model.render() }
                .keyboardShortcut(.defaultAction)
                .disabled({ if case .rendering = model.renderState { return true }
                            return model.segments.isEmpty }())
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
    }

    private func inspectorSlider(_ value: Binding<Double>, _ range: ClosedRange<Double>,
                                 display: String, enabled: Bool) -> some View {
        HStack(spacing: 6) {
            Slider(value: value, in: range)
                .controlSize(.small).frame(width: 110)
                .disabled(!enabled)
            Text(display)
                .font(.system(size: 11)).monospacedDigit()
                .frame(width: 38, alignment: .trailing)
                .foregroundStyle(.secondary)
        }
    }

    private func timeLabel(_ seg: ZoomSegment) -> String {
        if seg.kind == .manual {
            let end = seg.end.map(Self.mmss) ?? L10n.t(.segmentToEnd)
            return "\(Self.mmss(seg.start))–\(end)"
        }
        return Self.mmss(seg.start)
    }

    static func mmss(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// The segment track: ruler, blocks (width reacts live to hold edits),
/// playhead, click-to-select/seek.
struct TimelineView: View {
    @ObservedObject var model: ZoomEditorModel
    let currentTime: Double
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(.quinary)

                if model.duration > 0 {
                    ruler(width: width)
                    ForEach(model.segments) { seg in
                        let f = StudioTimelineMath.blockFraction(
                            start: seg.start, end: seg.end, hold: seg.hold,
                            kind: seg.kind, duration: model.duration)
                        RoundedRectangle(cornerRadius: 5)
                            .fill(blockColor(seg))
                            .overlay {
                                if model.selectedSegmentID == seg.id {
                                    RoundedRectangle(cornerRadius: 5)
                                        .strokeBorder(.orange, lineWidth: 2)
                                }
                            }
                            .frame(width: max(6, f.w * width), height: 28)
                            .offset(x: f.x * width, y: 22)
                    }
                    // Playhead
                    Rectangle().fill(.red)
                        .frame(width: 2)
                        .offset(x: min(max(currentTime / model.duration, 0), 1) * width)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { g in
                handleTap(at: g.location, width: width)
            })
        }
    }

    private func handleTap(at point: CGPoint, width: CGFloat) {
        guard model.duration > 0, width > 0 else { return }
        let time = Double(point.x / width) * model.duration
        // Hit-test blocks (topmost = last in sorted order wins on overlap).
        for seg in model.segments.reversed() {
            let f = StudioTimelineMath.blockFraction(
                start: seg.start, end: seg.end, hold: seg.hold,
                kind: seg.kind, duration: model.duration)
            let x0 = f.x * width, x1 = x0 + max(6, f.w * width)
            if point.x >= x0 && point.x <= x1 && point.y >= 18 {
                model.selectedSegmentID = seg.id
                onSeek(seg.start)
                return
            }
        }
        onSeek(time)
    }

    private func blockColor(_ seg: ZoomSegment) -> Color {
        if !seg.enabled { return Color.white.opacity(0.18) }
        return seg.kind == .click ? Color.blue : Color(red: 0.37, green: 0.51, blue: 0.67)
    }

    @ViewBuilder private func ruler(width: CGFloat) -> some View {
        let step = StudioTimelineMath.rulerStep(duration: model.duration)
        ForEach(Array(stride(from: 0.0, through: model.duration, by: step)), id: \.self) { t in
            Text(ZoomEditorView.mmss(t))
                .font(.system(size: 8)).monospacedDigit()
                .foregroundStyle(.tertiary)
                .offset(x: (t / model.duration) * width + 3, y: 3)
        }
    }
}
```

- [ ] **Step 4:** `swift build && swift test` → 綠(37)。若編譯器有異議(binding into computed index、keyboardShortcut(.space)),最小調整並回報。
- [ ] **Step 5:**

```bash
git add Sources/ScreenMacCore/ZoomEditor.swift Sources/ScreenMacCore/L10n.swift
git commit -m "feat: studio layout — live preview, timeline with reactive blocks, inspector

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 6: E2E + 視覺驗證(coordinator 執行)

- [ ] bundle + SCREENMAC_OPEN_ZOOM_EDITOR 開 studio(用合成 fixture:2 clicks + 1 manual)
- [ ] 自錄抽格:(a) 靜止版面(預覽+時間軸色塊+inspector);(b) 播放中經過 click 段的畫格 → 預覽有 zoom(badge 顯示、與未 zoom 畫格差異大);(c) 選中段後 inspector 顯示
- [ ] 時間軸反應性:改 hold 滑桿 → 色塊寬度變(抽兩格對比)
- [ ] `swift test` 全綠;Render e2e 沿用(管線未動)

---

## Self-Review 紀錄

- **Spec coverage:** 預覽引擎/定點+平滑(Task 2/4)、版面四區(Task 5)、時間軸反應寬度(blockFraction 以 seg.hold 即時計算 ✓)、暫停即時反映(onReceive $segments → refreshPaused ✓)、badge(zoomLevel ✓)、雙語(Task 5 Step 1)、視窗 resizable(Step 2)、移除縮圖(Task 3)——spec 各節皆有對應。
- **Type consistency:** `StudioPreviewMath`/`StudioTimelineMath` 簽名 ↔ 測試 ↔ Task 4/5 呼叫;`PreviewEngine(model:)` ↔ ZoomEditorView init;`TimelineView(model:currentTime:onSeek:)` ↔ 呼叫處;`effectiveKeyframes`(Task 3)↔ engine tick/snap。
- **已知取捨:** presentationSize 未 ready 前 fallback 16:9;playhead 不含拖曳 scrub(點擊跳播已覆蓋基本盤);blockFraction 的 0.15s 最小 hold 顯示下限只影響視覺寬度。
