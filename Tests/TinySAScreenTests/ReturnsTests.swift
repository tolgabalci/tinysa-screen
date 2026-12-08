import TinySAKit
import XCTest

@testable import TinySAScreen

/// What goes back on Trace 2 as the app lets go: each point only while the settings count is still the one it was
/// worked out at, not the latest probe's or read's (routine work moves the count: a valid put-back isn't dropped for a
/// count it never had).
final class ReturnsTests: XCTestCase {
  func testEachReturnGoesByItsOwnCount() {
    let writes = [
      RollingHold.Write(point: 3, level: -40),  // a batch's write at count 5
      RollingHold.Write(point: 7, level: -60),  // a read's put-back at count 6
      RollingHold.Write(point: 9, level: -70),  // not known: not sure, left out
    ]
    let since = [3: 5, 7: 6]
    XCTAssertEqual(HeldMarkers.returning(writes, since: since, now: 6).map(\.point), [7])
    XCTAssertEqual(HeldMarkers.returning(writes, since: since, now: 5).map(\.point), [3])
    XCTAssertEqual(HeldMarkers.returning(writes, since: since, now: 8), [])
  }
}
