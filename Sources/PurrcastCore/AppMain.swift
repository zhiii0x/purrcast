import AppKit
import CoreGraphics
import Combine

// Menu-bar app with a Dock presence while running (no main window; the Dock
// icon and status item both surface the panel).
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBarController?
    private var recordHotKey: HotKey?
    private var cancellables: Set<AnyCancellable> = []
    private var captureObservers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A translocated copy can never keep its Screen Recording grant, so deal
        // with that before the onboarding tour asks the user to grant one.
        // Skipped under the e2e hooks (dev builds are never translocated).
        if ProcessInfo.processInfo.environment["PURRCAST_AUTOSTART"] == nil,
           InstallLocationPrompt.runIfNeeded() {
            return   // relaunching from /Applications
        }

        let menuBar = MenuBarController()
        self.menuBar = menuBar

        registerRecordHotKey()
        // Re-register whenever the user changes the combo in Settings.
        // @Published emits on willSet, so defer one hop to read the stored value.
        Preferences.shared.$recordHotKey
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.registerRecordHotKey() }
            }
            .store(in: &cancellables)

        // While a ShortcutRecorderField is capturing, our Carbon registration
        // would swallow the very keypress the field is trying to record —
        // suspend for the duration of the capture.
        captureObservers.append(NotificationCenter.default.addObserver(
            forName: .shortcutCaptureDidBegin, object: nil, queue: .main) { [weak self] _ in
            self?.recordHotKey = nil
        })
        captureObservers.append(NotificationCenter.default.addObserver(
            forName: .shortcutCaptureDidEnd, object: nil, queue: .main) { [weak self] _ in
            self?.registerRecordHotKey()
        })

        // Debug hook: open the zoom editor for a recording on launch (UI inspection).
        if let path = ProcessInfo.processInfo.environment["PURRCAST_OPEN_ZOOM_EDITOR"] {
            ZoomEditorWindowController.shared.show(recording: URL(fileURLWithPath: path))
        }

        // Debug hook: open the settings window on launch (UI inspection).
        if ProcessInfo.processInfo.environment["PURRCAST_OPEN_SETTINGS"] != nil {
            SettingsWindowController.shared.show()
        }

        // Debug hook: force the onboarding tour open on launch (UI inspection).
        // First launch: show it for real. Suppressed under AUTOSTART so e2e
        // capture runs stay deterministic.
        let env = ProcessInfo.processInfo.environment
        if env["PURRCAST_OPEN_ONBOARDING"] != nil
            || (!Preferences.shared.hasSeenOnboarding && env["PURRCAST_AUTOSTART"] == nil) {
            OnboardingWindowController.shared.show()
        }

        if ProcessInfo.processInfo.environment["PURRCAST_AUTOSTART"] != nil {
            NSLog("[Purrcast] AUTOSTART — record for 8s then finalize and quit")
            let region = ProcessInfo.processInfo.environment["PURRCAST_REGION"]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if let region, let rect = Self.parseRect(region) {
                    menuBar.debugStartRegion(rect)
                } else {
                    menuBar.triggerStartForDebug()
                }
            }
            // PURRCAST_AUTOSTOP_AFTER (seconds, default 9) — e2e runs stretch
            // this when SCShareableContent is slow to hand the stream over.
            let stopAfter = ProcessInfo.processInfo.environment["PURRCAST_AUTOSTOP_AFTER"]
                .flatMap(Double.init) ?? 9.0
            DispatchQueue.main.asyncAfter(deadline: .now() + stopAfter) {
                menuBar.stopIfRecording {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    /// (Re)register the global start/stop hotkey from Preferences.
    private func registerRecordHotKey() {
        recordHotKey = nil   // release (and unregister) any previous registration first
        let combo = Preferences.shared.recordHotKey
        recordHotKey = HotKey(keyCode: combo.keyCode,
                              modifiers: combo.carbonModifiers) { [weak self] in
            Task { @MainActor in self?.menuBar?.toggleRecording() }
        }
        NSLog("[Purrcast] record hotkey (\(combo.display)) registered: \(recordHotKey != nil)")
    }

    /// Parse "x,y,w,h" into a CGRect (AppKit points).
    static func parseRect(_ s: String) -> CGRect? {
        let p = s.split(separator: ",").compactMap { Double($0) }
        guard p.count == 4 else { return nil }
        return CGRect(x: p[0], y: p[1], width: p[2], height: p[3])
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    /// Dock-icon click: surface the main panel (the app has no main window).
    func applicationShouldHandleReopen(_ sender: NSApplication,
                                       hasVisibleWindows flag: Bool) -> Bool {
        if !flag { menuBar?.openPanelFromDock() }
        return true
    }

    // Finalize any in-progress recording before quitting so we never leave a
    // moov-less (unplayable) .mov behind.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let menuBar, menuBar.isRecording else { return .terminateNow }
        NSLog("[Purrcast] terminating while recording — finalizing file first")
        menuBar.stopIfRecording {
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

public enum AppMain {
    private static var delegate: AppDelegate?

    public static func run() {
        // One-time migration from the pre-rename identity (tw.legacy.screenmac);
        // must run before Preferences.shared is first touched, including on the
        // CLI paths below so save-dir resolution matches.
        Preferences.migrateLegacyIfNeeded()

        // CLI mode: `Purrcast --check-permission` prints the current Screen Recording
        // grant state and exits — used to confirm the grant survives rebuilds.
        if CommandLine.arguments.contains("--check-permission") {
            let ok = CGPreflightScreenCaptureAccess()
            let line = "ScreenRecordingGranted=\(ok)\n"
            if let oidx = CommandLine.arguments.firstIndex(of: "--out"),
               oidx + 1 < CommandLine.arguments.count {
                try? line.write(toFile: CommandLine.arguments[oidx + 1], atomically: true, encoding: .utf8)
            }
            FileHandle.standardOutput.write(Data(line.utf8))
            exit(ok ? 0 : 1)
        }

        // CLI mode: `Purrcast --zoom <path.mov>` renders the auto-zoom version and
        // exits without launching the menu-bar UI. Handy for scripting / verification.
        if let idx = CommandLine.arguments.firstIndex(of: "--zoom"),
           idx + 1 < CommandLine.arguments.count {
            let url = URL(fileURLWithPath: CommandLine.arguments[idx + 1])
            let sema = DispatchSemaphore(value: 0)
            var exitCode: Int32 = 0
            Task {
                do {
                    let out = try await ZoomRenderer.render(recording: url)
                    FileHandle.standardOutput.write(Data("OK \(out.path)\n".utf8))
                } catch {
                    FileHandle.standardError.write(Data("ERROR \(error.localizedDescription)\n".utf8))
                    exitCode = 1
                }
                sema.signal()
            }
            sema.wait()
            exit(exitCode)
        }

        let app = NSApplication.shared
        let d = AppDelegate()
        delegate = d
        app.delegate = d
        app.setActivationPolicy(.regular)   // Dock icon visible while running
        app.mainMenu = makeMainMenu()
        app.run()
    }

    /// Minimal main menu so standard shortcuts (⌘Q) work while the app is
    /// active — a .regular app without one leaves users unable to quit from
    /// the keyboard.
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu

        let about = NSMenuItem(title: L10n.t(.aboutApp),
                               action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                               keyEquivalent: "")
        about.target = NSApp
        appMenu.addItem(about)
        appMenu.addItem(.separator())
        let quit = NSMenuItem(title: L10n.t(.quit),
                              action: #selector(NSApplication.terminate(_:)),
                              keyEquivalent: "q")
        quit.target = NSApp
        appMenu.addItem(quit)
        return main
    }
}
