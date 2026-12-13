import ImageIO
import XCTest

@testable import TinySAKit

/// A recording's list of peaks (`PeakTally`): each peak a row, kept after it leaves; its segment the clears before it;
/// its first time never after its highest level's.
final class PeakTallyTests: XCTestCase {
  /// Text recognition made ready first, untimed: these tests wait a limited time for labels (`VisionWarm`).
  override class func setUp() {
    super.setUp()
    VisionWarm.once()
  }

  func testSegmentsAndFirstTimes() throws {
    let url = try XCTUnwrap(Bundle.module.url(forResource: "screen-915-burst.png", withExtension: nil, subdirectory: "Fixtures"))
    let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
    let screen = try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))))
    let then = Date().addingTimeInterval(-30)
    /// The burst's peak held, its level from `time`.
    func held(at time: Date) throws -> PeakHold.State {
      let hold = PeakHold()
      hold.add(screen, at: time)
      return try XCTUnwrap(hold.labelsRead(by: Date().addingTimeInterval(90)).state)
    }
    var tally = PeakTally()
    // Carried in: its level came 10 s before the recording's hold had it.
    let appeared = tally.add(try held(at: then), at: then.addingTimeInterval(10))
    XCTAssertEqual(appeared.map(\.kind), [.appeared])
    tally.add(nil, at: then.addingTimeInterval(12))  // cleared
    tally.add(try held(at: then.addingTimeInterval(14)), at: then.addingTimeInterval(14))
    tally.end(at: then.addingTimeInterval(20))
    let rows = tally.entries
    XCTAssertEqual(rows.count, 2, "the same peak again after the clear: a row of its own")
    XCTAssertEqual(rows.map(\.number), [1, 1], "as their labels show them")
    XCTAssertEqual(rows.map(\.segment), [0, 1])
    XCTAssertEqual(rows[0].first, then, "carried in: first when its level came")
    XCTAssertEqual(rows[0].last, then.addingTimeInterval(12), "cleared then")
    XCTAssertFalse(rows[0].held)
    XCTAssertEqual(rows[0].why, .cleared)
    XCTAssertNil(rows[1].why)
    XCTAssertTrue(rows[1].held)
    XCTAssertEqual(rows[1].last, then.addingTimeInterval(20))
    // Each its own key (the numbers come again after a clear), the same as in its events; each segment's start, and
    // the clears.
    XCTAssertNotEqual(rows[0].key, rows[1].key)
    XCTAssertEqual(appeared.first?.peak.key, rows[0].key)
    XCTAssertEqual(rows[0].since, then.addingTimeInterval(10), "the hold's start")
    XCTAssertEqual(rows[1].since, then.addingTimeInterval(12), "the clear before it")
    XCTAssertEqual(tally.clears, [then.addingTimeInterval(12)])
    // A clear before anything was held starts no segment.
    var fresh = PeakTally()
    fresh.add(nil, at: then)
    fresh.add(try held(at: then.addingTimeInterval(1)), at: then.addingTimeInterval(1))
    XCTAssertEqual(fresh.entries.map(\.segment), [0])
  }
}
