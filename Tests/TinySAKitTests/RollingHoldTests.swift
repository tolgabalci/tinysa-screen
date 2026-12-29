import XCTest

@testable import TinySAKit

/// tinySA Markers' held trace let go point by point (`RollingHold`): each level stays the Peak hold time after the
/// live trace last came back to it, then goes down to the highest the live trace reached in that time.
final class RollingHoldTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
  private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

  /// Ten points of noise at -90 dBm, `burst` (point and level) in one picture.
  private func live(_ bursts: [Int: Double] = [:], noise: Double = -90, points: Int = 10) -> [RollingHold.Live] {
    (0..<points).map { .level(bursts[$0] ?? noise) }
  }

  /// A hold read at 0 s (all noise), seen following the live trace (a probe judged), a picture every second from 1 s to
  /// `seconds`, with `bursts` at their seconds.
  private func held(
    window: TimeInterval? = 30, until seconds: Int, bursts: [Int: [Int: Double]] = [:]
  ) -> RollingHold {
    var hold = RollingHold(window: window)
    follow(&hold, points: 10, at: at(0))
    for second in 1...seconds { hold.seen(live(bursts[second] ?? [:]), at: at(Double(second))) }
    return hold
  }

  /// Read at `time`, all at -90 dBm, a probe on the last point with drawing 1, and read again after drawing 2 with the
  /// point measured again: the held trace follows the live trace.
  private func follow(_ hold: inout RollingHold, points: Int, at time: Date) {
    let levels = Array(repeating: -90.0, count: points)
    hold.exact(levels, at: time, drawing: 1)
    hold.wrote(RollingHold.Batch(writes: [], probe: points - 1), at: time, drawing: 1)
    XCTAssertEqual(hold.exact(levels, at: time, drawing: 2, restored: true), [])
    XCTAssertEqual(hold.following, .yes)
    // A picture after the probe, and a read: nothing left to check.
    hold.seen(levels.map { .level($0) }, at: time.addingTimeInterval(0.001))
    hold.exact(levels, at: time, drawing: 3)
    XCTAssertFalse(hold.writesToCheck)
  }

  func testNothingBeforeTheFirstRead() {
    var hold = RollingHold(window: 30)
    hold.seen(live([3: -20]), at: at(1))
    XCTAssertFalse(hold.started)
    XCTAssertEqual(hold.due(at: at(100)), [])
    XCTAssertTrue(hold.wantsRead(at: at(1)))
  }

  /// A burst's points are lowered once the live trace hasn't come back to them for the hold time, to the noise.
  func testABurstGoesAfterItsHoldTime() {
    var hold = held(until: 34, bursts: [5: [3: -20, 4: -25]])
    XCTAssertEqual(hold.held[3], -20)
    XCTAssertEqual(hold.due(at: at(34.5)), [], "held 29 s")
    hold.seen(live(), at: at(35))
    hold.seen(live(), at: at(36))
    let due = hold.due(at: at(36.2))
    XCTAssertEqual(Set(due.map(\.point)), [3, 4])
    XCTAssertEqual(due.first?.point, 3, "the most out of date first")
    XCTAssertEqual(due.first?.level, -90, "the live trace's highest in the hold time, never under it")
    XCTAssertEqual(due.first?.command(trace: 2), "trace 2 value 3 -90.00")
    XCTAssertEqual(hold.heldFor(3, at: at(36.2)) ?? 0, 31.2, accuracy: 0.001, "held since the burst at 5 s")
    XCTAssertEqual(hold.heldFor(0, at: at(36.2)) ?? 0, 0.2, accuracy: 0.001, "noise, seen every sweep")
  }

  /// A burst landing a second or two before another's expiry stays its whole hold time.
  func testABurstJustBeforeAnothersExpiryStaysItsWholeHold() {
    var hold = held(until: 32, bursts: [1: [2: -30], 29: [7: -10]])
    XCTAssertEqual(hold.due(at: at(32.5)).map(\.point), [2])
    hold.wrote(hold.due(at: at(32.5)), at: at(32.5))
    for second in 33...58 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(hold.due(at: at(58.5)), [], "the later burst still held at 29.5 s")
    hold.seen(live(), at: at(59))
    hold.seen(live(), at: at(60))
    XCTAssertEqual(hold.due(at: at(60.5)).map(\.point), [7])
  }

  /// The live trace coming back within the tolerance keeps the level; a weaker one, lower than that, is what's left
  /// once the stronger one's time is up.
  func testComingBackKeepsTheLevelAndAWeakerOneIsWhatsLeft() {
    var hold = held(until: 45, bursts: [1: [3: -20, 5: -20], 20: [3: -22, 5: -40]])
    XCTAssertEqual(hold.due(at: at(45.5)).map(\.point), [5], "point 3 came back within 3 dB at 20 s")
    XCTAssertEqual(hold.due(at: at(45.5)).first?.level, -40)
    hold.wrote(hold.due(at: at(45.5)), at: at(45.5))
    XCTAssertEqual(hold.held[5], -40)
    for second in 46...52 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(Set(hold.due(at: at(52)).map(\.point)), [3, 5])
    XCTAssertEqual(hold.due(at: at(52)).first { $0.point == 5 }?.level, -90)
  }

  /// A level that came late in its second is still held the whole hold time: it goes 30 to 31 s after it came, never
  /// sooner, as the time is kept a second at a time.
  func testNeverSoonerThanTheHoldTime() {
    var hold = RollingHold(window: 30)
    hold.exact(Array(repeating: -90, count: 10), at: at(0))
    hold.seen(live([3: -20]), at: at(5.9))
    for second in 6...35 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(hold.due(at: at(35.8)), [], "29.9 s")
    hold.seen(live(), at: at(36))
    XCTAssertEqual(hold.due(at: at(36.1)).map(\.point), [3], "30.2 s")
  }

  func testUntilClearedLetsNothingGo() {
    let hold = held(window: nil, until: 200, bursts: [1: [3: -20]])
    XCTAssertEqual(hold.due(at: at(200)), [])
    XCTAssertEqual(hold.held[3], -20)
    XCTAssertEqual(hold.readEvery, 60)
  }

  /// Noise a few decibels either way of its level, a picture a second for ten minutes: a level is lowered only when the
  /// noise's highest has fallen more than 3 dB, which hardly happens.
  func testNoiseLowersFewPoints() {
    var hold = RollingHold(window: 30)
    let points = 450
    follow(&hold, points: points, at: at(0))
    var seed: UInt64 = 42
    func noise() -> Double {
      // The sum of four uniform draws: about ±2 dB, rarely ±4.
      var sum = 0.0
      for _ in 0..<4 {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        sum += Double(seed >> 11) / Double(1 << 53) - 0.5
      }
      return -90 + 2 * sum
    }
    var writes = 0
    for second in 1...600 {
      hold.seen((0..<points).map { _ in .level(noise()) }, at: at(Double(second)))
      let due = hold.due(at: at(Double(second) + 0.5))
      writes += due.count
      hold.wrote(due, at: at(Double(second) + 0.5))
    }
    XCTAssertLessThan(Double(writes) / 600, 0.5, "\(writes) points lowered in 600 sweeps of 450 points")
  }

  /// At the graph's bottom the live trace is that level or lower: a point held on the graph goes down to the bottom,
  /// one held under it (noise under the graph) is never lowered. At its top, the held level is that one at least.
  func testPointsBeyondTheGraph() {
    var hold = RollingHold(window: 10)
    hold.exact([-95, -20, -95, -95], at: at(0))
    for second in 1...12 {
      hold.seen([.below(-80), .below(-80), .above(10), .unknown], at: at(Double(second)))
    }
    let due = hold.due(at: at(12.5))
    XCTAssertEqual(due, [RollingHold.Write(point: 1, level: -80)], "the graph's bottom")
    XCTAssertEqual(hold.held[2], 10, "at the top: that level at least")
  }

  /// A level the read has that the pictures didn't (sweeps they missed) is seen as it's read, then held its whole time.
  func testALevelThePicturesMissedIsSeenAtTheRead() {
    var hold = held(until: 10)
    var levels = Array(repeating: -90.0, count: 10)
    levels[4] = -30
    XCTAssertEqual(hold.exact(levels, at: at(10.5)), [])
    for second in 11...39 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(hold.due(at: at(39.9)), [], "a level goes 29 to 30 s after it came, as the window's hold lets go")
    hold.seen(live(), at: at(40))
    hold.seen(live(), at: at(41))
    XCTAssertEqual(hold.due(at: at(41.2)).map(\.point), [4])
  }

  /// Measured on the bench (2026-12-08): noise points rose 0.5 or 1 dB between two reads, no picture showing the live
  /// trace there, and were let go 2 to 24 s later. A rise since the last read is a level seen, whatever the pictures
  /// showed.
  func testARiseSinceTheLastReadIsSeen() {
    var hold = held(until: 40)  // noise at -90 all along: read at 0 s
    var levels = Array(repeating: -90.0, count: 10)
    hold.exact(levels, at: at(40.5))
    hold.seen(live([6: -93.5]), at: at(41))
    hold.seen(live([6: -93.5]), at: at(42))
    levels[6] = -89.5  // risen half a decibel, the pictures showing -93.5 there
    hold.exact(levels, at: at(42.5))
    for second in 43...72 { hold.seen(live([6: -93.5]), at: at(Double(second))) }
    XCTAssertEqual(hold.due(at: at(72.4)), [], "seen at 42.5 s")
    hold.seen(live([6: -93.5]), at: at(73))
    hold.seen(live([6: -93.5]), at: at(74))
    XCTAssertEqual(hold.due(at: at(74.2)).map(\.point), [6])
  }

  /// A write goes with a drawing, after that sweep's levels are in: a point it lowered that the live trace reached in
  /// that very sweep is put back at the next read, to the level the picture saw.
  func testAPointLoweredAsTheLiveTraceReachedItIsPutBack() {
    var hold = held(until: 36, bursts: [5: [3: -20]])
    let due = hold.due(at: at(36.2))
    XCTAssertEqual(due.map(\.point), [3])
    hold.seen(live([3: -25]), at: at(36.4))  // the sweep the write goes with
    hold.wrote(due, at: at(36.5))
    XCTAssertTrue(hold.writesToCheck)
    XCTAssertTrue(hold.wantsRead(at: at(36.6)))
    var levels = Array(repeating: -90.0, count: 10)
    levels[3] = -90  // as written
    // Read before a picture newer than the write: the sweep it went with may still be on its way.
    XCTAssertEqual(hold.exact(levels, at: at(36.8)), [])
    XCTAssertTrue(hold.writesToCheck)
    hold.seen(live(), at: at(37))
    XCTAssertEqual(hold.exact(levels, at: at(37.5)), [RollingHold.Write(point: 3, level: -25)])
    // Not written (the app couldn't act): worked out again at the next read.
    XCTAssertTrue(hold.writesToCheck)
    XCTAssertEqual(hold.exact(levels, at: at(38.5)), [RollingHold.Write(point: 3, level: -25)])
    hold.putBack([RollingHold.Write(point: 3, level: -25)], at: at(38.6))
    hold.seen(live(), at: at(39))
    levels[3] = -25
    XCTAssertEqual(hold.exact(levels, at: at(39.5)), [])
    XCTAssertFalse(hold.writesToCheck)
    // A write the live trace didn't reach stays.
    var other = held(until: 36, bursts: [5: [3: -20]])
    other.wrote(other.due(at: at(36.2)), at: at(36.5))
    other.seen(live(), at: at(37))
    XCTAssertEqual(other.exact(Array(repeating: -90, count: 10), at: at(37.5)), [])
  }

  /// A level put back goes with a drawing too, over that sweep's levels: a burst there in that very sweep is put back at
  /// the next read, as after a lowering (1.9.0 and before lost it for a hold time, -29 dBm to -71, found 2026-12-25).
  func testABurstAsALevelIsPutBackIsPutBackToo() {
    var hold = held(until: 36, bursts: [5: [3: -20]])
    hold.wrote(hold.due(at: at(36.2)), at: at(36.5))
    hold.seen(live([3: -70]), at: at(37))  // a burst in the sweep the lowering went with
    var levels = Array(repeating: -90.0, count: 10)
    let back = hold.exact(levels, at: at(37.5))
    XCTAssertEqual(back, [RollingHold.Write(point: 3, level: -70)])
    hold.putBack(back, at: at(38))
    XCTAssertTrue(hold.wantsRead(at: at(38.1)))
    hold.seen(live([3: -30]), at: at(38.4))  // a stronger one in the sweep the put-back went with
    levels[3] = -70
    let again = hold.exact(levels, at: at(38.5))
    XCTAssertEqual(again, [RollingHold.Write(point: 3, level: -30)])
    hold.putBack(again, at: at(39))
    hold.seen(live(), at: at(39.4))
    levels[3] = -30
    XCTAssertEqual(hold.exact(levels, at: at(39.5)), [])
    XCTAssertFalse(hold.writesToCheck, "nothing more to put back")
  }

  /// Pictures missing for longer than three sweeps: the time between counts as the live trace back at every level.
  func testPicturesMissingCountAsSeen() {
    var hold = held(until: 20, bursts: [2: [3: -20]])
    hold.seen(live(), at: at(31))  // nothing from 21 s to 30 s
    XCTAssertEqual(hold.due(at: at(33)), [], "taken for seen at 31 s")
    for second in 32...61 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(hold.due(at: at(61.5)), [], "30.5 s after 31 s, whose second goes on to 32 s")
    hold.seen(live(), at: at(62))
    XCTAssertEqual(hold.due(at: at(62.5)).map(\.point), [3])
  }

  /// A point a picture can't see (a menu, a marker's symbol) counts as seen.
  func testUnseenPointsCountAsSeen() {
    var hold = held(until: 3, bursts: [2: [3: -20]])
    for second in 4...40 {
      var picture = live()
      picture[3] = .unknown
      hold.seen(picture, at: at(Double(second)))
    }
    XCTAssertEqual(hold.due(at: at(40.5)), [])
  }

  /// Another hold time: every level counts as seen then, so none goes sooner than a whole new hold time.
  func testAnotherHoldTimeTimesEveryLevelAfresh() {
    var hold = held(until: 20, bursts: [2: [3: -20]])
    hold.hold(for: 60, at: at(20.5))
    for second in 21...79 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(hold.due(at: at(79.5)), [])
    hold.seen(live(), at: at(80))
    hold.seen(live(), at: at(81))
    XCTAssertEqual(hold.due(at: at(81.5)).map(\.point), [3])
    hold.hold(for: 0, at: at(82))
    XCTAssertNil(hold.window)
    XCTAssertEqual(hold.due(at: at(500)), [])
  }

  /// When the held trace is read: to start, after writes, with a point due, and every hold time (15 s at least).
  func testWhenItsRead() {
    var hold = held(until: 10)
    XCTAssertFalse(hold.wantsRead(at: at(10)))
    XCTAssertTrue(hold.wantsRead(at: at(30)), "a hold time since the read")
    hold.exact(Array(repeating: -90, count: 10), at: at(30))
    XCTAssertFalse(hold.wantsRead(at: at(31)))
    XCTAssertEqual(RollingHold(window: 10).readEvery, 15)
    // A menu over the graph: a burst meanwhile is only on the held trace, read as soon as the graph is back.
    hold.covered()
    hold.comeBack(at: at(31))
    XCTAssertTrue(hold.wantsRead(at: at(32)))
    hold.exact(Array(repeating: -90, count: 10), at: at(32))
    XCTAssertFalse(hold.wantsRead(at: at(33)))
  }

  /// With many points due, the most out of date go first, `mostWrites` with a drawing.
  func testAtMostSoManyWritesADrawing() {
    var hold = RollingHold(window: 10)
    follow(&hold, points: 200, at: at(0))
    hold.seen((0..<200).map { .level(-20 - Double($0) / 10) }, at: at(1))
    for second in 2...12 { hold.seen((0..<200).map { _ in .level(-90) }, at: at(Double(second))) }
    let due = hold.due(at: at(12.5))
    XCTAssertEqual(due.count, RollingHold.mostWrites)
    XCTAssertEqual(due.first?.point, 0)
  }

  /// Another number of points (the span's points changed): it starts again from the read, every level seen then.
  func testAnotherNumberOfPointsStartsAgain() {
    var hold = held(until: 5, bursts: [2: [3: -20]])
    hold.exact(Array(repeating: -80, count: 20), at: at(6))
    XCTAssertEqual(hold.points, 20)
    hold.seen(live(), at: at(7))  // a picture of the old size: passed over
    XCTAssertEqual(hold.held, Array(repeating: -80, count: 20))
    hold.clear()
    XCTAssertFalse(hold.started)
  }

  /// The live trace at each point from a picture's rows: the firmware's column for each point, the graph's top and
  /// bottom as limits.
  /// A tinySA Ultra's graph is 450 columns wide (`Graph.find` on its screen: 30 to 480), and the firmware draws its
  /// 450 points over 451: point `i` at `(i × 450 + 224) / 449`. Until 225 that's column `i`, after it `i + 1`, and the
  /// last is past the edge. Read one column off, a noise spike was taken for its neighbour's lower level and let go
  /// early (measured on the bench, 2026-12-08: 11 of 13 early points were 225 or later).
  func testTheLiveTraceAtEachPointFromAPicture() throws {
    let screen = try Fixture.screen("screen-915.png")
    let found = try XCTUnwrap(Graph.find(on: screen))
    XCTAssertEqual(found.right - found.left, 450)
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48])
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 120, count: 450)
    rows[0] = 0
    rows[449] = 240
    rows[2] = 24
    rows[224] = 48
    rows[226] = nil
    rows[301] = 72
    let live = RollingHold.live(rows: rows, graph: graph, scale: scale, points: 450)
    XCTAssertEqual(live.count, 450)
    XCTAssertEqual(live[0], .above(10))
    XCTAssertEqual(live[448], .below(-90), "point 448 at column 449")
    XCTAssertEqual(live[449], .below(-90), "point 449 past the edge: the last column")
    XCTAssertEqual(live[2], .level(0))  // point 2 at column 2
    XCTAssertEqual(live[1], .level(-40))
    XCTAssertEqual(live[224], .level(-10), "point 224 at column 224")
    XCTAssertEqual(live[225], .unknown, "point 225 at column 226")
    XCTAssertEqual(live[300], .level(-20), "point 300 at column 301")
    XCTAssertEqual(live[301], .level(-40))
  }

  // MARK: From the review of 902aa3a

  /// A rise a picture showed is timed by the picture, not by the read: a burst read 20 s after it came still goes a hold
  /// time after it came.
  func testARiseAPictureShowedIsTimedByThePicture() {
    var hold = held(until: 21, bursts: [1: [3: -20]])
    var levels = Array(repeating: -90.0, count: 10)
    levels[3] = -20
    hold.exact(levels, at: at(21.5))
    for second in 22...32 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(hold.due(at: at(32.5)).map(\.point), [3])
  }

  /// A peak goes whole: on its steep side a column holds the line from far below the point's level to far above it, so
  /// its own level can't be told. Read 20 s later, that point goes with the peak's top all the same, not 20 s after it.
  func testAPeaksSteepSideGoesWithItsTop() {
    var hold = held(until: 1)
    hold.seen(live([3: -20, 4: -30]), own: (0..<10).map { $0 == 3 ? -20 : $0 == 4 ? -65 : -90 }, at: at(2))
    for second in 3...22 { hold.seen(live(), at: at(Double(second))) }
    var levels = Array(repeating: -90.0, count: 10)
    (levels[3], levels[4]) = (-20, -40)
    hold.exact(levels, at: at(22.5))
    for second in 23...33 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(Set(hold.due(at: at(33.5)).map(\.point)), [3, 4])
  }

  /// The markers wait for a read where the pictures raised the held trace since the last one, and only there.
  func testARiseThePicturesShowedIsReadFirst() {
    var hold = held(until: 1)
    XCTAssertFalse(hold.rose(near: [3], within: 2))
    hold.seen(live([3: -20, 7: -88]), at: at(2))
    XCTAssertTrue(hold.rose(near: [5], within: 2))
    XCTAssertFalse(hold.rose(near: [6], within: 2), "noise within the tolerance is no rise")
    hold.exact((0..<10).map { $0 == 3 ? -20 : -90 }, at: at(2.2))
    XCTAssertFalse(hold.rose(near: [3], within: 2))
  }

  /// A point beside a strong neighbour: its column's top is the line rising to the neighbour, its own level lower. It's
  /// let go by the top (later rather than sooner) but lowered to its own level, never the line's.
  func testLoweredToThePointsOwnLevel() {
    var hold = held(until: 1, bursts: [1: [3: -20]])
    for second in 2...36 {
      var own = [Double?](repeating: nil, count: 10)
      own[3] = -80
      hold.seen(live([3: -45]), own: own, at: at(Double(second)))
    }
    XCTAssertEqual(hold.due(at: at(36.5)), [RollingHold.Write(point: 3, level: -80)])
  }

  /// A point lowered just as a burst hit its neighbour: the column's top rose with the line to the neighbour, but the
  /// point's own level didn't, so it isn't put back (it would be held at the line's level a whole hold time).
  func testNotPutBackToALineToANeighbour() {
    var hold = held(until: 36, bursts: [5: [3: -20]])
    let due = hold.due(at: at(36.2))
    XCTAssertEqual(due.map(\.point), [3])
    var own = [Double?](repeating: nil, count: 10)
    own[3] = -88
    hold.seen(live([3: -45, 4: -10]), own: own, at: at(36.4))
    hold.wrote(due, at: at(36.5))
    hold.seen(live(), at: at(37))
    XCTAssertEqual(hold.exact(Array(repeating: -90, count: 10), at: at(37.5)), [])
    // Its own level reached: put back to that.
    var other = held(until: 36, bursts: [5: [3: -20]])
    let lowered = other.due(at: at(36.2))
    own[3] = -25
    other.seen(live([3: -25]), own: own, at: at(36.4))
    other.wrote(lowered, at: at(36.5))
    other.seen(live(), at: at(37))
    XCTAssertEqual(other.exact(Array(repeating: -90, count: 10), at: at(37.5)), [RollingHold.Write(point: 3, level: -25)])
  }

  /// A gap of more than a sweep and a half between pictures (a picture dropped, the live screen off a moment) counts as
  /// the live trace back at every level.
  func testAGapOverASweepAndAHalfCountsAsSeen() {
    var hold = held(until: 10, bursts: [2: [3: -20]])
    hold.seen(live(), at: at(11.6))
    XCTAssertEqual(hold.gapsCounted, 1)
    XCTAssertEqual(hold.lastPictureAt, at(11.6))
    for second in 12...33 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(hold.due(at: at(33.5)), [], "seen at 11.6 s")
    for second in 34...43 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertEqual(hold.due(at: at(43.5)).map(\.point), [3])
  }

  /// Points written in two drawings between reads (put back, then lowered) are all checked at the next read.
  func testEveryPointWrittenSinceTheReadIsChecked() {
    var hold = held(until: 36, bursts: [5: [3: -20, 6: -20]])
    let due = hold.due(at: at(36.2))
    XCTAssertEqual(Set(due.map(\.point)), [3, 6])
    hold.seen(live([3: -25, 6: -26]), at: at(36.4))
    hold.wrote([due[0]], at: at(36.5))
    hold.wrote([due[1]], at: at(36.6))
    hold.seen(live(), at: at(37))
    let back = hold.exact(Array(repeating: -90, count: 10), at: at(37.5))
    XCTAssertEqual(Set(back.map(\.point)), [3, 6])
  }

  /// Another hold time (until cleared here) keeps a put-back due: the point is still put back at the next read.
  func testAnotherHoldTimeKeepsAPutBack() {
    var hold = held(until: 36, bursts: [5: [3: -20]])
    let due = hold.due(at: at(36.2))
    hold.seen(live([3: -25]), at: at(36.4))
    hold.wrote(due, at: at(36.5))
    hold.seen(live(), at: at(36.9))
    hold.hold(for: nil, at: at(37))
    XCTAssertEqual(hold.exact(Array(repeating: -90, count: 10), at: at(37.5)), [RollingHold.Write(point: 3, level: -25)])
  }

  /// Each point's own level from the picture's runs: its column's top where it's at least as high as its neighbours'
  /// columns, the run's bottom beside a higher one.
  func testEachPointsOwnLevelFromThePicture() throws {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48])
    let scale = GraphScale(level0: 10, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    var runs = [(top: Int, bottom: Int)?](repeating: (216, 216), count: 450)
    runs[100] = (130, 200)  // the line rising to point 101, its own row lower
    runs[101] = (24, 130)  // a burst at -0 dBm
    runs[102] = (130, 210)
    let picture = RollingHold.live(runs: runs, graph: graph, scale: scale, points: 450)
    XCTAssertEqual(picture.live[100], .level(scale.level(atRow: 130)))
    XCTAssertEqual(picture.own[100], scale.level(atRow: 200), "beside a higher neighbour: the run's bottom")
    XCTAssertEqual(picture.own[101], 0, "the top: its own row")
    XCTAssertEqual(picture.own[50], scale.level(atRow: 216))
    runs[200] = (130, 239)  // the line from a burst down to a point under the graph, on its last row inside
    runs[201] = (24, 130)
    let under = RollingHold.live(runs: runs, graph: graph, scale: scale, points: 450)
    XCTAssertEqual(under.own[200], scale.level(atRow: 240), "the graph's bottom level, or lower")
  }

  /// Measured on the bench (2026-12-08, +30 dBm at the top): noise under the graph is drawn on its last row inside
  /// (239 of 0–240), not on the bottom grid line. Read as a level there, it stood 4 dB over the held trace at 233 points,
  /// and the held trace was taken for one that doesn't follow.
  func testATraceOnTheLastRowIsUnderTheGraph() {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 24, 48])
    let scale = GraphScale(level0: 30, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let runs = [(top: Int, bottom: Int)?](repeating: (239, 239), count: 450)
    let picture = RollingHold.live(runs: runs, graph: graph, scale: scale, points: 450)
    XCTAssertEqual(picture.live[100], .below(-70))
    XCTAssertEqual(picture.own[100], -70, "the graph's bottom level, or lower")
  }

  /// A burst over points just lowered, in the sweep the write went with: put back, and no sign the held trace doesn't
  /// follow (those points' own levels are over it because the write lowered them).
  func testABurstOverPointsJustLoweredIsPutBack() {
    var hold = held(until: 36, bursts: [5: [2: -20, 3: -20, 4: -20, 5: -20]])
    let due = hold.due(at: at(36.2))
    XCTAssertEqual(Set(due.map(\.point)), [2, 3, 4, 5])
    hold.seen(live([2: -22, 3: -21, 4: -22, 5: -23]), at: at(36.4))
    hold.wrote(due, at: at(36.5))
    hold.seen(live(), at: at(37))
    let back = hold.exact(Array(repeating: -90, count: 10), at: at(37.5))
    XCTAssertEqual(Set(back.map(\.point)), [2, 3, 4, 5])
  }

  // MARK: From the third review

  /// A read at the clock's time doesn't let go of a bucket the latest picture still counts: pictures may lag on the
  /// frames queue, and points are judged due as of the latest one.
  func testAReadDoesntLetGoOfWhatTheLatestPictureStillCounts() {
    var hold = held(until: 20, bursts: [5: [3: -20]])
    // The pictures stop at 20 s (on the frames queue); a read at 40 s finds a level the pictures missed elsewhere.
    var levels = Array(repeating: -90.0, count: 10)
    levels[7] = -40
    hold.exact(levels, at: at(40))
    XCTAssertEqual(hold.due(at: hold.lastPictureAt ?? at(40)), [], "the burst at 5 s still held as of 20 s")
  }

  // MARK: The probe (fourth review)

  // MARK: The probe

  /// A probe goes with every batch, on one of its own writes: that point is written at the probe's level instead of
  /// its own, and the read that judges it (after a later drawing) writes its own. Measured again there, the held trace
  /// follows. Nothing else is written while the probe is out.
  func testAProbeGoesWithEveryBatchOnOneOfItsWrites() {
    var hold = RollingHold(window: 30)
    hold.exact(Array(repeating: -90, count: 10), at: at(0), drawing: 1)
    XCTAssertEqual(hold.following, .unknown)
    hold.seen(live([3: -20, 5: -30]), at: at(1))
    for second in 2...33 { hold.seen(live(), at: at(Double(second))) }
    let first = try? XCTUnwrap(hold.batch(at: at(33)))
    XCTAssertEqual(first?.writes.map(\.point), [3, 5])
    XCTAssertEqual(first?.probe, 3)
    XCTAssertEqual(first?.commands(trace: 2), ["trace 2 value 3 -150.00", "trace 2 value 5 -90.00"])
    hold.wrote(first!, at: at(33.2), drawing: 40)
    XCTAssertEqual(hold.probeRestore, RollingHold.Write(point: 3, level: -90), "the read writes its own level")
    XCTAssertNil(hold.batch(at: at(33.5)), "nothing while the probe is still to be judged")
    XCTAssertTrue(hold.wantsRead(at: at(33.5)))
    var levels = Array(repeating: -90.0, count: 10)
    levels[3] = -150
    XCTAssertEqual(hold.exact(levels, at: at(33.6), drawing: 40), [], "read with the probe's own drawing: not judged")
    XCTAssertEqual(hold.following, .unknown)
    levels[3] = -93  // the next sweep's level
    XCTAssertEqual(hold.exact(levels, at: at(34.5), drawing: 41), [RollingHold.Write(point: 3, level: -90)])
    XCTAssertEqual(hold.following, .yes)
    hold.putBack([RollingHold.Write(point: 3, level: -90)], at: at(34.6))
    hold.seen(live([7: -40]), at: at(35))
    for second in 36...66 { hold.seen(live(), at: at(Double(second))) }
    let next = hold.batch(at: at(66))
    XCTAssertEqual(next?.writes.map(\.point), [7])
    XCTAssertEqual(next?.probe, 7, "a probe with every batch")
  }

  /// Frozen on the tinySA (`trace 2 freeze on`): the probe's point still has the probe's level a drawing later. That
  /// batch's points go back to their levels from before, and a probe goes alone after that, every 15 s, on a point due,
  /// until one shows it follows again.
  func testAFrozenHeldTraceGetsItsWritesBack() {
    var hold = held(until: 36, bursts: [5: [2: -20, 3: -25]])
    var before = Array(repeating: -90.0, count: 10)
    before[2] = -20
    before[3] = -25
    hold.exact(before, at: at(36.1), drawing: 49)  // the read before a batch
    let batch = hold.batch(at: at(36.2))!
    XCTAssertEqual(batch.writes.map(\.point), [2, 3])
    let point = batch.probe!
    hold.wrote(batch, at: at(36.5), drawing: 50)
    hold.seen(live(), at: at(37))
    var levels = Array(repeating: -90.0, count: 10)
    levels[point] = -150  // not measured again: frozen
    let back = hold.exact(levels, at: at(37.5), drawing: 51)
    XCTAssertEqual(hold.following, .no)
    XCTAssertEqual(back, [RollingHold.Write(point: 2, level: -20), RollingHold.Write(point: 3, level: -25)])
    // Not put back yet (the app couldn't act): again at the next read.
    XCTAssertEqual(hold.exact(levels, at: at(38), drawing: 52), back)
    hold.putBack(back, at: at(38.1))
    levels[2] = -20
    levels[3] = -25
    XCTAssertEqual(hold.exact(levels, at: at(38.5), drawing: 53), [])
    // Due again: a probe alone, on one of them, 15 s after the last one.
    for second in 39...80 { hold.seen(live(), at: at(Double(second))) }
    XCTAssertNil(hold.batch(at: at(51)))
    let alone = hold.batch(at: at(52))
    XCTAssertEqual(alone?.writes.count, 1)
    XCTAssertEqual(alone?.probe, alone?.writes.first?.point)
    XCTAssertEqual(alone?.commands(trace: 2).count, 1)
  }

  /// Judged frozen, its writes still to go back, and then Clear Peaks: a frozen trace keeps its levels, so they go back
  /// at the first read after. Another span (or a setting that may have been one): the trace may have been unfrozen
  /// since and started over in the new span, where the old levels would go wrong, so only a probe still in tells, and
  /// with none out, nothing goes back.
  func testAnotherSpanPutsBackOnlyWhatAProbeShowsKept() {
    func judgedFrozen() -> RollingHold {
      var hold = held(until: 36, bursts: [5: [2: -20, 3: -25]])
      var before = Array(repeating: -90.0, count: 10)
      before[2] = -20
      before[3] = -25
      hold.exact(before, at: at(36.1), drawing: 49)
      let batch = hold.batch(at: at(36.2))!
      hold.wrote(batch, at: at(36.5), drawing: 50)
      var levels = Array(repeating: -90.0, count: 10)
      levels[batch.probe!] = -150
      _ = hold.exact(levels, at: at(37.5), drawing: 51)
      XCTAssertEqual(hold.following, .no)
      return hold
    }
    let after = Array(repeating: -90.0, count: 10)
    var cleared = judgedFrozen()
    cleared.startOver()
    XCTAssertEqual(
      Set(cleared.exact(after, at: at(38), drawing: 52)),
      [RollingHold.Write(point: 2, level: -20), RollingHold.Write(point: 3, level: -25)])
    var spanned = judgedFrozen()
    spanned.startOver(mayBeAnotherSpan: true)
    XCTAssertEqual(spanned.exact(after, at: at(38), drawing: 52), [])
  }

  /// The probe goes to the write whose level is nearest the live level the latest picture showed there: the next
  /// sweep's level, which it shows for a drawing as it goes down, is likeliest near the level it's lowered to.
  func testTheProbeGoesToTheWriteNearestTheLiveLevel() {
    var hold = held(until: 36, bursts: [5: [2: -20, 3: -20]])
    hold.seen(live([2: -95, 3: -90.5]), at: at(36.1))
    let batch = hold.batch(at: at(36.2))
    XCTAssertEqual(batch?.writes.map(\.point), [2, 3])
    XCTAssertEqual(batch?.probe, 3, "0.5 dB from its level, against 5")
  }

  /// A probe whose reply was lost (its drawing not known): not judged, its point's own level written once a read has it
  /// lower.
  func testAProbeWhoseReplyWasLost() {
    var hold = held(until: 36, bursts: [5: [2: -20]])
    let batch = hold.batch(at: at(36.2))!
    hold.wrote(batch, at: at(36.5), drawing: nil)
    hold.seen(live(), at: at(37))
    var levels = Array(repeating: -90.0, count: 10)
    levels[2] = -150
    XCTAssertEqual(hold.exact(levels, at: at(37.5), drawing: 51), [RollingHold.Write(point: 2, level: -90)])
    XCTAssertEqual(hold.following, .yes, "as it was")
  }

  /// The read's last line writes the probe's point's own level after the level is read (`probeRestore`): judged by the
  /// level read, nothing more to write, unless the sweep caught a level over it, which goes back in.
  func testTheProbesPointWrittenByTheRead() {
    var hold = held(until: 36, bursts: [5: [2: -20]])
    let batch = hold.batch(at: at(36.2))!
    XCTAssertEqual(batch.probe, 2)
    hold.wrote(batch, at: at(36.5), drawing: 50)
    XCTAssertEqual(hold.probeRestore, RollingHold.Write(point: 2, level: -90))
    var levels = Array(repeating: -90.0, count: 10)
    levels[2] = -93
    XCTAssertEqual(hold.exact(levels, at: at(37), drawing: 51, restored: true), [])
    XCTAssertEqual(hold.following, .yes)
    XCTAssertNil(hold.probeRestore)
    XCTAssertEqual(hold.held[2], -90, "as the read's last line left it")
    // A burst there in the sweep measured after the probe: written back over what the read's last line wrote.
    var other = held(until: 36, bursts: [5: [2: -20]])
    other.wrote(other.batch(at: at(36.2))!, at: at(36.5), drawing: 50)
    levels[2] = -40
    XCTAssertEqual(
      other.exact(levels, at: at(37), drawing: 51, restored: true), [RollingHold.Write(point: 2, level: -40)])
  }

  // MARK: Fifth review

  /// `data` prints the levels in the analyzer's unit, `trace 2 value` takes dBm (firmware v1.4-345: plot.c `value`,
  /// main.c `cmd_trace`): a level written goes back to dBm. Linear units and RAW can't be written.
  func testWritesGoInDBm() {
    XCTAssertEqual(RollingHold.offset(unit: "dBm"), 0)
    XCTAssertEqual(RollingHold.offset(unit: "dBmV") ?? 0, 46.99, accuracy: 0.01)
    XCTAssertEqual(RollingHold.offset(unit: "dBµV") ?? 0, 106.99, accuracy: 0.01)
    XCTAssertEqual(RollingHold.offset(unit: "dBV") ?? 0, -13.01, accuracy: 0.01)
    for unit in ["V", "Vpp", "W", "RAW"] { XCTAssertNil(RollingHold.offset(unit: unit), unit) }
    let offset = RollingHold.offset(unit: "dBµV")!
    XCTAssertEqual(RollingHold.Write(point: 17, level: 8).command(trace: 2, offset: offset), "trace 2 value 17 -98.99")
    let batch = RollingHold.Batch(writes: [RollingHold.Write(point: 3, level: 20)], probe: 0)
    XCTAssertEqual(
      batch.commands(trace: 2, offset: offset), ["trace 2 value 3 -86.99", "trace 2 value 0 -150.00"],
      "the probe's level is dBm")
  }

  /// In dBµV a probe reads back as -43 dBµV (-150 dBm): still the probe's level, frozen; the noise's level, following.
  func testAProbeJudgedInTheUnitsLevels() {
    var hold = RollingHold(window: 30)
    hold.offset = RollingHold.offset(unit: "dBµV")!
    hold.exact(Array(repeating: 17, count: 10), at: at(0), drawing: 1)
    hold.wrote(RollingHold.Batch(writes: [], probe: 4), at: at(0.1), drawing: 1)
    var levels = Array(repeating: 17.0, count: 10)
    levels[4] = -150 + hold.offset
    hold.exact(levels, at: at(1), drawing: 2)
    XCTAssertEqual(hold.following, .no)
    var other = RollingHold(window: 30)
    other.offset = hold.offset
    other.exact(Array(repeating: 17, count: 10), at: at(0), drawing: 1)
    other.wrote(RollingHold.Batch(writes: [], probe: 4), at: at(0.1), drawing: 1)
    levels[4] = 14
    other.exact(levels, at: at(1), drawing: 2)
    XCTAssertEqual(other.following, .yes)
  }


  /// The app lets go (quits, lends the tinySA, a program's session opens) with a probe out. The last probe showed the
  /// held trace following: it's taken to follow still, the probe's point gets its own level and the batch's points stay
  /// lowered. Never judged (or frozen when last judged): the batch's points go back to their levels from before. Once
  /// written, nothing's left.
  func testWhatsOutstandingAsTheAppLetsGo() {
    var hold = held(until: 36, bursts: [5: [2: -20, 3: -25]])
    var before = Array(repeating: -90.0, count: 10)
    before[2] = -20
    before[3] = -25
    hold.exact(before, at: at(36.1), drawing: 49)
    let batch = hold.batch(at: at(36.2))!
    XCTAssertEqual(hold.outstanding, [])
    hold.wrote(batch, at: at(36.3), drawing: 50)
    XCTAssertEqual(hold.outstanding, [RollingHold.Write(point: batch.probe!, level: -90)], "following, as last judged")
    hold.settled()
    XCTAssertEqual(hold.outstanding, [])
    XCTAssertNil(hold.probeRestore)

    var unjudged = RollingHold(window: 30)
    unjudged.exact(before, at: at(0), drawing: 1)
    for second in 1...36 { unjudged.seen(live(), at: at(Double(second))) }
    let first = unjudged.batch(at: at(36.2))!
    unjudged.wrote(first, at: at(36.3), drawing: 50)
    XCTAssertEqual(
      unjudged.outstanding, [RollingHold.Write(point: 2, level: -20), RollingHold.Write(point: 3, level: -25)],
      "never judged: the batch goes back")
  }

  /// The probe's line in the batch's commands is at its point's own place: a line refused there means no probe.
  func testTheProbesLine() {
    let batch = RollingHold.Batch(
      writes: [RollingHold.Write(point: 3, level: -90), RollingHold.Write(point: 5, level: -88)], probe: 5)
    XCTAssertEqual(batch.probeLine, 1)
    XCTAssertEqual(batch.commands(trace: 2), ["trace 2 value 3 -90.00", "trace 2 value 5 -150.00"])
    XCTAssertEqual(RollingHold.Batch(writes: [RollingHold.Write(point: 3, level: -90)], probe: 7).probeLine, 1)
    XCTAssertNil(RollingHold.Batch(writes: [RollingHold.Write(point: 3, level: -90)], probe: nil).probeLine)
  }

  /// Clear Peaks or another span with a probe out: a held trace that follows starts over, its probe's point measured
  /// again, and nothing is put back; a frozen one keeps its levels, the probe's among them, and what the app wrote goes
  /// back at the first read after.
  func testStartingOverWithAProbeOut() {
    func probed() -> RollingHold {
      var hold = held(until: 36, bursts: [5: [2: -20, 3: -25]])
      var before = Array(repeating: -90.0, count: 10)
      before[2] = -20
      before[3] = -25
      hold.exact(before, at: at(36.1), drawing: 49)
      hold.wrote(hold.batch(at: at(36.2))!, at: at(36.3), drawing: 50)
      hold.startOver()
      return hold
    }
    var following = probed()
    XCTAssertEqual(following.exact(Array(repeating: -90, count: 10), at: at(38), drawing: 52), [])
    var frozen = probed()
    var levels = Array(repeating: -90.0, count: 10)
    levels[2] = -150  // the probe's (on point 2: its live level is nearest its own)
    XCTAssertEqual(
      Set(frozen.exact(levels, at: at(38), drawing: 52)),
      [RollingHold.Write(point: 2, level: -20), RollingHold.Write(point: 3, level: -25)])
    XCTAssertEqual(frozen.following, .no)
  }

  /// The tinySA paused: it draws without measuring, so a probe still at -150 a drawing later says nothing. Not judged;
  /// its own level written by the read, it's done, and the batch stays to be undone if the next probe finds it frozen.
  func testAProbeIsntJudgedWhileTheAnalyzerIsPaused() {
    var hold = held(until: 36, bursts: [5: [2: -20]])
    var before = Array(repeating: -90.0, count: 10)
    before[2] = -20
    hold.exact(before, at: at(36.1), drawing: 49)
    let batch = hold.batch(at: at(36.2))!
    hold.wrote(batch, at: at(36.3), drawing: 50)
    var levels = Array(repeating: -90.0, count: 10)
    levels[batch.probe!] = -150
    XCTAssertEqual(hold.exact(levels, at: at(37), drawing: 51, restored: true, paused: true), [])
    XCTAssertEqual(hold.following, .yes, "as it was")
    XCTAssertNil(hold.probeRestore)
    XCTAssertEqual(hold.outstanding, [], "following as far as known")
  }

  /// The read that would judge the probe lost its reply: its last line may have written the point's level, so a read
  /// after it can't tell a frozen trace. Not judged; the point's level written if it's lower.
  func testAProbeWhoseJudgingReadWasLost() {
    var hold = held(until: 36, bursts: [5: [2: -20]])
    let batch = hold.batch(at: at(36.2))!
    hold.wrote(batch, at: at(36.3), drawing: 50)
    hold.probeLost()
    var levels = Array(repeating: -90.0, count: 10)
    levels[batch.probe!] = -150
    XCTAssertEqual(hold.exact(levels, at: at(38), drawing: 52), [RollingHold.Write(point: batch.probe!, level: -90)])
    XCTAssertEqual(hold.following, .yes, "not judged")
  }

  /// A burst on the probe's point in the sweep it went with: the pictures show it, and it goes back over what the read
  /// wrote, even when the next sweep's level there was over that too.
  func testABurstOnTheProbesPointInItsOwnSweep() {
    var hold = held(until: 36, bursts: [5: [2: -20]])
    var before = Array(repeating: -90.0, count: 10)
    before[2] = -20
    hold.exact(before, at: at(36.1), drawing: 49)
    let batch = hold.batch(at: at(36.2))!
    XCTAssertEqual(batch.probe, 2)
    hold.wrote(batch, at: at(36.3), drawing: 50)
    hold.seen(live([2: -30]), at: at(36.5))  // the sweep the probe went with, its picture after
    var levels = Array(repeating: -90.0, count: 10)
    levels[2] = -85  // the next sweep's level there, over the point's own
    let back = hold.exact(levels, at: at(37), drawing: 51, restored: true)
    XCTAssertEqual(back.first { $0.point == 2 }?.level, -30)
  }
}
