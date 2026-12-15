import XCTest

@testable import TinySAKit

/// How the live screen's drawings are told into sweeps, and a recording's sweeps into read and unread (`unread-exact`):
/// the cases where an earlier build said what the data didn't bear out. scripts/live-check.py has each of them on
/// its stand-in analyzer too.
final class SweepAccountingTests: XCTestCase {
  /// A drawing begun within half a measuring of the one before it is taken for one read back to back with it only
  /// with a backlog behind it (what the Mac's USB driver kept): with nothing waiting, the gap is the analyzer's own,
  /// its measuring faster than the one learned (a wider RBW set at the analyzer, no program saying so), learned in
  /// turn. An earlier build took any such gap for back to back, and never learned the faster measuring.
  func testABackToBackDrawingNeedsABacklogBehindIt() {
    XCTAssertFalse(Session.readBackToBack(gap: 0.45, measure: 1.0, behind: 0), "the measuring halved")
    XCTAssertFalse(Session.readBackToBack(gap: 0.45, measure: 1.0, behind: 2_000), "a moment's bytes behind")
    XCTAssertTrue(Session.readBackToBack(gap: 0.01, measure: 1.0, behind: 200_000), "read back to back")
    XCTAssertTrue(Session.readBackToBack(gap: 0.45, measure: 1.0, behind: 200_000))
    XCTAssertFalse(Session.readBackToBack(gap: 0.6, measure: 1.0, behind: 200_000), "a measuring's gap")
  }

  /// A region that isn't the graph's first cell, under 0.1 s after the drawing before's last, is that drawing's still,
  /// though the time going by closed it (the Mac held the reading up after a parse; the rest then came from its USB
  /// driver's backlog, timed as it came). An earlier build began a sweep with it, one that isn't.
  func testARegionSoonAfterAClosedDrawingContinuesIt() {
    XCTAssertTrue(Session.continuesDrawing(pause: 0.02, opens: false, measure: 0.5, unfinished: false))
    XCTAssertTrue(Session.continuesDrawing(pause: 0.02, opens: false, measure: nil, unfinished: false))
    XCTAssertFalse(Session.continuesDrawing(pause: 0.02, opens: true, measure: 0.5, unfinished: false), "a sweep's")
    XCTAssertTrue(Session.continuesDrawing(pause: 0.3, opens: false, measure: 0.5, unfinished: false))
    XCTAssertFalse(Session.continuesDrawing(pause: 0.6, opens: false, measure: 0.5, unfinished: false))
    XCTAssertTrue(Session.continuesDrawing(pause: 2, opens: false, measure: 0.5, unfinished: true))
    XCTAssertFalse(Session.continuesDrawing(pause: .infinity, opens: false, measure: 0.5, unfinished: true))

    // The drawing closed by the time going by, then its rest: the same drawing, counted once.
    var bursts = Bursts()
    let start = Date()
    bursts.region(at: start, continuing: false, opens: true)
    bursts.region(at: start.addingTimeInterval(0.01), continuing: true, opens: false)
    bursts.tick(start.addingTimeInterval(0.35))
    XCTAssertFalse(bursts.drawing, "closed by the time going by")
    XCTAssertEqual(bursts.count, 1)
    bursts.region(at: start.addingTimeInterval(0.03), continuing: true, opens: false)
    XCTAssertTrue(bursts.drawing, "open again")
    XCTAssertEqual(bursts.count, 0, "not counted twice")
    bursts.tick(start.addingTimeInterval(0.5))
    XCTAssertEqual(bursts.count, 1)
  }

  /// A recording asks which sweeps it shows weren't read once its wait for the reads on their way is over: a sweep
  /// still on its way then (its reply lost, or not levels, sent again with another) is unread, its levels in nothing
  /// it holds. An earlier build left any sweep on its way out of the unread, so a recording could say `unread: 0` and
  /// `from: "data"` without that sweep's levels.
  func testASweepWhoseReadIsStillOnItsWayIsUnread() {
    let session = Session()
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    session.sweepEnds = [1: start.addingTimeInterval(1), 2: start.addingTimeInterval(2), 3: start.addingTimeInterval(3)]
    session.sweepsRead = [1, 3]
    session.readsInFlight = [2]
    let counted = session.sweepsUnread(endedAfter: start, by: start.addingTimeInterval(4))
    XCTAssertEqual(counted.seen, 3)
    XCTAssertEqual(counted.unread.map(\.sweep), [2])
    XCTAssertEqual(session.sweeps(endedAfter: start, by: start.addingTimeInterval(4)).unread, 1)
  }

