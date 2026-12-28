import XCTest

@testable import TinySAKit

/// The live screen's sweeps, as bursts of regions over the graph, and a reply read from its text.
final class LiveConsoleTests: XCTestCase {
  let start = Date(timeIntervalSince1970: 1_800_000_000)

  func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

  /// A sweep is a burst of regions milliseconds apart, over once none has come for a tenth of a second. A burst going
  /// on for seconds is no sweep (sweeps too fast to tell apart), and says since when it's drawn.
  func testSweepsAsBurstsAndADrawingWithoutEnd() throws {
    var bursts = Bursts()
    for k in 0..<5 { bursts.region(at: at(Double(k) * 0.01)) }
    XCTAssertTrue(bursts.drawing)
    XCTAssertEqual(bursts.drawingSince, at(0))
    XCTAssertEqual(bursts.count, 0, "not over yet")
    bursts.tick(at(0.2))
    XCTAssertFalse(bursts.drawing)
    XCTAssertNil(bursts.drawingSince)
    XCTAssertEqual(bursts.count, 1)
    XCTAssertEqual(bursts.last, Bursts.Burst(start: at(0), end: at(0.04)))
    for k in 0..<3 { bursts.region(at: at(0.6 + Double(k) * 0.02)) }  // the next sweep, half a second later
    bursts.tick(at(0.8))
    XCTAssertEqual(bursts.count, 2)
    XCTAssertEqual(bursts.before?.start, at(0))
    var seconds = 1.0
    while seconds < 5 {  // paused: regions with no quiet between them
      bursts.region(at: at(seconds))
      bursts.tick(at(seconds + 0.05))
      seconds += 0.05
    }
    XCTAssertEqual(bursts.count, 2, "no sweep drawn")
    let since = try XCTUnwrap(bursts.drawingSince)
    XCTAssertEqual(since, at(1))
    XCTAssertTrue(bursts.endless(now: at(5)), "taken for no sweep")
    XCTAssertFalse(bursts.endless(now: at(3.5)))
  }

  /// A drawing paused in the middle (the Mac held up reading, the analyzer waiting on USB) and gone on: the same
  /// drawing, opened again, counted once and timed from its start to its real end; the time from the sweep before it
  /// as it was. A region that doesn't continue it (a new sweep's) after a pause is a new drawing, as ever.
  func testADrawingPausedInTheMiddleStaysOne() {
    var bursts = Bursts()
    bursts.region(at: at(0))
    bursts.region(at: at(0.02))
    bursts.tick(at(0.2))  // a sweep before
    bursts.region(at: at(0.8))
    bursts.region(at: at(0.82))
    bursts.tick(at(0.95))  // paused: over, as far as the regions say
    XCTAssertEqual(bursts.count, 2)
    XCTAssertEqual(bursts.sweepTime ?? 0, 0.8, accuracy: 0.001)
    bursts.region(at: at(1.2), continuing: true)  // 0.38 s later: its rest
    bursts.region(at: at(1.22))
    XCTAssertTrue(bursts.drawing)
    XCTAssertEqual(bursts.count, 1, "opened again: the one being drawn")
    XCTAssertEqual(bursts.started, 2, "the same drawing's number")
    XCTAssertEqual(bursts.drawingSince, at(0.8), "from its own start")
    bursts.tick(at(1.4))
    XCTAssertEqual(bursts.count, 2, "counted once")
    XCTAssertEqual(bursts.last, Bursts.Burst(start: at(0.8), end: at(1.22)))
    XCTAssertEqual(bursts.before?.start, at(0))
    XCTAssertEqual(bursts.sweepTime ?? 0, 0.8, accuracy: 0.001, "the time from the sweep before as it was")
    bursts.region(at: at(1.9), continuing: false)  // the next sweep's drawing
    XCTAssertEqual(bursts.started, 3)
    bursts.region(at: at(1.95), continuing: true)  // still open: just goes on
    XCTAssertEqual(bursts.started, 3)
    XCTAssertEqual(bursts.drawingSince, at(1.9))
  }

