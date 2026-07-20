import Testing
import Foundation
@testable import PurrcastCore

@Test func onboardingHasSixPagesInOrder() {
    #expect(OnboardingPage.allCases.count == 6)
    #expect(OnboardingPage.allCases.first == .welcome)
    #expect(OnboardingPage.allCases[1] == .permissions)
    #expect(OnboardingPage.allCases.last == .done)
}

@Test func relaunchCommandWaitsThenOpens() {
    let cmd = Relaunch.command(bundlePath: "/Applications/Purrcast.app")
    #expect(cmd == "sleep 0.5; /usr/bin/open -n '/Applications/Purrcast.app'")
}

@Test func relaunchCommandEscapesSingleQuotes() {
    let cmd = Relaunch.command(bundlePath: "/tmp/Purr'cast.app")
    #expect(cmd.contains("'/tmp/Purr'\\''cast.app'"))
}

@Test func screenStateMapsPreflightAndProbe() {
    // preflight=false 一律未授權(probe 結果無關)
    #expect(PermissionStatus.screenState(preflight: false, probe: nil) == .denied)
    #expect(PermissionStatus.screenState(preflight: false, probe: false) == .denied)
    // preflight=true:等 probe、真的能擷取、或「已授權但未生效」的 stale 陷阱
    #expect(PermissionStatus.screenState(preflight: true, probe: nil) == .checking)
    #expect(PermissionStatus.screenState(preflight: true, probe: true) == .granted)
    #expect(PermissionStatus.screenState(preflight: true, probe: false) == .stale)
}
