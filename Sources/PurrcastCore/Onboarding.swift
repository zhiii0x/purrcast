import AppKit
import SwiftUI
import AVFoundation
import CoreGraphics
import ScreenCaptureKit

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

    static func perform(bundlePath: String = Bundle.main.bundlePath) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command(bundlePath: bundlePath)]
        try? p.run()
        NSApp.terminate(nil)
    }
}

/// Singleton window host for the onboarding tour (mirrors SettingsWindowController).
@MainActor
final class OnboardingWindowController {
    static let shared = OnboardingWindowController()
    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: OnboardingView(close: { [weak self] in
                self?.window?.close()
            }))
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
            // Closing — via Get Started OR the close button — marks the tour seen.
            // The window is then destroyed (deferred one hop: releasing it inside
            // its own willClose is unsafe): dropping the SwiftUI tree cancels the
            // permissions-page poll, and the next show() starts fresh from page one.
            closeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                Preferences.shared.hasSeenOnboarding = true
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let obs = self.closeObserver {
                        NotificationCenter.default.removeObserver(obs)
                    }
                    self.closeObserver = nil
                    self.window = nil
                }
            }
        }
        window?.title = L10n.t(.onboardingTitle)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Six-page tour: content area + back/dots/next bar.
struct OnboardingView: View {
    @ObservedObject private var prefs = Preferences.shared
    @State private var index = 0
    let close: () -> Void