  /// Sweeps the Mac's USB driver kept for a reader held up come back to back, read at once: a region at the graph's
  /// first cell (where each sweep's drawing begins) begins a new drawing with no pause before it, and the time between
  /// them, which isn't a sweep's, isn't learned. Not at the first cell, the drawing goes on as before.
  func testTheFirstCellBeginsADrawingWithNoPauseBeforeIt() {
    var bursts = Bursts()
    bursts.region(at: at(0), continuing: false, opens: true)
    bursts.region(at: at(0.02), continuing: false, opens: false)
    bursts.tick(at(0.2))
    bursts.region(at: at(0.8), continuing: false, opens: true)  // the next sweep, after its measuring: as ever
    bursts.region(at: at(0.82), continuing: false, opens: false)
    bursts.tick(at(1.0))
    XCTAssertEqual(bursts.count, 2)
    XCTAssertEqual(bursts.sweepTime ?? 0, 0.8, accuracy: 0.001)
    bursts.region(at: at(1.6), continuing: false, opens: true)
    bursts.region(at: at(1.61), continuing: false, opens: false)
    bursts.region(at: at(1.612), continuing: false, opens: true)  // read back to back: another sweep's drawing
    XCTAssertEqual(bursts.started, 4, "a drawing of its own")
    XCTAssertEqual(bursts.count, 3, "the one before over")
    XCTAssertEqual(bursts.last, Bursts.Burst(start: at(1.6), end: at(1.61)))
    XCTAssertEqual(bursts.drawingSince, at(1.612))
    bursts.region(at: at(1.613), continuing: false, opens: false)
    XCTAssertEqual(bursts.started, 4, "the rest of it")
    bursts.region(at: at(1.614), continuing: false, opens: true)
    XCTAssertEqual(bursts.started, 5)
    bursts.tick(at(1.8))
    XCTAssertEqual(bursts.count, 5)
    XCTAssertEqual(
      bursts.sweepTime ?? 0, 0.8, accuracy: 0.001,
      "the time before the first of them learned; none between those read back to back")
  }

