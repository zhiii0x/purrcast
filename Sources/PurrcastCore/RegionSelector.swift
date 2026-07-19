import AppKit

/// Dimmed drag-to-select overlay covering EVERY display, like the macOS
/// screenshot crosshair. Returns the selected rect in GLOBAL AppKit points
/// (bottom-left origin of the primary screen), or nil if cancelled
/// (Esc / tiny drag).
///
/// Non-activating panels keep the current Space untouched (activating the app
/// could yank the user to another desktop) and still show over full-screen
/// apps via `.fullScreenAuxiliary`.
@MainActor
final class RegionSelector {
    private var panels: [NSPanel] = []
    private var completion: ((CGRect?) -> Void)?
    private var keyMonitor: Any?

    func begin(_ completion: @escaping (CGRect?) -> Void) {
        guard panels.isEmpty, !NSScreen.screens.isEmpty else { completion(nil); return }
        self.completion = completion

        for screen in NSScreen.screens {
            let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.onFinish = { [weak self] local in
                // Window-local -> global AppKit points.
                self?.finish(local?.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY))
            }
            let panel = SelectionPanel(contentRect: screen.frame,
                                       styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .screenSaver
            panel.ignoresMouseEvents = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = view
            panels.append(panel)
        }
        // Key status goes to the panel under the cursor so Esc lands with us
        // immediately; clicking any other overlay makes that one key.
        let mouse = NSEvent.mouseLocation
        for (screen, panel) in zip(NSScreen.screens, panels) {
            if NSMouseInRect(mouse, screen.frame, false) {
                panel.makeKeyAndOrderFront(nil)
            } else {
                panel.orderFrontRegardless()
            }
        }
        // Esc cancels no matter which overlay is key.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.finish(nil); return nil }
            return event
        }
    }

    private func finish(_ rect: CGRect?) {
        guard completion != nil else { return }   // both a view and Esc can race here
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panels.forEach { $0.orderOut(nil) }
        panels = []
        let done = completion
        completion = nil
        done?(rect)
    }

    /// Borderless windows refuse key status by default — without this, Esc
    /// (keyDown) never reaches the overlay.
    private final class SelectionPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    // MARK: - Selection view

    private final class SelectionView: NSView {
        var onFinish: ((CGRect?) -> Void)?
        private var start: NSPoint?
        private var current: NSPoint?

        override var acceptsFirstResponder: Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeKey()   // pull key status to the display being dragged on
            start = convert(event.locationInWindow, from: nil)
            current = start
            needsDisplay = true
        }
        override func mouseDragged(with event: NSEvent) {
            current = convert(event.locationInWindow, from: nil)
            needsDisplay = true
        }
        override func mouseUp(with event: NSEvent) {
            if let r = selectionRect(), r.width >= 8, r.height >= 8 {
                onFinish?(r)
            } else {
                onFinish?(nil)
            }
        }
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { onFinish?(nil) }   // Esc
        }

        private func selectionRect() -> CGRect? {
            guard let s = start, let c = current else { return nil }
            return CGRect(x: min(s.x, c.x), y: min(s.y, c.y),
                          width: abs(s.x - c.x), height: abs(s.y - c.y))
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.black.withAlphaComponent(0.28).setFill()
            bounds.fill()
            guard let rect = selectionRect() else { return }
            // Punch a transparent hole so the user sees exactly what will be captured.
            rect.fill(using: .clear)
            NSColor.controlAccentColor.setStroke()
            let path = NSBezierPath(rect: rect)
            path.lineWidth = 2
            path.stroke()

            // Size readout.
            let label = "\(Int(rect.width)) × \(Int(rect.height))"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: NSColor.white
            ]
            let size = label.size(withAttributes: attrs)
            let pt = NSPoint(x: rect.minX, y: rect.maxY + 6)
            NSColor.black.withAlphaComponent(0.6).setFill()
            NSRect(x: pt.x - 4, y: pt.y - 2, width: size.width + 8, height: size.height + 4).fill()
            label.draw(at: pt, withAttributes: attrs)
        }
    }
}
