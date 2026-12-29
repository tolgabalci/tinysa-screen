import XCTest

@testable import TinySAKit

/// When markers on the analyzer's screen are taken for ones turned on there, so the Peaks menu switches to tinySA
/// Markers: after two pictures in a row, never while they're going off, a program's, or the check at launch is still
/// asking about them.
final class MarkersSeenTests: XCTestCase {
  let now = Date(timeIntervalSinceReferenceDate: 10_000)

  private func picture(
    _ shown: Bool = true, programHolds: Bool = false, peaksChosen: Bool = true, goingOff: Bool = false,
    launchCheckOpen: Bool = false, fed: Bool = false, says: String? = nil, goneBy: TimeInterval = -3_600
  ) -> MarkersSeen.Picture {
    MarkersSeen.Picture(
      shown: shown, programHolds: programHolds, peaksChosen: peaksChosen, goingOff: goingOff,
      launchCheckOpen: launchCheckOpen, fed: fed, feederSays: says, goneBy: now.addingTimeInterval(goneBy))
  }

  func testTwoPicturesInARowAreThePersonsOwn() {
    var seen = MarkersSeen()
    XCTAssertEqual(seen.count(picture(), now: now), .counted, "one picture could be a marker on its way off")
    XCTAssertEqual(seen.count(picture(), now: now), .own)
    XCTAssertEqual(seen.count(picture(false), now: now), .counted, "gone: the count starts over")
    XCTAssertEqual(seen.pictures, 0)
    XCTAssertEqual(seen.count(picture(), now: now), .counted)
  }

  /// MEASURE's markers show before the tinySA has drawn the panel that names it: not the person's until that's read.
  func testMarkersThatMayBeAMeasurementsWait() {
    var seen = MarkersSeen()
    var maybe = picture()
    maybe.mayBeMeasure = true
    for _ in 0..<5 { XCTAssertEqual(seen.count(maybe, now: now), .counted) }
    XCTAssertEqual(seen.count(picture(), now: now), .own, "the panel read: counted from the first picture on")
  }

  /// A tinySA at its defaults shows marker 1. From the tinySA found to the launch question answered, its pictures
  /// never switch Peaks to tinySA Markers, however many come.
  func testNothingCountsWhileTheCheckAtLaunchIsOpen() {
    var seen = MarkersSeen()
    for _ in 0..<50 {
      XCTAssertEqual(seen.count(picture(launchCheckOpen: true), now: now), .passedOver)
    }
    XCTAssertEqual(seen.pictures, 0)
  }

  /// Set Up turns the markers off before the check closes: Peak hold carries on.
  func testAfterSetUpTheMarkersAreGoneAndNothingSwitches() {
    var seen = MarkersSeen()
    for _ in 0..<10 { _ = seen.count(picture(launchCheckOpen: true), now: now) }
    for _ in 0..<10 {
      XCTAssertEqual(seen.count(picture(false), now: now), .counted)
    }
    XCTAssertEqual(seen.pictures, 0)
  }

  /// Not Now leaves the markers on: they count from the answer on, as markers turned on at the tinySA do.
  func testAfterNotNowTheMarkersCountFromTheAnswerOn() {
    var seen = MarkersSeen()
    for _ in 0..<10 { _ = seen.count(picture(launchCheckOpen: true), now: now) }
    XCTAssertEqual(seen.count(picture(), now: now), .counted, "the pictures before the answer don't count")
    XCTAssertEqual(seen.count(picture(), now: now), .own)
  }

  func testAProgramsMarkersAndMarkersGoingOffAreNeverCounted() {
    var seen = MarkersSeen()
    _ = seen.count(picture(), now: now)
    XCTAssertEqual(seen.count(picture(programHolds: true), now: now), .passedOver)
    XCTAssertEqual(seen.pictures, 0, "the count starts over")
    _ = seen.count(picture(), now: now)
    XCTAssertEqual(seen.count(picture(goingOff: true), now: now), .passedOver)
    XCTAssertEqual(seen.count(picture(peaksChosen: false), now: now), .passedOver, "tinySA Markers chosen, or no hold")
    XCTAssertEqual(seen.pictures, 0)
  }

  func testWithinTheGraceMarkersCountOnlyOnceItIsOver() {
    var seen = MarkersSeen()
    XCTAssertEqual(seen.count(picture(goneBy: 5), now: now), .counted)
    XCTAssertEqual(seen.count(picture(goneBy: 5), now: now), .counted, "still within the grace")
    XCTAssertEqual(seen.count(picture(goneBy: 5), now: now.addingTimeInterval(6)), .own, "they stayed past it")
  }

  func testAFollowingFeedersWordIsWaitedForButNotForLong() {
    var seen = MarkersSeen()
    XCTAssertEqual(seen.count(picture(fed: true, says: "on", goneBy: -5), now: now), .passedOver, "its off to come")
    XCTAssertEqual(seen.count(picture(fed: true, says: "on", goneBy: -11), now: now), .counted, "not for long")
    XCTAssertEqual(seen.count(picture(fed: true, says: "on", goneBy: -11), now: now), .own)
    seen.startOver()
    XCTAssertEqual(seen.count(picture(fed: true, says: "off", goneBy: 5), now: now), .counted)
    XCTAssertEqual(seen.count(picture(fed: true, says: "off", goneBy: 5), now: now), .own, "off said: any seen are new")
  }
}
