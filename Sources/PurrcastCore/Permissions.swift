import AVFoundation
import AppKit
import CoreGraphics
import ScreenCaptureKit
import SwiftUI

/// Single source of truth for the two TCC permissions Purrcast needs.
///
/// Screen Recording has a third state beyond granted/denied: the TCC row can
/// exist (`CGPreflightScreenCaptureAccess()` returns true) while macOS still
/// refuses to hand over frames — after a rebuild, after an OS update, or when
/// the app is running translocated (see `InstallLocation`). Only an actual
/// `SCShareableContent` fetch can tell the difference, so every decision that
/// matters routes through `probeScreenCapture()`.
public enum Permissions {

    // MARK: - State

    public enum ScreenState: Equatable {
        /// Probe still in flight — we don't know yet.
        case checking
        /// No TCC row: the system prompt (or System Settings) can still fix it.
        case denied
        case granted
        /// TCC row exists but capture is refused. Re-requesting is a no-op;
        /// only a relaunch (or toggling the switch in System Settings) helps.
        case stale
    }

    public static func preflightScreen() -> Bool { CGPreflightScreenCaptureAccess() }

    public static var micStatus: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    /// `probe` is nil while the `SCShareableContent` fetch is still running.
    public static func screenState(preflight: Bool, probe: Bool?) -> ScreenState {
        guard preflight else { return .denied }
        guard let probe else { return .checking }
        return probe ? .granted : .stale
    }

    /// The real question: will ScreenCaptureKit actually give us frames?
    public static func probeScreenCapture() async -> Bool {
        (try? await SCShareableContent.excludingDesktopWindows(
            true, onScreenWindowsOnly: true)) != nil
    }

    /// Live state, probe included. Used by the pre-recording gate.
    public static func currentScreenState() async -> ScreenState {
        let pre = preflightScreen()
        guard pre else { return .denied }
        return await probeScreenCapture() ? .granted : .stale
    }

    // MARK: - Gates (pure — these decide, the UI just renders)

    /// Whether a recording may start, and if not, why.
    public enum ScreenGate: Equatable {
        case ready
        /// Send the user to the prompt / System Settings.
        case needsGrant
        /// Grant exists but is inert — only relaunching fixes it.
        case needsRelaunch
    }

    public static func screenGate(_ state: ScreenState) -> ScreenGate {
        switch state {
        case .granted: return .ready
        // `.checking` can't reach the gate (the probe is awaited first), but
        // treating an unknown as "let them try" beats blocking a working setup.
        case .checking: return .ready
        case .denied: return .needsGrant
        case .stale: return .needsRelaunch
        }
    }

    /// What to do about the microphone before a recording that wants it.
    /// Never blocks: a missing mic costs one audio track, not the recording.
    public enum MicGate: Equatable {
        /// Mic capture is switched off — nothing to do.
        case notNeeded
        case ready
        /// Never asked: show the system prompt.
        case shouldRequest
        /// Refused: warn that the recording will have no mic track.
        case warnUnavailable
    }

    public static func micGate(wantsMic: Bool, status: AVAuthorizationStatus) -> MicGate {
        guard wantsMic else { return .notNeeded }
        switch status {
        case .authorized: return .ready
        case .notDetermined: return .shouldRequest
        default: return .warnUnavailable
        }
    }

    // MARK: - Requests

    /// Shows the system Screen Recording prompt when the state is still
    /// undetermined. A no-op once the user has answered — hence the
    /// System Settings fallback everywhere this is offered.
    public static func requestScreen() {
        CGRequestScreenCaptureAccess()
    }

    @discardableResult
    public static func requestMic() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    public enum PrivacyPane: String {
        case screenCapture = "Privacy_ScreenCapture"
        case microphone = "Privacy_Microphone"
    }

    public static func openPrivacyPane(_ pane: PrivacyPane) {
        if let url = URL(string:
            "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Shared live-status rows

/// The permission rows shown on the onboarding page and in Settings ▸ Permissions.
/// Polls cheap status every second and re-probes screen capture every third tick,
/// so a grant made in System Settings shows up without reopening the window.
struct PermissionRowsView: View {
    /// Onboarding fires the system prompts on sight; Settings only reports.
    var autoRequestOnAppear: Bool = false

    @State private var screenPreflight = Permissions.preflightScreen()
    @State private var micStatus = Permissions.micStatus
    @State private var screenProbe: Bool?
    @State private var probing = false
    @State private var requested = false
    @State private var tick = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var screenState: Permissions.ScreenState {
        Permissions.screenState(preflight: screenPreflight, probe: screenProbe)
    }

    /// Exposed so hosts can react (e.g. the onboarding stale hint).
    var isStale: Bool { screenState == .stale }

    var body: some View {
        VStack(spacing: 10) {
            row(name: L10n.t(.obScreenPermission),
                dot: screenDotColor,
                statusText: screenStatusText) {
                switch screenState {
                case .denied:
                    Button(L10n.t(.obGrantScreen)) {
                        Permissions.requestScreen()
                        Permissions.openPrivacyPane(.screenCapture)
                    }
                    .controlSize(.small)
                case .stale:
                    // The row already exists, so re-requesting does nothing —
                    // send the user to the toggle instead.
                    Button(L10n.t(.obGrantScreen)) {
                        Permissions.openPrivacyPane(.screenCapture)
                    }
                    .controlSize(.small)
                case .checking, .granted:
                    EmptyView()
                }
            }
            row(name: L10n.t(.obMicPermission),
                dot: micStatus == .authorized ? .green : Color.red.opacity(0.85),
                statusText: micStatusText) {
                if micStatus == .notDetermined {
                    Button(L10n.t(.obAllowMic)) {
                        Task { await Permissions.requestMic() }
                    }
                    .controlSize(.small)
                } else if micStatus != .authorized {
                    Button(L10n.t(.obGrantScreen)) {
                        Permissions.openPrivacyPane(.microphone)
                    }
                    .controlSize(.small)
                }
            }
        }
        .onAppear {
            probeScreen()
            if autoRequestOnAppear { autoRequest() }
        }
        .onReceive(timer) { _ in
            screenPreflight = Permissions.preflightScreen()
            micStatus = Permissions.micStatus
            tick += 1
            if tick % 3 == 0 { probeScreen() }
        }
    }

    /// First run: surface both system prompts without making the user hunt for
    /// the buttons. Both calls are no-ops once the user has answered.
    private func autoRequest() {
        guard !requested else { return }
        requested = true
        if !Permissions.preflightScreen() {
            // CGRequestScreenCaptureAccess blocks while the prompt is up.
            DispatchQueue.global(qos: .userInitiated).async { Permissions.requestScreen() }
        }
        if Permissions.micStatus == .notDetermined {
            Task { await Permissions.requestMic() }
        }
    }

    /// One in-flight probe at a time; the result lands back on @State.
    private func probeScreen() {
        guard !probing else { return }
        probing = true
        Task {
            screenProbe = await Permissions.probeScreenCapture()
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
        switch micStatus {
        case .authorized: return L10n.t(.obStatusGranted)
        case .notDetermined: return L10n.t(.obStatusNotAsked)
        default: return L10n.t(.obStatusDenied)
        }
    }

    @ViewBuilder
    private func row<Action: View>(name: String, dot: Color, statusText: String,
                                   @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 10) {
            Circle().fill(dot).frame(width: 9, height: 9)
            Text(name).font(.system(size: 13, weight: .medium))
            Spacer()
            Text(statusText).font(.system(size: 12)).foregroundStyle(.secondary)
            action()
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
    }
}
