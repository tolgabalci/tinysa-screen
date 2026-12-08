import XCTest

@testable import TinySAKit

/// Where the app puts the tinySA's markers (`MarkerPlacement`): on the Labels' peaks, marker 1 on the highest and the
/// rest in the List's order, each refined as the firmware refines its own, unused ones off.
final class MarkerPlacementTests: XCTestCase {
  private let span = MarkerPlacement.Span(start: 902_000_000, stop: 928_000_000, points: 450)
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  /// The firmware's own frequencies (main.c `getFrequency`): 26 MHz over 449 steps of 57,906 Hz, the 206 Hz left
  /// spread over them.
  func testAPointsFrequencyAsTheFirmwareHasIt() {
    XCTAssertEqual(span.frequency(of: 0), 902_000_000)
    XCTAssertEqual(span.frequency(of: 1), 902_057_906)
    XCTAssertEqual(span.frequency(of: 2), 902_115_813)
    XCTAssertEqual(span.frequency(of: 100), 907_790_646)
    XCTAssertEqual(span.frequency(of: 449), 928_000_000)
    XCTAssertEqual(span.point(nearest: 907_790_646 + 20_000), 100)
    XCTAssertEqual(span.point(nearest: 1), 0)
    XCTAssertEqual(span.point(nearest: 999_000_000), 449)
    XCTAssertEqual(MarkerPlacement.Span(reply: "902000000 928000000 450"), span)
    XCTAssertNil(MarkerPlacement.Span(reply: "902000000 928000000"))
  }

  /// The top of the parabola through the point and its neighbours (sa_core.c `interpolate_maximum`).
  func testAFrequencyRefinedAsTheFirmwareRefinesIt() {
    var levels = Array(repeating: -90.0, count: 450)
    levels[99] = -30
    levels[100] = -20
    levels[101] = -26
    // 57,906 / 2 × (−30 + 26) / (−30 + 40 − 26) = 7,238.25 Hz to the right, toward the higher neighbour.
    XCTAssertEqual(MarkerPlacement.refined(100, levels: levels, span: span), 907_790_646 + 7_238)
    levels[101] = -30
    XCTAssertEqual(MarkerPlacement.refined(100, levels: levels, span: span), 907_790_646)
    XCTAssertEqual(MarkerPlacement.refined(0, levels: levels, span: span), 902_000_000)
    XCTAssertEqual(MarkerPlacement.refined(449, levels: levels, span: span), 928_000_000)
    // A flat top (the parabola's top far away): kept within half a spacing, on the point.
    levels[99] = -20
    levels[101] = -20.000001
    let refined = MarkerPlacement.refined(100, levels: levels, span: span)
    XCTAssertLessThan(abs(refined - 907_790_646), 57_906 / 2)
  }

  /// By frequency inside the span, by point at its ends, where the firmware's search by frequency doesn't look.
  func testAMarkerSetByFrequencyOrByPoint() {
    let place = { (point: Int) in
      MarkerPlacement.place(3, at: .init(point: point, frequency: self.span.frequency(of: point)), span: self.span)
    }
    XCTAssertEqual(place(100), "marker 3 907790646")
    XCTAssertEqual(place(447), "marker 3 \(span.frequency(of: 447))")
    XCTAssertEqual(place(0), "marker 3 0")
    XCTAssertEqual(place(448), "marker 3 448")
    XCTAssertEqual(place(449), "marker 3 449")
  }

  /// Three peaks on the held trace, each a little off where the picture shows it.
  private func threePeaks() -> (peaks: [MarkerPlacement.Peak], levels: [Double]) {
    var levels = Array(repeating: -90.0, count: 450)
    for (point, level) in [(50, -20.0), (200, -10.0), (300, -30.0)] {
      levels[point - 1] = level - 4
      levels[point] = level
      levels[point + 1] = level - 6
    }
    let peaks = [
      MarkerPlacement.Peak(number: 1, frequency: span.frequency(of: 202), time: start.addingTimeInterval(5)),
      MarkerPlacement.Peak(number: 2, frequency: span.frequency(of: 48), time: start.addingTimeInterval(10)),
      MarkerPlacement.Peak(number: 3, frequency: span.frequency(of: 300), time: start.addingTimeInterval(1)),
    ]
    return (peaks, levels)
  }

