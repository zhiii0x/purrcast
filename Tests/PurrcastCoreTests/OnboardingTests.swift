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
