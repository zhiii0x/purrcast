import AppKit

/// Status-bar face of the app. Idle: any click toggles the main panel.
/// Recording: red icon + elapsed timer, any click stops immediately.
@MainActor
final class MenuBarController {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let engine = RecordingEngine()
    private let regionSelector = RegionSelector()
    private let windowPicker = WindowPicker()
    private let countdown = CountdownController()
    private var panel: PanelController!
    private var timer: Timer?
    /// Cached at onStateChange(true) — never poll engine.recordingStartDate from
    /// the timer; the engine clears it off-main when a stream dies.
    private var recordingStartedAt: Date?
    private var busy = false

    init() {
        panel = PanelController(actions: PanelActions(
            recordFullScreen: { [weak self] in
                self?.beginRecording(.fullScreen(anchor: NSEvent.mouseLocation))
            },
            recordWindow: { [weak self] in self?.pickWindowAndRecord() },
            recordRegion: { [weak self] in self?.pickRegionAndRecord() },
            openZoomEditor: { [weak self] url in
                self?.panel.close()
                ZoomEditorWindowController.shared.show(recording: url)
            },
            openSettings: { [weak self] in
                guard let self else { return }
                self.panel.close()
                SettingsWindowController.shared.show()
            },
            quit: { NSApp.terminate(nil) }))

        configureButton(recording: false)
        engine.onStateChange = { [weak self] recording in
            self?.recordingStateChanged(recording)
        }
    }

    // MARK: - Status item

