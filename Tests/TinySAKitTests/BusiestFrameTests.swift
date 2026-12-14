import XCTest

@testable import TinySAKit

/// The frame that stands for a recording in its small picture (`BusiestFrame`): a busy one, not the idle start, away
/// from the very ends where it can, and the middle one where nothing happens.
final class BusiestFrameTests: XCTestCase {
  /// A frame 12 by 8: a floor line across it, and a burst `tall` pixels high at `column` (none for nil), lit.
  private func frame(burst column: Int? = nil, tall: Int = 0, waterfall: Int = 0) -> BusiestFrame.Small {
    var levels = [UInt8](repeating: 10, count: 12 * 8)
    for x in 0..<12 { levels[6 * 12 + x] = 200 }
    if let column { for y in (6 - tall)..<6 { levels[y * 12 + column] = 220 } }
    for x in 0..<waterfall { levels[7 * 12 + x] = 180 }
    return BusiestFrame.Small(width: 12, height: 8, levels: levels)
  }

  /// An idle start, then signals: a busy later frame is picked, not the first.
  func testAnIdleStartPicksABusyLaterFrame() throws {
    var frames = [BusiestFrame.Small](repeating: frame(), count: 8)
    frames += [frame(burst: 3, tall: 2), frame(burst: 3, tall: 4, waterfall: 3), frame(burst: 3, tall: 4, waterfall: 3)]
    frames += [BusiestFrame.Small](repeating: frame(), count: 9)
    let picked = try XCTUnwrap(BusiestFrame.index(frames))
    XCTAssertEqual(picked, 9, "the frame where the burst came up whole, with its waterfall row")
    XCTAssertNotEqual(picked, 0)
    let scores = BusiestFrame.scores(frames)
    XCTAssertEqual(scores[0], 0, "the idle first frame scores nothing")
    XCTAssertGreaterThan(scores[9], scores[8], "more lit and more changed than the frame before")
    XCTAssertGreaterThan(scores[9], scores[10], "the same picture again changed nothing")
  }

  /// What stands in a frame is its score, and what changed only settles between equals: a later frame with more
  /// standing wins over the frame that changed the most.
  func testMoreStandingWinsOverMoreChange() throws {
    var frames = [BusiestFrame.Small](repeating: frame(), count: 20)
    // A big change at frame 6: a burst comes up, then is gone.
    frames[6] = frame(burst: 3, tall: 4, waterfall: 8)
    // From frame 10 on more stands, a little more each frame, as held peaks' labels do.
    for i in 10..<20 { frames[i] = frame(burst: 5, tall: 5, waterfall: min(i - 4, 12)) }
    let tally = frames.reduce(into: BusiestFrame.Tally()) { $0.add($1) }
    XCTAssertEqual(tally.changed.max(), tally.changed[6], "frame 6 changed the most")
    XCTAssertEqual(try XCTUnwrap(tally.index), 16, "the most standing, away from the last tenth")
    XCTAssertEqual(BusiestFrame.index(frames), 16)
    XCTAssertLessThanOrEqual(BusiestFrame.changeCounts, 0.1, "a tiebreaker")
  }

  /// Of two frames as busy, the one away from the recording's very ends.
  func testAwayFromTheVeryEnds() throws {
    var frames = [BusiestFrame.Small](repeating: frame(), count: 20)
    frames[0] = frame(burst: 5, tall: 4)  // busy as it starts
    frames[1] = frame()
    frames[11] = frame(burst: 5, tall: 4)
    frames[19] = frame(burst: 5, tall: 4)  // and as it's stopped
    XCTAssertEqual(try XCTUnwrap(BusiestFrame.index(frames)), 11)
    let scores = BusiestFrame.scores(frames)
    XCTAssertEqual(scores[19], scores[11] * BusiestFrame.atTheEnds, accuracy: 1e-9, "the last tenth counts for less")
    // A recording busy only at its end still shows that.
    var late = [BusiestFrame.Small](repeating: frame(), count: 20)
    late[19] = frame(burst: 5, tall: 4)
    XCTAssertEqual(try XCTUnwrap(BusiestFrame.index(late)), 19)
  }

  /// Nothing happens: the middle frame. One frame: that one. None: nil.
  func testAQuietRecordingGivesItsMiddle() throws {
    XCTAssertEqual(BusiestFrame.index([BusiestFrame.Small](repeating: frame(), count: 11)), 5)
    XCTAssertEqual(BusiestFrame.index([BusiestFrame.Small](repeating: frame(), count: 10)), 4)
    XCTAssertEqual(BusiestFrame.index([frame()]), 0)
    XCTAssertNil(BusiestFrame.index([]))
    XCTAssertEqual(BusiestFrame.index([frame(), frame(burst: 2, tall: 3)]), 1, "two frames: the busy one")
  }

  /// A long recording is looked at evenly, its first and last frames among those.
  func testALongRecordingIsSampled() {
    XCTAssertEqual(BusiestFrame.sampled(5), [0, 1, 2, 3, 4])
    let some = BusiestFrame.sampled(2000)
    XCTAssertEqual(some.count, 240)
    XCTAssertEqual(some.first, 0)
    XCTAssertEqual(some.last, 1999)
    XCTAssertEqual(some, some.sorted())
    XCTAssertEqual(Set(some).count, 240)
    XCTAssertEqual(BusiestFrame.sampled(0), [])
  }

  /// Where the labels are is the score, not how many: labels in several places win over a frame with labels
  /// everywhere, and over one with a few heaped together. What's lit only settles between equals.
  func testSpreadLabelsWinOverDenseOnes() throws {
    func spots(_ cells: [(Int, Int)], extra: Int = 0) -> [(x: Double, y: Double)] {
      let placed = cells.map { (x: (Double($0.0) + 0.5) / Double(BusiestFrame.columns), y: (Double($0.1) + 0.5) / Double(BusiestFrame.rows)) }
      return placed + (0..<extra).map { placed[$0 % placed.count] }
    }
    var frames = [BusiestFrame.Small](repeating: frame(), count: 20)
    // Dense: 18 labels over 12 cells, and the most lit.
    frames[6] = frame(burst: 3, tall: 5, waterfall: 12)
    frames[6].labels = spots((0..<12).map { ($0 % 8, $0 / 8) }, extra: 6)
    // Heaped: 6 labels in 2 cells.
    frames[9] = frame(burst: 3, tall: 2)
    frames[9].labels = spots([(0, 0), (1, 0)], extra: 4)
    // Spread: 7 labels in 7 cells, fewer lit.
    frames[12] = frame(burst: 3, tall: 2)
    frames[12].labels = spots([(0, 0), (2, 0), (3, 1), (5, 0), (6, 2), (7, 0), (1, 1)])
    XCTAssertGreaterThan(BusiestFrame.spread(frames[12].labels), BusiestFrame.spread(frames[6].labels))
    XCTAssertGreaterThan(BusiestFrame.spread(frames[12].labels), BusiestFrame.spread(frames[9].labels))
    XCTAssertEqual(try XCTUnwrap(BusiestFrame.index(frames)), 12)
    // Two frames as spread: the one with more standing.
    frames[14] = frame(burst: 5, tall: 5, waterfall: 6)
    frames[14].labels = frames[12].labels
    XCTAssertEqual(try XCTUnwrap(BusiestFrame.index(frames)), 14)
    XCTAssertLessThanOrEqual(BusiestFrame.litCounts, 0.1, "a tiebreaker where there are labels")
  }
}
