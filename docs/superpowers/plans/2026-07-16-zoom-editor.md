# Zoom 編輯器 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 錄後逐段編輯 Auto-Zoom(啟用/倍率/停留),縮圖+橘框預覽,確認後 render。

**Architecture:** `Keyframe` 加 optional `enabled/scale/hold`(雙向相容);`ZoomRenderer.target()` 尊重逐段參數並改 internal 可測;新 `ZoomEditor.swift`(Model/View/WindowController,同 Settings 的 singleton 模式);面板加「編輯 Zoom…」chip 經 `PanelActions` 接線。

**Tech Stack:** SwiftUI + AppKit(既有模式)、AVAssetImageGenerator 縮圖、swift-testing。

**Spec:** `docs/superpowers/specs/2026-07-16-zoom-editor-design.md`

---

## File Structure

```
Sources/ScreenMacCore/
  ClickLogger.swift      # 改:Keyframe + enabled/scale/hold(optional)
  ZoomRenderer.swift     # 改:target/buildSamples internal、逐段參數
  ZoomEditor.swift       # 新:ZoomSegment + ZoomEditorModel + ZoomEditorView + ZoomEditorWindowController
  PanelView.swift        # 改:PanelActions.openZoomEditor + 編輯 Zoom… chip
  MenuBarController.swift# 改:openZoomEditor closure 接線
  L10n.swift             # 改:新 key(雙語)
Tests/ScreenMacCoreTests/
  ZoomEditingTests.swift # 新:round-trip / target 逐段 / 配對 / save 映射
```

---

### Task 1: 分支 + spec 提交

**Files:** none(git 操作)

- [ ] **Step 1:**

```bash
cd /path/to/Purrcast
git checkout -b feat/zoom-editor
git add docs/superpowers/specs/2026-07-16-zoom-editor-design.md docs/superpowers/plans/2026-07-16-zoom-editor.md
git commit -m "docs: zoom editor spec + implementation plan

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 2: Keyframe 新欄位(TDD)

**Files:**
- Modify: `Sources/ScreenMacCore/ClickLogger.swift`(Keyframe struct)
- Test: `Tests/ScreenMacCoreTests/ZoomEditingTests.swift`(新)

- [ ] **Step 1: 失敗測試**

```swift
import Testing
import Foundation
@testable import ScreenMacCore

@Test func keyframeDecodesLegacySidecar() throws {
    // 舊格式:沒有 enabled/scale/hold 欄位
    let legacy = #"[{"time":4.5,"x":0.3,"y":0.4,"kind":"click"},{"time":9.1,"x":0.6,"y":0.5}]"#
    let kfs = try JSONDecoder().decode([ClickLogger.Keyframe].self, from: Data(legacy.utf8))
    #expect(kfs.count == 2)
    #expect(kfs[0].enabled == nil && kfs[0].scale == nil && kfs[0].hold == nil)
    #expect(kfs[0].isEnabled)          // nil → 視為啟用
}

@Test func keyframeRoundTripsEditedFields() throws {
    var kf = ClickLogger.Keyframe(time: 1.0, x: 0.5, y: 0.5, kind: "click")
    kf.enabled = false
    kf.scale = 2.0
    kf.hold = 3.0
    let back = try JSONDecoder().decode(ClickLogger.Keyframe.self,
                                        from: JSONEncoder().encode(kf))
    #expect(back.enabled == false && back.scale == 2.0 && back.hold == 3.0)
    #expect(!back.isEnabled)
}
```

- [ ] **Step 2:** `swift test --filter keyframe` → 編譯失敗(`enabled` 不存在)。

- [ ] **Step 3: 實作** — Keyframe struct 改為:

```swift
    struct Keyframe: Codable {
        let time: Double      // seconds from recording start
        let x: Double         // normalized 0...1 (screen space, top-left origin)
        let y: Double
        /// nil / "click" = transient auto-zoom; "zin"/"zout" = sustained manual
        /// zoom toggled by hotkey.
        var kind: String?
        // Post-edit overrides (Zoom editor). All optional so legacy sidecars
        // decode unchanged and old builds ignore edited files gracefully.
        var enabled: Bool?    // nil = true
        var scale: Double?    // nil = global Preferences.zoomScale at render
        var hold: Double?     // nil = global Preferences.zoomHold; clicks only

        var isEnabled: Bool { enabled ?? true }
    }
