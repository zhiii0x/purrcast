import CoreGraphics

/// Pure geometry for multi-display capture, kept free of AppKit/SCK types so
/// every mapping is unit-testable.
///
/// Two coordinate worlds meet here:
/// - AppKit global points: origin at the primary screen's bottom-left, y up.
///   Secondary screens can sit at negative coordinates.
/// - CG/SCK global points: origin at the primary screen's top-left, y down
///   (`CGDisplayBounds` / `SCDisplay.frame` space). `SCStreamConfiguration
///   .sourceRect` wants display-LOCAL points in this orientation.
enum RegionMath {
    struct Screen: Equatable {
        let id: UInt32
        let frame: CGRect     // AppKit global points
        let scale: CGFloat
    }
    struct Display: Equatable {
        let id: UInt32
        let frame: CGRect     // CG global points (top-left origin)
    }
    struct Resolved: Equatable {
        let displayID: UInt32
        let sourceRect: CGRect   // display-local points, top-left origin
        let scale: CGFloat
        let clipped: CGRect      // AppKit global rect actually captured
    }

    /// CG global rect (top-left origin, `SCContentFilter.contentRect` /
    /// `CGDisplayBounds` space) -> AppKit global rect. The flip is involutive.
    static func appKitRect(fromCG rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY,
               width: rect.width, height: rect.height)
    }

    /// Maps a global AppKit-points rect onto the single display that owns the
    /// largest part of it. The rect is clipped to that screen, so a selection
    /// straddling two displays captures its bigger side instead of failing.
    /// `primaryHeight` is the primary screen's height — the AppKit↔CG flip axis.
    static func resolve(rect: CGRect, screens: [Screen], displays: [Display],
                        primaryHeight: CGFloat) -> Resolved? {
        let candidates = screens.compactMap { screen -> (Screen, CGRect)? in
            let hit = screen.frame.intersection(rect)
            guard !hit.isNull, hit.width >= 1, hit.height >= 1 else { return nil }
            return (screen, hit)
        }
        guard let (screen, clipped) = candidates.max(by: {
            $0.1.width * $0.1.height < $1.1.width * $1.1.height
        }), let display = displays.first(where: { $0.id == screen.id }) else { return nil }

        // AppKit global (bottom-left origin) -> CG global (top-left origin),
        // then shift into the display's own coordinate space.
        let cg = CGRect(x: clipped.minX, y: primaryHeight - clipped.maxY,
                        width: clipped.width, height: clipped.height)
        return Resolved(displayID: screen.id,
                        sourceRect: cg.offsetBy(dx: -display.frame.minX,
                                                dy: -display.frame.minY),
                        scale: screen.scale,
                        clipped: clipped)
    }
}

/// The captured area in global AppKit points — lets ClickLogger turn a mouse
/// location into a normalized point of the recorded VIDEO, not of some screen.
struct CaptureSpace: Equatable {
    let area: CGRect

    /// Normalized top-left-origin position of `location` inside the captured
    /// area, or nil when the click landed outside the recording.
    func normalize(_ location: CGPoint) -> (x: Double, y: Double)? {
        guard area.width > 0, area.height > 0, area.contains(location) else { return nil }
        return (Double((location.x - area.minX) / area.width),
                Double(1.0 - (location.y - area.minY) / area.height))
    }

    /// Like `normalize`, but clamps outside locations to the nearest edge —
    /// manual zoom must always emit a keyframe so zin/zout stay paired.
    func normalizeClamped(_ location: CGPoint) -> (x: Double, y: Double) {
        let x = min(max(location.x, area.minX), area.maxX)
        let y = min(max(location.y, area.minY), area.maxY)
        return (Double((x - area.minX) / max(area.width, 1)),
                Double(1.0 - (y - area.minY) / max(area.height, 1)))
    }
}
