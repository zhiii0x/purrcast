import Testing
@testable import ScreenMacCore

@Test func allKeysHaveBothLanguages() {
    for key in L10n.Key.allCases {
        #expect(!L10n.string(key, .zh).isEmpty, "missing zh for \(key)")
        #expect(!L10n.string(key, .en).isEmpty, "missing en for \(key)")
    }
}

@Test func formattedKey() {
    #expect(L10n.string(.hotkeyHint, .zh).contains("%@"))
    #expect(L10n.string(.zoomRendering, .en).contains("%ld"))
}

@Test func formattedSubstitution() {
    #expect(L10n.formatted(.hotkeyHint, .zh, "⌥⌘R") == "⌥⌘R 隨時開錄 / 停止全螢幕錄影")
    #expect(L10n.formatted(.zoomRendering, .en, 47) == "Rendering Auto-Zoom… 47%")
}
