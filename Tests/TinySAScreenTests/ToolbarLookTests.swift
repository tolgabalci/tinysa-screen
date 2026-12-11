import AppKit
import XCTest

@testable import TinySAScreen

/// The title bar's symbols in their ink: a see-through ink (a button that can't be used, a window behind) draws the
/// symbol fainter on what's under it. Laid over the symbol's own black instead, it came out darker: the Waterfall
/// button's symbol vanished in dark mode while a program had the tinySA, and in light mode no symbol dimmed at all.
@MainActor
final class ToolbarLookTests: XCTestCase {
  /// These are of the app's own look, with the ink and fills drawn by the app, whatever this Mac's is.
  private var look = false

  override func setUp() async throws {
    try await super.setUp()
    look = ToolbarLook.glass
    ToolbarLook.glass = false
  }

  override func tearDown() async throws {
    ToolbarLook.glass = look
    try await super.tearDown()
  }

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

  /// A view of one colour behind a button, as the title bar is.
  private final class Backdrop: NSView {
    var colour = NSColor.black
    override func draw(_ dirtyRect: NSRect) {
      colour.setFill()
      bounds.fill()
    }
  }

  /// The greys (0 to 255) inside an outlined button with its words and symbol (Waterfall's), as the title bar draws it
  /// in `look`: the commonest (its fill), the lightest and the darkest, 4 points in from its edges.
  private func outlinedGreys(_ look: NSAppearance.Name, on: Bool) throws -> (fill: Int, lightest: Int, darkest: Int) {
    let dark = [NSAppearance.Name.darkAqua, .vibrantDark].contains(look)
    let backdrop = Backdrop(frame: NSRect(x: 0, y: 0, width: 200, height: 40))
    backdrop.appearance = NSAppearance(named: look)
    backdrop.colour = NSColor(white: dark ? 0.2 : 0.92, alpha: 1)
    let button = ToolbarButton()
    button.title = "Waterfall"
    button.image = ToolbarLook.symbol("water.waves")
    button.imagePosition = .imageLeading
    button.font = ToolbarLook.font
    button.setButtonType(.pushOnPushOff)
    let item = OutlinedToolbarItem(button)
    backdrop.addSubview(item)
    button.state = on ? .on : .off
    button.isEnabled = false
    item.frame = NSRect(origin: NSPoint(x: 4, y: 4), size: item.fittingSize)
    backdrop.layoutSubtreeIfNeeded()
    let rep = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 80, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    rep.size = backdrop.bounds.size
    backdrop.displayIgnoringOpacity(backdrop.bounds, in: try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep)))
    var counts: [Int: Int] = [:]
    let place = item.frame.insetBy(dx: 4, dy: 4)
    for y in Int(place.minY * 2)..<Int(place.maxY * 2) {
      for x in Int(place.minX * 2)..<Int(place.maxX * 2) {
        let colour = try XCTUnwrap(rep.colorAt(x: x, y: rep.pixelsHigh - 1 - y)?.usingColorSpace(.deviceRGB))
        let grey = (colour.redComponent + colour.greenComponent + colour.blueComponent) / 3 * 255
        counts[Int(grey.rounded()), default: 0] += 1
      }
    }
    let fill = try XCTUnwrap(counts.max { $0.value < $1.value }?.key)
    return (fill, try XCTUnwrap(counts.keys.max()), try XCTUnwrap(counts.keys.min()))
  }

  /// A button with words that can't be used (Max Decay or Waterfall while a program holds the tinySA) draws them and
  /// its symbol fainter than its outline, on or off: lighter in dark mode, darker in light, in the title bar's vibrant
  /// looks too. With `tertiaryLabelColor`, a grey the vibrant looks mean to be blended, Waterfall on came out darker
  /// than its fill in dark mode, all but hidden.
  func testAnOutlinedButtonThatCantBeUsedDrawsFainterNotDarker() throws {
    for look in [NSAppearance.Name.darkAqua, .vibrantDark, .aqua, .vibrantLight] {
      let dark = [NSAppearance.Name.darkAqua, .vibrantDark].contains(look)
      for on in [false, true] {
        let greys = try outlinedGreys(look, on: on)
        let apart = dark ? greys.lightest - greys.fill : greys.fill - greys.darkest
        XCTAssertGreaterThanOrEqual(apart, 25, "\(look.rawValue), on \(on): \(greys)")
      }
    }
  }

  /// A button that's on has the Mac's accent and white words in the window in front, and the grey behind or out of
  /// reach.
  @MainActor
  func testAButtonThatIsOnHasTheAccentInFront() {
    let button = ToolbarButton()
    button.title = "Waterfall"
    button.setButtonType(.pushOnPushOff)
    let item = OutlinedToolbarItem(button)
    let was = ToolbarLook.drawnInFront
    defer { ToolbarLook.drawnInFront = was }
    ToolbarLook.drawnInFront = true
    XCTAssertFalse(item.accented)
    button.state = .on
    XCTAssertTrue(item.accented)
    XCTAssertEqual(ToolbarLook.ink(for: button, tint: Look.danger), Look.onAccent)
    button.isEnabled = false
    XCTAssertFalse(item.accented)
    XCTAssertEqual(ToolbarLook.ink(for: button, tint: nil), ToolbarLook.dimmedInk)
    button.isEnabled = true
    ToolbarLook.drawnInFront = false
    XCTAssertFalse(item.accented)
    XCTAssertGreaterThan(item.fill, 0)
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