    private var page: OnboardingPage { OnboardingPage.allCases[index] }
    private var isLast: Bool { index == OnboardingPage.allCases.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(EdgeInsets(top: 20, leading: 36, bottom: 8, trailing: 36))
            bottomBar
        }
        .frame(width: 520, height: 340)
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .welcome:
            pageLayout(art: "cat-idle-large", artHeight: 72,
                       body: L10n.t(.obWelcomeBody))
        case .permissions:
            PermissionsPageView()
        case .recording:
            pageLayout(art: "cat-recording-large", artHeight: 72,
                       body: L10n.t(.obRecordBody, prefs.recordHotKey.display))
        case .zoom:
            pageLayout(badge: prefs.manualZoomHotKey.display,
                       body: L10n.t(.obZoomBody, prefs.manualZoomHotKey.display))
        case .studio:
            pageLayout(chips: ["MOV", "MP4", "GIF"],
                       body: L10n.t(.obStudioBody))
        case .done:
            VStack(spacing: 14) {
                artView("cat-idle-large", height: 72)
                title
                Text(L10n.t(.obDoneBody, prefs.recordHotKey.display,
                            prefs.manualZoomHotKey.display))
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 24) {
                    Link(L10n.t(.obManualLink),
                         destination: URL(string: "https://github.com/zhiii0x/Purrcast/blob/main/docs/manual.md")!)
                    Link("GitHub",
                         destination: URL(string: "https://github.com/zhiii0x/Purrcast")!)
                }
                .font(.system(size: 12))
            }
        }
    }

    private var title: some View {
        Text(L10n.t(page.titleKey)).font(.title2).bold()
    }

    /// Standard page: optional illustration / hotkey badge / format chips,
    /// then title + body.
    private func pageLayout(art: String? = nil, artHeight: CGFloat = 150,
                            badge: String? = nil, chips: [String]? = nil,
                            body: String) -> some View {
        VStack(spacing: 14) {
            if let art { artView(art, height: artHeight) }
            if let badge {
                Text(badge)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 18).padding(.vertical, 10)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                    .padding(.top, 30)
            }
            if let chips {
                HStack(spacing: 10) {
                    ForEach(chips, id: \.self) { chip in
                        Text(chip)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.top, 40)
            }
            title
            Text(body)
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func artView(_ name: String, height: CGFloat) -> some View {
        if let art = Icons.illustration(named: name, height: height) {
            Image(nsImage: art)
        }
    }

    private var bottomBar: some View {
        HStack {
            Button(L10n.t(.onboardingBack)) { index -= 1 }
                .opacity(index == 0 ? 0 : 1)
                .disabled(index == 0)
            Spacer()
            HStack(spacing: 7) {
                ForEach(0..<OnboardingPage.allCases.count, id: \.self) { i in
                    Circle()
                        .fill(i == index ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .frame(width: 7, height: 7)
                }
            }
            Spacer()
            Button(isLast ? L10n.t(.onboardingStart) : L10n.t(.onboardingNext)) {
                if isLast { close() } else { index += 1 }
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(EdgeInsets(top: 10, leading: 20, bottom: 14, trailing: 20))
    }
}

/// Live permission status for the interactive permissions page.
struct PermissionStatus {
    var screen: Bool
    var mic: AVAuthorizationStatus

    static func current() -> PermissionStatus {
        PermissionStatus(screen: CGPreflightScreenCaptureAccess(),
                         mic: AVCaptureDevice.authorizationStatus(for: .audio))
    }

    /// Real screen-capture health, beyond the TCC database row.
    enum ScreenState: Equatable {
        case checking, denied, granted, stale
    }

    /// `preflight` = CGPreflightScreenCaptureAccess (the TCC row exists);
    /// `probe` = whether an actual SCShareableContent fetch succeeded
    /// (nil = still pending). preflight-true + probe-false is the "stale
    /// grant" trap: the row exists but macOS refuses capture until the app
    /// relaunches or the toggle is cycled in System Settings.
    static func screenState(preflight: Bool, probe: Bool?) -> ScreenState {
        guard preflight else { return .denied }
        guard let probe else { return .checking }
        return probe ? .granted : .stale
    }
}

/// Interactive permissions page: live rows (1s poll while visible), grant
/// buttons, and the always-available relaunch escape hatch. Screen recording
/// is verified with a REAL SCShareableContent fetch (every 3s), because the
/// TCC row can exist while capture is refused — the "stale grant" trap.
private struct PermissionsPageView: View {
    @State private var status = PermissionStatus.current()
    @State private var screenProbe: Bool?
    @State private var probing = false
    @State private var tick = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var screenState: PermissionStatus.ScreenState {
        PermissionStatus.screenState(preflight: status.screen, probe: screenProbe)
    }

    var body: some View {
        VStack(spacing: 14) {
            Text(L10n.t(.obPermissionsTitle)).font(.title2).bold()
                .padding(.top, 12)
            Text(L10n.t(.obPermissionsBody))
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                row(name: L10n.t(.obScreenPermission), dot: screenDotColor,
                    statusText: screenStatusText) {
                    switch screenState {
                    case .denied:
                        Button(L10n.t(.obGrantScreen)) {
                            CGRequestScreenCaptureAccess()
                            openPrivacyPane("Privacy_ScreenCapture")
                        }
                        .controlSize(.small)
                    case .stale:
                        // The row exists — re-requesting is a no-op. Send the
                        // user to the toggle instead.
                        Button(L10n.t(.obGrantScreen)) { openPrivacyPane("Privacy_ScreenCapture") }
                            .controlSize(.small)
                    case .checking, .granted:
                        EmptyView()
                    }
                }
                row(name: L10n.t(.obMicPermission),
                    dot: status.mic == .authorized ? .green : Color.red.opacity(0.85),
                    statusText: micStatusText) {
                    if status.mic == .notDetermined {
                        Button(L10n.t(.obAllowMic)) {
                            AVCaptureDevice.requestAccess(for: .audio) { _ in }
                        }
                        .controlSize(.small)
                    } else if status.mic != .authorized {
                        Button(L10n.t(.obGrantScreen)) { openPrivacyPane("Privacy_Microphone") }
                            .controlSize(.small)
                    }
                }
            }
            .padding(.horizontal, 8)

            Divider().padding(.horizontal, 20)
            HStack(spacing: 10) {
                Text(L10n.t(screenState == .stale ? .obStaleHint : .obRelaunchHint))
                    .font(.footnote)
                    .foregroundStyle(screenState == .stale ? AnyShapeStyle(.orange)
                                                           : AnyShapeStyle(.secondary))
                Button(L10n.t(.obRelaunch)) { Relaunch.perform() }
                    .controlSize(.small)
            }
        }
        .onAppear { probeScreenCapture() }
        .onReceive(timer) { _ in
            status = .current()
            tick += 1
            if tick % 3 == 0 { probeScreenCapture() }
        }
    }

    /// One in-flight probe at a time; result lands back on @State.
    private func probeScreenCapture() {
        guard !probing else { return }
        probing = true
        Task {
            let ok = (try? await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: true)) != nil
            screenProbe = ok
            probing = false
        }
    }

    private var screenDotColor: Color {
        switch screenState {
        case .granted: return .green
        case .checking: return Color.gray.opacity(0.7)
        case .stale: return .orange
        case .denied: return Color.red.opacity(0.85)
        }
    }

    private var screenStatusText: String {
        switch screenState {
        case .granted: return L10n.t(.obStatusGranted)
        case .checking: return L10n.t(.obStatusChecking)
        case .stale: return L10n.t(.obStatusStale)
        case .denied: return L10n.t(.obStatusDenied)
        }
    }

    private var micStatusText: String {
        switch status.mic {
        case .authorized: return L10n.t(.obStatusGranted)
        case .notDetermined: return L10n.t(.obStatusNotAsked)
        default: return L10n.t(.obStatusDenied)
        }
    }

    private func row(name: String, dot: Color, statusText: String,
                     @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(dot)
                .frame(width: 9, height: 9)
            Text(name).font(.system(size: 13, weight: .medium))
            Spacer()
            Text(statusText).font(.system(size: 12)).foregroundStyle(.secondary)
            action()
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
    }

    private func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
