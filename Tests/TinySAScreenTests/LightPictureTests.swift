import AppKit
import ImageIO
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The analyzer's picture in light colours (`LightPicture`, `ScreenParts`), made by `WindowPicture` for the window in
/// the light look, from pictures of a real analyzer's screens.
final class LightPictureTests: XCTestCase {
  private func screen(_ name: String) throws -> Snapshot {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("TinySAKitTests/Fixtures/\(name).png")
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    return try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
  }

  /// The window's picture of `screen`, each pixel as red, green, blue and alpha (0xAABBGGRR).
  private func drawn(_ screen: Snapshot, light: Bool, by converter: WindowPicture = WindowPicture()) throws -> [UInt32] {
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let ready = try XCTUnwrap(
      converter.picture(try XCTUnwrap(screen.image()), in: space, clear: true, floor: Frost.blackFloor, light: light))
    return try pixels(ready)
  }

  private func pixels(_ ready: CGImage) throws -> [UInt32] {
    let data = try XCTUnwrap(ready.dataProvider?.data as Data?)
    return (0..<ready.width * ready.height).map { i in
      let (b, g, r, a) = (UInt32(data[i * 4]), UInt32(data[i * 4 + 1]), UInt32(data[i * 4 + 2]), UInt32(data[i * 4 + 3]))
      return r | g << 8 | b << 16 | a << 24
    }
  }

  private func hex(_ pixel: UInt32) -> UInt32 { (pixel & 0xFF) << 16 | pixel & 0xFF00 | pixel >> 16 & 0xFF }

  func testTheWaterfallIsFound() throws {
    for (name, rows) in [
      ("screen-915", 240..<311), ("screen-menu", 180..<311), ("screen-915-markers-trace2", 240..<311),
      ("screen-multi-band", 240..<311), ("screen-menu-trace", 240..<311), ("screen-915-no-waterfall", 0..<0),
      ("screen-measure-cp", 0..<0), ("screen-version", 0..<0),
    ] {
      let parts = ScreenParts(of: try screen(name))
      XCTAssertEqual(parts.waterfall, rows, name)
    }
    // A strong wideband signal across its newest row, yellow and white, is the waterfall's too.
    var wide = try screen("screen-915")
    for x in 30..<480 { wide.pixels[240 * 480 + x] = Snapshot.pixel(r: 255, g: 255, b: x % 2 == 0 ? 0x29 : 0xA4) }
    XCTAssertEqual(ScreenParts(of: wide).waterfall, 240..<311)
  }

  /// Under a menu the buttons keep the analyzer's colours, their black words opaque, and the frequency line's words are
  /// one colour from end to end: STOP runs on under the menu, and its part there came out garbled in a trial.
  func testAMenuKeepsItsColoursAndTheWordsUnderItAreWhole() throws {
    for name in ["screen-menu", "screen-menu-trace"] {
      let screen = try screen(name)
      let light = try drawn(screen, light: true)
      let buttons = ScreenParts(of: screen).plates
      XCTAssertFalse(buttons.isEmpty, name)
      for plate in buttons {
        for y in plate.rows {
          for x in plate.columns { XCTAssertEqual(light[y * 480 + x], screen.pixels[y * 480 + x] | 0xFF00_0000, "\(name) \(x),\(y)") }
        }
      }
      var words = 0
      for y in 312..<320 {
        for x in 130..<480 {
          let own = screen.pixels[y * 480 + x] & 0xFF_FFFF
          if own == 0xFF_FFFF { words += 1 }
          XCTAssertEqual(light[y * 480 + x], own == 0 ? 0 : 0xFF12_1212, "\(name) \(x),\(y)")
        }
      }
      XCTAssertGreaterThan(words, 300, name)
    }
  }

  func testAKeypadIsAsTheAnalyzerDrawsIt() throws {
    for name in ["screen-keypad-center", "screen-name-keyboard", "screen-browser"] {
      let screen = try screen(name)
      XCTAssertTrue(try drawn(screen, light: true) == screen.pixels.map { $0 | 0xFF00_0000 }, name)
    }
    // A form too, with the sheet around it.
    let form = try screen("screen-generator-form")
    let light = try drawn(form, light: true)
    XCTAssertEqual(light[100 * 480 + 10], 0)
    XCTAssertEqual(light[100 * 480 + 200], form.pixels[100 * 480 + 200] | 0xFF00_0000)
  }