    private func configureButton(recording: Bool) {
        guard let button = statusItem.button else { return }
        button.image = Icons.statusIcon(recording: recording)
        button.imagePosition = recording ? .imageLeft : .imageOnly
        if !recording { button.attributedTitle = NSAttributedString(string: "") }
        button.toolTip = L10n.t(recording ? .statusTooltipRecording : .statusTooltipIdle)
        button.target = self
        button.action = #selector(statusButtonClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// Dock-icon click / reopen: surface the panel like an idle status click.
    func openPanelFromDock() {
        if countdown.isActive { countdown.cancelWithCallback(); return }
        guard !busy, !engine.isRecording else { return }
        panel.model.refresh(url: engine.outputURL)
        panel.show(relativeTo: statusItem.button)
    }

    @objc private func statusButtonClicked() {
        if countdown.isActive { countdown.cancelWithCallback(); return }
        // While a start/stop transition is in flight (e.g. the TCC permission
        // dialog is up), ignore clicks — the icon still looks idle and opening
        // the panel would just swallow record actions in the busy guards.
        guard !busy else { return }
        if engine.isRecording {
            stopRecording()
        } else {
            panel.model.refresh(url: engine.outputURL)
            panel.toggle(relativeTo: statusItem.button)
        }
    }

    // MARK: - Recording state

    private func recordingStateChanged(_ recording: Bool) {
        configureButton(recording: recording)
        if recording {
            recordingStartedAt = engine.recordingStartDate ?? Date()
            startTimer()
        } else {
            recordingStartedAt = nil
            stopTimer()
            if Preferences.shared.showPanelAfterStop {
                panel.model.refresh(url: engine.outputURL)
                panel.show(relativeTo: statusItem.button)
            }
        }
    }

    private func startTimer() {
        stopTimer()   // defensive: never orphan a previous timer
        updateElapsed()
        // .common so the timer keeps ticking during event tracking (e.g. while
        // the user drags a Settings slider).
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateElapsed() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func updateElapsed() {
        guard let start = recordingStartedAt, let button = statusItem.button else { return }
        let s = Int(Date().timeIntervalSince(start))
        button.attributedTitle = NSAttributedString(
            string: String(format: " %d:%02d", s / 60, s % 60),
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.systemRed,
                .baselineOffset: 1
            ])
    }

    // MARK: - Actions

    /// Global-hotkey entry: start full-screen or stop, whichever applies.
    func toggleRecording() {
        if countdown.isActive { countdown.cancelWithCallback(); return }
        if engine.isRecording {
            stopRecording()
        } else {
            beginRecording(.fullScreen(anchor: NSEvent.mouseLocation))
        }
    }

    private func beginRecording(_ target: CaptureTarget, useCountdown: Bool = true) {
        guard !busy, !engine.isRecording, !countdown.isActive else { return }
        panel.close()

        // Settle permissions BEFORE the 3-2-1: counting a user down and then
        // telling them the recording can't start is the worst possible order,
        // and a stale grant would otherwise only surface as a failed capture.
        // `busy` holds the door shut for the duration of the probe.
        busy = true
        Task {
            let allowed = await self.ensurePermissions()
            self.busy = false
            guard allowed else { return }
            if useCountdown && Preferences.shared.countdownBeforeRecording {
                self.countdown.begin(on: Self.screen(for: target),
                                     onFinish: { [weak self] in self?.startEngine(target) })
            } else {
                self.startEngine(target)
            }
        }
    }

    /// Returns false when the recording must not start. The microphone never
    /// blocks — a denied mic costs one audio track, so we warn and continue.
    private func ensurePermissions() async -> Bool {
        switch Permissions.screenGate(await Permissions.currentScreenState()) {
        case .needsGrant:
            Permissions.requestScreen()   // no-op unless still undetermined
            presentPermissionAlert(message: L10n.t(.permScreenNeededBody),
                                   actionTitle: L10n.t(.permOpenSettings),
                                   dismissTitle: L10n.t(.permCancel)) {
                Permissions.openPrivacyPane(.screenCapture)
            }
            return false
        case .needsRelaunch:
            presentPermissionAlert(message: L10n.t(.permScreenStaleBody),
                                   actionTitle: L10n.t(.obRelaunch),
                                   dismissTitle: L10n.t(.permCancel)) {
                Relaunch.perform()
            }
            return false
        case .ready:
            break
        }

        switch Permissions.micGate(wantsMic: Preferences.shared.captureMicrophone,
                                   status: Permissions.micStatus) {
        case .shouldRequest:
            await Permissions.requestMic()
        case .warnUnavailable:
            presentPermissionAlert(message: L10n.t(.permMicDeniedBody),
                                   actionTitle: L10n.t(.permOpenSettings),
                                   dismissTitle: L10n.t(.permRecordWithoutMic)) {
                Permissions.openPrivacyPane(.microphone)
            }
        case .ready, .notNeeded:
            break
        }
        return true
    }

    /// Accessory-app alerts are invisible unless the app is activated first.
    private func presentPermissionAlert(message: String, actionTitle: String,
                                        dismissTitle: String,
                                        action: @escaping () -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.t(.permTitle)
        alert.informativeText = message
        alert.addButton(withTitle: actionTitle)
        alert.addButton(withTitle: dismissTitle)
        if alert.runModal() == .alertFirstButtonReturn { action() }
    }

    /// The display a target will record — the countdown shows there.
    static func screen(for target: CaptureTarget) -> NSScreen? {
        switch target {
        case .fullScreen(let anchor):
            guard let anchor else { return NSScreen.screens.first }
            return NSScreen.screens.first { NSMouseInRect(anchor, $0.frame, false) }
                ?? NSScreen.screens.first
        case .region(let rect):
            return NSScreen.screens
                .filter { $0.frame.intersects(rect) }
                .max { a, b in
                    let ia = a.frame.intersection(rect), ib = b.frame.intersection(rect)
                    return ia.width * ia.height < ib.width * ib.height
                }
        case .window(let filter):
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            let area = RegionMath.appKitRect(fromCG: filter.contentRect,
                                             primaryHeight: primaryHeight)
            return NSScreen.screens.first { $0.frame.intersects(area) }
        }
    }

    private func startEngine(_ target: CaptureTarget) {
        guard !busy, !engine.isRecording else { return }
        busy = true
        Task {
            do { try await engine.start(target: target) }
            catch { self.presentError(error) }
            self.busy = false
        }
    }

    private func stopRecording() {
        guard !busy, engine.isRecording else { return }
        busy = true
        Task {
            await engine.stop()
            self.busy = false
        }
    }

    private func pickWindowAndRecord() {
        guard !busy, !countdown.isActive else { return }
        panel.close()
        windowPicker.pick { [weak self] filter in
            guard let self, let filter else { return }
            self.beginRecording(.window(filter))
        }
    }

    private func pickRegionAndRecord() {
        guard !busy, !countdown.isActive else { return }
        panel.close()
        regionSelector.begin { [weak self] rect in
            guard let self, let rect else { return }
            self.beginRecording(.region(rect))
        }
    }

    // MARK: - Hooks (debug + lifecycle)

    /// Debug hook: lets the app auto-attempt a recording on launch so the
    /// permission path can be diagnosed without a manual click.
    func triggerStartForDebug() { beginRecording(.fullScreen(anchor: nil), useCountdown: false) }

    /// Debug hook: start a region recording with a fixed rect (AppKit points).
    func debugStartRegion(_ rect: CGRect) { beginRecording(.region(rect), useCountdown: false) }

    var isRecording: Bool { engine.isRecording }

    /// Finalizes an in-progress recording (moov atom + zoom sidecar) before the
    /// app exits, so quitting never leaves a corrupt file.
    func stopIfRecording(_ completion: @escaping () -> Void) {
        guard engine.isRecording else { completion(); return }
        Task {
            await engine.stop()
            await MainActor.run { completion() }
        }
    }

    private func presentError(_ error: Error) {
        // Accessory apps' modal alerts are invisible unless the app is activated
        // first — and an unseen runModal blocks the main thread forever. Log
        // before showing so the failure is diagnosable either way.
        NSLog("[Purrcast] error: \(error.localizedDescription)")
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Purrcast"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}
