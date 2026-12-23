import TinySAKit
import XCTest

@testable import TinySAScreen

/// What `close` prints without --json: whether the window closed, or the reply's note. It used to print a recording's
/// line, "Saved : 0.0 s, 0 frames…".
final class CloseTextTests: XCTestCase {
  func testCloseSaysWhatHappenedToTheWindow() {
    var reply = ControlReply(ok: true)
    reply.closed = true
    XCTAssertEqual(CommandLineTool.describe(reply, command: "close"), "Closed \(Edition.name)'s window.")
    reply.closed = false
    reply.note = "\(Edition.name)'s window stays open because the person opened it."
    XCTAssertEqual(CommandLineTool.describe(reply, command: "close"), reply.note)
    reply.note = nil
    XCTAssertEqual(CommandLineTool.describe(reply, command: "close"), "\(Edition.name)'s window stays open.")
  }
}
