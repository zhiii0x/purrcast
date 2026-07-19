import AppKit

/// Code-drawn solid-rounded icon set — the app's visual identity. All glyphs are
/// designed on a flipped 24×24 grid; negative space is punched out with
/// .destinationOut so icons stay a single tintable silhouette.
enum Icons {
    enum Glyph: CaseIterable {
        case fullScreen, window, region, record, stop, sliders
        case tabGeneral, tabRecording, tabZoom, tabShortcuts
    }

    static func image(_ glyph: Glyph, pointSize: CGFloat = 24, color: NSColor = .labelColor) -> NSImage {
        NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: rect.width / 24, y: rect.height / 24)
            color.setFill()
            color.setStroke()
            draw(glyph)
            return true
        }
    }

    /// Menu-bar icon — the pixel-art tabby cat. Idle: cat profile. Recording:
    /// cat holding a camcorder. Colored PNGs, so neither state is a template
    /// image (the elapsed-timer text next to it stays red regardless).
    static func statusIcon(recording: Bool) -> NSImage {
        if let cat = pixelCat(named: recording ? "menubar-recording" : "menubar-idle") {
            return cat
        }
        // Fallback: code-drawn glyphs, e.g. if the resource bundle wasn't
        // copied next to a bare binary. Never crash over an icon.
        let img = image(recording ? .stop : .record, pointSize: 18,
                        color: recording ? .systemRed : .black)
        img.isTemplate = !recording
        return img
    }

    /// Loads a 36px-tall pixel-art PNG and sizes it to 18pt for the menu bar
    /// (width proportional; the @2x pixels carry the retina detail).
    private static func pixelCat(named name: String) -> NSImage? {
        guard let url = resourceBundle?.url(forResource: name, withExtension: "png"),
              let img = NSImage(contentsOf: url),
              let rep = img.representations.first else { return nil }
        let height: CGFloat = 18
        img.size = NSSize(width: height * CGFloat(rep.pixelsWide) / CGFloat(rep.pixelsHigh),
                          height: height)
        img.isTemplate = false
        return img
    }

    /// Full-size illustration art from the resource bundle (onboarding pages).
    /// Returns nil instead of crashing when the bundle or file is missing.
    static func illustration(named name: String, height: CGFloat) -> NSImage? {
        guard let url = resourceBundle?.url(forResource: name, withExtension: "png"),
              let img = NSImage(contentsOf: url),
              let rep = img.representations.first else { return nil }
        img.size = NSSize(width: height * CGFloat(rep.pixelsWide) / CGFloat(rep.pixelsHigh),
                          height: height)
        return img
    }

    /// SPM resource bundle, resolved with the same candidates as the generated
    /// `Bundle.module` accessor but without its fatalError — a missing bundle
    /// degrades to the drawn glyphs instead of crashing the app.
    private static let resourceBundle: Bundle? = {
        let bundleName = "Purrcast_PurrcastCore.bundle"
        let candidates: [URL?] = [
            Bundle.main.resourceURL,
            Bundle(for: BundleFinder.self).resourceURL,
            Bundle.main.bundleURL,
            // swift test: the bundle sits NEXT TO the .xctest bundle in .build/<config>/.
            Bundle(for: BundleFinder.self).bundleURL.deletingLastPathComponent(),
        ]
        for candidate in candidates {
            if let url = candidate?.appendingPathComponent(bundleName),
               let bundle = Bundle(url: url) {
                return bundle
            }
        }
        return nil
    }()

    private final class BundleFinder {}

    // MARK: - Drawing (24×24 flipped grid)

    private static func draw(_ glyph: Glyph) {
        switch glyph {
        case .fullScreen:
            rounded(3, 4, 18, 13, r: 3)
            bar(8, 19, 8, 2.4)

        case .window:
            rounded(3, 4, 18, 16, r: 3)
            punch(NSBezierPath(rect: NSRect(x: 3, y: 8.4, width: 18, height: 1.6)))

        case .region:
            // Four corner brackets + centre square.
            bar(4, 4, 2.6, 6);     bar(4, 4, 6, 2.6)        // top-left
            bar(17.4, 4, 2.6, 6);  bar(14, 4, 6, 2.6)       // top-right
            bar(4, 14, 2.6, 6);    bar(4, 17.4, 6, 2.6)     // bottom-left
            bar(17.4, 14, 2.6, 6); bar(14, 17.4, 6, 2.6)    // bottom-right
            rounded(9.5, 9.5, 5, 5, r: 1.2)

        case .record:
            // Donut ring + solid centre dot.
            // Bullseye: hole r=4.6 vs dot r=3.4 leaves the 1.2-unit gap ring — keep the two radii in sync if tweaked.
            oval(4, 4, 16, 16)
            punch(NSBezierPath(ovalIn: NSRect(x: 7.4, y: 7.4, width: 9.2, height: 9.2)))
            oval(8.6, 8.6, 6.8, 6.8)

        case .stop:
            rounded(5, 5, 14, 14, r: 3.5)

        case .sliders:
            for (y, knobX): (CGFloat, CGFloat) in [(6.2, 9.5), (10.7, 15.0), (15.2, 8.0)] {
                bar(4, y, 16, 2.6)
                let cy = y + 1.3
                punch(NSBezierPath(ovalIn: NSRect(x: knobX - 2.6, y: cy - 2.6, width: 5.2, height: 5.2)))
                oval(knobX - 1.6, cy - 1.6, 3.2, 3.2)
            }

        case .tabGeneral:
            rounded(4, 4, 16, 16, r: 5)
            punch(NSBezierPath(ovalIn: NSRect(x: 8, y: 8, width: 8, height: 8)))
            oval(10, 10, 4, 4)

        case .tabRecording:
            draw(.record)

        case .tabZoom:
            // Magnifier ring with a "+" inside and a 45° handle.
            oval(4, 4, 13, 13)
            punch(NSBezierPath(ovalIn: NSRect(x: 6.6, y: 6.6, width: 7.8, height: 7.8)))
            bar(8.3, 9.7, 4.4, 1.6)
            bar(9.7, 8.3, 1.6, 4.4)
            let handle = NSBezierPath()
            handle.move(to: NSPoint(x: 15.4, y: 15.4))
            handle.line(to: NSPoint(x: 19.4, y: 19.4))
            handle.lineWidth = 2.6
            handle.lineCapStyle = .round
            handle.stroke()

        case .tabShortcuts:
            rounded(4, 4, 16, 16, r: 3.5)
            punch(NSBezierPath(rect: NSRect(x: 8, y: 9.2, width: 8, height: 1.8)))
            punch(NSBezierPath(rect: NSRect(x: 8, y: 13, width: 8, height: 1.8)))
        }
    }

    // MARK: - Primitives

    private static func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat) {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h),
                     xRadius: r, yRadius: r).fill()
    }

    /// Capsule bar (radius = half the short side).
    private static func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        rounded(x, y, w, h, r: min(w, h) / 2)
    }

    private static func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
        NSBezierPath(ovalIn: NSRect(x: x, y: y, width: w, height: h)).fill()
    }

    /// Erase `path` from what's been drawn so far (negative space).
    private static func punch(_ path: NSBezierPath) {
        guard let ctx = NSGraphicsContext.current else { return }
        let saved = ctx.compositingOperation
        ctx.compositingOperation = .destinationOut
        path.fill()
        ctx.compositingOperation = saved
    }
}
