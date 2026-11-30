import XCTest

@testable import TinySAKit

/// How the live screen's drawings are told into sweeps, and a recording's sweeps into read and unread (`unread-exact`):
/// the four cases a code review of build 207 found it said what the data didn't bear out. scripts/live-check.py has
/// each of them on its stand-in analyzer too.
final class SweepAccountingTests: XCTestCase {
  /// A drawing begun within half a measuring of the one before it is taken for one read back to back with it only
  /// with a backlog behind it (what the Mac's USB driver kept): with nothing waiting, the gap is the analyzer's own,
  /// its measuring faster than the one learned (a wider RBW set at the analyzer, no program saying so), learned in
  /// turn. Build 207 took any such gap for back to back, and never learned the faster measuring.
  func testABackToBackDrawingNeedsABacklogBehindIt() {
    XCTAssertFalse(Session.readBackToBack(gap: 0.45, measure: 1.0, behind: 0), "the measuring halved")
    XCTAssertFalse(Session.readBackToBack(gap: 0.45, measure: 1.0, behind: 2_000), "a moment's bytes behind")
    XCTAssertTrue(Session.readBackToBack(gap: 0.01, measure: 1.0, behind: 200_000), "read back to back")
    XCTAssertTrue(Session.readBackToBack(gap: 0.45, measure: 1.0, behind: 200_000))
    XCTAssertFalse(Session.readBackToBack(gap: 0.6, measure: 1.0, behind: 200_000), "a measuring's gap")
  }

  /// A region that isn't the graph's first cell, under 0.1 s after the drawing before's last, is that drawing's still,
  /// though the time going by closed it (the Mac held the reading up after a parse; the rest then came from its USB
  /// driver's backlog, timed as it came). Build 207 began a sweep with it, one that isn't.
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
  /// it holds. Build 207 left any sweep on its way out of the unread, so a recording could say `unread: 0` and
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
  /// in it yet. Build 207 marked it read first. A reply that isn't levels marks nothing read.
  func testAReadCountsOnlyOnceItsLevelsAreHandedOn() {
    let session = Session()
    session.readsInFlight = [0]
    let seen = Locked<[String]>([])
    // Called on this thread, within `heard`, the session's lock not held.
    let token = session.onLevels { levels, _, _ in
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
      "18 KB behind, as on the bench under load: still with its drawing")
    XCTAssertTrue(Session.readsInTime(behind: 9_000, drawn: 1_200, sizes: sizes, typical: typical), "near the stream")
    XCTAssertFalse(Session.readsInTime(behind: 165_000, drawn: 1_200, sizes: sizes, typical: typical), "all of it here")
    XCTAssertTrue(Session.readsInTime(behind: 2_000, drawn: 0, sizes: [], typical: nil), "no drawing known: near")
    XCTAssertFalse(Session.readsInTime(behind: 20_000, drawn: 0, sizes: [], typical: nil), "no drawing known: far")
  }

  /// The graph's left edge as a live screen starts over a picture with its grid hidden (a keypad, a menu): the edge
  /// found last on this connection, else the tinySA's own (x = 30 on both models), so a sweep's drawing still begins at
  /// its first cell. Build 207 took an eighth of the screen (60 on a tinySA Ultra), and drawings read back to back
  /// were taken for one.
  func testTheGraphsLeftEdgeWithItsGridHidden() {
    XCTAssertEqual(Session.graphLeft(found: nil, last: nil, width: 480, tinySA: true), 30)
    XCTAssertEqual(Session.graphLeft(found: nil, last: nil, width: 320, tinySA: true), 30)
    XCTAssertEqual(Session.graphLeft(found: nil, last: 31, width: 480, tinySA: true), 31, "as found before")
    XCTAssertEqual(Session.graphLeft(found: 30, last: 45, width: 480, tinySA: true), 30, "as found now")
    XCTAssertEqual(Session.graphLeft(found: nil, last: nil, width: 480, tinySA: false), 60, "not a tinySA")
  }
}
