import Testing
import CoreGraphics
@testable import PurrcastCore

@Test func coreModuleLinks() {
    #expect(AppDelegate.parseRect("1,2,3,4") == CGRect(x: 1, y: 2, width: 3, height: 4))
    #expect(AppDelegate.parseRect("bogus") == nil)
}
