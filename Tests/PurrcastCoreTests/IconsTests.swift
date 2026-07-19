import Testing
import AppKit
@testable import PurrcastCore

private func hasVisiblePixels(_ image: NSImage) -> Bool {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff) else { return false }
    for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            if let c = rep.colorAt(x: x, y: y), c.alphaComponent > 0.1 { return true }
        }
    }
    return false
}

@Test func everyGlyphRenders() {
    for glyph in Icons.Glyph.allCases {
        let img = Icons.image(glyph, pointSize: 24, color: .black)
        #expect(img.size == NSSize(width: 24, height: 24))
        #expect(hasVisiblePixels(img), "empty glyph: \(glyph)")
    }
}

/// Guards the .destinationOut punch mechanism: the record glyph is a bullseye
/// whose gap ring (annulus between dot r=3.4 and hole r=4.6, centred at 12,12)
/// must be transparent. If punching broke (e.g. .sourceOver), the glyph would
/// render as a solid blob and the gap sample would turn opaque.
/// Rendered at 96pt: tiffRepresentation rasterises at 1x, and at 24pt the
/// 1.2-unit gap band is thinner than the anti-aliased edges around it — no
/// pixel reads fully transparent, so a strict alpha < 0.1 needs the finer grid.
@Test func recordGlyphHasPunchedRing() {
    let img = Icons.image(.record, pointSize: 96, color: .black)
    guard let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff) else {
        Issue.record("could not rasterise record glyph")
        return
    }

    /// Alpha at a 24-grid coordinate (grid and bitmap are both top-left origin).
    func alpha(atGrid gx: Double, _ gy: Double) -> CGFloat {
        let x = Int(gx / 24 * Double(rep.pixelsWide))
        let y = Int(gy / 24 * Double(rep.pixelsHigh))
        return rep.colorAt(x: x, y: y)?.alphaComponent ?? 0
    }

    #expect(alpha(atGrid: 12, 8) < 0.1, "gap ring (r=4 from centre) must be punched out")
    #expect(alpha(atGrid: 12, 12) > 0.5, "centre dot must be solid")
    #expect(alpha(atGrid: 12, 6) > 0.5, "outer ring (r=6) must be solid")
}

/// Orange-tabby pixels prove the PNG resource actually loaded — the code-drawn
/// fallback is monochrome black (idle) / red (recording), and red fails the
/// green-channel check.
private func hasOrangePixels(_ image: NSImage) -> Bool {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff) else { return false }
    for x in 0..<rep.pixelsWide {
        for y in 0..<rep.pixelsHigh {
            if let c = rep.colorAt(x: x, y: y), c.alphaComponent > 0.5,
               c.redComponent > 0.55,
               c.greenComponent > 0.35,
               c.blueComponent < c.redComponent - 0.2 {
                return true
            }
        }
    }
    return false
}

/// Status icons are the colored pixel-art tabby cat PNGs — neither state is a
/// template image (color must survive the menu bar).
@Test func statusIconStates() {
    let idle = Icons.statusIcon(recording: false)
    let rec = Icons.statusIcon(recording: true)
    #expect(!idle.isTemplate)
    #expect(!rec.isTemplate)
    #expect(hasVisiblePixels(idle) && hasVisiblePixels(rec))
    #expect(hasOrangePixels(idle), "idle should be the pixel cat, not the drawn fallback")
    #expect(hasOrangePixels(rec), "recording should be the pixel cat, not the drawn fallback")
    #expect(idle.tiffRepresentation != rec.tiffRepresentation, "states must be visually distinct")
}

@Test func illustrationLoadsFromBundle() {
    let img = Icons.illustration(named: "cat-idle-large", height: 100)
    #expect(img != nil)
    #expect(img?.size.height == 100)
    #expect(Icons.illustration(named: "no-such-art", height: 100) == nil)
}
