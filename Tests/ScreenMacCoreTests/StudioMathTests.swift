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
    let edge = StudioTimelineMath.blockFraction(start: 99.99, end: nil, hold: 5,
                                                kind: .click, duration: 100)
    #expect(edge.x + edge.w <= 1.0, "floor must not push past track end")
    let atEnd = StudioTimelineMath.blockFraction(start: 100, end: nil, hold: 5,
                                                 kind: .click, duration: 100)
    #expect(atEnd.x + atEnd.w <= 1.0)
}

@Test func rulerStepTargetsFewMarks() {
    #expect(StudioTimelineMath.rulerStep(duration: 8) == 1)
    #expect(StudioTimelineMath.rulerStep(duration: 64) == 10)
    #expect(StudioTimelineMath.rulerStep(duration: 600) == 120)
}

@Test func mergedIntervalsCoalescesOverlaps() {
    let merged = StudioTimelineMath.mergedIntervals([
        (start: 1.0, end: 3.0), (start: 2.0, end: 4.5), (start: 6.0, end: 7.0),
    ])
    #expect(merged.count == 2)
    #expect(merged[0].start == 1.0 && merged[0].end == 4.5)
    #expect(merged[1].start == 6.0 && merged[1].end == 7.0)
}

@Test func mergedIntervalsHandlesUnsortedAdjacentAndDegenerate() {
    let merged = StudioTimelineMath.mergedIntervals([
        (start: 5.0, end: 5.0),          // degenerate — dropped
        (start: 4.0, end: 6.0),
        (start: 1.0, end: 4.0),          // adjacent to previous → merges
    ])
    #expect(merged.count == 1)
    #expect(merged[0].start == 1.0 && merged[0].end == 6.0)
    #expect(StudioTimelineMath.mergedIntervals([]).isEmpty)
}
