import Testing
import Foundation
import AVFoundation
import ImageIO
@testable import PurrcastCore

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

@Test func gifDurationLimitErrorExists() {
    #expect(ZoomRenderer.RenderError.gifTooLong.errorDescription?.contains("60") == true)
}

/// Generates a tiny synthetic recording (1s, 320x180, solid frames) with one
/// click keyframe, then renders GIF and MP4 through the real pipeline.
@Test @MainActor func exportPipelineProducesGIFAndMP4() async throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ze-export-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let mov = dir.appendingPathComponent("r.mov")

    // Synthetic 1s @ 10fps H.264 clip.
    let writer = try AVAssetWriter(outputURL: mov, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: 320, AVVideoHeightKey: 180,
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
        sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String:
                                      kCVPixelFormatType_32BGRA])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    for i in 0..<10 {
        while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &pb)
        if let pb {
            CVPixelBufferLockBaseAddress(pb, [])
            memset(CVPixelBufferGetBaseAddress(pb), i % 2 == 0 ? 200 : 60,
                   CVPixelBufferGetDataSize(pb))
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 10))
        }
    }
    input.markAsFinished()
    await writer.finishWriting()
    #expect(writer.status == .completed)

    // One click keyframe so the render has material.
    let sidecar = dir.appendingPathComponent("r.zoom.json")
    try Data(#"[{"time":0.3,"x":0.5,"y":0.5,"kind":"click","hold":0.5}]"#.utf8).write(to: sidecar)
    let tuning = ZoomRenderer.Tuning(scale: 1.6, hold: 1.8, smoothing: 0.16)

    // GIF: signature + multi-frame + width cap. Apple's ImageIO stamps the
    // GIF87a version header even for animated GIFs (loop/delay extensions are
    // still written), so accept either signature.
    let gif = try await ZoomRenderer.render(recording: mov, tuning: tuning, format: .gif)
    let gifData = try Data(contentsOf: gif)
    let gifSig = String(data: gifData.prefix(6), encoding: .ascii)
    #expect(gifData.count > 6 && (gifSig == "GIF89a" || gifSig == "GIF87a"))
    let src = CGImageSourceCreateWithURL(gif as CFURL, nil)
    #expect(src != nil && CGImageSourceGetCount(src!) >= 10)
    if let src, let first = CGImageSourceCreateImageAtIndex(src, 0, nil) {
        #expect(first.width <= 800)
    }

    // MP4: readable with a video track.
    let mp4 = try await ZoomRenderer.render(recording: mov, tuning: tuning, format: .mp4)
    let tracks = try await AVURLAsset(url: mp4).loadTracks(withMediaType: .video)
    #expect(!tracks.isEmpty)
}

@Test func removingClickSegmentDeletesItsKeyframe() {
    let kfs = [click(1.0), click(2.0), click(3.0)]
    let segs = ZoomEditorModel.pair(kfs, defaultScale: 1.6, defaultHold: 1.8)
    let out = ZoomEditorModel.removing(segment: segs[1], from: kfs)
    #expect(out.map(\.time) == [1.0, 3.0])
    // 重新配對後索引重建,剩餘段落時間不變
    let repaired = ZoomEditorModel.pair(out, defaultScale: 1.6, defaultHold: 1.8)
    #expect(repaired.map(\.start) == [1.0, 3.0])
    #expect(repaired.map(\.id) == [0, 1])
}

@Test func removingManualSegmentDeletesZinAndZout() {
    let kfs = [
        click(0.5),
        ClickLogger.Keyframe(time: 1.0, x: 0.5, y: 0.5, kind: "zin"),
        ClickLogger.Keyframe(time: 5.0, x: 0.5, y: 0.5, kind: "zout"),
        click(7.0),
    ]
    let segs = ZoomEditorModel.pair(kfs, defaultScale: 1.6, defaultHold: 1.8)
    let manual = segs.first { $0.kind == .manual }!
    let out = ZoomEditorModel.removing(segment: manual, from: kfs)
    #expect(out.map(\.time) == [0.5, 7.0])
    #expect(out.allSatisfy { $0.kind == "click" })
}

@Test func removingUnclosedManualSegmentDeletesOnlyItsZin() {
    let kfs = [click(0.5),
               ClickLogger.Keyframe(time: 2.0, x: 0.5, y: 0.5, kind: "zin")]
    let segs = ZoomEditorModel.pair(kfs, defaultScale: 1.6, defaultHold: 1.8)
    let manual = segs.first { $0.kind == .manual }!
    let out = ZoomEditorModel.removing(segment: manual, from: kfs)
    #expect(out.map(\.time) == [0.5])
}

@MainActor
@Test func deleteSelectedSegmentPersistsToSidecar() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let model = ZoomEditorModel(recording: dir.appendingPathComponent("r.mov"))
    try JSONEncoder().encode([click(1.0), click(2.0), click(3.0)])
        .write(to: model.sidecarURL)
    model.load()
    #expect(model.segments.count == 3)

    model.selectedSegmentID = model.segments[1].id
    model.deleteSelectedSegment()
    #expect(model.segments.map(\.start) == [1.0, 3.0])
    #expect(model.selectedSegmentID == nil)

    model.flushPendingSave()
    let saved = try JSONDecoder().decode([ClickLogger.Keyframe].self,
                                         from: Data(contentsOf: model.sidecarURL))
    #expect(saved.map(\.time) == [1.0, 3.0])
}
