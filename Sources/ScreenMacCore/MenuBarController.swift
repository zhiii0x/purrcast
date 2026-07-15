import AppKit

/// The menu-bar face of the app (the CleanShot X-style toolbar). Owns the status
/// item and drives the RecordingEngine.
@MainActor
final class MenuBarController {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let engine = RecordingEngine()
    private let regionSelector = RegionSelector()
    private let windowPicker = WindowPicker()
    private var busy = false

    init() {
        configureButton(recording: false)
        engine.onStateChange = { [weak self] recording in
            self?.configureButton(recording: recording)
        }
    }

    // MARK: - Status item

    private func configureButton(recording: Bool) {
        guard let button = statusItem.button else { return }
        let symbol = recording ? "stop.circle.fill" : "record.circle"
        button.image = NSImage(systemSymbolName: symbol,
                               accessibilityDescription: "ScreenMac")
        button.image?.isTemplate = !recording
        button.contentTintColor = recording ? .systemRed : nil
        button.toolTip = recording
            ? "ScreenMac — click to STOP recording  (right-click for menu)"
            : "ScreenMac — click to start recording  (right-click for menu)"
        // Left-click toggles recording directly; right-/ctrl-click opens the menu.
        button.target = self
        button.action = #selector(statusButtonClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    /// Left-click = start/stop immediately (what users expect). Right-click or
    /// ctrl-click = the full menu (zoom, folder, quit).
    @objc private func statusButtonClicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        if wantsMenu {
            showMenu()
        } else {
            toggleRecording()
        }
    }

    private func showMenu() {
        // Attach the menu just for this click, then detach so the next left-click
        // hits the action rather than reopening the menu.
        statusItem.menu = makeMenu(recording: engine.isRecording)
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func makeMenu(recording: Bool) -> NSMenu {
        let menu = NSMenu()

        if recording {
            addItem(menu, "Stop Recording", #selector(toggleRecording), "r")
        } else {
            addItem(menu, "Record Full Screen", #selector(recordFullScreen), "r")
            addItem(menu, "Record a Window / App…", #selector(recordWindow), "w")
            addItem(menu, "Record a Region…", #selector(recordRegion), "s")
        }

        menu.addItem(.separator())

        if let last = engine.outputURL, !recording {
            let zoom = NSMenuItem(title: "Apply Auto-Zoom to Last Recording…",
                                  action: #selector(applyZoom), keyEquivalent: "z")
            zoom.target = self
            zoom.representedObject = last
            menu.addItem(zoom)
        }

        addItem(menu, "Open Recordings Folder", #selector(openFolder), "")

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit ScreenMac",
                              action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = nil   // route up the responder chain to NSApp
        menu.addItem(quit)

        return menu
    }

    @discardableResult
    private func addItem(_ menu: NSMenu, _ title: String,
                         _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    /// Debug hook: lets the app auto-attempt a recording on launch so the
    /// permission path can be diagnosed without a manual menu click.
    func triggerStartForDebug() { toggleRecording() }

    /// Debug hook: start a region recording with a fixed rect (AppKit points).
    func debugStartRegion(_ rect: CGRect) { startRecording(.region(rect)) }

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

    // MARK: - Actions

    /// Left-click behavior: stop if recording, otherwise quick full-screen record.
    @objc private func toggleRecording() {
        if engine.isRecording {
            guard !busy else { return }
            busy = true
            Task { await engine.stop(); self.busy = false }
        } else {
            startRecording(.fullScreen)
        }
    }

    private func startRecording(_ target: CaptureTarget) {
        guard !busy, !engine.isRecording else { return }
        busy = true
        Task {
            do { try await engine.start(target: target) }
            catch { self.presentError(error) }
            self.busy = false
        }
    }

    @objc private func recordFullScreen() { startRecording(.fullScreen) }

    @objc private func recordWindow() {
        windowPicker.pick { [weak self] filter in
            guard let self, let filter else { return }
            self.startRecording(.window(filter))
        }
    }

    @objc private func recordRegion() {
        regionSelector.begin { [weak self] rect in
            guard let self, let rect else { return }
            self.startRecording(.region(rect))
        }
    }

    @objc private func openFolder() {
        let dir = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ScreenMac", isDirectory: true)
        if let dir { NSWorkspace.shared.open(dir) }
    }

    @objc private func applyZoom(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        Task {
            do {
                let out = try await ZoomRenderer.render(recording: url)
                NSWorkspace.shared.activateFileViewerSelecting([out])
            } catch {
                self.presentError(error)
            }
        }
    }

    private func presentError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "ScreenMac"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}