  /// A read's reply heard: its levels go to those who want each sweep's first, and only then is its sweep read and no
  /// longer on its way, so a recording waiting for the reads on their way never finds one arrived whose levels aren't
  /// in it yet. An earlier build marked it read first. A reply that isn't levels marks nothing read.
  func testAReadCountsOnlyOnceItsLevelsAreHandedOn() {
    let session = Session()
    session.readsInFlight = [0]
    let seen = Locked<[String]>([])
    // Called on this thread, within `heard`, the session's lock not held.
    let token = session.onLevels { levels, _, _, _ in
      let state = (session.readsInFlight.contains(0), session.sweepsRead.contains(0))
      seen.value.append("levels \(levels.count): on its way \(state.0), read \(state.1)")
    }
    defer { session.removeLevelsHandler(token) }
    let levels = (0..<450).map { _ in "-7.500000e+01" }.joined(separator: "\r\n")
    session.heard(ConsoleRun.Sent(command: "data 2", reply: levels, t0: Date(), t1: Date()))
    XCTAssertEqual(seen.value, ["levels 450: on its way true, read false"])
    XCTAssertTrue(session.sweepsRead.contains(0))
    XCTAssertFalse(session.readsInFlight.contains(0))

    session.sweepsRead = []
    session.readsInFlight = [0]
    session.heard(ConsoleRun.Sent(command: "data 2", reply: "bulk not a level", t0: Date(), t1: Date()))
    XCTAssertEqual(seen.value.count, 1, "nothing handed on")
    XCTAssertFalse(session.sweepsRead.contains(0), "not read")
    XCTAssertFalse(session.readsInFlight.contains(0), "no longer on its way")
  }

  /// Far behind the stream (read from what the Mac's USB driver kept), a read goes with a drawing only if the smallest
  /// of the latest sweep-sized drawings leaves a quarter of a drawing to come; otherwise it waits for the next drawing,
  /// a sweep later, the one between counted unread, rather than take a later sweep's levels for this one's. Near the
  /// stream the rule is as it was. Before this, a read went 144 KB behind its drawing's first region with 21 KB to come
  /// by the smallest of the latest: that drawing was over, and the read got a later sweep.
  func testAReadFarBehindGoesWithItsDrawingOnlyWithAClearMargin() {
    let sizes = [166_475, 170_120, 175_300, 181_000]
    let typical = 172_710
    XCTAssertFalse(Session.readsInTime(behind: 143_780, drawn: 1_200, sizes: sizes, typical: typical), "144 KB behind")
    XCTAssertTrue(
      Session.readsInTime(behind: 18_000, drawn: 1_200, sizes: sizes, typical: typical),
      "18 KB behind, as measured under load: still with its drawing")
    XCTAssertTrue(Session.readsInTime(behind: 9_000, drawn: 1_200, sizes: sizes, typical: typical), "near the stream")
    XCTAssertFalse(Session.readsInTime(behind: 165_000, drawn: 1_200, sizes: sizes, typical: typical), "all of it here")
    XCTAssertTrue(Session.readsInTime(behind: 2_000, drawn: 0, sizes: [], typical: nil), "no drawing known: near")
    XCTAssertFalse(Session.readsInTime(behind: 20_000, drawn: 0, sizes: [], typical: nil), "no drawing known: far")
  }

  /// The graph's left edge as a live screen starts over a picture with its grid hidden (a keypad, a menu): the edge
  /// found last on this connection, else the tinySA's own (x = 30 on both models), so a sweep's drawing still begins at
  /// its first cell. Once it took an eighth of the screen (60 on a tinySA Ultra), and drawings read back to back
  /// were taken for one.
  func testTheGraphsLeftEdgeWithItsGridHidden() {
    XCTAssertEqual(Session.graphLeft(found: nil, last: nil, width: 480, tinySA: true), 30)
    XCTAssertEqual(Session.graphLeft(found: nil, last: nil, width: 320, tinySA: true), 30)
    XCTAssertEqual(Session.graphLeft(found: nil, last: 31, width: 480, tinySA: true), 31, "as found before")
    XCTAssertEqual(Session.graphLeft(found: 30, last: 45, width: 480, tinySA: true), 30, "as found now")
    XCTAssertEqual(Session.graphLeft(found: nil, last: nil, width: 480, tinySA: false), 60, "not a tinySA")
  }