  /// Marker 1 on the highest, then the List's order: by time the oldest first, by level the strongest; each on the
  /// held trace's highest point near where the picture has it.
  func testMarkerOneOnTheHighestThenTheListsOrder() {
    let (peaks, levels) = threePeaks()
    let byTime = MarkerPlacement.spots(for: peaks, count: 5, order: .time, levels: levels, span: span)
    XCTAssertEqual(byTime.map(\.point), [200, 300, 50])
    XCTAssertEqual(byTime[0].frequency, MarkerPlacement.refined(200, levels: levels, span: span))
    let byLevel = MarkerPlacement.spots(for: peaks, count: 5, order: .level, levels: levels, span: span)
    XCTAssertEqual(byLevel.map(\.point), [200, 50, 300])
    XCTAssertEqual(
      MarkerPlacement.spots(for: peaks, count: 2, order: .time, levels: levels, span: span).map(\.point), [200, 300])
    XCTAssertEqual(
      MarkerPlacement.spots(for: peaks, count: 20, order: .time, levels: levels, span: span).count, 3)
    XCTAssertEqual(MarkerPlacement.spots(for: [], count: 5, order: .time, levels: levels, span: span), [])
    XCTAssertEqual(
      MarkerPlacement.spots(for: peaks, count: 5, order: .time, levels: [], span: span), [], "levels of another span")
  }

  /// Two peaks whose highest point nearby is the same one (a signal's two tips at once): the second on its own point.
  func testTwoPeaksNeverShareAPoint() {
    var levels = Array(repeating: -90.0, count: 450)
    levels[100] = -10
    let peaks = [
      MarkerPlacement.Peak(number: 1, frequency: span.frequency(of: 100)),
      MarkerPlacement.Peak(number: 2, frequency: span.frequency(of: 104)),
    ]
    let spots = MarkerPlacement.spots(for: peaks, count: 8, order: .level, levels: levels, span: span)
    XCTAssertEqual(spots.map(\.point), [100, 104])
  }

  /// The first time every marker is set (each coming on put on the held trace first); then only what changed: a
  /// marker moved, one turned off with no peak, one back on.
  func testOnlyWhatChangedIsSent() {
    var placement = MarkerPlacement()
    XCTAssertNil(placement.placed)
    XCTAssertFalse(placement.noneOn)
    XCTAssertEqual(placement.letGo, [])
    let (peaks, levels) = threePeaks()
    let spots = MarkerPlacement.spots(for: peaks, count: 5, order: .time, levels: levels, span: span)
    let first = placement.commands(for: Array(spots.prefix(2)), span: span)
    XCTAssertEqual(
      first,
      [
        "marker 1 trace 2", "marker 1 delta off", "marker 1 \(spots[0].frequency)",
        "marker 2 trace 2", "marker 2 delta off", "marker 2 \(spots[1].frequency)",
      ] + (3...8).flatMap { ["marker \($0) tracking off", "marker \($0) off"] })
    XCTAssertEqual(placement.on, [1, 2])
    XCTAssertEqual(placement.commands(for: Array(spots.prefix(2)), span: span), [])
    // A few hertz off: left where it is.
    var nudged = Array(spots.prefix(2))
    nudged[1].frequency += 1_000
    XCTAssertEqual(placement.commands(for: nudged, span: span), [])
    XCTAssertEqual(placement.commands(for: [spots[0], spots[2]], span: span), ["marker 2 \(spots[2].frequency)"])
    XCTAssertEqual(placement.commands(for: [spots[0]], span: span), ["marker 2 tracking off", "marker 2 off"])
    XCTAssertEqual(
      placement.commands(for: [spots[0], spots[1]], span: span),
      ["marker 2 trace 2", "marker 2 delta off", "marker 2 \(spots[1].frequency)"])
    XCTAssertEqual(placement.letGo, ["marker 1 tracking on", "marker 2 tracking on"])
    XCTAssertEqual(
      placement.commands(for: [], span: span),
      ["marker 1 tracking off", "marker 1 off", "marker 2 tracking off", "marker 2 off"])
    XCTAssertTrue(placement.noneOn)
    XCTAssertEqual(placement.letGo, [])
    placement.forget()
    XCTAssertNil(placement.placed)
  }
}
