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
  /// Peaks the window held back (a feeding program's markers still going off) aren't drawn in a GIF, but its hold holds
  /// on through them: the GIF doesn't start its hold over there, as it would after Clear Peaks.
  func testPeaksHeldBackAreHiddenNotCleared() throws {
    let screen = try Fixture.screen("screen-915.png")
    let hold = PeakHold()
    hold.add(screen, at: start)
    let state = try XCTUnwrap(hold.state)
    let frames = (0..<4).map { RecordedFrame(screen, at: start.addingTimeInterval(Double($0))) }
    // Noted a moment after each frame (the app notes a frame's change at the frame's own time; a little later holds
    // as well): the frame at 1 s held back, the one at 2 s drawn again.
    let late = 0.025
    func clip(_ middle: PeakMoment) throws -> Clip {
      try XCTUnwrap(
        Clip(
          frames: frames, from: start, to: start.addingTimeInterval(3.5),
          peaks: [
            PeakMoment(time: start.addingTimeInterval(late), state: state), middle,
            PeakMoment(time: start.addingTimeInterval(2 + late), state: state),
          ]))
    }
    let held = try clip(PeakMoment(time: start.addingTimeInterval(1 + late), state: state, hidden: true))
    XCTAssertNotNil(held.peaks(at: start.addingTimeInterval(0.5)))
    XCTAssertNil(held.peaks(at: start.addingTimeInterval(1.5)), "held back: not drawn")
    XCTAssertNotNil(held.peaks(at: start.addingTimeInterval(2.5)))
    let replayed = held.peaksReplayed(window: nil, fresh: false, count: 5)
    XCTAssertNotNil(replayed.peaks(at: start.addingTimeInterval(0.5)), "the frame at 0 s drawn")
    XCTAssertNil(replayed.peaks(at: start.addingTimeInterval(1)), "the frame at 1 s, as the window had it: held back")
    XCTAssertNil(replayed.peaks(at: start.addingTimeInterval(1.5)), "still not drawn")
    XCTAssertNotNil(replayed.peaks(at: start.addingTimeInterval(2)), "the frame at 2 s drawn again, as in the window")
    let before = try XCTUnwrap(replayed.peaks(at: start.addingTimeInterval(0.5)))
    let after = try XCTUnwrap(replayed.peaks(at: start.addingTimeInterval(2.5)))
    XCTAssertEqual(after.since, before.since, "held on through it, not started over")
    // As Clear Peaks pressed there would be, for the difference.
    let cleared = try clip(PeakMoment(time: start.addingTimeInterval(1 + late), state: nil)).peaksReplayed(
      window: nil, fresh: false, count: 5)
    // Started over from the frame at 2 s, the one the window started over on (its note made just after it).
    let afterClear = try XCTUnwrap(cleared.peaks(at: start.addingTimeInterval(2.5)))
    XCTAssertGreaterThan(afterClear.since, before.since, "Clear Peaks starts it over")
  }

  /// A fast feeder's pictures, 0.3 s apart, each dated when the analyzer drew it and noted by the app later than the
  /// next one's date: noted at their own frames' times, the frame the window held back (markers on it) is the one a
  /// GIF leaves bare, not the one after it.
  func testAFastFeedersHeldBackFrameIsTheOneAGIFLeavesBare() throws {
    let screen = try Fixture.screen("screen-915.png")
    let hold = PeakHold(readsLabels: false)
    hold.add(screen, at: start)
    let state = try XCTUnwrap(hold.state)
    let frames = (0..<4).map { RecordedFrame(screen, at: start.addingTimeInterval(0.3 * Double($0))) }
    func replayed(late: TimeInterval) throws -> Clip {
      try XCTUnwrap(
        Clip(
          frames: frames, from: start, to: start.addingTimeInterval(1.1),
          peaks: [
            PeakMoment(time: start.addingTimeInterval(late), state: state),
            PeakMoment(time: start.addingTimeInterval(0.3 + late), state: state, hidden: true),
            PeakMoment(time: start.addingTimeInterval(0.6 + late), state: state),
          ])
      ).peaksReplayed(window: nil, fresh: false, count: 5)
    }
    let atFrames = try replayed(late: 0)
    XCTAssertNotNil(atFrames.peaks(at: start), "the frame at 0 s drawn")
    XCTAssertNil(atFrames.peaks(at: start.addingTimeInterval(0.3)), "the frame at 0.3 s held back, as in the window")
    XCTAssertNotNil(atFrames.peaks(at: start.addingTimeInterval(0.6)), "the frame at 0.6 s drawn again")
    // Noted when the app had them, 0.35 s on (after the next picture's date): one frame late, the held-back frame drawn.
    let late = try replayed(late: 0.35)
    XCTAssertNotNil(late.peaks(at: start.addingTimeInterval(0.3)), "why notes go by their frames' times")
  }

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
    XCTAssertLessThan(columns.max() ?? 0, PeakHold.menuEdge(menu) * 2, "none over the menu")
    XCTAssertGreaterThanOrEqual(columns.max() ?? 0, PeakHold.menuLeft(menu) * 2, "and right up to its edge")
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
