import XCTest

@testable import TinySAKit

/// The peaks' labels in a recording's small picture (`ThumbnailPicture.labels`, `marks`, `reduced`): found by their
/// boxes in any GIF, left out of the picture, and drawn as a few small boxes apart from one another, in the graph's
/// middle as well as along its top.
final class ThumbnailLabelsTests: XCTestCase {
  private static let pink = (r: 198, g: 63, b: 126)

  /// The analyzer's screen at one pixel a pixel: a dotted grid, a cyan burst, a green trace that wanders into
  /// shapes of boxes, a filled button, and four labels with their words and arrows, one in the graph's middle with
  /// the burst across it and over its corner.
  private func screen() -> (pixels: ThumbnailPicture.Pixels, labels: [ThumbnailPicture.Box]) {
    let (width, height) = (480, 320)
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    for i in stride(from: 3, to: rgba.count, by: 4) { rgba[i] = 255 }
    func set(_ x: Int, _ y: Int, _ c: (r: Int, g: Int, b: Int)) {
      guard x >= 0, x < width, y >= 0, y < height else { return }
      let i = (y * width + x) * 4
      (rgba[i], rgba[i + 1], rgba[i + 2]) = (UInt8(c.r), UInt8(c.g), UInt8(c.b))
    }
    // The grid: dotted lines every 30 pixels.
    for x in stride(from: 30, to: 480, by: 30) { for y in stride(from: 0, to: 240, by: 2) { set(x, y, (131, 129, 131)) } }
    for y in stride(from: 0, to: 240, by: 30) { for x in stride(from: 30, to: 480, by: 2) { set(x, y, (131, 129, 131)) } }
    // The waterfall, from row 240.
    for y in 240..<311 { for x in 30..<480 { set(x, y, (0, 40, 170)) } }
    // A green trace that steps up and down a pixel wide, into the shape of boxes, with more of itself inside them.
    for x in 300..<360 {
      let top = (x / 6) % 2 == 0 ? 150 : 170
      set(x, top, (65, 255, 65))
      if x % 6 == 0 { for y in 150...170 { set(x, y, (65, 255, 65)) } }
      if x % 3 == 0 { for y in 155...165 { set(x, y, (65, 255, 65)) } }
    }
    // A filled button, as the analyzer's menu has.
    for y in 20..<44 { for x in 420..<470 { set(x, y, (200, 200, 200)) } }
    // The labels: a pink edge, a darker fill, white words, an arrow down from the middle of the bottom.
    let labels = [(40, 10), (120, 12), (200, 100), (250, 20)].map {
      ThumbnailPicture.Box(x: $0.0, y: $0.1, width: 32, height: 24)
    }
    for box in labels {
      for y in box.y..<box.y + box.height {
        for x in box.x..<box.x + box.width {
          let edge = x == box.x || y == box.y || x == box.x + box.width - 1 || y == box.y + box.height - 1
          set(x, y, edge ? Self.pink : (40, 12, 25))
        }
      }
      for row in [5, 11, 17] { for x in stride(from: box.x + 4, to: box.x + 27, by: 2) { set(x, box.y + row, (255, 255, 255)) } }
      for y in box.y + box.height..<box.y + box.height + 12 { set(box.x + 16, y, Self.pink) }
    }
    // A cyan burst crossing the middle label, over its bottom left corner too.
    for y in 60..<200 { set(203, y, (32, 224, 248)) }
    for x in 190..<215 { set(x, 123, (32, 224, 248)) }
    for x in 195..<206 { set(x, 125, (32, 224, 248)) }
    return (ThumbnailPicture.Pixels(width: width, height: height, rgba: rgba), labels)
  }

