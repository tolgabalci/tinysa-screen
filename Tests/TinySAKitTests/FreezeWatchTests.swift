import XCTest

@testable import TinySAKit

/// Trace 1 frozen (TRACE › FREEZE), told from the pictures: a tinySA's screen, its trace kept or moved, its waterfall
/// going on.
final class FreezeWatchTests: XCTestCase {
  private let yellow: UInt32 = 0xFF00_FFFF
  private let black: UInt32 = 0xFF00_0000

  /// The tinySA's screen with a pixel of its waterfall in another blue each time: the analyzer drew a sweep.
  private func swept(_ screen: Snapshot, _ k: Int) -> Snapshot {
    var screen = screen
    let graph = Graph.find(on: screen)!
    let y = graph.bottom + 12
    screen.pixels[y * screen.width + graph.left + 40] = 0xFF00_0000 | UInt32(40 + k * 20) << 16
    return screen
  }

  /// The screen with Trace 1 drawn `rows` lower everywhere: a sweep of a live trace.
  private func moved(_ screen: Snapshot, by rows: Int) -> Snapshot {
    var screen = screen
    let graph = Graph.find(on: screen)!
    for x in graph.left..<graph.right {
      let ys = (graph.top...graph.bottom).filter { Graph.isTrace(screen.pixels[$0 * screen.width + x]) }
      for y in ys { screen.pixels[y * screen.width + x] = black }
      for y in ys where y + rows < graph.bottom { screen.pixels[(y + rows) * screen.width + x] = yellow }
    }
    return screen
  }

