import XCTest

@testable import TinySAKit

/// The side list's tinySA Markers rows from the tinySA's own list (`marker`): every marker on, whoever turned it on,
/// at the level the tinySA shows for it.
final class ListedMarkersTests: XCTestCase {
  private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

  /// Four markers a program turned on (MARKER › 4 MARKERS, each tracking) and the app placed none: all four listed,
  /// at the tinySA's levels.
  func testMarkersTheAppDidntPlaceAreListed() throws {
    var listed = ListedMarkers()
    XCTAssertNil(listed.readings(at: t0, placed: nil, near: 0), "no list yet")
    let reply = "1 172 912025000 -7.41e+01\r\n2 104 908094000 -7.41e+01\r\n3 95 907440000 -7.42e+01\r\n4 47 904710000 -7.42e+01\r\n"
    XCTAssertTrue(listed.listed(reply, asked: t0))
    let rows = try XCTUnwrap(listed.readings(at: t0.addingTimeInterval(1), placed: nil, near: 0))
    XCTAssertEqual(rows.map(\.number), [1, 2, 3, 4])
    XCTAssertEqual(rows.map(\.frequency), [912_025_000, 908_094_000, 907_440_000, 904_710_000])
    XCTAssertEqual(rows.map(\.level), [-74.1, -74.1, -74.2, -74.2])
    XCTAssertEqual(rows.map(\.time), Array(repeating: t0, count: 4))
    XCTAssertNil(listed.readings(at: t0.addingTimeInterval(ListedMarkers.fresh + 1), placed: nil, near: 0), "stale")
  }

  /// The app placed five markers where its model of Trace 2 said 9.4 dBm, while the tinySA showed −84 to −90 dBm:
  /// the rows have the tinySA's levels, and the app's times for the markers it placed where it placed them.
  func testTheLevelsAreTheTinySAsAndThePlacedTimesTheApps() throws {
    var listed = ListedMarkers()
    let reply = "1 4 902086630 -8.57e+01\n2 21 902550109 -8.62e+01\n3 31 902839641 -8.37e+01\n"
    listed.listed(reply, asked: t0.addingTimeInterval(5))
    let came = t0.addingTimeInterval(-60)
    let placed = [
      PeakLog.MarkerReading(number: 1, frequency: 902_086_630, level: 9.4, time: came),
      PeakLog.MarkerReading(number: 2, frequency: 915_000_000, level: 9.4, time: came),  // moved at the tinySA since
    ]
    let rows = try XCTUnwrap(listed.readings(at: t0.addingTimeInterval(6), placed: placed, near: 173_000))
    XCTAssertEqual(rows.map(\.level), [-85.7, -86.2, -83.7])
    XCTAssertEqual(rows.map(\.time), [came, t0.addingTimeInterval(5), t0.addingTimeInterval(5)])
  }

  /// A marker whose frequency is outside the span isn't listed: one showed at 887.42 MHz over 902–928 MHz.
  func testAMarkerOutsideTheSpanIsntListed() throws {
    var listed = ListedMarkers()
    listed.listed("1 233 915000000 -5.00e+01\n4 0 887420000 -7.01e+01\n2 449 928000000 -8.00e+01\n", asked: t0)
    let span = (start: Int64(902_000_000), stop: Int64(928_000_000))
    let rows = try XCTUnwrap(listed.readings(at: t0, placed: nil, near: 0, within: span, step: 57_906))
    XCTAssertEqual(rows.map(\.number), [1, 2])
    XCTAssertEqual(try XCTUnwrap(listed.readings(at: t0, placed: nil, near: 0)).count, 3, "no span known: all")
  }

  /// A marker keeps the time it came on while it stays on, wherever it tracks to; turned off and on again, it's new.
  /// An older list answered last isn't kept, and a refusal isn't a list.
  func testEachMarkerKeepsTheTimeItCameOn() throws {
    var listed = ListedMarkers()
    listed.listed("1 100 910000000 -5.00e+01\n", asked: t0)
    listed.listed("1 300 921000000 -6.00e+01\n2 50 905000000 -7.00e+01\n", asked: t0.addingTimeInterval(2))
    var rows = try XCTUnwrap(listed.readings(at: t0.addingTimeInterval(3), placed: nil, near: 0))
    XCTAssertEqual(rows.map(\.time), [t0, t0.addingTimeInterval(2)])
    XCTAssertEqual(rows.first?.frequency, 921_000_000)
    listed.listed("2 50 905000000 -7.00e+01\n", asked: t0.addingTimeInterval(4))
    listed.listed("1 100 910000000 -5.00e+01\n2 50 905000000 -7.00e+01\n", asked: t0.addingTimeInterval(6))
    listed.listed("", asked: t0.addingTimeInterval(5))  // asked before the latest
    rows = try XCTUnwrap(listed.readings(at: t0.addingTimeInterval(7), placed: nil, near: 0))
    XCTAssertEqual(rows.map(\.time), [t0.addingTimeInterval(6), t0.addingTimeInterval(2)])
    XCTAssertFalse(listed.listed("usage: marker [n] [on|off|{index}]\n", asked: t0.addingTimeInterval(8)))
    XCTAssertEqual(listed.markers.count, 2)
    XCTAssertEqual(ListedMarkers.markers(in: ""), [], "none on")
  }
}
