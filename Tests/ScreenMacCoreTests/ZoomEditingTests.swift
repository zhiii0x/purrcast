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

@Test func targetHoldsZoomWhenOnlyZoutDisabled() {
    // Hand-edited sidecar edge: disabling only the zout half of a pair makes
    // the zin behave like an unterminated manual zoom — held to the end.
    let kfs = [
        ClickLogger.Keyframe(time: 1.0, x: 0.5, y: 0.5, kind: "zin"),
        ClickLogger.Keyframe(time: 5.0, x: 0.5, y: 0.5, kind: "zout", enabled: false),
    ]
    let (s, _) = ZoomRenderer.target(at: 30.0, clicks: kfs, tuning: tuning)
    #expect(s == CGFloat(tuning.scale))
}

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

@Test func pairingDropsMalformedManualPairs() {
    // Double zin: second is ignored; orphan zout with no pending zin: dropped.
    let kfs = [
        ClickLogger.Keyframe(time: 1.0, x: 0.5, y: 0.5, kind: "zin"),
        ClickLogger.Keyframe(time: 2.0, x: 0.5, y: 0.5, kind: "zin"),
        ClickLogger.Keyframe(time: 4.0, x: 0.5, y: 0.5, kind: "zout"),
        ClickLogger.Keyframe(time: 6.0, x: 0.5, y: 0.5, kind: "zout"),
    ]
    let segs = ZoomEditorModel.pair(kfs, defaultScale: 1.6, defaultHold: 1.8)
    #expect(segs.count == 1)
    #expect(segs[0].kind == .manual && segs[0].start == 1.0 && segs[0].end == 4.0)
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

@Test @MainActor func flushPendingSaveWritesSidecarImmediately() throws {
    // Saves are debounced 300ms; render() must be able to force the pending
    // edit onto disk synchronously so the renderer never reads a stale sidecar.
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ZoomEditorFlushTest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let recording = dir.appendingPathComponent("rec.mov")
    let sidecar = dir.appendingPathComponent("rec.zoom.json")
    try JSONEncoder().encode([click(2.0)]).write(to: sidecar)

    let model = ZoomEditorModel(recording: recording)
    model.load()
    try #require(model.segments.count == 1)
    model.segments[0].enabled = false
    model.flushPendingSave()   // no sleep — must hit disk synchronously

    let saved = try JSONDecoder().decode([ClickLogger.Keyframe].self,
                                         from: Data(contentsOf: sidecar))
    #expect(saved[0].enabled == false)
}

@Test @MainActor func flushWithoutEditsDoesNotTouchSidecar() throws {
    // Opening the editor and closing it without editing must not rewrite the
    // sidecar — a rewrite would pin the current Preferences defaults into
    // every keyframe, freezing a recording that should follow global prefs.
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ze-noedit-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let mov = dir.appendingPathComponent("r.mov")
    let sidecar = dir.appendingPathComponent("r.zoom.json")
    let original = #"[{"time":1.0,"x":0.5,"y":0.5,"kind":"click"}]"#
    try Data(original.utf8).write(to: sidecar)

    let model = ZoomEditorModel(recording: mov)
    model.load()
    model.flushPendingSave()   // no edits — must not rewrite/pin defaults
    let after = try String(contentsOf: sidecar, encoding: .utf8)
    #expect(after == original)
}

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

@Test func exportOutputURLNaming() {
    let rec = URL(fileURLWithPath: "/tmp/dir/Recording-X.mov")
    #expect(ZoomRenderer.outputURL(for: rec, format: .mov).lastPathComponent == "Recording-X-zoomed.mov")
    #expect(ZoomRenderer.outputURL(for: rec, format: .mp4).lastPathComponent == "Recording-X-zoomed.mp4")
    #expect(ZoomRenderer.outputURL(for: rec, format: .gif).lastPathComponent == "Recording-X-zoomed.gif")
    #expect(ZoomRenderer.outputURL(for: rec, format: .gif).deletingLastPathComponent().path == "/tmp/dir")
}