  /// A recording holds the levels of each sweep it shows, the one being drawn as it began among them: that sweep's
  /// read went with its drawing, so its levels are of a sweep done before the recording began, but the GIF shows its
  /// trace drawn. A sweep over before it began isn't its, nor one whose drawing ended after it stopped. Once it
  /// dropped the first one's levels yet counted it read: `from: "data"` without the levels of a sweep it showed.
  func testARecordingHoldsTheLevelsOfEachSweepItShows() {
    let began = Date(timeIntervalSinceReferenceDate: 1000)
    func peak(at point: Int, _ level: Double) -> [Double] { (0..<450).map { $0 == point ? level : -90 } }
    func at(_ seconds: TimeInterval) -> Date { began.addingTimeInterval(seconds) }
    let span = SweepRange(start: 900_000_000, stop: 930_000_000, points: 450)

    // Sweep 10 being drawn as it began (begun 0.2 s before), its end not noted yet as its levels come.
    var shown = ShownLevels(first: 10, began: began, window: nil, count: 5)
    shown.heard(peak(at: 100, -30), done: at(-0.2), span: span, sweep: 10, firstEnded: nil)
    XCTAssertTrue(shown.held.isEmpty, "waits for its drawing's end to be noted")
    shown.heard(peak(at: 200, -50), done: at(0.6), span: span, sweep: 11, firstEnded: at(0.25))
    shown.heard(peak(at: 300, -60), done: at(1.4), span: span, sweep: 12, firstEnded: at(0.25))
    XCTAssertEqual(shown.held, [10, 11, 12])
    // Stopped as sweep 13 was drawn: its levels come during the wait for reads on their way, but it isn't one it shows.
    shown.stop()
    shown.heard(peak(at: 400, -20), done: at(2.2), span: span, sweep: 13, firstEnded: at(0.25))
    XCTAssertEqual(shown.finish(shown: [10, 11, 12]), [], "none it shows unread")
    XCTAssertEqual(shown.held, [10, 11, 12])
    let levels = shown.peaks.tally(span: span, end: at(2)).entries.map(\.level)
    XCTAssertTrue(levels.contains(-30), "the first sweep's peak, the strongest it showed: \(levels)")
    XCTAssertFalse(levels.contains(-20), "not the peak of a sweep drawn after it stopped: \(levels)")

    // Sweep 10 over just before it began (its end noted a moment later): not one it shows.
    var over = ShownLevels(first: 10, began: began, window: nil, count: 5)
    over.heard(peak(at: 100, -30), done: at(-0.6), span: span, sweep: 10, firstEnded: nil)
    over.heard(peak(at: 200, -50), done: at(0.3), span: span, sweep: 11, firstEnded: at(-0.05))
    over.heard(peak(at: 9, -40), done: at(0.4), span: span, sweep: 9, firstEnded: at(-0.05))
    XCTAssertEqual(over.held, [11], "nor sweep 9, over before it")
    XCTAssertEqual(over.finish(shown: [11]), [])
    XCTAssertFalse(over.peaks.tally(span: span, end: at(2)).entries.map(\.level).contains(-30))

    // Sweep 10's end still not noted when a later sweep's levels come: being drawn as it began, so its.
    var unnoted = ShownLevels(first: 10, began: began, window: nil, count: 5)
    unnoted.heard(peak(at: 100, -30), done: at(-0.2), span: span, sweep: 10, firstEnded: nil)
    unnoted.heard(peak(at: 200, -50), done: at(0.6), span: span, sweep: 11, firstEnded: nil)
    XCTAssertEqual(unnoted.held, [10, 11])
  }

