import XCTest

@testable import TinySAKit

/// The live screen's sweeps, as bursts of regions over the graph, and a reply read from its text.
final class LiveConsoleTests: XCTestCase {
  let start = Date(timeIntervalSince1970: 1_800_000_000)

  func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

  /// A sweep is a burst of regions milliseconds apart, over once none has come for a tenth of a second. A burst going
  /// on for seconds (a paused analyzer redraws its graph without end) is no sweep, and says since when it's drawn.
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
    XCTAssertGreaterThan(at(5).timeIntervalSince(since), Session.endlessDrawing, "taken for no sweep")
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
