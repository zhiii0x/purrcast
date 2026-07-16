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