  /// Every label is found, the one a trace crosses too, and nothing else: not the grid, the trace's boxes or the
  /// button.
  func testLabelsAreFoundByTheirBoxes() throws {
    let (pixels, labels) = screen()
    let crop = try XCTUnwrap(ThumbnailPicture.crop(of: pixels))
    let found = ThumbnailPicture.labels(in: pixels, crop: crop)
    XCTAssertEqual(found.boxes.sorted { ($0.x, $0.y) < ($1.x, $1.y) }, labels)
    let colour = try XCTUnwrap(found.colour)
    XCTAssertTrue(colour.near(ThumbnailPicture.Colour(Self.pink.r, Self.pink.g, Self.pink.b), 0))
    // Without labels, none: the analyzer's own screen draws no box.
    var bare = pixels
    for box in labels {
      for y in box.y - 1..<box.y + box.height + 13 {
        for x in box.x - 1...box.x + box.width {
          let i = (y * 480 + x) * 4
          (bare.rgba[i], bare.rgba[i + 1], bare.rgba[i + 2]) = (0, 0, 0)
        }
      }
    }
    XCTAssertEqual(ThumbnailPicture.labels(in: bare, crop: crop), .none)
    // And what the frame is scored by has them, across and down the graph.
    let spots = ThumbnailPicture.graph(of: pixels, crop: crop).labels
    XCTAssertEqual(spots.count, 4)
    XCTAssertTrue(spots.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
  }

  /// Labels close together make one mark, and every two marks stand a mark's width or height apart, a few at most.
  func testMarksStandApart() {
    let crop = ThumbnailPicture.Crop(x: 30, y: 0, width: 450, height: 275, waterfallTop: 240)
    func box(_ x: Int, _ y: Int) -> ThumbnailPicture.Box { .init(x: x, y: y, width: 32, height: 24) }
    // Six labels heaped at the left, three at the right, one in the middle low down.
    let labels = [box(40, 5), box(55, 5), box(40, 30), box(70, 20), box(60, 40), box(75, 8)]
      + [box(380, 5), box(400, 5), box(410, 30)] + [box(250, 150)]
    let mark = (width: 8, height: 6)
    let marks = ThumbnailPicture.marks(of: labels, crop: crop, width: 168, height: 48, mark: mark, most: 5)
    XCTAssertEqual(marks.count, 3, "one for each heap, and one for the label alone: \(marks)")
    for (i, a) in marks.enumerated() {
      XCTAssertTrue(a.x >= 0 && a.x + a.width <= 168 && a.y >= 0 && a.y + a.height <= 48 * 240 / 275, "\(a) in the graph")
      for b in marks[(i + 1)...] {
        let across = max(b.x - (a.x + a.width), a.x - (b.x + b.width))
        let down = max(b.y - (a.y + a.height), a.y - (b.y + b.height))
        XCTAssertTrue(across >= mark.width || down >= mark.height, "\(a) and \(b) stand apart")
      }
    }
    // Labels everywhere: no more than the most, still apart.
    let many = (0..<40).map { box(30 + ($0 % 10) * 42, ($0 / 10) * 55) }
    let few = ThumbnailPicture.marks(of: many, crop: crop, width: 168, height: 48, mark: mark, most: 4)
    XCTAssertLessThanOrEqual(few.count, 4)
    XCTAssertGreaterThanOrEqual(few.count, 2)
    XCTAssertTrue(ThumbnailPicture.marks(of: [], crop: crop, width: 168, height: 48, mark: mark, most: 4).isEmpty)
  }

  /// The small picture leaves the labels out and draws a mark of their colour for each, black inside, the middle
  /// one too, where the burst's brighter pixels used to win over its edge. The traces stay.
  func testThePictureMarksTheLabelsTheMiddleOneToo() throws {
    let (pixels, _) = screen()
    let crop = try XCTUnwrap(ThumbnailPicture.crop(of: pixels))
    let labels = ThumbnailPicture.labels(in: pixels, crop: crop)
    let (width, height) = (168, 48)
    let mark = (width: 8, height: 6)
    let small = ThumbnailPicture.reduced(pixels, crop: crop, width: width, height: height, labels: labels, mark: mark, most: 5)
    func at(_ x: Int, _ y: Int) -> (Int, Int, Int) {
      let i = (y * width + x) * 4
      return (Int(small.rgba[i]), Int(small.rgba[i + 1]), Int(small.rgba[i + 2]))
    }
    let marks = ThumbnailPicture.marks(of: labels.boxes, crop: crop, width: width, height: height, mark: mark, most: 5)
    XCTAssertEqual(marks.count, 4, "the four labels stand apart at this size")
    let middle = try XCTUnwrap(marks.max { $0.y < $1.y })
    XCTAssertGreaterThan(middle.y, 12, "the middle label's mark is in the graph's middle")
    for m in marks {
      XCTAssertTrue(at(m.x, m.y) == (198, 63, 126), "\(m): its edge in the labels' colour")
      XCTAssertTrue(at(m.x + m.width - 1, m.y + m.height - 1) == (198, 63, 126))
      XCTAssertTrue(at(m.x + 2, m.y + 2) == (0, 0, 0), "\(m): black inside, not the trace under it")
    }
    // No label's words or edges left anywhere else: every pink pixel is a mark's, and nothing white.
    for y in 0..<height {
      for x in 0..<width where !marks.contains(where: { $0.holds(x, y) }) {
        let p = at(x, y)
        XCTAssertFalse(p == (198, 63, 126), "(\(x), \(y)) is a label's left behind")
        XCTAssertFalse(p.0 > 200 && p.1 > 200 && p.2 > 200, "(\(x), \(y)) is a label's words left behind")
      }
    }
    // The burst stays, away from the label it crosses.
    XCTAssertTrue((0..<height).contains { at((203 - 30) * width / 450, $0) == (32, 224, 248) }, "the burst's column")
  }
}