```

(`Keyframe(time:x:y:kind:)` 呼叫處不需改——新欄位有預設 nil?struct memberwise init 需要全部參數;為相容既有呼叫處,補一個便利 init:)

```swift
        init(time: Double, x: Double, y: Double, kind: String? = nil,
             enabled: Bool? = nil, scale: Double? = nil, hold: Double? = nil) {
            self.time = time; self.x = x; self.y = y; self.kind = kind
            self.enabled = enabled; self.scale = scale; self.hold = hold
        }
```

- [ ] **Step 4:** `swift test` → 全綠(16)。
- [ ] **Step 5:**

```bash
git add Sources/ScreenMacCore/ClickLogger.swift Tests/ScreenMacCoreTests/ZoomEditingTests.swift
git commit -m "feat: keyframe carries optional per-segment enabled/scale/hold

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 3: Renderer 逐段參數(TDD)

**Files:**
- Modify: `Sources/ScreenMacCore/ZoomRenderer.swift`
- Test: `Tests/ScreenMacCoreTests/ZoomEditingTests.swift`(追加)

- [ ] **Step 1: 失敗測試**(追加到 ZoomEditingTests.swift)

```swift
private let tuning = ZoomRenderer.Tuning(scale: 1.6, hold: 1.8, smoothing: 0.16)

private func click(_ t: Double, enabled: Bool? = nil, scale: Double? = nil,
                   hold: Double? = nil) -> ClickLogger.Keyframe {
    ClickLogger.Keyframe(time: t, x: 0.3, y: 0.4, kind: "click",
                         enabled: enabled, scale: scale, hold: hold)
}

@Test func targetSkipsDisabledClick() {
    let (s, _) = ZoomRenderer.target(at: 1.0, clicks: [click(0.5, enabled: false)],
                                     tuning: tuning)
    #expect(s == 1.0)   // 停用 → 不 zoom
}

@Test func targetUsesPerSegmentScaleAndHold() {
    let kfs = [click(0.5, scale: 2.2, hold: 0.6)]
    let (s1, _) = ZoomRenderer.target(at: 1.0, clicks: kfs, tuning: tuning)
    #expect(s1 == 2.2)                    // 自訂倍率
    let (s2, _) = ZoomRenderer.target(at: 1.3, clicks: kfs, tuning: tuning)
    #expect(s2 == 1.0)                    // 自訂 hold 0.6s 已過(全域 1.8 未到)
}

@Test func targetSkipsDisabledManualSegment() {
    let kfs = [
        ClickLogger.Keyframe(time: 1.0, x: 0.5, y: 0.5, kind: "zin", enabled: false),
        ClickLogger.Keyframe(time: 5.0, x: 0.5, y: 0.5, kind: "zout", enabled: false),
    ]
    let (s, _) = ZoomRenderer.target(at: 3.0, clicks: kfs, tuning: tuning)
    #expect(s == 1.0)
}

@Test func targetUsesManualSegmentScale() {
    let kfs = [ClickLogger.Keyframe(time: 1.0, x: 0.5, y: 0.5, kind: "zin", scale: 1.9)]
    let (s, _) = ZoomRenderer.target(at: 3.0, clicks: kfs, tuning: tuning)
    #expect(s == 1.9)
}
```

- [ ] **Step 2:** `swift test --filter target` → 編譯失敗(`target` 是 private)。

- [ ] **Step 3: 實作** — ZoomRenderer 修改:

`target` 與 `buildSamples` 的 `private static` 改 `static`(internal)。`target` 內容改為(邏輯:先濾掉停用段,倍率/停留取逐段值):