  private func at(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: 1_000_000 + seconds) }

  func testAFrozenTraceIsToldOnceItStaysWhileTheWaterfallGoesOn() throws {
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    XCTAssertNil(watch.seen(swept(screen, 0), at: at(0)))
    XCTAssertNil(watch.seen(swept(screen, 1), at: at(0.7)))
    XCTAssertNil(watch.seen(swept(screen, 2), at: at(1.4)), "Three pictures: not yet")
    XCTAssertEqual(watch.seen(swept(screen, 3), at: at(2.1)), true, "Four, over two seconds: frozen")
    XCTAssertNil(watch.seen(swept(screen, 4), at: at(2.8)), "Told once")
    XCTAssertEqual(watch.frozen, true)
    // Unfrozen: the next sweep moves it.
    XCTAssertEqual(watch.seen(moved(swept(screen, 5), by: 4), at: at(3.5)), false)
    XCTAssertEqual(watch.frozen, false)
  }

  /// A screen whose trace stays for a few sweeps and then moves, round after round, as a stand-in analyzer's did (six
  /// sweeps the same, one moved, one moved back, 0.7 s apart): told frozen in the first two rounds and never again,
  /// since each verdict that doesn't last doubles how long the trace must stay.
  func testATraceThatStaysAFewSweepsAndMovesIsToldFrozenTwiceAtMost() throws {
    try onlyOnDemand("freeze")
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    var verdicts: [(round: Int, frozen: Bool)] = []
    var sweep = 0
    for round in 0..<12 {
      for step in 0..<8 {
        let picture = step == 6 ? moved(swept(screen, sweep % 9), by: 4) : swept(screen, sweep % 9)
        if let verdict = watch.seen(picture, at: at(Double(sweep) * 0.7)) { verdicts.append((round, verdict)) }
        sweep += 1
      }
    }
    let frozen = verdicts.filter(\.frozen)
    XCTAssertEqual(frozen.map(\.round), [0, 1], "\(verdicts)")
    XCTAssertEqual(watch.needed, 8, "2 s, then 4, then 8: longer than the trace ever stays")
    XCTAssertEqual(watch.frozen, false)
  }

  /// After such verdicts a trace that's frozen for real is still told, once it has stayed the longer time. Left
  /// frozen for half a minute and then unfrozen, it puts the time back to 2 s.
  func testARealFreezeIsStillToldAndPutsTheTimeBack() throws {
    try onlyOnDemand("freeze")
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    var time = 0.0
    func sweeps(_ count: Int, moving: Bool = false) -> [Bool] {
      var verdicts: [Bool] = []
      for k in 0..<count {
        let picture = moving && k % 2 == 1 ? moved(swept(screen, k % 9), by: 4) : swept(screen, k % 9)
        if let verdict = watch.seen(picture, at: at(time)) { verdicts.append(verdict) }
        time += 0.7
      }
      return verdicts
    }
    XCTAssertEqual(sweeps(4), [true])
    XCTAssertEqual(sweeps(2, moving: true), [false], "moved 1.4 s after: it wasn't frozen")
    XCTAssertEqual(watch.needed, 4)
    XCTAssertEqual(sweeps(6), [], "3.5 s the same: not yet")
    XCTAssertEqual(sweeps(1), [true], "over 4 s: frozen")
    XCTAssertEqual(sweeps(50), [], "and it stays, for 35 s")
    XCTAssertEqual(sweeps(2, moving: true), [false], "unfrozen")
    XCTAssertEqual(watch.needed, FreezeWatch.span, "a verdict that lasted: back to 2 s")
    XCTAssertEqual(sweeps(3), [], "1.4 s since it moved back")
    XCTAssertEqual(sweeps(1), [true], "2.1 s: frozen, as at first")
  }

  /// Starting over (a read, a command followed) keeps how long a trace must stay, and it never passes a minute or so.
  func testStartingOverKeepsTheTimeAndItHasALongest() throws {
    try onlyOnDemand("freeze")
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    var time = 0.0
    for _ in 0..<8 {  // told frozen, moved at once, again and again
      var k = 0
      while watch.seen(swept(screen, k % 9), at: at(time)) != true {
        k += 1
        time += 0.7
        XCTAssertLessThan(k, 200)
      }
      time += 0.7
      XCTAssertEqual(watch.seen(moved(swept(screen, 3), by: 4), at: at(time)), false)
      time += 0.7
    }
    XCTAssertEqual(watch.needed, FreezeWatch.longest)
    watch.reset()
    XCTAssertNil(watch.frozen)
    XCTAssertEqual(watch.needed, FreezeWatch.longest)
    XCTAssertEqual(FreezeWatch().needed, FreezeWatch.span, "a new watch starts at 2 s")
  }

  func testALiveTraceIsLiveAtItsFirstMove() throws {
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    XCTAssertNil(watch.seen(swept(screen, 0), at: at(0)))
    XCTAssertEqual(watch.seen(moved(swept(screen, 1), by: 3), at: at(0.7)), false)
    XCTAssertNil(watch.seen(swept(screen, 2), at: at(1.4)), "Live already")
  }

  func testTheSameScreenAgainIsntFrozen() throws {
    // Nothing else changed either: a screen shown again (paused, say), not a sweep drawn with the trace kept.
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    for k in 0..<8 { XCTAssertNil(watch.seen(screen, at: at(Double(k) * 0.7))) }
    XCTAssertNil(watch.frozen)
  }

  func testFourPicturesInUnderTwoSecondsArentEnough() throws {
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    for k in 0..<4 { XCTAssertNil(watch.seen(swept(screen, k), at: at(Double(k) * 0.3))) }
    XCTAssertEqual(watch.seen(swept(screen, 4), at: at(2.0)), true)
  }

  func testATraceHeldAtTheGraphsEdgeIsntJudged() throws {
    // Out of range (signals below the bottom), a live trace is a flat line at the edge too.
    var screen = try Fixture.screen("screen-915.png")
    let graph = Graph.find(on: screen)!
    for i in screen.pixels.indices where Graph.isTrace(screen.pixels[i]) { screen.pixels[i] = black }
    for x in graph.left..<graph.right { screen.pixels[(graph.bottom - 1) * screen.width + x] = yellow }
    var watch = FreezeWatch()
    for k in 0..<8 { XCTAssertNil(watch.seen(swept(screen, k), at: at(Double(k) * 0.7))) }
    XCTAssertNil(watch.frozen)
  }

  func testAMenuOverTheGraphStartsAgain() throws {
    let screen = try Fixture.screen("screen-915.png")
    let menu = try Fixture.screen("screen-menu.png")
    var watch = FreezeWatch()
    XCTAssertNil(watch.seen(swept(screen, 0), at: at(0)))
    XCTAssertNil(watch.seen(swept(screen, 1), at: at(0.7)))
    XCTAssertNil(watch.seen(menu, at: at(1.4)))
    XCTAssertNil(watch.seen(swept(screen, 2), at: at(2.1)))
    XCTAssertNil(watch.seen(swept(screen, 3), at: at(2.8)), "Counted again from after the menu")
  }

  /// The screen with a slow sweep's progress line `length` pixels long under the graph, as v1.4-333 draws it.
  private func progress(_ screen: Snapshot, _ length: Int) -> Snapshot {
    var screen = screen
    let graph = Graph.find(on: screen)!
    let y = screen.height - 9
    for x in graph.left..<min(graph.left + length, screen.width) { screen.pixels[y * screen.width + x] = 0xFF00_FF00 }
    return screen
  }

  func testASlowSweepsProgressLineIsntASweep() throws {
    // A sweep over a second draws its progress every 8 points: pictures come with only that line changed, the
    // trace the same until the sweep ends. Neither the line nor such a sweep counts.
    let screen = try Fixture.screen("screen-915.png")
    var watch = FreezeWatch()
    for k in 0..<12 { XCTAssertNil(watch.seen(progress(screen, 10 + 20 * k), at: at(Double(k) * 0.7)), "picture \(k)") }
    XCTAssertNil(watch.frozen)
    // The waterfall going on too (a slow sweep's end), the line drawn: still not judged.
    for k in 12..<20 {
      XCTAssertNil(watch.seen(progress(swept(screen, k), 10 + 20 * (k - 12)), at: at(Double(k) * 0.7)))
    }
    XCTAssertNil(watch.frozen)
    // The line's row changing alone isn't the rest of the screen moving.
    let graph = Graph.find(on: screen)!
    XCTAssertFalse(
      FreezeWatch.restChanged(
        progress(screen, 30).pixels, progress(screen, 90).pixels, width: screen.width, graph: graph))
    XCTAssertTrue(FreezeWatch.progressShown(progress(screen, 30), graph: graph))
    XCTAssertFalse(FreezeWatch.progressShown(screen, graph: graph))
  }

  func testATraceRedrawnBitByBitIsntFrozen() throws {
    try onlyOnDemand("freeze")
    // Over 10 s a sweep redraws the traces every 8 points: Trace 1 a few columns at a time, the waterfall going on.
    // (The analyzer draws its progress line then too, which stops the judging; this is without it.) Held up against
    // the run's first picture, 2 % more each time starts the run again before four pictures count.
    let screen = try Fixture.screen("screen-915.png")
    let graph = Graph.find(on: screen)!
    let moved = self.moved(screen, by: 5)
    var watch = FreezeWatch()
    let width = graph.right - graph.left
    for k in 0..<30 {
      var picture = swept(screen, k)
      // Columns up to k × 2 % of the graph redrawn from the next sweep.
      let redrawn = graph.left + min(width, width * 2 * k / 100)
      for y in 0..<screen.height {
        for x in graph.left..<redrawn { picture.pixels[y * screen.width + x] = moved.pixels[y * screen.width + x] }
      }
      XCTAssertNotEqual(watch.seen(picture, at: at(Double(k) * 0.7)), true, "picture \(k)")
    }
    XCTAssertNotEqual(watch.frozen, true)
  }

  /// While the set-up may have changed (not read again yet), a Trace 1 that stays put isn't called frozen: it may be a
  /// hold set at the analyzer. One that moves is live whatever. Read again, a frozen one is told.
  func testFrozenWaitsForAReadButLiveDoesnt() throws {
    let screen = try Fixture.screen("screen-915.png")
    let keeper = SetupKeeper(session: Session())
    let live = AnalyzerTraces.State([
      .init(on: true, mode: .live), .init(on: true, mode: .maxDecay), .init(on: false, mode: .live),
      .init(on: false, mode: .live),
    ])
    keeper.know(AnalyzerSetup.State(traces: live), stale: true)
    for k in 0..<6 { keeper.traceSeen(swept(screen, k), at: at(Double(k) * 0.7)) }
    XCTAssertNil(keeper.state.traceOneFrozen, "still, but maybe a hold: not frozen until it's read")
    keeper.traceSeen(moved(swept(screen, 6), by: 4), at: at(4.2))
    XCTAssertEqual(keeper.state.traceOneFrozen, false, "moving: live")
    keeper.know(AnalyzerSetup.State(traces: live, traceOneFrozen: false), stale: false)
    for k in 7..<13 { keeper.traceSeen(swept(moved(screen, by: 4), k), at: at(Double(k) * 0.7)) }
    XCTAssertEqual(keeper.state.traceOneFrozen, true, "read again, staying put: frozen")
  }

  /// A keypad open on the latest picture: a program's session isn't set up by reading (a read would be refused, or
  /// held until it closes); once it's closed, it is.
  func testNoSetUpReadWhileAKeypadShows() throws {
    let session = Session()
    let keeper = SetupKeeper(session: session)
    XCTAssertFalse(keeper.keypadShown, "no picture yet")
    session.recorder.add(try Fixture.screen("screen-keypad.png"), at: Date())
    XCTAssertTrue(keeper.keypadShown)
    XCTAssertNil(keeper.readBetweenSweeps(), "not read, nothing sent")
    XCTAssertFalse(keeper.readFailedLately, "a keypad isn't a read with no answer")
    session.recorder.add(try Fixture.screen("screen-915.png"), at: Date().addingTimeInterval(0.1))
    XCTAssertFalse(keeper.keypadShown)
  }

  /// The app opened onto the tinySA's Version screen (CONFIG › VERSION: white words on black, no graph), which waits
  /// for a touch and answers nothing a sweep runs. The set-up made as the tinySA is found, a program's before its
  /// screenshot, and a read were each sent and waited for 30 s in vain ("setup read: no answer", about once a minute on
  /// a tinySA Ultra+ on v1.4-345). They're put off with nothing sent, the window told, and they go once the graph is back.
  func testASetUpOnTheVersionScreenIsPutOffWithNothingSent() throws {
    let session = Session()
    let keeper = SetupKeeper(session: session)
    let putOff = LockedValue(0)
    keeper.onPutOff = { putOff.value += 1 }
    let white = Snapshot.pixel(r: 255, g: 255, b: 255)
    let version = Snapshot(
      width: 480, height: 320,
      pixels: (0..<320).flatMap { y in
        (0..<480).map { x in (y - 5) % 15 < 11 && x >= 5 && x < 200 && (x * 7 + y * 3) % 5 < 2 ? white : self.black }
      })
    XCTAssertEqual(ScreenState.of(version), .other)
    session.recorder.add(version, at: Date())
    XCTAssertEqual(keeper.waitingScreen(), .other)
    let asked = Date()
    let found = keeper.setUp(AnalyzerSetup.Item.required, fresh: true, unfreeze: true, for: "the tinySA found")
    let program = keeper.setUp(AnalyzerSetup.Item.required, mayRead: true, for: "a program's screenshot")
    let inSession = keeper.setUp(AnalyzerSetup.Item.required, mayRead: false, for: "a program's peaks")
    XCTAssertNil(keeper.read(for: "a Trace menu opened"))
    XCTAssertLessThan(Date().timeIntervalSince(asked), 2, "nothing sent, so nothing waited for")
    for outcome in [found, program, inSession] {
      XCTAssertTrue(outcome.putOff)
      XCTAssertEqual(outcome.failure, SetupKeeper.screenWaits)
      XCTAssertEqual(outcome.fixed, [])
    }
    XCTAssertEqual(putOff.value, 4, "the window told each time")
    XCTAssertFalse(keeper.readFailedLately, "the tinySA didn't fail to answer")
    // Its graph back: nothing waits.
    session.recorder.add(try Fixture.screen("screen-915.png"), at: Date().addingTimeInterval(0.1))
    XCTAssertNil(keeper.waitingScreen())
    // A menu beside the graph doesn't wait either; a keypad does.
    session.recorder.add(try Fixture.screen("screen-menu.png"), at: Date().addingTimeInterval(0.2))
    XCTAssertNil(keeper.waitingScreen())
    session.recorder.add(try Fixture.screen("screen-keypad.png"), at: Date().addingTimeInterval(0.3))
    XCTAssertEqual(keeper.waitingScreen(), .numberKeypad)
  }

  func testTheSetUpKnowsAFrozenTraceOneAndUnfreezesIt() {
    let live = AnalyzerTraces.State([
      .init(on: true, mode: .live), .init(on: true, mode: .maxDecay), .init(on: false, mode: .live),
      .init(on: false, mode: .live),
    ])
    let frozen = AnalyzerSetup.State(traces: live, traceOneFrozen: true)
    let differences = AnalyzerSetup.differences(frozen, items: [.trace1])
    XCTAssertEqual(differences.map(\.now), ["Trace 1 is frozen (TRACE › FREEZE)"])
    XCTAssertEqual(AnalyzerSetup.commands(for: differences, state: frozen), ["trace 1 freeze off"])
    XCTAssertEqual(AnalyzerSetup.assuming(frozen, after: ["trace 1 freeze off"]).traceOneFrozen, false)
    XCTAssertEqual(
      AnalyzerSetup.assuming(AnalyzerSetup.State(traces: live), after: ["trace 1 freeze on"]).traceOneFrozen, true)
    XCTAssertTrue(AnalyzerSetup.differences(AnalyzerSetup.State(traces: live), items: [.trace1]).isEmpty)
  }
}
