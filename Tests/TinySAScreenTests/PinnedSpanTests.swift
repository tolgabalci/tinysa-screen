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
}
