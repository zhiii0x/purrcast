#!/usr/bin/env swift
// Renders README marketing assets from the real app icon + menu-bar cat
// frames: a logo, and a warm menu-bar "idle vs. recording" states strip.
// Output: Assets/logo.png, Assets/states.png
//
// Note: this repo's root already has an `Assets/` (capital A) folder holding
// the app icon — on the default case-insensitive APFS volume that IS the
// same directory as a lowercase `assets/`, so the rendered marketing images
// live there too instead of a separate `assets/` folder.
import AppKit

let menubar = "Sources/PurrcastCore/Resources"
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: a)
}
let cream = rgb(1.000, 0.965, 0.918)      // #FFF6EA
let creamDeep = rgb(0.976, 0.906, 0.816)  // #F9E7D0
let ink = rgb(0.286, 0.180, 0.106)        // warm ink brown, #492E1B
let barTop = rgb(0.145, 0.129, 0.114)     // near-black warm menu-bar top
let barBot = rgb(0.078, 0.067, 0.059)     // menu-bar bottom
let recRed = rgb(0.937, 0.267, 0.212)     // recording-red timer

func img(_ name: String) -> NSImage? { NSImage(contentsOfFile: "\(menubar)/\(name).png") }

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

// ---------- MENU BAR STATES ----------
render(780, 300, to: "Assets/states.png") {
    NSGradient(colors: [cream, creamDeep])?.draw(in: NSRect(x: 0, y: 0, width: 780, height: 300), angle: -90)

    let pillH: CGFloat = 40
    let iconH: CGFloat = 24
    let pad: CGFloat = 16

    func drawPill(cx: CGFloat, width: CGFloat, icon: String, timer: String?) {
        let rect = NSRect(x: cx - width / 2, y: 160, width: width, height: pillH)
        let pill = NSBezierPath(roundedRect: rect, xRadius: pillH / 2, yRadius: pillH / 2)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.20)
        sh.shadowBlurRadius = 12; sh.shadowOffset = NSSize(width: 0, height: -4); sh.set()
        barTop.setFill(); pill.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState(); pill.addClip()
        NSGradient(colors: [barTop, barBot])?.draw(in: rect, angle: -90)
        NSGraphicsContext.restoreGraphicsState()
        rgb(1, 1, 1, 0.08).setStroke(); pill.lineWidth = 1; pill.stroke()

        var x = rect.minX + pad
        if let cat = img(icon) {
            let w = iconH * cat.size.width / cat.size.height
            drawCat(cat, centerX: x + w / 2, centerY: rect.midY, height: iconH)
            x += w
        }
        if let timer {
            let s = NSAttributedString(string: timer, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold),
                .foregroundColor: recRed,
            ])
            let sz = s.size()
            s.draw(at: NSPoint(x: x + 7, y: rect.midY - sz.height / 2 + 1))
        }
    }

    // Widths hug their content, like a real compact menu-bar status item.
    let idleW: CGFloat = pad * 2 + iconH * 33 / 36
    let recW: CGFloat = pad * 2 + iconH * 39 / 36 + 7 + 44
    let idleCX: CGFloat = 220, recCX: CGFloat = 560

    drawPill(cx: idleCX, width: idleW, icon: "menubar-idle", timer: nil)
    drawPill(cx: recCX, width: recW, icon: "menubar-recording", timer: "0:42")

    text("idle", font: .systemFont(ofSize: 19, weight: .semibold), color: ink, centerX: idleCX, y: 100)
    text("recording", font: .systemFont(ofSize: 19, weight: .semibold), color: ink, centerX: recCX, y: 100)

    text("clicks while recording become auto-zoom punch-ins — baked in at render",
         font: .systemFont(ofSize: 14, weight: .medium), color: ink.withAlphaComponent(0.6),
         centerX: 390, y: 44)
}

print("done")
