import TinySAKit
import XCTest

@testable import TinySAScreen

/// Markers the person moved are given back on another span, as the set-up follows it.
final class PinnedSpanTests: XCTestCase {
  func testAnotherSpanIsItsStartOrStop() {
    let band = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    XCTAssertTrue(AppDelegate.anotherSpan(band, SweepRange(start: 902_000_000, stop: 929_000_000, points: 450)))
    XCTAssertTrue(AppDelegate.anotherSpan(band, SweepRange(start: 903_000_000, stop: 928_000_000, points: 450)))
    XCTAssertFalse(AppDelegate.anotherSpan(band, SweepRange(start: 902_000_000, stop: 928_000_000, points: nil)))
    XCTAssertFalse(AppDelegate.anotherSpan(band, band))
    XCTAssertFalse(AppDelegate.anotherSpan(nil, band), "nothing known before")
    XCTAssertFalse(AppDelegate.anotherSpan(band, nil), "the tinySA gone")
  }

  /// A span the app set started the hold over as it was set: the set-up reading it seconds later doesn't start it over
  /// again. One set at the tinySA does, the same span as before too.
  func testTheHoldStartsOverOnceForASpan() {
    let band = SweepRange(start: 902_000_000, stop: 928_000_000, points: 450)
    let other = SweepRange(start: 420_920_000, stop: 446_920_000, points: 450)
    var spans = AppDelegate.SpansForHold()
    XCTAssertTrue(spans.isNew(other, after: band), "set at the tinySA")
    spans.set(band)
    XCTAssertFalse(spans.isNew(band, after: other), "set by the app, read now")
    XCTAssertTrue(spans.isNew(other, after: band), "set at the tinySA since")
    XCTAssertTrue(spans.isNew(band, after: other), "and back, at the tinySA")
    spans.set(band)
    XCTAssertTrue(spans.isNew(other, after: band), "another than the one the app set")
    XCTAssertTrue(spans.isNew(band, after: other))
  }
}
