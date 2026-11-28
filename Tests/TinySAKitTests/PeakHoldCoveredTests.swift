import XCTest

@testable import TinySAKit

/// What covers the analyzer's graph isn't its trace: the peak hold takes nothing from under a menu, whose buttons down
/// the screen's right side read as levels at the top of the graph (held there as peaks at +10 dBm), nor from a frame
/// with a keypad over the graph.
final class PeakHoldCoveredTests: XCTestCase {
  let start = Date(timeIntervalSinceReferenceDate: 1000)

  func testAMenuIsNotTheTrace() throws {
    let graph = try Fixture.screen("screen-915.png")
    let hold = PeakHold()
    hold.add(graph, at: start)
    let before = try XCTUnwrap(hold.state)
    for (k, name) in ["screen-menu.png", "screen-menu-frequency.png", "screen-menu-speed.png"].enumerated() {
      let menu = try Fixture.screen(name)
      XCTAssertEqual(ScreenState.of(menu), .menu, name)
      hold.add(menu, at: start.addingTimeInterval(Double(k + 1)))
      // While it's open (its labels covered, the hold shows what came since): nothing higher under it, no peak there.
      let during = try XCTUnwrap(hold.state, name)
      XCTAssertEqual(during.graph, before.graph, "\(name): the graph held, not the narrower one beside the menu")
      let under = (menu.width - menu.width / 6 - 4) - during.graph.left
      for i in during.rows.indices where i >= under {
        if let row = during.rows[i], let was = before.rows[i] {
          XCTAssertGreaterThanOrEqual(row, was, "\(name): column \(during.graph.left + i), under the menu")
        }
      }
      XCTAssertFalse(during.peaks.contains { $0.column - during.graph.left >= under }, "\(name): a peak under it")
    }
    // Closed: under it, the hold as it was (left of it, the menu screens' own sweeps, from another time, count).
    hold.add(graph, at: start.addingTimeInterval(4))
    let after = try XCTUnwrap(hold.state)
    let under = (graph.width - graph.width / 6 - 4) - after.graph.left
    XCTAssertEqual(Array(after.rows[under...]), Array(before.rows[under...]))
  }

  /// A picture (a screenshot, the editor's) draws no peak hold over the analyzer's keypad, the hold not being what
  /// that shows, and over a menu only left of it; a GIF's moments the same.
  func testTheHoldIsDrawnOnlyWhereTheGraphShows() throws {
    let graph = try Fixture.screen("screen-915.png")
    let hold = PeakHold()
    hold.add(graph, at: start)
    let state = try XCTUnwrap(hold.state)
    let options = GIFOptions(scale: 2, showsDate: false, showsTime: false, peaks: PeakLook())
    let cyan = PeakLook.Color.cyan.pixel
    func cyanColumns(_ still: Snapshot, height: Int) -> [Int] {
      (0..<height).flatMap { y in (0..<still.width).filter { still.pixels[y * still.width + $0] == cyan } }
    }
    let keypad = try Fixture.screen("screen-keypad.png")
    let overKeypad = GIF.still(keypad, caption: Caption(clock: start), options: options, peaks: state)
    let bare = GIF.still(keypad, caption: Caption(clock: start), options: options)
    XCTAssertEqual(overKeypad.pixels, bare.pixels, "nothing over the keypad")
    let menu = try Fixture.screen("screen-menu.png")
    let overMenu = GIF.still(menu, caption: Caption(clock: start), options: options, peaks: state)
    let columns = cyanColumns(overMenu, height: menu.height * 2)
    XCTAssertFalse(columns.isEmpty, "the hold left of the menu")
    XCTAssertLessThan(columns.max() ?? 0, PeakHold.menuLeft(menu) * 2, "none over the menu")
    let frames = [
      RecordedFrame(graph, at: start), RecordedFrame(keypad, at: start.addingTimeInterval(1)),
      RecordedFrame(graph, at: start.addingTimeInterval(2)),
    ]
    let clip = try XCTUnwrap(
      Clip(frames: frames, from: start, to: start.addingTimeInterval(3), peaks: [PeakMoment(time: start, state: state)]))
    let gif = try DecodedGIF(try XCTUnwrap(GIF.make(clip, options: options)).data)
    let drawn = gif.images.map { image in image.canvas.filter { $0 == GIFTests.rgb(cyan) }.count }
    XCTAssertGreaterThan(drawn.first ?? 0, 100, "over the graph")
    XCTAssertTrue(drawn.contains(0), "none over the keypad")
    XCTAssertGreaterThan(drawn.last ?? 0, 100, "over the graph again")
  }

  func testAKeypadIsNotTheTrace() throws {
    let hold = PeakHold()
    hold.add(try Fixture.screen("screen-915.png"), at: start)
    let before = try XCTUnwrap(hold.state)
    let keypad = try Fixture.screen("screen-keypad.png")
    XCTAssertEqual(ScreenState.of(keypad), .numberKeypad)
    hold.add(keypad, at: start.addingTimeInterval(1))
    XCTAssertEqual(hold.state?.rows, before.rows)
  }
}
