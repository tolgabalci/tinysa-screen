import AppKit
import XCTest

@testable import TinySAScreen

/// The title bar's symbols in their ink: a see-through ink (a button that can't be used, a window behind) draws the
/// symbol fainter on what's under it. Laid over the symbol's own black instead, it came out darker: the Waterfall
/// button's symbol vanished in dark mode while a program had the tinySA, and in light mode no symbol dimmed at all.
@MainActor
final class ToolbarLookTests: XCTestCase {
  /// The grey (0 to 255) a symbol filling its square comes out in, tinted `ink` and drawn over `background`.
  private func grey(_ ink: NSColor, over background: NSColor) throws -> Double {
    let symbol = try XCTUnwrap(NSImage(systemSymbolName: "square.fill", accessibilityDescription: nil))
    XCTAssertTrue(symbol.isTemplate)
    let rep = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let whole = NSRect(x: 0, y: 0, width: 40, height: 40)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    background.setFill()
    whole.fill()
    tinted(symbol, ink).draw(in: whole)
    NSGraphicsContext.restoreGraphicsState()
    let middle = try XCTUnwrap(rep.colorAt(x: 20, y: 20)?.usingColorSpace(.deviceRGB))
    return (middle.redComponent * 255).rounded()
  }

  private func device(_ white: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(deviceRed: white, green: white, blue: white, alpha: alpha)
  }

  func testASeeThroughInkDrawsTheSymbolFainterNotDarker() throws {
    // Dark mode's dimmed ink, white a quarter seen, over a mid grey: lighter than the grey, not near black.
    XCTAssertEqual(try grey(device(1, 0.25), over: device(0.5)), 160, accuracy: 4)
    // Light mode's, black half seen, over white: a mid grey, not black.
    XCTAssertEqual(try grey(device(0, 0.5), over: device(1)), 128, accuracy: 4)
    // A solid ink stays solid.
    XCTAssertEqual(try grey(device(1), over: device(0)), 255, accuracy: 2)
    XCTAssertEqual(try grey(device(0), over: device(1)), 0, accuracy: 2)
  }
}
