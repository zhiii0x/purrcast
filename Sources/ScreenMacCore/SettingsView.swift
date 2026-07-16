import SwiftUI
import AppKit

extension Notification.Name {
    /// Posted while a ShortcutRecorderField is capturing so global hotkey
    /// registrations can be suspended — a registered Carbon hotkey would
    /// consume the keypress before the field's keyDown ever sees it.
    static let shortcutCaptureDidBegin = Notification.Name("ScreenMac.shortcutCaptureDidBegin")
    static let shortcutCaptureDidEnd = Notification.Name("ScreenMac.shortcutCaptureDidEnd")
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

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label { Text(L10n.t(.tabGeneral)) } icon: {
                    Image(nsImage: Icons.image(.tabGeneral, pointSize: 18)) } }
            recordingTab
                .tabItem { Label { Text(L10n.t(.tabRecording)) } icon: {
                    Image(nsImage: Icons.image(.tabRecording, pointSize: 18)) } }
            zoomTab
                .tabItem { Label { Text(L10n.t(.tabZoom)) } icon: {
                    Image(nsImage: Icons.image(.tabZoom, pointSize: 18)) } }
            shortcutsTab
                .tabItem { Label { Text(L10n.t(.tabShortcuts)) } icon: {
                    Image(nsImage: Icons.image(.tabShortcuts, pointSize: 18)) } }
        }
        .frame(width: 440)
        .padding(.bottom, 4)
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
        .padding(20)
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
        .padding(20)
    }

    private var shortcutsTab: some View {
        Form {
            LabeledContent(L10n.t(.shortcutRecord)) {
                ShortcutRecorderField(combo: $prefs.recordHotKey,
                                      isTaken: { $0 == prefs.manualZoomHotKey })
            }
            LabeledContent(L10n.t(.shortcutManualZoom)) {
                ShortcutRecorderField(combo: $prefs.manualZoomHotKey,
                                      isTaken: { $0 == prefs.recordHotKey })
            }
            Text(L10n.t(.shortcutFieldHint))
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(20)
    }

    // MARK: - Helpers

    private func sliderRow(_ label: String, _ value: Binding<Double>,
                           _ range: ClosedRange<Double>, display: String) -> some View {
        HStack {
            Text(label).frame(width: 90, alignment: .leading)
            Slider(value: value, in: range)
            Text(display).monospacedDigit()
                .frame(width: 48, alignment: .trailing)
                .foregroundStyle(.secondary)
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
            label.frame = bounds.insetBy(dx: 4, dy: 3)
        }

        private func restyle() {
            layer?.borderColor = (conflict ? NSColor.systemRed : NSColor.separatorColor).cgColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        }
    }
}
