import CoreGraphics

/// Pure geometry for the studio's live zoom preview. Focus coordinates are
/// normalized with a TOP-LEFT origin (matching keyframes / ZoomRenderer).
enum StudioPreviewMath {
    /// Aspect-fit rect of `video` centred inside `container` (points).
    static func aspectFitRect(video: CGSize, in container: CGSize) -> CGRect {
        guard video.width > 0, video.height > 0,
              container.width > 0, container.height > 0 else { return .zero }
        let scale = min(container.width / video.width, container.height / video.height)
        let size = CGSize(width: video.width * scale, height: video.height * scale)
        return CGRect(x: (container.width - size.width) / 2,
                      y: (container.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    /// Fixed-point zoom transform for a BOTTOM-LEFT-origin layer of `layerSize`:
    /// keeps the focus pixel fixed while scaling — the same geometry
    /// ZoomRenderer bakes into the export (which works in top-left coords;
    /// the y flip here converts).
    static func zoomTransform(scale: CGFloat, focus: CGPoint,
                              layerSize: CGSize) -> CGAffineTransform {
        guard scale != 1.0 else { return .identity }
        let px = focus.x * layerSize.width
        let py = (1 - focus.y) * layerSize.height
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                 tx: (1 - scale) * px, ty: (1 - scale) * py)
    }

    /// One exponential-smoothing step toward the target — the renderer's
    /// per-sample lerp, reused so the live preview eases identically.
    static func smoothStep(current: CGFloat, target: CGFloat,
                           smoothing: CGFloat) -> CGFloat {
        current + (target - current) * smoothing
    }
}

/// Pure layout for the studio timeline.
enum StudioTimelineMath {
    /// (offset, width) of a segment as fractions of the total duration.
    /// Click blocks span their hold window; manual blocks run start→end
    /// (or to the end of the clip when unclosed). Tiny blocks get a floor
    /// so they stay visible and clickable.
    static func blockFraction(start: Double, end: Double?, hold: Double,
                              kind: ZoomSegment.Kind,
                              duration: Double) -> (x: Double, w: Double) {
        guard duration > 0 else { return (0, 0) }
        let s = max(0, min(start, duration))
        let e: Double
        switch kind {
        case .click:  e = min(s + max(hold, 0.15), duration)
        case .manual: e = min(end ?? duration, duration)
        }
        let x = s / duration
        let w = max(min(max((e - s) / duration, 0.008), max(1 - x, 0)), 0.001)
        // The visibility floor wins over the track-end clamp: shift the block
        // left instead of shrinking it, so x + w never exceeds 1.
        return (min(x, 1 - w), w)
    }

    /// Ruler mark spacing (seconds) aiming for ~5–8 marks.
    static func rulerStep(duration: Double) -> Double {
        let candidates: [Double] = [1, 2, 5, 10, 15, 30, 60, 120, 300]
        for c in candidates where duration / c <= 8 { return c }
        return 600
    }

    /// Union of possibly-overlapping time intervals: sorted, coalesced
    /// (touching intervals merge), degenerate (end <= start) dropped.
    static func mergedIntervals(_ intervals: [(start: Double, end: Double)])
        -> [(start: Double, end: Double)] {
        let sorted = intervals.filter { $0.end > $0.start }
            .sorted { $0.start < $1.start }
        var out: [(start: Double, end: Double)] = []
        for iv in sorted {
            if var last = out.last, iv.start <= last.end {
                last.end = max(last.end, iv.end)
                out[out.count - 1] = last
            } else {
                out.append(iv)
            }
        }
        return out
    }
}