  /// A drawing read back to back with the one before it gives no time between them as it closes. Paused in the middle
  /// and opened again, it has none to take back: the time learned from the sweeps before it stays, and so does how long
  /// a sweep is taken to last. A drawing that came after a pause still takes its own time back while it's open again.
  func testADrawingReadBackToBackAndOpenedAgainKeepsTheTimeLearnedBefore() {
    var bursts = Bursts()
    bursts.region(at: at(0), continuing: false, opens: true)
    bursts.region(at: at(0.02), continuing: false, opens: false)
    bursts.tick(at(0.2))
    bursts.region(at: at(4.0), continuing: false, opens: true)  // the live screen off between: 4 s, no sweep's time
    bursts.region(at: at(4.02), continuing: false, opens: false)
    bursts.tick(at(4.2))
    bursts.region(at: at(4.8), continuing: false, opens: true)  // the next sweep, 0.8 s after it
    bursts.region(at: at(4.82), continuing: false, opens: false)
    bursts.region(at: at(4.83), continuing: false, opens: true)  // one more the Mac kept, read back to back
    bursts.region(at: at(4.84), continuing: false, opens: false)
    XCTAssertEqual(bursts.sweepTime ?? 0, 0.8, accuracy: 0.001)
    bursts.tick(at(5.0))  // paused in its middle: over, as far as the regions say
    XCTAssertEqual(bursts.count, 4)
    XCTAssertEqual(bursts.last?.backToBack, true)
    XCTAssertEqual(bursts.sweepTime ?? 0, 0.8, accuracy: 0.001)
    bursts.region(at: at(5.2), continuing: true, opens: false)  // its rest
    XCTAssertEqual(bursts.count, 3, "opened again")
    XCTAssertEqual(bursts.drawingSince, at(4.83))
    XCTAssertEqual(bursts.sweepTime ?? 0, 0.8, accuracy: 0.001, "the 0.8 s before it kept, not 4 s")
    XCTAssertFalse(bursts.quiet(since: at(5.2), now: at(5.25)))
    bursts.tick(at(5.4))
    XCTAssertEqual(bursts.count, 4, "counted once")
    XCTAssertEqual(bursts.last, Bursts.Burst(start: at(4.83), end: at(5.2), backToBack: true))
    XCTAssertEqual(bursts.sweepTime ?? 0, 0.8, accuracy: 0.001)
    XCTAssertTrue(bursts.quiet(since: at(5.4), now: at(8.5)), "not sweeping after 3 s, as for sweeps of 0.8 s")
    // Again and again, as in a long backlog: nothing more is lost.
    for k in 0..<4 {
      let from = 5.6 + Double(k)
      bursts.region(at: at(from), continuing: true, opens: false)
      bursts.tick(at(from + 0.3))
    }
    XCTAssertEqual(bursts.count, 4)
    XCTAssertEqual(bursts.sweepTime ?? 0, 0.8, accuracy: 0.001)

    // The only time learned so far, and a drawing read back to back opened again: still known.
    var few = Bursts()
    few.region(at: at(0), continuing: false, opens: true)
    few.tick(at(0.2))
    few.region(at: at(0.8), continuing: false, opens: true)
    few.region(at: at(0.83), continuing: false, opens: true)  // back to back
    few.tick(at(1.0))
    few.region(at: at(1.2), continuing: true, opens: false)
    XCTAssertEqual(few.sweepTime ?? 0, 0.8, accuracy: 0.001)
    few.tick(at(1.4))
    XCTAssertEqual(few.sweepTime ?? 0, 0.8, accuracy: 0.001)

    // One that came after a pause takes its own time back while it's open again, and gives it again as it closes.
    var plain = Bursts()
    plain.region(at: at(0), continuing: false, opens: true)
    plain.tick(at(0.2))
    plain.region(at: at(0.8), continuing: false, opens: true)
    plain.tick(at(1.0))
    plain.region(at: at(1.3), continuing: false, opens: true)  // 0.5 s after it: the shortest so far
    plain.tick(at(1.5))
    XCTAssertEqual(plain.sweepTime ?? 0, 0.5, accuracy: 0.001)
    plain.region(at: at(1.7), continuing: true, opens: false)
    XCTAssertEqual(plain.count, 2)
    XCTAssertEqual(plain.sweepTime ?? 0, 0.8, accuracy: 0.001, "its own time taken back")
    plain.tick(at(1.9))
    XCTAssertEqual(plain.count, 3)
    XCTAssertEqual(plain.sweepTime ?? 0, 0.5, accuracy: 0.001, "and given again")
  }

  /// How long a sweep takes, as drawn: the shortest time from one to the next, one with the live screen off between
  /// them longer. No sweep drawn for three sweeps' time (3 s at least) is an analyzer not sweeping, waiting from when
  /// it was asked; 5 s before how long a sweep takes is known.
  func testAnAnalyzerNotSweepingIsTold() {
    var bursts = Bursts()
    func sweep(at seconds: TimeInterval) {
      bursts.region(at: at(seconds))
      bursts.region(at: at(seconds + 0.03))
      bursts.tick(at(seconds + 0.2))
    }
    XCTAssertNil(bursts.sweepTime)
    XCTAssertFalse(bursts.quiet(since: at(0), now: at(4.9)), "not known yet: 5 s")
    XCTAssertTrue(bursts.quiet(since: at(0), now: at(5.1)))
    sweep(at: 0)
    sweep(at: 1)
    sweep(at: 9)  // the live screen off between (a job the paused way)
    sweep(at: 10)
    XCTAssertEqual(bursts.sweepTime ?? 0, 1, accuracy: 0.001)
    XCTAssertFalse(bursts.quiet(since: at(10.5), now: at(12)), "a sweep's time: still sweeping")
    XCTAssertFalse(bursts.quiet(since: at(10.5), now: at(13.4)), "3 s from the last sweep drawn, at least")
    XCTAssertTrue(bursts.quiet(since: at(10.5), now: at(13.6)))
    XCTAssertFalse(bursts.quiet(since: at(20), now: at(22)), "from when it was asked, not from long before")
    XCTAssertTrue(bursts.quiet(since: at(20), now: at(23.1)))
    bursts.region(at: at(23))
    XCTAssertFalse(bursts.quiet(since: at(20), now: at(23.05)), "drawing: not quiet")
    for k in 0..<4 { sweep(at: 30 + Double(k) * 4) }  // slower sweeps now: 4 s each
    XCTAssertEqual(bursts.sweepTime ?? 0, 4, accuracy: 0.001)
    XCTAssertFalse(bursts.quiet(since: at(43), now: at(54.9)), "three of them: 12 s")
    XCTAssertTrue(bursts.quiet(since: at(43), now: at(55.1)))
    bursts.settingsChanged()  // another span, say: how long a sweep takes learned afresh
    XCTAssertNil(bursts.sweepTime)
    XCTAssertFalse(bursts.quiet(since: at(60), now: at(64.9)))
    XCTAssertTrue(bursts.quiet(since: at(60), now: at(65.1)))
  }

