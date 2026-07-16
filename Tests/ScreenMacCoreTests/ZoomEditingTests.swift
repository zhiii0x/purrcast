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