  /// Every colour a real screen has outside its waterfall is still seen on the light sheet: words, traces and readouts at
  /// 3 to 1 or more, the grid fainter.
  func testWordsAndTracesReadOnTheSheet() throws {
    for name in ["screen-915", "screen-915-markers-trace2", "screen-measure-cp", "screen-multi-band", "screen-zero-span-menu"] {
      let screen = try screen(name)
      let parts = ScreenParts(of: screen)
      let light = try drawn(screen, light: true)
      var seen = Set<UInt32>()
      for y in 0..<320 where !parts.waterfall.contains(y) {
        for x in 0..<(parts.plates.isEmpty ? 480 : 400) where light[y * 480 + x] != 0 { seen.insert(hex(light[y * 480 + x])) }
      }
      for ink in seen where ink != 0xADADAD {  // the grid
        XCTAssertGreaterThanOrEqual(
          Look.contrast(LightPicture.nsColor(LightPicture.hex(ink)), Frost.lightSheet), 3, "\(name) \(String(ink, radix: 16))")
      }
    }
    for n in 0..<4 {
      let own = NSColor(srgbRed: [1, 0.25, 1, 1][n], green: [1, 1, 0, 0.25][n], blue: [0, 0.25, 1, 0.25][n], alpha: 1)
      XCTAssertEqual(LightPicture.ink(own), LightPicture.nsColor(LightPicture.traces[n]), "Trace \(n + 1), as its button's dot")
    }
  }

  /// The waterfall goes from near white to dark to red with the level: each step of the analyzer's own scale at least as
  /// strong as the one before.
  func testTheWaterfallsScaleKeepsItsOrder() {
    let own: [UInt32] = [
      0x000083, 0x0018A4, 0x0834BD, 0x0850D5, 0x1069E6, 0x2091FF, 0x62B2FF, 0xA4D2FF, 0xE6F2FF, 0xFFFFDE, 0xFFFF8B,
      0xFFFF18, 0xFFCA08, 0xFF8110, 0xFF5508, 0xFF2C00, 0xFF0C00,
    ]
    let strengths = own.compactMap { LightPicture.strength(LightPicture.hex($0)) }
    XCTAssertEqual(strengths.count, own.count)
    XCTAssertEqual(strengths, strengths.sorted())
    // Clear at the quietest, so what's behind shows there, and solid from where the blue is full.
    let drawn = own.map { LightPicture.waterfall(LightPicture.hex($0)) }
    XCTAssertLessThan(drawn[0].opacity, 0.01)
    XCTAssertEqual(drawn.map(\.opacity), drawn.map(\.opacity).sorted())
    XCTAssertEqual(drawn.filter { $0.opacity == 1 }.count, 10, "from light blue to red")
    for other: UInt32 in [0x838183, 0x00FF00, 0x18E200] {
      XCTAssertNil(LightPicture.strength(LightPicture.hex(other)), "a word or a grid dot in the waterfall's columns")
    }
  }

  /// Dark and light from one table, one after the other: dark is as it is with no light picture made before it.
  func testDarkIsAsItWasAfterLight() throws {
    let converter = WindowPicture()
    for name in ["screen-915", "screen-menu-trace"] {
      let screen = try screen(name)
      let before = try drawn(screen, light: false)
      XCTAssertFalse(try drawn(screen, light: true, by: converter) == before, name)
      XCTAssertTrue(try drawn(screen, light: false, by: converter) == before, name)
    }
  }