```swift
    static func target(at t: Double,
                       clicks: [ClickLogger.Keyframe],
                       tuning: Tuning) -> (CGFloat, CGPoint) {
        let active = clicks.filter { $0.isEnabled }

        // Manual hotkey zoom (sustained) wins: hold the zoom from a "zin" until
        // the matching "zout", regardless of the click hold window.
        var manual: ClickLogger.Keyframe?
        for k in active where (k.kind == "zin" || k.kind == "zout") && k.time <= t {
            manual = k
        }
        if let m = manual, m.kind == "zin" {
            return (CGFloat(m.scale ?? Double(tuning.scale)), CGPoint(x: m.x, y: m.y))
        }

        // Otherwise, transient auto-zoom: most recent click still inside its window.
        var activeClick: ClickLogger.Keyframe?
        for c in active where (c.kind == nil || c.kind == "click")
            && c.time <= t && t <= c.time + (c.hold ?? tuning.hold) {
            activeClick = c
        }
        if let c = activeClick {
            return (CGFloat(c.scale ?? Double(tuning.scale)), CGPoint(x: c.x, y: c.y))
        }
        return (1.0, CGPoint(x: 0.5, y: 0.5))
    }
```

- [ ] **Step 4:** `swift test` → 全綠(20)。
- [ ] **Step 5:**

```bash
git add Sources/ScreenMacCore/ZoomRenderer.swift Tests/ScreenMacCoreTests/ZoomEditingTests.swift
git commit -m "feat: renderer honors per-segment enabled/scale/hold overrides

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 4: L10n 新 key

**Files:**
- Modify: `Sources/ScreenMacCore/L10n.swift`

- [ ] **Step 1:** Key enum 加(在 `case aboutApp` 後):

```swift
        case editZoom, zoomEditorTitle, segmentClick, segmentManual
        case renderButton, noKeyframes, segmentToEnd
```

zh switch 加:

```swift
        case .editZoom: return "編輯 Zoom…"
        case .zoomEditorTitle: return "Zoom 編輯"
        case .segmentClick: return "點擊"
        case .segmentManual: return "手動"
        case .renderButton: return "Render"
        case .noKeyframes: return "這支錄影沒有 zoom 標記"
        case .segmentToEnd: return "結尾"
```

en switch 加:

```swift
        case .editZoom: return "Edit Zoom…"
        case .zoomEditorTitle: return "Zoom Editor"
        case .segmentClick: return "Click"
        case .segmentManual: return "Manual"
        case .renderButton: return "Render"
        case .noKeyframes: return "No zoom keyframes in this recording"
        case .segmentToEnd: return "end"
```

- [ ] **Step 2:** `swift test` → 全綠(exhaustive switch 保證雙語都補了,`allKeysHaveBothLanguages` 自動覆蓋)。
- [ ] **Step 3:**

```bash
git add Sources/ScreenMacCore/L10n.swift
git commit -m "feat: L10n keys for the zoom editor

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 5: ZoomEditorModel — 配對與儲存(TDD)

**Files:**
- Create: `Sources/ScreenMacCore/ZoomEditor.swift`(本 task 先寫 model 部分)
- Test: `Tests/ScreenMacCoreTests/ZoomEditingTests.swift`(追加)

- [ ] **Step 1: 失敗測試**

```swift
@Test func pairingBuildsSegments() {
    let kfs = [
        click(2.0),
        ClickLogger.Keyframe(time: 5.0, x: 0.5, y: 0.5, kind: "zin"),
        click(6.0),   // click during manual — still listed as its own segment
        ClickLogger.Keyframe(time: 9.0, x: 0.5, y: 0.5, kind: "zout"),
        click(12.0),
    ]
    let segs = ZoomEditorModel.pair(kfs, defaultScale: 1.6, defaultHold: 1.8)
    #expect(segs.count == 4)
    #expect(segs[0].kind == .click && segs[0].start == 2.0)
    #expect(segs[1].kind == .manual && segs[1].start == 5.0 && segs[1].end == 9.0
            && segs[1].zoutIndex == 3)
    #expect(segs[2].kind == .click && segs[2].start == 6.0)
    #expect(segs[3].start == 12.0)
}

@Test func pairingHandlesUnclosedZin() {
    let kfs = [ClickLogger.Keyframe(time: 3.0, x: 0.5, y: 0.5, kind: "zin")]
    let segs = ZoomEditorModel.pair(kfs, defaultScale: 1.6, defaultHold: 1.8)
    #expect(segs.count == 1 && segs[0].kind == .manual && segs[0].end == nil)
}

@Test func applyWritesSegmentEditsBack() {
    let kfs = [
        click(2.0),
        ClickLogger.Keyframe(time: 5.0, x: 0.5, y: 0.5, kind: "zin"),
        ClickLogger.Keyframe(time: 9.0, x: 0.5, y: 0.5, kind: "zout"),
    ]
    var segs = ZoomEditorModel.pair(kfs, defaultScale: 1.6, defaultHold: 1.8)
    segs[0].enabled = false
    segs[0].scale = 2.0
    segs[1].enabled = false          // manual 段
    let out = ZoomEditorModel.apply(segments: segs, to: kfs)
    #expect(out[0].enabled == false && out[0].scale == 2.0)
    #expect(out[1].enabled == false)   // zin
    #expect(out[2].enabled == false)   // zout 跟隨 zin
}
```

