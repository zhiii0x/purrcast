import Testing
import AVFoundation
@testable import PurrcastCore

// Screen gate: what the pre-countdown check decides.

@Test func grantedScreenLetsRecordingStart() {
    #expect(Permissions.screenGate(.granted) == .ready)
}

@Test func deniedScreenAsksForAGrant() {
    #expect(Permissions.screenGate(.denied) == .needsGrant)
}

/// The stale trap: re-requesting does nothing, so the gate must route the user
/// to a relaunch rather than to the permission prompt.
@Test func staleScreenAsksForARelaunch() {
    #expect(Permissions.screenGate(.stale) == .needsRelaunch)
}

/// An unresolved probe must not block a working setup.
@Test func checkingScreenDoesNotBlock() {
    #expect(Permissions.screenGate(.checking) == .ready)
}

// Mic gate: never blocks, but must not silently record nothing.

@Test func micIgnoredWhenCaptureIsOff() {
    for status: AVAuthorizationStatus in [.authorized, .denied, .notDetermined, .restricted] {
        #expect(Permissions.micGate(wantsMic: false, status: status) == .notNeeded)
    }
}

@Test func micPromptsOnlyWhenNeverAsked() {
    #expect(Permissions.micGate(wantsMic: true, status: .notDetermined) == .shouldRequest)
    #expect(Permissions.micGate(wantsMic: true, status: .authorized) == .ready)
}

/// Mic on + refused is the silent-audio-track bug: it has to warn.
@Test func deniedMicWarnsInsteadOfRecordingSilence() {
    #expect(Permissions.micGate(wantsMic: true, status: .denied) == .warnUnavailable)
    #expect(Permissions.micGate(wantsMic: true, status: .restricted) == .warnUnavailable)
}