  /// A program's picture can be a PNG of any kind: with alpha, without it, with a palette. Each comes out light, the same
  /// as the analyzer's own, and so does one at twice the size.
  func testAProgramsPictureOfAnyLayoutIsLightToo() throws {
    let screen = try screen("screen-915")
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let own = try XCTUnwrap(screen.image())
    let wanted = try drawn(screen, light: true)
    func through(_ image: CGImage, _ light: Bool = true) throws -> CGImage? {
      WindowPicture().picture(image, in: space, clear: true, floor: Frost.blackFloor, light: light)
    }
    func redrawn(_ scale: Int, _ info: CGImageAlphaInfo) throws -> CGImage {
      let context = try XCTUnwrap(
        CGContext(
          data: nil, width: 480 * scale, height: 320 * scale, bitsPerComponent: 8, bytesPerRow: 0, space: space,
          bitmapInfo: info.rawValue))
      context.interpolationQuality = .none
      context.draw(own, in: CGRect(x: 0, y: 0, width: 480 * scale, height: 320 * scale))
      return try XCTUnwrap(context.makeImage())
    }
    func png(_ image: CGImage) throws -> CGImage {
      let data = NSMutableData()
      let file = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
      CGImageDestinationAddImage(file, image, nil)
      XCTAssertTrue(CGImageDestinationFinalize(file))
      let source = try XCTUnwrap(CGImageSourceCreateWithData(data, nil))
      return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
    // With a palette: each pixel the number of its colour.
    let colours = Array(Set(screen.pixels))
    XCTAssertLessThanOrEqual(colours.count, 256)
    let table = colours.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8 & 0xFF), UInt8($0 >> 16 & 0xFF)] }
    let places = Dictionary(uniqueKeysWithValues: colours.enumerated().map { ($1, UInt8($0)) })
    let palette = try XCTUnwrap(
      CGImage(
        width: 480, height: 320, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 480,
        space: try XCTUnwrap(CGColorSpace(indexedBaseSpace: space, last: colours.count - 1, colorTable: table)),
        bitmapInfo: [], provider: try XCTUnwrap(CGDataProvider(data: Data(screen.pixels.map { places[$0]! }) as CFData)),
        decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    for (name, image) in [
      ("with alpha", try redrawn(1, .premultipliedLast)), ("a PNG with alpha", try png(try redrawn(1, .premultipliedLast))),
      ("a PNG without", try png(own)), ("with a palette", palette), ("a PNG with a palette", try png(palette)),
    ] {
      XCTAssertTrue(try pixels(try XCTUnwrap(through(image), name)) == wanted, name)
    }
    let twice = try pixels(try XCTUnwrap(through(try redrawn(2, .premultipliedLast))))
    var off = 0
    for y in 0..<320 {
      for x in 0..<480 {
        let large: UInt32 = twice[2 * y * 960 + 2 * x]
        if large != wanted[y * 480 + x] { off += 1 }
      }
    }
    XCTAssertEqual(off, 0, "twice the size")
  }

  /// A picture of another kind, with more colours than the table has places, is left to Core Animation.
  func testAPictureOfManyColoursIsLeftAsItIs() throws {
    let many = Snapshot(width: 120, height: 100, pixels: (0..<12_000).map { UInt32($0) * 97 | 0xFF00_0000 })
    let image = try XCTUnwrap(many.image())
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let converter = WindowPicture()
    for light in [false, true] {
      XCTAssertNil(converter.picture(image, in: space, clear: true, floor: Frost.blackFloor, light: light))
    }
    XCTAssertEqual(converter.colours, 0)
  }

  /// A paused picture changes with the window's theme at once, and so does a trace's dot in the toolbar.
  @MainActor
  func testAPausedPictureFollowsTheTheme() throws {
    let glass = ToolbarLook.glass
    ToolbarLook.glass = false
    defer { ToolbarLook.glass = glass }
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
    (view.blackFloor, view.blackIsClear) = (Frost.blackFloor, true)
    let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = view
    window.appearance = NSAppearance(named: .darkAqua)
    view.show(try XCTUnwrap(try screen("screen-915").image()))
    func shown() throws -> Data? { try XCTUnwrap(view.pictureContents as! CGImage?).dataProvider?.data as Data? }
    let dark = try shown()
    window.appearance = NSAppearance(named: .aqua)
    XCTAssertNotEqual(try shown(), dark, "light at once, no new picture needed")
    window.appearance = NSAppearance(named: .darkAqua)
    XCTAssertEqual(try shown(), dark, "and back")

    // A picture that can't be light, a photo say, keeps its own colours in a light window, and its labels are dark.
    window.appearance = NSAppearance(named: .aqua)
    XCTAssertEqual(view.labelLook, .light)
    let photo = Snapshot(width: 120, height: 100, pixels: (0..<12_000).map { UInt32($0) * 97 | 0xFF00_0000 })
    view.show(try XCTUnwrap(photo.image()))
    XCTAssertEqual(view.labelLook, .dark)
    view.show(try XCTUnwrap(try screen("screen-915").image()))
    XCTAssertEqual(view.labelLook, .light)

    // One picture of the dot, drawn in either appearance.
    let dot = TraceController.glyph(1, on: true)
    for (name, wanted) in [
      (NSAppearance.Name.aqua, LightPicture.nsColor(LightPicture.traces[0])), (.darkAqua, TraceController.colours[0]),
      (.aqua, LightPicture.nsColor(LightPicture.traces[0])),
    ] {
      let context = try XCTUnwrap(
        CGContext(
          data: nil, width: 12, height: 20, bitsPerComponent: 8, bytesPerRow: 48,
          space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        dot.draw(in: NSRect(x: 0, y: 0, width: 12, height: 20))
        NSGraphicsContext.restoreGraphicsState()
      }
      let pixel = try XCTUnwrap(context.data).load(fromByteOffset: 10 * 48 + 6 * 4, as: UInt32.self)
      let seen = LightPicture.nsColor(LightPicture.hex(hex(pixel)))
      XCTAssertEqual(seen.redComponent, wanted.redComponent, accuracy: 0.03, "\(name.rawValue)")
      XCTAssertEqual(seen.greenComponent, wanted.greenComponent, accuracy: 0.03, "\(name.rawValue)")
    }
  }
}
