#!/usr/bin/env swift
// Renders README marketing assets from the real app icon + full-size cat
// art: a logo, and a warm "idle vs. recording" states strip.
// Output: Assets/logo.png, Assets/states.png
//
// Note: this repo's root already has an `Assets/` (capital A) folder holding
// the app icon — on the default case-insensitive APFS volume that IS the
// same directory as a lowercase `assets/`, so the rendered marketing images
// live there too instead of a separate `assets/` folder.
import AppKit

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}
let cream = rgb(1.000, 0.965, 0.918)      // #FFF6EA
let creamDeep = rgb(0.976, 0.906, 0.816)  // #F9E7D0
let ink = rgb(0.286, 0.180, 0.106)        // warm ink brown, #492E1B
let recRed = rgb(0.937, 0.267, 0.212)     // recording-red timer

func render(_ w: CGFloat, _ h: CGFloat, scale: CGFloat = 2, to path: String, draw: () -> Void) {
    let pxW = Int(w * scale), pxH = Int(h * scale)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pxW, pixelsHigh: pxH,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: CGFloat(pxW), height: CGFloat(pxH))
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = g
    g.cgContext.scaleBy(x: scale, y: scale)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try? FileManager.default.createDirectory(atPath: "Assets", withIntermediateDirectories: true)
    if let d = rep.representation(using: .png, properties: [:]) {
        try? d.write(to: URL(fileURLWithPath: path)); print("→ \(path) (\(pxW)×\(pxH))")
    }
}

func text(_ s: String, font: NSFont, color: NSColor, centerX: CGFloat, y: CGFloat) {
    let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
    let sz = str.size()
    str.draw(at: NSPoint(x: centerX - sz.width / 2, y: y))
}
func drawCat(_ image: NSImage, centerX: CGFloat, centerY: CGFloat, height: CGFloat) {
    NSGraphicsContext.current?.imageInterpolation = .none   // crisp pixel art
    let w = height * image.size.width / image.size.height
    image.draw(in: NSRect(x: centerX - w / 2, y: centerY - height / 2, width: w, height: height),
               from: .zero, operation: .sourceOver, fraction: 1)
}

// ---------- LOGO ----------
// The app icon is already a finished piece of art (Assets/AppIcon.icns) —
// unlike Whispurr's composed card-on-cat logo, we just render it straight
// into a 150pt-square rep at 2x, matching Whispurr's <img width="150"> sizing.
render(150, 150, to: "Assets/logo.png") {
    if let icon = NSImage(contentsOfFile: "Assets/AppIcon.icns") {
        icon.draw(in: NSRect(x: 0, y: 0, width: 150, height: 150),
                   from: .zero, operation: .sourceOver, fraction: 1)
    }
}

// ---------- IDLE / RECORDING STATES ----------
// Full-size cat art (Assets/cat-*-large.png, 480px tall from make-icons.py).
// Cats draw at 240pt so the 2x raster hits the source pixels 1:1 — no resample.
render(820, 440, to: "Assets/states.png") {
    NSGradient(colors: [cream, creamDeep])?.draw(in: NSRect(x: 0, y: 0, width: 820, height: 440), angle: -90)

    let catH: CGFloat = 240
    let catY: CGFloat = 272

    func ground(cx: CGFloat, w: CGFloat) {
        let shadow = NSBezierPath(ovalIn: NSRect(x: cx - w / 2, y: catY - catH / 2 - 12, width: w, height: 26))
        ink.withAlphaComponent(0.10).setFill(); shadow.fill()
    }

    if let cat = NSImage(contentsOfFile: "Assets/cat-idle-large.png") {
        let w = catH * cat.size.width / cat.size.height
        ground(cx: 215, w: w * 0.85)
        drawCat(cat, centerX: 215, centerY: catY, height: catH)
    }
    if let cat = NSImage(contentsOfFile: "Assets/cat-recording-large.png") {
        let w = catH * cat.size.width / cat.size.height
        ground(cx: 565, w: w * 0.85)
        drawCat(cat, centerX: 565, centerY: catY, height: catH)
        let s = NSAttributedString(string: "0:42", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 26, weight: .bold),
            .foregroundColor: recRed,
        ])
        s.draw(at: NSPoint(x: 565 + w / 2 + 14, y: catY + catH / 2 - 56))
    }

    text("idle", font: .systemFont(ofSize: 20, weight: .semibold), color: ink, centerX: 215, y: 96)
    text("recording", font: .systemFont(ofSize: 20, weight: .semibold), color: ink, centerX: 565, y: 96)

    text("clicks while recording become auto-zoom punch-ins — baked in at render",
         font: .systemFont(ofSize: 14, weight: .medium), color: ink.withAlphaComponent(0.6),
         centerX: 410, y: 44)
}

print("done")