  /// A clear while the first sweep waits (its drawing paused, its end as the pause closed it, not noted anew yet): it
  /// waits behind that sweep, which is decided with the next sweep's levels on its last end, and is taken after it, in
  /// order. An earlier build decided the first sweep at the clear, on the end as the pause closed it: `unread: 1` for a
  /// sweep that was read.
  func testAClearWaitsBehindTheFirstSweep() {
    let began = Date(timeIntervalSinceReferenceDate: 1000)
    func at(_ seconds: TimeInterval) -> Date { began.addingTimeInterval(seconds) }
    func peak(at point: Int, _ level: Double) -> [Double] { (0..<450).map { $0 == point ? level : -90 } }
    let span = SweepRange(start: 900_000_000, stop: 930_000_000, points: 450)
    var shown = ShownLevels(first: 10, began: began, window: nil, count: 5)
    shown.heard(peak(at: 100, -30), done: at(-0.2), span: span, sweep: 10, firstEnded: at(-0.05))
    shown.clear(at: at(0.05), firstEnded: at(-0.05))
    XCTAssertTrue(shown.held.isEmpty, "the clear decides nothing")
    shown.heard(peak(at: 200, -50), done: at(0.6), span: span, sweep: 11, firstEnded: at(0.12))
    XCTAssertEqual(shown.held, [10, 11])
    let tally = shown.peaks.tally(span: span, end: at(2))
    XCTAssertEqual(tally.clears, [at(0.05)], "taken between them")
    XCTAssertEqual(Set(tally.entries.map(\.level)), [-30, -50], "each sweep's peak, one each side of the clear")
    XCTAssertEqual(shown.finish(shown: [10, 11]), [])
  }

  /// Levels that come once a recording stopped, of another span than those it holds, are none of its: `record` puts
  /// its span back after it stops, and a read then sent the paused way takes the latest counted sweep's number, which
  /// can be one it shows. An earlier build held them by that number: the levels of another span over its own.
  func testLevelsOfTheSpanPutBackAreNoneOfIts() {
    let began = Date(timeIntervalSinceReferenceDate: 1000)
    func peak(at point: Int, _ level: Double) -> [Double] { (0..<450).map { $0 == point ? level : -90 } }
    let own = SweepRange(start: 915_000_000, stop: 917_000_000, points: 450)
    let back = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    var shown = ShownLevels(first: 0, began: began, window: nil, count: 5)
    shown.heard(peak(at: 100, -30), done: began.addingTimeInterval(0.8), span: own, sweep: 1, firstEnded: nil)
    shown.heard(peak(at: 200, -40), done: began.addingTimeInterval(1.6), span: own, sweep: 2, firstEnded: nil)
    shown.stop()
    shown.heard(peak(at: 300, -10), done: began.addingTimeInterval(2.9), span: back, sweep: 2, firstEnded: nil)
    XCTAssertEqual(shown.finish(shown: [1, 2]), [])
    XCTAssertEqual(shown.peaks.span, own, "its own span's")
    let levels = shown.peaks.tally(span: own, end: began.addingTimeInterval(3)).entries.map(\.level)
    XCTAssertEqual(Set(levels), [-30, -40], "not the span put back's peak: \(levels)")
  }

  /// A recording's levels handler is taken before it begins: levels heard in between wait for its start, then are
  /// decided as any are. An earlier build took its start first, and a reply handed on in between was never heard.
  func testLevelsHeardBeforeTheStartWaitForIt() {
    let began = Date(timeIntervalSinceReferenceDate: 1000)
    let flat = [Double](repeating: -80, count: 450)
    var shown = ShownLevels(first: 10, window: nil, count: 5)
    shown.heard(flat, done: began.addingTimeInterval(-0.2), span: nil, sweep: 10, firstEnded: nil)
    shown.heard(flat, done: began.addingTimeInterval(0.6), span: nil, sweep: 11, firstEnded: began.addingTimeInterval(0.25))
    XCTAssertTrue(shown.held.isEmpty, "nothing decided before it began")
    shown.begin(at: began, firstEnded: began.addingTimeInterval(0.25))
    XCTAssertEqual(shown.held, [10, 11])
  }

