import XCTest

@testable import TinySAKit

/// Where the tinySA's markers are, known without asking it: the latest list (whoever asked) and the app's own
/// placement, while either is fresher than 3 seconds and of the span shown.
final class KnownMarkersTests: XCTestCase {
  private let span = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
  private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
  private let one = DragPickup.Listed(number: 1, index: 100)
  private let two = DragPickup.Listed(number: 2, index: 300)
  private let moved = DragPickup.Listed(number: 1, index: 200)

  func testAListStandsForThreeSeconds() {
    var known = KnownMarkers()
    XCTAssertNil(known.at(t0, span: span, placed: nil), "nothing known")
    XCTAssertNil(known.lastKnown(span: span, placed: nil))
    known.listed(.init(markers: [one, two], at: t0, span: span))
    XCTAssertEqual(known.at(t0.addingTimeInterval(2.9), span: span, placed: nil), [one, two])
    XCTAssertNil(known.at(t0.addingTimeInterval(3.1), span: span, placed: nil), "stale: asked again")
    XCTAssertEqual(known.lastKnown(span: span, placed: nil), [one, two], "still the points last known")
    known.listed(.init(markers: [], at: t0.addingTimeInterval(4), span: span))
    XCTAssertEqual(known.at(t0.addingTimeInterval(5), span: span, placed: nil), [], "none on")
  }

  func testAnOlderListComingLaterIsntKept() {
    var known = KnownMarkers()
    known.listed(.init(markers: [moved], at: t0.addingTimeInterval(1), span: span))
    known.listed(.init(markers: [one], at: t0, span: span))  // asked first, answered last
    XCTAssertEqual(known.at(t0.addingTimeInterval(2), span: span, placed: nil), [moved])
  }

  /// A placement after the list was asked for: the list shows the markers it moved where they were, so both count. One
  /// before the list: the list has it.
  func testThePlacementCountsWhenItCameAfterTheList() throws {
    var known = KnownMarkers()
    known.listed(.init(markers: [one, two], at: t0, span: span))
    let after = KnownMarkers.Known(markers: [moved, two], at: t0.addingTimeInterval(1), span: span)
    let both = try XCTUnwrap(known.at(t0.addingTimeInterval(2), span: span, placed: after))
    XCTAssertEqual(both, [one, two, moved, two])
    XCTAssertEqual(KnownMarkers.count(both), 2, "two markers, each at both its points")
    let before = KnownMarkers.Known(markers: [moved], at: t0.addingTimeInterval(-1), span: span)
    XCTAssertEqual(known.at(t0.addingTimeInterval(2), span: span, placed: before), [one, two])
    // The list stale and the placement fresh: both, as a marker the app doesn't place may be on.
    let late = KnownMarkers.Known(markers: [moved], at: t0.addingTimeInterval(5), span: span)
    XCTAssertEqual(known.at(t0.addingTimeInterval(6), span: span, placed: late), [one, two, moved])
    XCTAssertEqual(KnownMarkers().at(t0.addingTimeInterval(6), span: span, placed: late), [moved], "no list")
  }

  /// Points of another span mean nothing: neither fresh nor last known.
  func testAnotherSpansMarkersDontCount() {
    var known = KnownMarkers()
    let other = SweepRange(start: 2_400_000_000, stop: 2_500_000_000, points: 450)
    known.listed(.init(markers: [one], at: t0, span: other))
    XCTAssertNil(known.at(t0.addingTimeInterval(1), span: span, placed: nil))
    XCTAssertNil(known.lastKnown(span: span, placed: nil))
    let placed = KnownMarkers.Known(markers: [two], at: t0, span: span)
    XCTAssertEqual(known.lastKnown(span: span, placed: placed), [two])
    // The same span said without its points (a `sweep` sent with none): it stands.
    let unsaid = SweepRange(start: span.start, stop: span.stop)
    XCTAssertEqual(known.lastKnown(span: unsaid, placed: placed), [two])
    XCTAssertNil(known.lastKnown(span: SweepRange(start: span.start, stop: span.stop, points: 290), placed: placed))
  }
}