- [ ] **Step 2:** `swift test --filter pairing` → 編譯失敗。

- [ ] **Step 3: 實作** — 建立 `Sources/ScreenMacCore/ZoomEditor.swift`:

```swift
import SwiftUI
import AVFoundation
import AppKit
import Combine

/// One editable zoom segment — a transient click punch-in or a sustained
/// manual zin→zout pair. `id`/`zoutIndex` are indices into the sidecar array.
struct ZoomSegment: Identifiable {
    enum Kind { case click, manual }
    let id: Int
    let kind: Kind
    let start: Double
    let end: Double?          // manual only; nil = recording ended zoomed-in
    let focus: CGPoint        // normalized, top-left origin
    var enabled: Bool
    var scale: Double
    var hold: Double          // clicks only
    let zoutIndex: Int?
}

/// Loads a recording's zoom sidecar into editable segments, saves edits back
/// immediately (debounced), and drives the final render.
@MainActor
final class ZoomEditorModel: ObservableObject {
    enum RenderState: Equatable {
        case idle
        case rendering(Double)
        case failed(String)
    }

    let recording: URL
    @Published var segments: [ZoomSegment] = []
    @Published var thumbnails: [Int: NSImage] = [:]
    @Published var renderState: RenderState = .idle

    private var keyframes: [ClickLogger.Keyframe] = []
    private var saveCancellable: AnyCancellable?

    init(recording: URL) {
        self.recording = recording
    }

    var sidecarURL: URL {
        recording.deletingPathExtension().appendingPathExtension("zoom.json")
    }

    func load() {
        let prefs = Preferences.shared
        keyframes = (try? JSONDecoder().decode([ClickLogger.Keyframe].self,
                                               from: Data(contentsOf: sidecarURL))) ?? []
        segments = Self.pair(keyframes, defaultScale: prefs.zoomScale,
                             defaultHold: prefs.zoomHold)

        // Persist edits as they happen; debounce so slider drags don't write
        // the file on every tick.
        saveCancellable = $segments
            .dropFirst()
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] segs in self?.save(segs) }

        loadThumbnails()
    }

    /// Pure pairing: clicks become one segment each; zin opens a manual
    /// segment closed by the next zout (unclosed zin runs to the end).
    static func pair(_ keyframes: [ClickLogger.Keyframe],
                     defaultScale: Double, defaultHold: Double) -> [ZoomSegment] {
        var segments: [ZoomSegment] = []
        var pendingZin: (index: Int, kf: ClickLogger.Keyframe)?

        for (i, k) in keyframes.enumerated() {
            switch k.kind {
            case "zin":
                if pendingZin == nil { pendingZin = (i, k) }
            case "zout":
                if let zin = pendingZin {
                    segments.append(ZoomSegment(
                        id: zin.index, kind: .manual, start: zin.kf.time, end: k.time,
                        focus: CGPoint(x: zin.kf.x, y: zin.kf.y),
                        enabled: zin.kf.isEnabled,
                        scale: zin.kf.scale ?? defaultScale,
                        hold: defaultHold, zoutIndex: i))
                    pendingZin = nil
                }
            default:
                segments.append(ZoomSegment(
                    id: i, kind: .click, start: k.time, end: nil,
                    focus: CGPoint(x: k.x, y: k.y),
                    enabled: k.isEnabled,
                    scale: k.scale ?? defaultScale,
                    hold: k.hold ?? defaultHold, zoutIndex: nil))
            }
        }
        if let zin = pendingZin {
            segments.append(ZoomSegment(
                id: zin.index, kind: .manual, start: zin.kf.time, end: nil,
                focus: CGPoint(x: zin.kf.x, y: zin.kf.y),
                enabled: zin.kf.isEnabled,
                scale: zin.kf.scale ?? defaultScale,
                hold: defaultHold, zoutIndex: nil))
        }
        return segments.sorted { $0.start < $1.start }
    }

    /// Pure inverse of `pair`: write segment edits onto the keyframe array
    /// (zout mirrors its zin's enabled state).
    static func apply(segments: [ZoomSegment],
                      to keyframes: [ClickLogger.Keyframe]) -> [ClickLogger.Keyframe] {
        var out = keyframes
        for seg in segments {
            guard out.indices.contains(seg.id) else { continue }
            out[seg.id].enabled = seg.enabled
            out[seg.id].scale = seg.scale
            if seg.kind == .click { out[seg.id].hold = seg.hold }
            if let zi = seg.zoutIndex, out.indices.contains(zi) {
                out[zi].enabled = seg.enabled
            }
        }
        return out
    }

    private func save(_ segs: [ZoomSegment]) {
        keyframes = Self.apply(segments: segs, to: keyframes)
        if let data = try? JSONEncoder().encode(keyframes) {
            try? data.write(to: sidecarURL)
        }
    }

    private func loadThumbnails() {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: recording))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 320, height: 180)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        let targets = segments.map { (id: $0.id, time: $0.start) }
        Task {
            for t in targets {
                let time = CMTime(seconds: max(0.05, t.time), preferredTimescale: 600)
                if let cg = try? await gen.image(at: time).image {
                    self.thumbnails[t.id] = NSImage(cgImage: cg, size: .zero)
                }
            }
        }
    }

    func render() {
        if case .rendering = renderState { return }
        renderState = .rendering(0)
        Task {
            do {
                let out = try await ZoomRenderer.render(recording: recording) { fraction in
                    Task { @MainActor in
                        if case .rendering = self.renderState {
                            self.renderState = .rendering(fraction)
                        }
                    }
                }
                self.renderState = .idle
                NSWorkspace.shared.activateFileViewerSelecting([out])
            } catch {
                self.renderState = .failed(error.localizedDescription)
            }
        }
    }
}
```

