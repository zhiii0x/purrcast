import Testing
import Foundation
@testable import ScreenMacCore

@Test @MainActor func mmssFormatsAndGuardsNaN() {
    #expect(PanelView.mmss(84.4) == "1:24")
    #expect(PanelView.mmss(0) == "0:00")
    #expect(PanelView.mmss(Double.nan) == "0:00")
}