  /// A reply from the live screen's text: what came before its echo passed over (a tap's echo, a prompt left over),
  /// whole at the prompt after it.
  func testAReplyReadFromTheLiveScreensText() {
    var reply = LiveReply(command: "vbat")
    XCTAssertNil(reply.add("ch> touch 10 10\r\nch> "))
    XCTAssertNil(reply.add("vbat\r\n41"))
    XCTAssertEqual(reply.add("20 mV\r\nch> "), "4120 mV")
  }
}

extension LiveConsoleTests {
  /// Firmware v1.4-333 drops its shell's echo while its USB output is full of a drawing: a read sent then comes back
  /// with no echo at all, its reply after the drawing, then the prompt (seen on 2026-11-29). Made as it's
  /// sent, a reply is the text from then up to the prompt, with any of the echo's first characters left out.
  func testAReplyWithoutItsEcho() {
    var data = LiveReply(command: "data 2", echoOptional: true)
    XCTAssertNil(data.add("-8.071875e+01\r\n-8.015625e+01\r\n"))
    XCTAssertEqual(data.add("-7.871875e+01\r\nch> "), "-8.071875e+01\n-8.015625e+01\n-7.871875e+01")
    var sweep = LiveReply(command: "sweep", echoOptional: true)
    XCTAssertEqual(sweep.add("902000000 928000000 450\r\nch> "), "902000000 928000000 450")
    // A few of the echo's characters got through: left out.
    var partly = LiveReply(command: "sweep", echoOptional: true)
    XCTAssertEqual(partly.add("sw902000000 928000000 450\r\nch> "), "902000000 928000000 450")
    // The echo whole, as before.
    var echoed = LiveReply(command: "vbat", echoOptional: true)
    XCTAssertEqual(echoed.add("vbat\r\n4259 mV\r\nch> "), "4259 mV")
    // Without echoOptional (a shell command sent between drawings), the echo is waited for: a prompt left over
    // before it isn't a reply.
    var shell = LiveReply(command: "status")
    XCTAssertNil(shell.add("refresh on\r\nch> "))
    XCTAssertEqual(shell.add("status\r\nResumed\r\nch> "), "Resumed")
  }
}

extension LiveConsoleTests {
  /// Several lines sent together with a drawing (`Session.between`): the first's echo lost in the drawing (or a few of
  /// its characters through), the shell reads the next only once the one before has run, so their echoes and prompts
  /// come after the drawing. Whole at the last prompt, each line's reply split out.
  func testSeveralLinesSentTogether() {
    let lines = ["sweep", "calc 2", "data 1"]
    var reply = LiveReply(command: lines.joined(separator: "\r"), echoOptional: true)
    XCTAssertNil(reply.add("swe902000000 928000000 450\r\nch> calc 2\r\nusage: calc [{trace#}] "))
    XCTAssertNil(reply.add("off|minh|maxh\r\nMAXH\r\nch> data 1\r\n-9.0e+01\r\n"))
    let whole = reply.add("-2.0e+01\r\nch> ")
    XCTAssertNotNil(whole)
    XCTAssertEqual(
      LiveReply.replies(whole ?? "", to: lines),
      ["902000000 928000000 450", "usage: calc [{trace#}] off|minh|maxh\nMAXH", "-9.0e+01\n-2.0e+01"])
    // Writes print nothing: a prompt each.
    let writes = ["trace 2 value 3 -90.00", "trace 2 value 4 -88.50"]
    var written = LiveReply(command: writes.joined(separator: "\r"), echoOptional: true)
    XCTAssertNil(written.add("ch> trace 2 value 4 -88.50\r\n"))
    let both = written.add("ch> ")
    XCTAssertEqual(both.flatMap { LiveReply.replies($0, to: writes) }, ["", ""])
    // With the first echo whole.
    var echoed = LiveReply(command: writes.joined(separator: "\r"), echoOptional: true)
    XCTAssertEqual(
      echoed.add("trace 2 value 3 -90.00\r\nch> trace 2 value 4 -88.50\r\nch> ").flatMap {
        LiveReply.replies($0, to: writes)
      }, ["", ""])
    XCTAssertNil(LiveReply.replies("ch> ", to: lines), "not a reply for each")
  }

