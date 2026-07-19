import AppKit

/// The six tour pages, in presentation order.
enum OnboardingPage: Int, CaseIterable {
    case welcome, permissions, recording, zoom, studio, done

    var titleKey: L10n.Key {
        switch self {
        case .welcome: return .obWelcomeTitle
        case .permissions: return .obPermissionsTitle
        case .recording: return .obRecordTitle
        case .zoom: return .obZoomTitle
        case .studio: return .obStudioTitle
        case .done: return .obDoneTitle
        }
    }
}

/// Relaunches the app: a detached shell waits out our termination, then
/// re-opens the bundle. Sleep first — `open -n` while the old instance is
/// mid-exit can race it for the status item.
enum Relaunch {
    /// Pure builder so the escaping is unit-testable.
    static func command(bundlePath: String) -> String {
        let escaped = bundlePath.replacingOccurrences(of: "'", with: "'\\''")
        return "sleep 0.5; /usr/bin/open -n '\(escaped)'"
    }

    static func perform() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command(bundlePath: Bundle.main.bundlePath)]
        try? p.run()
        NSApp.terminate(nil)
    }
}
