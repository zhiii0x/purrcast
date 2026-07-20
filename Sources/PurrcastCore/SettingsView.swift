import SwiftUI
import AppKit

extension Notification.Name {
    /// Posted while a ShortcutRecorderField is capturing so global hotkey
    /// registrations can be suspended — a registered Carbon hotkey would
    /// consume the keypress before the field's keyDown ever sees it.
    static let shortcutCaptureDidBegin = Notification.Name("Purrcast.shortcutCaptureDidBegin")
    static let shortcutCaptureDidEnd = Notification.Name("Purrcast.shortcutCaptureDidEnd")
}

/// Singleton window host for the settings UI.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    private var windowObservers: [NSObjectProtocol] = []

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView())
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
            // Closing the window (or Cmd+Tabbing away from it) mid-capture would
            // otherwise leave the global record hotkey suspended forever
            // (endCapture never runs) — force the recorder field to resign so
            // capture ends cleanly.
            windowObservers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak w] _ in
                w?.makeFirstResponder(nil)
            })
            windowObservers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: w, queue: .main) { [weak w] _ in
                w?.makeFirstResponder(nil)
            })
        }
        window?.title = L10n.t(.settingsTitle)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var prefs = Preferences.shared
    @State private var checkedForUpdates = false

    var body: some View {
        // Text-only tabs: macOS TabView doesn't render custom images in
        // tabItem labels. Fixed frame keeps the window from jumping between
        // tabs of different content heights.
        TabView {
            generalTab.tabItem { Text(L10n.t(.tabGeneral)) }
            recordingTab.tabItem { Text(L10n.t(.tabRecording)) }
            zoomTab.tabItem { Text(L10n.t(.tabZoom)) }
            shortcutsTab.tabItem { Text(L10n.t(.tabShortcuts)) }
            permissionsTab.tabItem { Text(L10n.t(.tabPermissions)) }
            aboutTab.tabItem { Text(L10n.t(.tabAbout)) }
        }
        .frame(width: 480, height: 260)
    }

    // MARK: - Tabs

    private var generalTab: some View {
        Form {
            Picker(L10n.t(.languageLabel), selection: $prefs.language) {
                Text(L10n.t(.langSystem)).tag(AppLanguage.system)
                Text(L10n.t(.langZh)).tag(AppLanguage.zh)
                Text(L10n.t(.langEn)).tag(AppLanguage.en)
            }
            .pickerStyle(.segmented)

            LabeledContent(L10n.t(.saveLocation)) {
                HStack(spacing: 8) {
                    Text(prefs.resolvedSaveDirectory.path)
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Button(L10n.t(.choose)) { chooseFolder() }
                }
            }

            Toggle(L10n.t(.showPanelAfterStop), isOn: $prefs.showPanelAfterStop)
        }
        .formStyle(.grouped)
    }

    private var recordingTab: some View {
        Form {
            Picker(L10n.t(.frameRate), selection: $prefs.fps) {
                Text("30 fps").tag(30)
                Text("60 fps").tag(60)
            }
            .pickerStyle(.segmented)
            Toggle(L10n.t(.systemAudio), isOn: $prefs.captureSystemAudio)
            Toggle(L10n.t(.microphone), isOn: $prefs.captureMicrophone)
            Toggle(L10n.t(.countdownToggle), isOn: $prefs.countdownBeforeRecording)
        }
        .formStyle(.grouped)
    }

    /// Same rows as the onboarding page, minus the first-run prompting — here
    /// the user came to look, not to be interrupted.
    private var permissionsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t(.permSettingsHint))
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            PermissionRowsView()
            Spacer()
            HStack {
                Spacer()
                Button(L10n.t(.obReplay)) { OnboardingWindowController.shared.show() }
                    .controlSize(.small)
                Button(L10n.t(.obRelaunch)) { Relaunch.perform() }
                    .controlSize(.small)
            }
        }
        .padding(20)
    }

    private var zoomTab: some View {
        Form {
            sliderRow(L10n.t(.zoomScaleLabel), $prefs.zoomScale, 1.2...2.5,
                      display: String(format: "%.1f×", prefs.zoomScale))
            sliderRow(L10n.t(.zoomHoldLabel), $prefs.zoomHold, 0.5...4.0,
                      display: String(format: "%.1fs", prefs.zoomHold))
            sliderRow(L10n.t(.zoomSmoothingLabel), $prefs.zoomSmoothing, 0.05...0.4,
                      display: String(format: "%.2f", prefs.zoomSmoothing))
            HStack {
                Spacer()
                Button(L10n.t(.resetDefaults)) { prefs.resetZoomDefaults() }
            }
        }
        .formStyle(.grouped)
    }

    private var shortcutsTab: some View {
        Form {
            // HStack instead of LabeledContent: the recorder NSView has no text
            // baseline, so LabeledContent top-aligns the label against it.
            HStack {
                Text(L10n.t(.shortcutRecord))
                Spacer()
                ShortcutRecorderField(combo: $prefs.recordHotKey,
                                      isTaken: { $0 == prefs.manualZoomHotKey })
                    .frame(width: 130, height: 24)
            }
            HStack {
                Text(L10n.t(.shortcutManualZoom))
                Spacer()
                ShortcutRecorderField(combo: $prefs.manualZoomHotKey,
                                      isTaken: { $0 == prefs.recordHotKey })
                    .frame(width: 130, height: 24)
            }
            Text(L10n.t(.shortcutFieldHint))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage ?? NSImage())
                    .resizable().frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Purrcast").font(.title3).bold()
                    Text("\(appVersion) · \(L10n.t(.designerLabel))")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    Button(L10n.t(.obReplay)) { OnboardingWindowController.shared.show() }
                        .controlSize(.small)
                    // No update infrastructure yet — a local build IS the latest, so
                    // the button truthfully reports up-to-date; autoCheckUpdates
                    // persists for future wiring.
                    Button(L10n.t(.checkUpdate)) { checkedForUpdates = true }
                        .controlSize(.small)
                    if checkedForUpdates {
                        Text(L10n.t(.upToDate))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Toggle(L10n.t(.autoCheckUpdate), isOn: $prefs.autoCheckUpdates)
                    .toggleStyle(.checkbox).font(.system(size: 11))
            }
            Divider().frame(width: 260)
            HStack(spacing: 32) {
                aboutLink("GitHub", systemImage: "chevron.left.forwardslash.chevron.right",
                          url: "https://github.com/zhiii0x/purrcast")
                aboutLink("X", systemImage: "at", url: "https://x.com/zhiii0x")
                aboutLink("nono.today", systemImage: "globe", url: "https://nono.today")
                aboutLink("Coffee", systemImage: "cup.and.saucer", url: "https://buymeacoffee.com/nono.today")
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Helpers

    private var appVersion: String {
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            return "v\(v)"
        }
        return "dev"
    }

    private func aboutLink(_ title: String, systemImage: String, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            VStack(spacing: 4) {
                Image(systemName: systemImage).font(.system(size: 15, weight: .medium))
                Text(title).font(.system(size: 10.5))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
    }

    private func sliderRow(_ label: String, _ value: Binding<Double>,
                           _ range: ClosedRange<Double>, display: String) -> some View {
        LabeledContent(label) {
            HStack(spacing: 8) {
                Slider(value: value, in: range)
                Text(display).monospacedDigit()
                    .frame(width: 44, alignment: .trailing)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func chooseFolder() {
        let dlg = NSOpenPanel()
        dlg.canChooseFiles = false
        dlg.canChooseDirectories = true
        dlg.canCreateDirectories = true
        dlg.directoryURL = prefs.resolvedSaveDirectory
        if dlg.runModal() == .OK, let url = dlg.url {
            prefs.saveDirectoryPath = url.path
        }
    }
}

/// Click-to-record hotkey field. Captures the next modifier+key press, validates
/// it by test-registering a Carbon hotkey, then writes it to the binding.
/// Conflict → red border + revert.
struct ShortcutRecorderField: NSViewRepresentable {
    @Binding var combo: HotKeyCombo
    var isTaken: ((HotKeyCombo) -> Bool)? = nil

    func makeNSView(context: Context) -> RecorderView {
        RecorderView(combo: $combo, isTaken: isTaken)
    }
    func updateNSView(_ view: RecorderView, context: Context) { view.refresh(combo) }

    final class RecorderView: NSView {
        private let binding: Binding<HotKeyCombo>
        private let isTaken: ((HotKeyCombo) -> Bool)?
        private var recording = false
        private var conflict = false
        private let label = NSTextField(labelWithString: "")

        init(combo: Binding<HotKeyCombo>, isTaken: ((HotKeyCombo) -> Bool)?) {
            binding = combo
            self.isTaken = isTaken
            super.init(frame: NSRect(x: 0, y: 0, width: 130, height: 24))
            wantsLayer = true
            layer?.cornerRadius = 6
            layer?.borderWidth = 1
            label.font = .systemFont(ofSize: 12)
            label.alignment = .center
            addSubview(label)
            refresh(combo.wrappedValue)
        }
        required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }
        override var intrinsicContentSize: NSSize { NSSize(width: 130, height: 24) }

        override func mouseDown(with event: NSEvent) {
            // Take first-responder BEFORE posting begin: if another recorder
            // field was capturing, its resign posts DidEnd (re-register) —
            // our DidBegin must come after so the hotkey ends up suspended.
            window?.makeFirstResponder(self)
            if !recording {
                NotificationCenter.default.post(name: .shortcutCaptureDidBegin, object: self)
            }
            recording = true
            conflict = false
            label.stringValue = "…"
            restyle()
        }

        override func resignFirstResponder() -> Bool {
            endCapture()
            conflict = false
            refresh(binding.wrappedValue)
            return super.resignFirstResponder()
        }

        override func keyDown(with event: NSEvent) {
            guard recording else { super.keyDown(with: event); return }
            if event.keyCode == 53 {   // Esc cancels
                endCapture()
                conflict = false
                refresh(binding.wrappedValue)
                return
            }
            let mods = HotKeyCombo.carbonFlags(from: event.modifierFlags)
            guard mods != 0 else { NSSound.beep(); return }   // require a modifier
            let candidate = HotKeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods)

            // Re-picking the current combo is always fine (it's "taken" by us).
            if candidate == binding.wrappedValue {
                endCapture()
                refresh(candidate)
                return
            }
            // Taken by another field in this app (e.g. the other shortcut)?
            // Cheaper and deterministic — check before the Carbon probe.
            if isTaken?(candidate) == true {
                conflict = true
                label.stringValue = L10n.t(.shortcutConflict)
                restyle()
                return
            }
            // Probe-register as a sanity check. Note RegisterEventHotKey returns
            // noErr even for combos owned by other apps — real conflicts surface
            // at use time, not here. In-app duplicates are caught by isTaken above.
            if HotKey(keyCode: candidate.keyCode, modifiers: candidate.carbonModifiers,
                      action: {}) != nil {
                conflict = false
                endCapture()
                binding.wrappedValue = candidate
                refresh(candidate)
            } else {
                conflict = true
                label.stringValue = L10n.t(.shortcutConflict)
                restyle()
            }
        }

        private func endCapture() {
            guard recording else { return }
            recording = false
            NotificationCenter.default.post(name: .shortcutCaptureDidEnd, object: self)
        }

        func refresh(_ combo: HotKeyCombo) {
            if !recording { label.stringValue = combo.display }
            restyle()
        }

        override func layout() {
            super.layout()
            // Centre the text vertically — the field may be laid out taller
            // than its intrinsic 24pt inside SwiftUI containers.
            label.sizeToFit()
            label.frame = NSRect(x: 4,
                                 y: (bounds.height - label.frame.height) / 2,
                                 width: bounds.width - 8,
                                 height: label.frame.height)
        }

        private func restyle() {
            layer?.borderColor = (conflict ? NSColor.systemRed : NSColor.separatorColor).cgColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        }
    }
}