  /// Whether a command for the analyzer's shell goes now or waits. Written with the `refresh on` that turned the live
  /// screen on in the middle of a drawing, before any region of it had come, a `marker` lost its echo and reply, and its
  /// job waited 10 s (1.6.1 to 1.9.0, found 2026-12-26 on the stand-in analyzer).
  func testAShellCommandWaitsForADrawingThatMayBeUnderWay() {
    let on = Date(timeIntervalSinceReferenceDate: 800_000_000)
    func goes(
      _ after: TimeInterval, drawing: Bool = false, ended: TimeInterval? = nil, began: TimeInterval? = nil,
      measure: TimeInterval? = 0.55
    ) -> Bool {
      Session.shellCanGo(
        drawing: drawing, ended: ended.map(on.addingTimeInterval), began: began.map(on.addingTimeInterval),
        measure: measure, on: on, now: on.addingTimeInterval(after))
    }
    // Just on, no drawing seen yet: one may be under way.
    for measure in [nil, 0.55, 5] {
      XCTAssertFalse(goes(0, began: 0, measure: measure))
      XCTAssertFalse(goes(0.05, began: 0, measure: measure))
      XCTAssertTrue(goes(0.11, began: 0, measure: measure), "a sweep just begun: its drawing is a while off")
    }
    // As a ZS406 lost them: the sweep began 0.42 s before the live screen came back, and its drawing comes any moment.
    XCTAssertFalse(goes(0.11, began: -0.42))
    XCTAssertFalse(goes(0.11, began: -0.42, measure: nil), "how long it measures not known yet")
    XCTAssertTrue(goes(0.11, began: -0.42, measure: 5), "a slow sweep's is seconds off")
    // The sweep's beginning not known, or that sweep over: its drawing waited for, a second and a bit at most.
    for began in [nil, -3.0] {
      XCTAssertFalse(goes(0.5, began: began))
      XCTAssertTrue(goes(0.76, began: began), "nothing drawn for a sweep's time: it isn't sweeping")
      XCTAssertTrue(goes(1.21, began: began.map { $0 * 5 }, measure: 5))
      XCTAssertTrue(goes(1.21, began: began, measure: nil))
    }
    XCTAssertFalse(goes(0.3, drawing: true), "a drawing under way, however long")
    // A drawing seen: as before, early in the sweep after it, or once the analyzer isn't sweeping as it was.
    XCTAssertTrue(goes(0.4, ended: 0.3))
    XCTAssertFalse(goes(0.65, ended: 0.3))
    XCTAssertTrue(goes(1.9, ended: 0.3))
  }

  /// A marker held is drawn again and again until it's let go: the release never waits for that to end. For a drawing
  /// a busy Mac reads late it waits longer, never for ever.
  func testAReleaseNeverWaitsForEver() {
    XCTAssertTrue(Session.releaseWaits(held: 0.5, behind: 0), "the drawing the touch came into")
    XCTAssertFalse(Session.releaseWaits(held: 1.6, behind: 0), "a marker held")
    XCTAssertTrue(Session.releaseWaits(held: 2.3, behind: 100_000), "a drawing read late")
    XCTAssertFalse(Session.releaseWaits(held: 6, behind: 100_000))
  }
}
