#if DEBUG
  import AppKit
  import XCTest

  @testable import TinySAScreen

  /// The README's pictures (Showcase): a window drawn whole without ever being shown.
  @MainActor
  final class ShowcasePictureTests: XCTestCase {
    /// A window that's never shown, pictured at two pixels a point as the screen shows it: the analyzer's pixels
    /// sharp, none smoothed into the next (a checkerboard of them stays black and white, magnified 5⅓ times), the
    /// corners cut round, the close button in its red; and the window still not shown.
    func testAWindowNeverShownIsPicturedAsTheScreenShowsIt() throws {
      let content = NSRect(x: 0, y: 0, width: 1280, height: 1280 * 2 / 3.0)
      let window = NSWindow(
        contentRect: content, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
        defer: false)
      let view = ScreenView(frame: content)
      window.contentView = view
      let board = try XCTUnwrap(
        CGContext(
          data: nil, width: 480, height: 320, bitsPerComponent: 8, bytesPerRow: 480 * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      let squares = try XCTUnwrap(board.data).bindMemory(to: UInt32.self, capacity: 480 * 320)
      for y in 0..<320 {
        for x in 0..<480 { squares[y * 480 + x] = (x + y) % 2 == 0 ? 0xFF00_0000 : 0xFFFF_FFFF }
      }
      view.show(try XCTUnwrap(board.makeImage()))

      let picture = try XCTUnwrap(Showcase.picture(of: window))
      let frame = try XCTUnwrap(window.contentView?.superview)
      XCTAssertEqual(picture.width, Int(frame.bounds.width) * 2)
      XCTAssertEqual(picture.height, Int(frame.bounds.height) * 2)
      let (width, height) = (picture.width, picture.height)
      let drawn = try XCTUnwrap(
        CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      drawn.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
      let pixels = try XCTUnwrap(drawn.data).bindMemory(to: UInt32.self, capacity: width * height)
      // Red, green, blue and alpha at x, y from the top left.
      func at(_ x: Int, _ y: Int) -> [Int] {
        let pixel = pixels[y * width + x]
        return [0, 8, 16, 24].map { Int(pixel >> UInt32($0) & 0xFF) }
      }

      // The middle of the screen, black and white only.
      var greyed = 0
      for y in stride(from: height / 3, to: height * 5 / 6, by: 3) {
        for x in stride(from: width / 6, to: width * 5 / 6, by: 3) where (11...244).contains(at(x, y)[0]) {
          greyed += 1
        }
      }
      XCTAssertEqual(greyed, 0, "the analyzer's pixels smoothed")
      XCTAssertEqual(at(0, 0)[3], 0, "the top left corner cut")
      XCTAssertEqual(at(width - 1, height - 1)[3], 0, "the bottom right corner cut")
      XCTAssertEqual(at(width / 2, 1)[3], 255, "the top edge whole between the corners")
      let close = try XCTUnwrap(window.standardWindowButton(.closeButton))
      let place = close.convert(close.bounds, to: frame)
      let red = at(Int(place.midX * 2), height - Int(place.midY * 2))
      XCTAssertGreaterThan(red[0], 200, "the close button red: \(red)")
      XCTAssertLessThan(red[1], 130, "the close button red: \(red)")
      XCTAssertFalse(window.isVisible, "never shown")
    }
  }
#endif
