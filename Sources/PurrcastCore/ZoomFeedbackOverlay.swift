import AppKit
import QuartzCore

/// Live on-screen feedback while recording: an expanding ring where a click
/// keyframe was just logged, and a persistent "1.6×" badge while a manual
/// zoom is held. The overlay window is EXCLUDED from the capture filter
/// (`SCContentFilter(display:excludingWindows:)`), so the user sees the
/// feedback but the recording never does.
@MainActor
final class ZoomFeedbackOverlay {
    private var panel: NSPanel?
    private var view: FeedbackView?
    /// CG window number of the live overlay — the engine excludes it from the
    /// capture filter. nil while hidden.
    private(set) var windowNumber: Int?

    nonisolated init() {}

    /// Shows a transparent, click-through overlay covering `screenFrame`
    /// (global AppKit points). `area` is the captured rect — the manual-zoom
    /// badge pins to its top-right corner.
    func show(screenFrame: CGRect, area: CGRect) {
        hide()
        let v = FeedbackView(frame: NSRect(origin: .zero, size: screenFrame.size))
        v.areaLocal = area.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
        let p = NSPanel(contentRect: screenFrame,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .screenSaver
        p.ignoresMouseEvents = true
        p.hasShadow = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = v
        p.orderFrontRegardless()
        panel = p
        view = v
        windowNumber = p.windowNumber
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
        view = nil
        windowNumber = nil
    }

    /// Expanding ring at a global AppKit point — a keyframe was recorded there.
    func ripple(at globalPoint: CGPoint) {
        guard let panel, let view else { return }
        view.ripple(at: CGPoint(x: globalPoint.x - panel.frame.minX,
                                y: globalPoint.y - panel.frame.minY))
    }

    /// Shows the zoom factor at the captured area's top-right while a manual
    /// zoom is held; nil hides it.
    func setBadge(scale: Double?) {
        view?.setBadge(scale)
    }

    /// Badge origin: top-right inside the captured area, 12pt inset
    /// (bottom-left-origin view coordinates). Pure for testability.
    nonisolated static func badgeOrigin(area: CGRect, size: CGSize) -> CGPoint {
        CGPoint(x: area.maxX - size.width - 12, y: area.maxY - size.height - 12)
    }
}

private final class FeedbackView: NSView {
    var areaLocal: CGRect = .zero
    private let badge = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        badge.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        badge.textColor = .white
        badge.alignment = .center
        badge.wantsLayer = true
        badge.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        badge.layer?.cornerRadius = 6
        badge.layer?.masksToBounds = true
        badge.isHidden = true
        addSubview(badge)
    }
    required init?(coder: NSCoder) { nil }

    func ripple(at point: CGPoint) {
        guard let layer else { return }
        let radius: CGFloat = 16
        let ring = CAShapeLayer()
        ring.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius,
                                             width: radius * 2, height: radius * 2),
                           transform: nil)
        ring.position = point
        ring.fillColor = nil
        ring.strokeColor = NSColor.controlAccentColor.cgColor
        ring.lineWidth = 3
        ring.opacity = 0.9

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.35
        scale.toValue = 1.6
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.9
        fade.toValue = 0.0
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = 0.45
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)
        group.isRemovedOnCompletion = false
        group.fillMode = .forwards

        CATransaction.begin()
        CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
        layer.addSublayer(ring)
        ring.add(group, forKey: "ripple")
        CATransaction.commit()
    }

    func setBadge(_ scale: Double?) {
        guard let scale else { badge.isHidden = true; return }
        badge.stringValue = String(format: "%.1f×", scale)
        badge.sizeToFit()
        var frame = badge.frame
        frame.size.width += 12
        frame.size.height += 6
        frame.origin = ZoomFeedbackOverlay.badgeOrigin(area: areaLocal, size: frame.size)
        badge.frame = frame
        badge.isHidden = false
    }
}
