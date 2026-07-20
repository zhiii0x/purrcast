import AppKit
import CoreMedia

/// Records left-mouse-down locations during a capture so the zoom pass can
/// automatically punch in on whatever the user clicked — the core Cap-style move.
///
/// Uses a global NSEvent monitor, which (unlike a CGEvent tap) needs no
/// Accessibility / Input-Monitoring permission for mouse events.
final class ClickLogger {

    struct Keyframe: Codable {
        let time: Double      // seconds from recording start
        let x: Double         // normalized 0...1 (screen space, top-left origin)
        let y: Double
        /// nil / "click" = transient auto-zoom; "zin"/"zout" = sustained manual
        /// zoom toggled by hotkey.
        var kind: String?
        // Post-edit overrides (Zoom editor). All optional so legacy sidecars
        // decode unchanged and old builds ignore edited files gracefully.
        var enabled: Bool?    // nil = true
        var scale: Double?    // nil = global Preferences.zoomScale at render
        var hold: Double?     // nil = global Preferences.zoomHold; clicks only

        var isEnabled: Bool { enabled ?? true }

        init(time: Double, x: Double, y: Double, kind: String? = nil,
             enabled: Bool? = nil, scale: Double? = nil, hold: Double? = nil) {
            self.time = time; self.x = x; self.y = y; self.kind = kind
            self.enabled = enabled; self.scale = scale; self.hold = hold
        }
    }

    private var monitor: Any?
    private var keyframes: [Keyframe] = []
    private var startHost: CMTime = .zero
    private var wallStart: Date?
    private var manualZoomedIn = false
    /// Captured area in global AppKit points. nil (window capture) falls back
    /// to normalizing over the cursor's screen.
    private var space: CaptureSpace?
    /// Fired (on the main thread — both event sources deliver there) whenever
    /// a keyframe is actually recorded: (global AppKit location, kind).
    /// Drives the live feedback overlay; dropped clicks fire nothing.
    var onKeyframe: ((CGPoint, String) -> Void)?

    func start(space: CaptureSpace? = nil) {
        keyframes.removeAll()
        manualZoomedIn = false
        wallStart = Date()
        self.space = space
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            self?.record(event)
        }
    }

    /// Called by the zoom hotkey during recording: first press zooms in on the
    /// cursor and stays there; next press zooms back out.
    func toggleManualZoom() {
        guard let wallStart else { return }
        let t = Date().timeIntervalSince(wallStart)
        let loc = NSEvent.mouseLocation
        // Clamp rather than drop: zin/zout must stay paired even if the cursor
        // sits outside the captured area at toggle time.
        let (nx, ny) = space.map { $0.normalizeClamped(loc) } ?? normalizedCursor()
        manualZoomedIn.toggle()
        let kind = manualZoomedIn ? "zin" : "zout"
        keyframes.append(Keyframe(time: t, x: nx, y: ny, kind: kind))
        onKeyframe?(loc, kind)
    }

    /// Anchor the timeline to the first video PTS so click times line up with frames.
    func markStart(_ pts: CMTime) {
        startHost = pts
        wallStart = Date()
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func record(_ event: NSEvent) {
        guard let wallStart else { return }
        let t = Date().timeIntervalSince(wallStart)
        let loc = NSEvent.mouseLocation
        let nx: Double, ny: Double
        if let space {
            // Clicks outside the captured area would zoom the video toward
            // nothing — skip them entirely.
            guard let n = space.normalize(loc) else { return }
            (nx, ny) = n
        } else {
            (nx, ny) = normalizedCursor()
        }
        keyframes.append(Keyframe(time: t, x: nx, y: ny, kind: "click"))
        onKeyframe?(loc, "click")
    }

    /// Current cursor as a top-left-origin 0...1 point on its screen.
    private func normalizedCursor() -> (Double, Double) {
        let loc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(loc, $0.frame, false) }
            ?? NSScreen.main
        guard let frame = screen?.frame else { return (0.5, 0.5) }
        let nx = (loc.x - frame.minX) / frame.width
        let ny = 1.0 - (loc.y - frame.minY) / frame.height
        return (Double(nx), Double(ny))
    }

    func write(besideRecording url: URL, recordingStart: CMTime) {
        let sidecar = url.deletingPathExtension().appendingPathExtension("zoom.json")
        do {
            let data = try JSONEncoder().encode(keyframes)
            try data.write(to: sidecar)
            NSLog("[Purrcast] wrote \(keyframes.count) zoom keyframes -> \(sidecar.lastPathComponent)")
        } catch {
            NSLog("[Purrcast] failed to write zoom keyframes: \(error)")
        }
    }
}
