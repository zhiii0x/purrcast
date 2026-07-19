import Testing
import Foundation
import Carbon.HIToolbox
@testable import PurrcastCore

@Test func preferencesDefaults() {
    let name = "test-\(UUID().uuidString)"
    defer { UserDefaults().removePersistentDomain(forName: name) }
    let p = Preferences(defaults: UserDefaults(suiteName: name)!)
    #expect(p.fps == 60)
    #expect(p.captureSystemAudio)
    #expect(p.captureMicrophone)
    #expect(p.zoomScale == 1.6)
    #expect(p.zoomHold == 1.8)
    #expect(p.zoomSmoothing == 0.16)
    #expect(p.recordHotKey == .defaultRecord)
    #expect(p.manualZoomHotKey == .defaultManualZoom)
    #expect(p.language == .system)
    #expect(p.showPanelAfterStop)
    #expect(p.resolvedSaveDirectory.path.hasSuffix("Movies/Purrcast"))
    #expect(p.countdownBeforeRecording)
    #expect(p.autoCheckUpdates)
    #expect(!p.hasSeenOnboarding)
}

@Test func preferencesRoundTrip() {
    let name = "test-\(UUID().uuidString)"
    defer { UserDefaults().removePersistentDomain(forName: name) }
    let p1 = Preferences(defaults: UserDefaults(suiteName: name)!)
    p1.fps = 30
    p1.captureMicrophone = false
    p1.zoomScale = 2.0
    p1.language = .zh
    p1.saveDirectoryPath = "/tmp/caps"
    p1.showPanelAfterStop = false
    p1.recordHotKey = HotKeyCombo(keyCode: UInt32(kVK_ANSI_S),
                                  carbonModifiers: UInt32(cmdKey | shiftKey))
    p1.countdownBeforeRecording = false
    p1.autoCheckUpdates = false
    p1.hasSeenOnboarding = true
    let p2 = Preferences(defaults: UserDefaults(suiteName: name)!)
    #expect(p2.fps == 30)
    #expect(!p2.captureMicrophone)
    #expect(p2.zoomScale == 2.0)
    #expect(p2.language == .zh)
    #expect(p2.saveDirectoryPath == "/tmp/caps")
    #expect(p2.resolvedSaveDirectory.path == "/tmp/caps")
    #expect(!p2.showPanelAfterStop)
    #expect(p2.recordHotKey.keyCode == UInt32(kVK_ANSI_S))
    #expect(!p2.countdownBeforeRecording)
    #expect(!p2.autoCheckUpdates)
    #expect(p2.hasSeenOnboarding)
}

@Test func resetZoomDefaults() {
    let name = "test-\(UUID().uuidString)"
    defer { UserDefaults().removePersistentDomain(forName: name) }
    let p = Preferences(defaults: UserDefaults(suiteName: name)!)
    p.zoomScale = 2.5; p.zoomHold = 3.0; p.zoomSmoothing = 0.3
    p.resetZoomDefaults()
    #expect(p.zoomScale == 1.6 && p.zoomHold == 1.8 && p.zoomSmoothing == 0.16)
}

@Test func zoomTuningClamps() {
    let t = ZoomRenderer.Tuning.clamped(scale: -2, hold: -1, smoothing: 5)
    #expect(t.scale == 1.0 && t.hold == 0 && t.smoothing == 1.0)
    let pass = ZoomRenderer.Tuning.clamped(scale: 1.6, hold: 1.8, smoothing: 0.16)
    #expect(pass.scale == 1.6 && pass.hold == 1.8 && pass.smoothing == 0.16)
}

@Test func hotKeyComboDisplay() {
    #expect(HotKeyCombo.defaultRecord.display == "⌥⌘R")
    #expect(HotKeyCombo.defaultManualZoom.display == "⌃⌥Z")
    let all = HotKeyCombo(keyCode: UInt32(kVK_ANSI_A),
                          carbonModifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))
    #expect(all.display == "⌃⌥⇧⌘A")
    #expect(HotKeyCombo(keyCode: UInt32(kVK_Escape), carbonModifiers: UInt32(cmdKey)).display == "⌘⎋")
    #expect(HotKeyCombo(keyCode: UInt32(kVK_F5), carbonModifiers: UInt32(optionKey)).display == "⌥F5")
    #expect(HotKeyCombo(keyCode: UInt32(kVK_LeftArrow), carbonModifiers: UInt32(controlKey)).display == "⌃←")
    #expect(HotKeyCombo(keyCode: UInt32(kVK_Delete), carbonModifiers: UInt32(cmdKey)).display == "⌘⌫")
    #expect(HotKeyCombo(keyCode: UInt32(kVK_PageDown), carbonModifiers: UInt32(cmdKey)).display == "⌘⇟")
}

@Test func hotKeyComboCodable() throws {
    let c = HotKeyCombo(keyCode: 42, carbonModifiers: UInt32(cmdKey))
    let back = try JSONDecoder().decode(HotKeyCombo.self, from: JSONEncoder().encode(c))
    #expect(back == c)
}

@Test func legacyDefaultsCopyPreservesTypesAndRespectsExisting() {
    let legacyName = "test-legacy-\(UUID().uuidString)"
    let targetName = "test-target-\(UUID().uuidString)"
    defer {
        UserDefaults().removePersistentDomain(forName: legacyName)
        UserDefaults().removePersistentDomain(forName: targetName)
    }
    let legacy = UserDefaults(suiteName: legacyName)!
    let target = UserDefaults(suiteName: targetName)!
    legacy.set(30, forKey: "fps")
    legacy.set("zh", forKey: "language")
    legacy.set(Data([1, 2, 3]), forKey: "recordHotKey")
    target.set(60, forKey: "fps")   // existing value must win

    Preferences.copyLegacyDefaults(from: legacy, to: target)

    #expect(target.integer(forKey: "fps") == 60)               // not overwritten
    #expect(target.string(forKey: "language") == "zh")         // copied
    #expect(target.data(forKey: "recordHotKey") == Data([1, 2, 3]))  // Data preserved
    #expect(target.object(forKey: "zoomScale") == nil)         // absent stays absent
}
