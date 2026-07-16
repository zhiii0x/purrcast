import AppKit
import SwiftUI

/// Borderless floating card anchored under the status item — the CleanShot-style
/// main panel. Closes on outside click or Esc. Rebuilt on every show so SwiftUI
/// sizing and state stay fresh.
@MainActor
final class PanelController {
    private var panel: NSPanel?
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    let model = PanelModel()
    private let actions: PanelActions

    init(actions: PanelActions) {
        self.actions = actions
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func toggle(relativeTo button: NSStatusBarButton?) {
        if isVisible { close() } else { show(relativeTo: button) }
    }

    func show(relativeTo button: NSStatusBarButton?) {
        close()

        let host = NSHostingView(rootView: PanelView(model: model, actions: actions))
        host.frame.size = host.fittingSize

        let panel = KeyablePanel(contentRect: NSRect(origin: .zero, size: host.frame.size),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: host.frame.size))
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 14
        effect.layer?.masksToBounds = true
        effect.autoresizingMask = [.width, .height]
        host.autoresizingMask = [.width, .height]
        effect.addSubview(host)
        panel.contentView = effect

        panel.setFrameOrigin(origin(for: host.frame.size, under: button))
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel

        // Any click outside the panel closes it.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
        // Esc closes it.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.close()
                return nil
            }
            return event
        }
    }

    func close() {
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        panel?.orderOut(nil)
        panel = nil
    }

    /// Centred under the status-item button, clamped to the screen edge.
    private func origin(for size: NSSize, under button: NSStatusBarButton?) -> NSPoint {
        guard let button, let btnWindow = button.window,
              let screen = btnWindow.screen ?? NSScreen.main else {
            return .zero
        }
        let btnFrame = btnWindow.convertToScreen(button.convert(button.bounds, to: nil))
        var x = btnFrame.midX - size.width / 2
        let y = btnFrame.minY - size.height - 6
        let visible = screen.visibleFrame
        x = max(visible.minX + 8, min(x, visible.maxX - size.width - 8))
        return NSPoint(x: x, y: y)
    }
}

/// Borderless panels can't become key by default — but we need key status for
/// Esc handling and button clicks.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
