import Testing
import CoreGraphics
@testable import PurrcastCore

// The developer's real three-display arrangement — primary DELL at the origin,
// a second DELL to its LEFT (negative x), the built-in above-left (negative
// x AND y). Exercises every sign combination the flip math can meet.
private let primary = RegionMath.Screen(id: 2, frame: CGRect(x: 0, y: 0, width: 1680, height: 945), scale: 2)
private let leftDell = RegionMath.Screen(id: 3, frame: CGRect(x: -1680, y: 0, width: 1680, height: 945), scale: 2)
private let builtin = RegionMath.Screen(id: 1, frame: CGRect(x: -903, y: -832, width: 1280, height: 832), scale: 2)
private let screens = [primary, leftDell, builtin]

// CG frames (top-left origin): y_cg(top) = primaryHeight - appKitFrame.maxY.
private let displays = [
    RegionMath.Display(id: 2, frame: CGRect(x: 0, y: 0, width: 1680, height: 945)),
    RegionMath.Display(id: 3, frame: CGRect(x: -1680, y: 0, width: 1680, height: 945)),
    RegionMath.Display(id: 1, frame: CGRect(x: -903, y: 945, width: 1280, height: 832)),
]
private let primaryH: CGFloat = 945

@Test func regionOnPrimaryDisplay() {
    let r = RegionMath.resolve(rect: CGRect(x: 100, y: 100, width: 200, height: 150),
                               screens: screens, displays: displays, primaryHeight: primaryH)
    #expect(r?.displayID == 2)
    #expect(r?.sourceRect == CGRect(x: 100, y: 695, width: 200, height: 150))
    #expect(r?.scale == 2)
    #expect(r?.clipped == CGRect(x: 100, y: 100, width: 200, height: 150))
}

@Test func regionOnLeftDisplayGetsItsOwnLocalCoords() {
    let r = RegionMath.resolve(rect: CGRect(x: -1000, y: 200, width: 300, height: 100),
                               screens: screens, displays: displays, primaryHeight: primaryH)
    #expect(r?.displayID == 3)
    // x: -1000 - (-1680) = 680; y: (945 - 300) - 0 = 645.
    #expect(r?.sourceRect == CGRect(x: 680, y: 645, width: 300, height: 100))
}

@Test func regionOnBuiltinAboveHandlesNegativeOrigins() {
    let r = RegionMath.resolve(rect: CGRect(x: -900, y: -800, width: 100, height: 50),
                               screens: screens, displays: displays, primaryHeight: primaryH)
    #expect(r?.displayID == 1)
    // cg y = 945 - (-750) = 1695; local y = 1695 - 945 = 750; local x = -900 + 903 = 3.
    #expect(r?.sourceRect == CGRect(x: 3, y: 750, width: 100, height: 50))
}

@Test func straddlingSelectionClipsToTheLargerSide() {
    // 100pt on the left DELL, 200pt on primary -> primary wins, clipped at x=0.
    let r = RegionMath.resolve(rect: CGRect(x: -100, y: 100, width: 300, height: 100),
                               screens: screens, displays: displays, primaryHeight: primaryH)
    #expect(r?.displayID == 2)
    #expect(r?.clipped == CGRect(x: 0, y: 100, width: 200, height: 100))
    #expect(r?.sourceRect == CGRect(x: 0, y: 745, width: 200, height: 100))
}

@Test func rectOutsideEveryScreenResolvesNil() {
    let r = RegionMath.resolve(rect: CGRect(x: 5000, y: 5000, width: 100, height: 100),
                               screens: screens, displays: displays, primaryHeight: primaryH)
    #expect(r == nil)
}

@Test func captureSpaceNormalizesIntoTheRecordedArea() {
    let space = CaptureSpace(area: CGRect(x: -1000, y: 200, width: 300, height: 100))
    let mid = space.normalize(CGPoint(x: -850, y: 250))
    #expect(mid?.x == 0.5)
    #expect(mid?.y == 0.5)
    // Bottom-left corner of the area -> top-left-origin (0, 1).
    let corner = space.normalize(CGPoint(x: -1000, y: 200))
    #expect(corner?.x == 0)
    #expect(corner?.y == 1)
    // Outside the captured area -> no keyframe.
    #expect(space.normalize(CGPoint(x: 0, y: 0)) == nil)
}

@Test func appKitRectFlipIsCorrectAndInvolutive() {
    // Built-in display: CG (-903, 945, 1280, 832) <-> AppKit (-903, -832, 1280, 832).
    let cg = CGRect(x: -903, y: 945, width: 1280, height: 832)
    let appKit = RegionMath.appKitRect(fromCG: cg, primaryHeight: primaryH)
    #expect(appKit == CGRect(x: -903, y: -832, width: 1280, height: 832))
    #expect(RegionMath.appKitRect(fromCG: appKit, primaryHeight: primaryH) == cg)
}

@Test func captureSpaceClampsForManualZoom() {
    let space = CaptureSpace(area: CGRect(x: 0, y: 0, width: 100, height: 100))
    let clamped = space.normalizeClamped(CGPoint(x: 500, y: -50))
    #expect(clamped.x == 1.0)
    #expect(clamped.y == 1.0)
}

@Test func feedbackBadgePinsToAreaTopRight() {
    let origin = ZoomFeedbackOverlay.badgeOrigin(area: CGRect(x: 100, y: 50, width: 400, height: 300),
                                                 size: CGSize(width: 48, height: 22))
    #expect(origin == CGPoint(x: 100 + 400 - 48 - 12, y: 50 + 300 - 22 - 12))
}