  /// The first sweep's drawing held up inside (the Mac busy, or the analyzer waiting on USB): the pause closed the
  /// drawing and its end was noted then, before the recording began; the rest opened it again and it ended after.
  /// Its levels come before its end is noted anew: they wait for the next sweep's, by when it is, and are held. Build
  /// 214 dropped them on the first end: `unread: 1` and the screen's peaks, for a sweep that was read.
  func testTheFirstSweepIsDecidedOnItsLastEnd() {
    let began = Date(timeIntervalSinceReferenceDate: 1000)
    func at(_ seconds: TimeInterval) -> Date { began.addingTimeInterval(seconds) }
    func peak(at point: Int, _ level: Double) -> [Double] { (0..<450).map { $0 == point ? level : -90 } }
    var shown = ShownLevels(first: 10, began: began, window: nil, count: 5)
    // Its end as the pause closed it: 0.05 s before the recording began.
    shown.heard(peak(at: 100, -30), done: at(-0.2), span: nil, sweep: 10, firstEnded: at(-0.05))
    XCTAssertTrue(shown.held.isEmpty, "waits for anything later")
    // The next sweep's levels: its end noted anew by then, 0.12 s after the recording began.
    shown.heard(peak(at: 200, -50), done: at(0.6), span: nil, sweep: 11, firstEnded: at(0.12))
    XCTAssertEqual(shown.held, [10, 11])
    XCTAssertEqual(shown.finish(shown: [10, 11]), [], "none it shows unread")

    // Stopped before anything later came: the session's count at the end decides.
    var short = ShownLevels(first: 10, began: began, window: nil, count: 5)
    short.heard(peak(at: 100, -30), done: at(-0.2), span: nil, sweep: 10, firstEnded: at(-0.05))
    short.stop()
    XCTAssertEqual(short.finish(shown: [10]), [])
    XCTAssertEqual(short.held, [10])
  }

  /// A sweep it shows whose levels came only after it stopped waiting for reads on their way (the session held up over
  /// 2 s) is unread, though the session marks it read when its reply comes. Once it asked the session which sweeps
  /// were read once its labels were read (up to 90 s later), so it said `unread: 0` and `from: "data"` without that
  /// sweep's levels.
  func testASweepWhoseLevelsCameTooLateIsUnread() {
    let began = Date(timeIntervalSinceReferenceDate: 1000)
    let flat = [Double](repeating: -80, count: 450)
    var shown = ShownLevels(first: 0, began: began, window: nil, count: 5)
    shown.heard(flat, done: began.addingTimeInterval(0.8), span: nil, sweep: 1, firstEnded: nil)
    shown.heard(flat, done: began.addingTimeInterval(1.6), span: nil, sweep: 2, firstEnded: nil)
    shown.stop()
    // Sweep 3's reply came once the wait was over, the levels handler gone: never heard here.
    XCTAssertEqual(shown.finish(shown: [1, 2, 3]), [3])
    // The session marks it read all the same: the recording's count is its own.
    let session = Session()
    session.sweepEnds = [
      1: began.addingTimeInterval(0.8), 2: began.addingTimeInterval(1.6), 3: began.addingTimeInterval(2.4),
    ]
    session.sweepsRead = [1, 2, 3]
    XCTAssertEqual(session.sweepsShown(endedAfter: began, by: began.addingTimeInterval(3)), [1, 2, 3])
    XCTAssertEqual(session.sweepEnded(3), began.addingTimeInterval(2.4))
    XCTAssertEqual(
      session.sweeps(endedAfter: began, by: began.addingTimeInterval(3)).unread, 0,
      "the session's count, which an earlier build's recordings asked, has it read")
  }

  /// The levels handed on say which sweep they are: the one the read went with, as `sweepsSeen` counts them (the
  /// latest the paused way, none seen yet here).
  func testTheLevelsHandedOnSayWhichSweep() {
    let session = Session()
    let seen = Locked<[Int]>([])
    let token = session.onLevels { _, _, _, sweep in seen.value.append(sweep) }
    defer { session.removeLevelsHandler(token) }
    let levels = (0..<450).map { _ in "-7.500000e+01" }.joined(separator: "\r\n")
    session.heard(ConsoleRun.Sent(command: "data 2", reply: levels, t0: Date(), t1: Date()))
    XCTAssertEqual(seen.value, [0])
  }

