import AppKit

/// Full-screen dimmed overlay that lets the user drag out a capture rectangle,
/// like the macOS screenshot crosshair. Returns the rect in main-screen points
/// (bottom-left origin), or nil if cancelled (Esc / tiny drag).
@MainActor
final class RegionSelector {
    private var window: NSWindow?
    private var completion: ((CGRect?) -> Void)?

    func begin(_ completion: @escaping (CGRect?) -> Void) {
        guard let screen = NSScreen.main else { completion(nil); return }
        self.completion = completion

        let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.onFinish = { [weak self] rect in self?.finish(rect) }

        let win = NSWindow(contentRect: screen.frame, styleMask: .borderless,
                           backing: .buffered, defer: false)
        win.isOpaque = false
        win.backgroundColor = .clear
        win.level = .screenSaver
        win.ignoresMouseEvents = false
        win.contentView = view
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        win.makeFirstResponder(view)
        self.window = win
    }

    private func finish(_ rect: CGRect?) {
        window?.orderOut(nil)
        window = nil
        completion?(rect)   // view coords on the main screen == main-display points
        completion = nil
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