- [ ] **Step 4:** `swift test` → 全綠(23)。
- [ ] **Step 5:**

```bash
git add Sources/ScreenMacCore/ZoomEditor.swift Tests/ScreenMacCoreTests/ZoomEditingTests.swift
git commit -m "feat: zoom editor model — segment pairing, debounced sidecar save, render driver

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 6: ZoomEditorView + WindowController

**Files:**
- Modify: `Sources/ScreenMacCore/ZoomEditor.swift`(追加 View 與 WindowController)

- [ ] **Step 1: 追加到 ZoomEditor.swift**

```swift
/// Singleton window host — same pattern as SettingsWindowController.
@MainActor
final class ZoomEditorWindowController {
    static let shared = ZoomEditorWindowController()
    private var window: NSWindow?
    private var model: ZoomEditorModel?

    func show(recording: URL) {
        let model = ZoomEditorModel(recording: recording)
        self.model = model
        model.load()
        let host = NSHostingController(rootView: ZoomEditorView(model: model))
        if window == nil {
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        } else {
            window?.contentViewController = host
        }
        window?.title = "\(L10n.t(.zoomEditorTitle)) — \(recording.lastPathComponent)"
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct ZoomEditorView: View {
    @ObservedObject var model: ZoomEditorModel

    var body: some View {
        VStack(spacing: 0) {
            if model.segments.isEmpty {
                Spacer()
                Text(L10n.t(.noKeyframes))
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach($model.segments) { $seg in
                            SegmentRow(segment: $seg,
                                       thumbnail: model.thumbnails[seg.id])
                        }
                    }
                    .padding(14)
                }
            }
            Divider()
            bottomBar
        }
        .frame(width: 560, height: 420)
    }

