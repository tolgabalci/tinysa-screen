import XCTest

@testable import TinySAKit

/// The analyzer's screen found in a GIF that has room for labels above it (`ThumbnailPicture.room`): the small picture
/// shows the same part of the screen however much room, whatever caption is under it and at one or two pixels a pixel.
final class ThumbnailRoomTests: XCTestCase {
  /// Rows of one colour, `count` of the analyzer's at `scale`.
  private func rows(_ count: Int, scale: Int, grey: UInt8 = 0) -> [UInt8] {
    [UInt8](repeating: grey, count: 480 * scale * count * scale * 4)
  }

  /// A fixture's screen at `scale`, red, green, blue and a fourth byte a pixel.
  private func screen(_ name: String, scale: Int) throws -> [UInt8] {
    let screen = try Fixture.screen(name + ".png")
    XCTAssertEqual(screen.width, 480)
    var bytes: [UInt8] = []
    bytes.reserveCapacity(480 * 320 * scale * scale * 4)
    for y in 0..<320 {
      var row: [UInt8] = []
      for x in 0..<480 {
        let (r, g, b) = Snapshot.rgb(screen.pixels[y * 480 + x])
        for _ in 0..<scale { row += [UInt8(r), UInt8(g), UInt8(b), 255] }
      }
      for _ in 0..<scale { bytes += row }
    }
    return bytes
  }

  /// The room above the picture, black with a label's box and white words in it.
  private func room(_ count: Int, scale: Int) -> [UInt8] {
    var bytes = rows(count, scale: scale)
    let width = 480 * scale
    guard count >= 8 else { return bytes }
    func set(_ x: Int, _ y: Int, _ colour: [UInt8]) {
      let i = (y * width + x) * 4
      if i + 3 < bytes.count { bytes.replaceSubrange(i..<i + 3, with: colour) }
    }
    for y in [2 * scale, (count - 2) * scale] {
      for x in 100 * scale..<140 * scale { set(x, y, [198, 100, 20]) }
      for x in stride(from: 104 * scale, to: 136 * scale, by: 2) { set(x, y + 2 * scale, [200, 200, 200]) }
    }
    return bytes
  }

  private func frame(_ bytes: [UInt8], scale: Int) -> ThumbnailPicture.Pixels {
    ThumbnailPicture.Pixels(width: 480 * scale, height: bytes.count / (480 * scale * 4), rgba: bytes)
  }

  func testTheScreenIsFoundUnderAnyRoomAndOverAnyCaption() throws {
    // The three sizes of waterfall, none, and a menu over the graph.
    let names = [
      "screen-915", "screen-915-big", "screen-915-waterfall-biggest", "screen-915-no-waterfall", "screen-menu",
    ]
    for name in names {
      for scale in [1, 2] {
        let screen = try screen(name, scale: scale)
        let plain = try XCTUnwrap(ThumbnailPicture.crop(of: frame(screen, scale: scale)))
        XCTAssertEqual(plain.y, 0)
        XCTAssertEqual(plain.waterfallTop == nil, name.hasSuffix("no-waterfall"), name)
        // None, a little, as much as a caption's one line or two, and one to three rows of room.
        for room in [0, 5, 16, 30, 32, 47, 60, 90] {
          for caption in [0, 16, 32] {
            let under = rows(caption, scale: scale, grey: 20)
            let tall = frame(self.room(room, scale: scale) + screen + under, scale: scale)
            var wanted = plain
            wanted.y = room * scale
            wanted.waterfallTop = plain.waterfallTop.map { $0 + room * scale }
            XCTAssertEqual(
              ThumbnailPicture.crop(of: tall), wanted, "\(name), scale \(scale), room \(room), caption \(caption)")
          }
        }
      }
    }
  }

  /// The README's hero: the window's toolbar above the room, 19 rows of it.
  func testTheScreenIsFoundUnderAToolbarToo() throws {
    let above = rows(19, scale: 2, grey: 45) + rows(2, scale: 2)
    let hero = above + (try screen("screen-915", scale: 2)) + rows(16, scale: 2)
    let crop = try XCTUnwrap(ThumbnailPicture.crop(of: frame(hero, scale: 2)))
    XCTAssertEqual(crop.y, 42)
    XCTAssertEqual(crop.waterfallTop, 42 + 480)
  }

  /// The small picture of a frame with room is the one it has without: no empty band at its top, and its waterfall.
  func testTheSmallPictureIsTheSameWithRoomAbove() throws {
    let screen = try screen("screen-915", scale: 2)
    func small(_ bytes: [UInt8]) throws -> ThumbnailPicture.Pixels {
      let frame = frame(bytes, scale: 2)
      let crop = try XCTUnwrap(ThumbnailPicture.crop(of: frame))
      return ThumbnailPicture.reduced(frame, crop: crop, width: 132, height: 44)
    }
    XCTAssertEqual(try small(room(60, scale: 2) + screen + rows(16, scale: 2)), try small(screen))
  }

  /// Where no grid says where the screen is, it's at the top, as in every GIF before there was room above.
  func testAFrameWithNoGridIsTakenFromItsTop() throws {
    let keypad = rows(60, scale: 1) + (try screen("screen-keypad", scale: 1)) + rows(16, scale: 1)
    for bytes in [rows(400, scale: 1), keypad] {
      XCTAssertEqual(try XCTUnwrap(ThumbnailPicture.crop(of: frame(bytes, scale: 1))).y, 0)
    }
    let small = [UInt8](repeating: 0, count: 320 * 240 * 4)
    XCTAssertNil(ThumbnailPicture.crop(of: ThumbnailPicture.Pixels(width: 320, height: 240, rgba: small)))
  }
}
