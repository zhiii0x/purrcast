import Testing
import AppKit
@testable import ScreenMacCore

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

@Test func statusIconStates() {
    let idle = Icons.statusIcon(recording: false)
    let rec = Icons.statusIcon(recording: true)
    #expect(idle.isTemplate)
    #expect(!rec.isTemplate)
    #expect(hasVisiblePixels(idle) && hasVisiblePixels(rec))
}
