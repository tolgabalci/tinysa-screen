import AppKit
import XCTest

@testable import TinySAScreen

/// Over the system's glass the picture's pure black is drawn clear, for what's under the picture to show through, and
/// leaves every other pixel as it is: the traces, the grid, the text, the waterfall and its near blacks.
@MainActor
final class ClearBlackTests: XCTestCase {
  /// An opaque picture `width` wide and one row high, of these colours (red, green, blue).
  private func image(_ colours: [(UInt8, UInt8, UInt8)]) throws -> CGImage {
    var bytes: [UInt8] = []
    for colour in colours { bytes += [colour.0, colour.1, colour.2, 255] }
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: colours.count, height: 1, bitsPerComponent: 8, bytesPerRow: colours.count * 4,
        space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let data = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: bytes.count)
    for (i, byte) in bytes.enumerated() { data[i] = byte }
    return try XCTUnwrap(context.makeImage())
  }

  /// The pixels of `image` as red, green, blue and alpha.
  private func pixels(_ image: CGImage) throws -> [[UInt8]] {
    let context = try XCTUnwrap(
      CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let data = try XCTUnwrap(context.data).bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
    return (0..<image.width * image.height).map { i in (0..<4).map { data[i * 4 + $0] } }
  }

  func testPureBlackIsClearAndEveryOtherPixelIsAsItWas() throws {
    // Black, the trace's green, the grid's grey, the waterfall's dark blue, yellow, white, and a near black.
    let colours: [(UInt8, UInt8, UInt8)] = [
      (0, 0, 0), (0x41, 0xff, 0x41), (0x83, 0x81, 0x83), (0x00, 0x18, 0xa4), (0xff, 0xff, 0x00), (0xff, 0xff, 0xff),
      (0, 0, 1), (0, 0, 0),
    ]
    let cleared = try XCTUnwrap(ScreenView.clearingBlack(try image(colours)))
    XCTAssertEqual(cleared.width, colours.count)
    XCTAssertEqual(cleared.height, 1)
    let got = try pixels(cleared)
    XCTAssertEqual(got[0], [0, 0, 0, 0], "black is clear")
    XCTAssertEqual(got[7], [0, 0, 0, 0])
    for i in 1...6 {
      XCTAssertEqual(got[i], [colours[i].0, colours[i].1, colours[i].2, 255], "pixel \(i) is as it was, and opaque")
    }
  }

  /// Cleared from the picture's own bytes (1.8.0, a debug build's main thread spent most of its time clearing by
  /// drawing), the same as by drawing: pure black alone in macOS 26's look, under the frost's floor in the app's own.
  func testClearedFromItsBytesAsByDrawing() throws {
    var colours: [(UInt8, UInt8, UInt8)] = [(0, 0, 0), (19, 19, 19), (20, 0, 0), (0, 0, 1), (255, 255, 255)]
    var seed: UInt64 = 7
    for _ in 0..<200 {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      colours.append((UInt8(seed >> 56 & 0x3F), UInt8(seed >> 48 & 0x3F), UInt8(seed >> 40 & 0x3F)))
    }
    let picture = try image(colours)
    let exact = try XCTUnwrap(ScreenView.cleared(picture, floor: 0))
    XCTAssertEqual(try pixels(exact), try pixels(try XCTUnwrap(ScreenView.clearingBlackByDrawing(picture))))
    let frost = try XCTUnwrap(ScreenView.cleared(picture, floor: Frost.blackFloor))
    XCTAssertEqual(try pixels(frost), try pixels(try XCTUnwrap(Frost.withoutBlack(picture))))
    XCTAssertNotEqual(try pixels(exact), try pixels(frost), "near blacks kept by the first, cleared by the second")
  }

  /// The view shows the picture as it came until the look is asked for, clear black then, and as it came again after.
  func testTheViewShowsThePictureClearOnlyWhileAskedTo() throws {
    _ = NSApplication.shared
    let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 480, height: 320))
    let picture = try image([(0, 0, 0), (0x41, 0xff, 0x41)])
    view.show(picture)
    XCTAssertEqual(view.layer?.backgroundColor, NSColor.black.cgColor, "black beside the picture")
    view.blackIsClear = true
    XCTAssertEqual(view.layer?.backgroundColor?.alpha, 0, "the bands beside the picture clear too")
    view.blackIsClear = false
    XCTAssertEqual(view.layer?.backgroundColor, NSColor.black.cgColor)
  }
}