    @ViewBuilder private var bottomBar: some View {
        HStack(spacing: 10) {
            switch model.renderState {
            case .idle:
                Spacer()
            case .rendering(let fraction):
                ProgressView(value: fraction).controlSize(.small)
                Text("\(Int(fraction * 100))%")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            case .failed(let message):
                Text("\(L10n.t(.zoomFailed)): \(message)")
                    .font(.caption).foregroundStyle(.red).lineLimit(1)
                Spacer()
            }
            Button(L10n.t(.renderButton)) { model.render() }
                .keyboardShortcut(.defaultAction)
                .disabled({ if case .rendering = model.renderState { return true }
                            return model.segments.isEmpty }())
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
    }
}

/// One segment row: thumbnail + zoom-region box, enable toggle, type/time,
/// scale + hold sliders.
private struct SegmentRow: View {
    @Binding var segment: ZoomSegment
    let thumbnail: NSImage?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            thumbnailView
            Toggle("", isOn: $segment.enabled)
                .toggleStyle(.checkbox).labelsHidden()
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(L10n.t(segment.kind == .click ? .segmentClick : .segmentManual))
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(segment.kind == .click
                                    ? AnyShapeStyle(.quaternary)
                                    : AnyShapeStyle(.tint.opacity(0.3)),
                                    in: RoundedRectangle(cornerRadius: 4))
                    Text(timeLabel)
                        .font(.system(size: 12)).monospacedDigit()
                }
                slider("×", $segment.scale, 1.0...2.5,
                       display: String(format: "%.1f×", segment.scale))
                if segment.kind == .click {
                    slider("s", $segment.hold, 0.5...4.0,
                           display: String(format: "%.1fs", segment.hold))
                }
            }
            .opacity(segment.enabled ? 1 : 0.4)
        }
        .padding(10)
        .background(.quinary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var timeLabel: String {
        if segment.kind == .manual {
            let end = segment.end.map(Self.mmss) ?? L10n.t(.segmentToEnd)
            return "\(Self.mmss(segment.start))–\(end)"
        }
        return Self.mmss(segment.start)
    }

    private func slider(_ tag: String, _ value: Binding<Double>,
                        _ range: ClosedRange<Double>, display: String) -> some View {
        HStack(spacing: 8) {
            Slider(value: value, in: range)
                .controlSize(.small)
                .disabled(!segment.enabled)
            Text(display)
                .font(.system(size: 11)).monospacedDigit()
                .frame(width: 38, alignment: .trailing)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var thumbnailView: some View {
        ZStack {
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(.quaternary)
            }
            // Zoom-region box: the visible area after punching in — centred on
            // the focus point, 1/scale of the frame, clamped inside bounds.
            GeometryReader { geo in
                let w = geo.size.width / segment.scale
                let h = geo.size.height / segment.scale
                let cx = min(max(segment.focus.x * geo.size.width, w / 2), geo.size.width - w / 2)
                let cy = min(max(segment.focus.y * geo.size.height, h / 2), geo.size.height - h / 2)
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(.orange, lineWidth: 1.5)
                    .frame(width: w, height: h)
                    .position(x: cx, y: cy)
                    .opacity(segment.enabled ? 1 : 0.3)
            }
        }
        .frame(width: 96, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    static func mmss(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
```

- [ ] **Step 2:** `swift build && swift test` → 綠。
- [ ] **Step 3:**

```bash
git add Sources/ScreenMacCore/ZoomEditor.swift
git commit -m "feat: zoom editor window — segment list with thumbnails and zoom-region overlay

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 7: 面板接線

**Files:**
- Modify: `Sources/ScreenMacCore/PanelView.swift`(PanelActions + zoomRow chip)
- Modify: `Sources/ScreenMacCore/MenuBarController.swift`(closure 接線)

- [ ] **Step 1:** `PanelActions` 加一個 closure(在 `openSettings` 前):

```swift
    var openZoomEditor: (URL) -> Void
```

- [ ] **Step 2:** `PanelView.zoomRow` 的 `.idle` case 改為三顆 chip:

```swift
        case .idle:
            HStack(spacing: 6) {
                chip(L10n.t(.applyZoom), prominent: true) { model.applyZoom() }
                chip(L10n.t(.editZoom), prominent: false) {
                    if let recent = model.recent { actions.openZoomEditor(recent.url) }
                }
                chip(L10n.t(.revealInFinder), prominent: false) { model.revealInFinder() }
            }
```

- [ ] **Step 3:** `MenuBarController.init` 的 `PanelActions(...)` 加(在 `openSettings:` 前,參數順序照 struct 宣告):

```swift
            openZoomEditor: { [weak self] url in
                self?.panel.close()
                ZoomEditorWindowController.shared.show(recording: url)
            },
```

- [ ] **Step 4:** `swift build && swift test` → 綠。
- [ ] **Step 5:**

```bash
git add Sources/ScreenMacCore/PanelView.swift Sources/ScreenMacCore/MenuBarController.swift
git commit -m "feat: Edit Zoom entry in the panel opens the zoom editor

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 8: 端對端 + 視覺驗證

**Files:** none(驗證)

- [ ] **Step 1: 建 bundle、開編輯器驗證**(用有 keyframe 的既有錄影)

```bash
./Scripts/bundle.sh
pkill -f "build/ScreenMac.app"; sleep 1
open build/ScreenMac.app
```

用 coordinator 既有的視覺驗證流程(accessibility 開面板 → 點「編輯 Zoom…」不可行時,直接以 osascript/debug 方式開啟編輯器;自錄螢幕 + frames.swift 抽格)確認:清單列出段落、縮圖 + 橘框、勾選/滑桿操作正常、視窗 560×420。

- [ ] **Step 2: 端對端 render 驗證**

對 `~/Movies/ScreenMac/Recording-2026-07-16_15-04-24.mov`(已知含 1 個點擊 keyframe):

```bash
# 手動把該 keyframe 停用(模擬編輯器操作後的 sidecar)
python3 - <<'EOF'
import json, pathlib
p = pathlib.Path.home()/"Movies/ScreenMac/Recording-2026-07-16_15-04-24.zoom.json"
kfs = json.loads(p.read_text())
orig = json.dumps(kfs)
kfs[0]["enabled"] = False
p.write_text(json.dumps(kfs))
pathlib.Path("/tmp/orig-sidecar.json").write_text(orig)
EOF
build/ScreenMac.app/Contents/MacOS/ScreenMac --zoom ~/Movies/ScreenMac/Recording-2026-07-16_15-04-24.mov
# 預期:仍輸出 OK(檔案有 keyframe,只是全部停用 → render 出「無 zoom」的影片)
# 還原
python3 -c "import pathlib; pathlib.Path.home().joinpath('Movies/ScreenMac/Recording-2026-07-16_15-04-24.zoom.json').write_text(pathlib.Path('/tmp/orig-sidecar.json').read_text())"
```

註:全部停用時 `loadKeyframes` 仍非空 → 不會丟 noKeyframes;render 產出等同原片的輸出。這是可接受的邊界(編輯器 UI 在全停用時 Render 仍可按)。

- [ ] **Step 3:** `swift test` 全綠後最終 commit(若驗證期間有修正)。

---

## Self-Review 紀錄

- **Spec coverage:** 資料模型(Task 2)、renderer(Task 3)、L10n(Task 4)、編輯器 model/UI(Task 5/6)、面板入口(Task 7)、測試+e2e(各 task + Task 8)——spec 各節皆有對應。範圍外項目未實作 ✓。
- **Type consistency:** `ZoomSegment` 欄位(Task 5)↔ SegmentRow/apply/pair 引用;`ZoomEditorModel.pair/apply` 簽名 ↔ 測試;`PanelActions.openZoomEditor`(Task 7)參數順序已註明照 struct 宣告;`L10n` 新 key ↔ View 引用;`Keyframe.isEnabled`(Task 2)↔ renderer(Task 3)。
- **已知取捨:** 編輯器儲存會把目前全域預設「pin」進 sidecar(確定性優先);縮圖逐張序列載入(數量小);全部停用時 render 輸出無 zoom 影片(可接受邊界,已註記)。