  /// No measuring is learned from the gap after a drawing the Mac paused reading inside: its last regions were parsed
  /// late, so the gap is short. Once it learned it, and two such within four sweeps lowered the measuring that tells
  /// a pause inside a drawing from a new sweep, so a later pause could split a drawing in two (`unread` one too many).
  func testNoMeasuringIsLearnedAfterADrawingPausedInside() {
    XCTAssertTrue(Session.learnsMeasure(gap: 0.45, backToBack: false, fellBehind: false, paused: false))
    XCTAssertFalse(Session.learnsMeasure(gap: 0.3, backToBack: false, fellBehind: false, paused: true), "paused inside")
    XCTAssertFalse(Session.learnsMeasure(gap: 0.45, backToBack: true, fellBehind: false, paused: false), "back to back")
    XCTAssertFalse(Session.learnsMeasure(gap: 0.45, backToBack: false, fellBehind: true, paused: false), "behind")
    XCTAssertFalse(Session.learnsMeasure(gap: 0.05, backToBack: false, fellBehind: false, paused: false), "no gap")
    XCTAssertFalse(Session.learnsMeasure(gap: 6, backToBack: false, fellBehind: false, paused: false), "no sweep's")
  }

  /// A recording of hours counts each sweep it shows: while it runs, the session keeps every sweep's end from its
  /// first on, and only the latest 2,000 or so otherwise. Once it kept the latest 2,000 whatever ran, so a recording
  /// past 2,500 sweeps counted only its latest 2,000, an unread sweep before them forgotten.
  func testARecordingOfHoursKeepsEachSweepsEnd() {
    let start = Date(timeIntervalSinceReferenceDate: 1000)
    var ends = Dictionary(uniqueKeysWithValues: (1...6_000).map { ($0, start.addingTimeInterval(Double($0))) })
    var read = Set(1...6_000)
    Session.prune(ends: &ends, read: &read, count: 6_000, keptFrom: 1_000)
    XCTAssertEqual(ends.count, 6_000, "the recording's, from sweep 1,000 on, and those before it as they were")
    Session.prune(ends: &ends, read: &read, count: 6_000, keptFrom: nil)
    XCTAssertEqual(ends.keys.min(), 4_001, "the recording over: the latest 2,000")
    XCTAssertEqual(read.min(), 4_001)
    var few = Dictionary(uniqueKeysWithValues: (1...2_400).map { ($0, start) })
    Session.prune(ends: &few, read: &read, count: 2_400, keptFrom: nil)
    XCTAssertEqual(few.count, 2_400, "up to 2,500 kept as they are")
  }
}

/// A sweep read from its picture (`ScreenScales`), for a program reading every sweep when a read was held back.
final class ScreenLevelsTests: XCTestCase {
  /// The trace's row in each column through the labels' scale, at the analyzer's points, a gap filled from the columns
  /// beside it.
  func testASweepsLevelsFromItsPicture() throws {
    let scale = GraphScale(level0: 0, perRow: -10.0 / 24, start: 902_000_000, stop: 928_000_000)
    let rows: [Int?] = [24, nil, 48, 48, 240]
    let levels = try XCTUnwrap(ScreenScales.levels(rows: rows, scale: scale, points: 5))
    XCTAssertEqual(levels, [-10, -15, -20, -20, -100])
    XCTAssertEqual(try XCTUnwrap(ScreenScales.levels(rows: rows, scale: scale, points: 3)), [-10, -20, -100])
    XCTAssertNil(ScreenScales.levels(rows: [nil, nil], scale: scale, points: 3), "no trace drawn")
  }

  /// On a real tinySA's screen: its strongest level where the screen shows it.
  func testTheLevelsOfARealScreen() throws {
    let screen = try Fixture.screen("screen-915-burst.png")  // the big waterfall: 18 rows a division
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 18, start: 902_000_000, stop: 928_000_000)  // its labels
    let levels = try XCTUnwrap(ScreenScales.levels(rows: graph.traceRows(on: screen), scale: scale, points: 450))
    XCTAssertEqual(levels.count, 450)
    XCTAssertEqual(try XCTUnwrap(levels.max()), -23.2, accuracy: 1, "the peak the hold reads there")
  }
}
