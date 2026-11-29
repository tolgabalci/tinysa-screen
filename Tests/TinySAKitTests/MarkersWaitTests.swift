import XCTest

@testable import TinySAKit

/// When the app's peaks wait for the analyzer's markers going off, in each kind of set-up: never shown together with
/// them, never held back for long.
final class MarkersWaitTests: XCTestCase {
  let now = Date(timeIntervalSinceReferenceDate: 10_000)

  private func wait(
    markersChosen: Bool = false, fed: Bool, says: String? = nil, offUntil: TimeInterval? = nil, goneBy: TimeInterval = 0,
    seen: Int = 0
  ) -> Bool {
    MarkersWait(
      markersChosen: markersChosen, fed: fed, feederSays: says, offUntil: offUntil.map { now.addingTimeInterval($0) },
      goneBy: now.addingTimeInterval(goneBy), markersSeen: seen
    ).peaksWait(now: now)
  }

  func testTheAnalyzersMarkersChosenNothingWaits() {
    XCTAssertFalse(wait(markersChosen: true, fed: true, says: "on", offUntil: 10, goneBy: 10, seen: 5))
    XCTAssertFalse(wait(markersChosen: true, fed: false, offUntil: 10))
  }

  func testOverUSBTheAppsOwnCommandIsWaitedFor() {
    XCTAssertTrue(wait(fed: false, offUntil: 5), "Labels chosen, the markers' off command on its way")
    XCTAssertFalse(wait(fed: false, offUntil: nil), "done")
    XCTAssertFalse(wait(fed: false, offUntil: -1), "not for long")
    XCTAssertFalse(wait(fed: false, goneBy: 5, seen: 3), "markers on the screen over USB: the menu's grace, no wait")
  }

  func testAFeederThatFollowsTheChoiceIsWaitedForUntilItSaysOff() {
    XCTAssertTrue(wait(fed: true, says: "on", goneBy: 5), "its markers still on")
    XCTAssertTrue(wait(fed: true, says: "on", goneBy: -5), "within the 10 s past the grace")
    XCTAssertFalse(wait(fed: true, says: "on", goneBy: -11), "not for long")
    XCTAssertFalse(wait(fed: true, says: "off", goneBy: 5), "off: the app's peaks at once")
    XCTAssertTrue(wait(fed: true, says: "on", offUntil: 3, goneBy: -20), "its bound when the app set one")
    XCTAssertFalse(wait(fed: true, says: "off", offUntil: 3), "off ends it however long was allowed")
  }

  func testThroughALendTheFollowingFeedersOffIsWaitedFor() {
    // The analyzer lent to the app: its status is the USB one, the feeder's word kept as a bound set as Labels was
    // chosen.
    XCTAssertTrue(wait(fed: false, offUntil: 20), "lent, its markers asked off")
    XCTAssertFalse(wait(fed: false, offUntil: nil), "its off came")
  }

  func testAFeederThatSaysNothingButShowsItsMarkers() {
    XCTAssertTrue(wait(fed: true, goneBy: 5, seen: 1), "its markers on the screen, within the grace")
    XCTAssertFalse(wait(fed: true, goneBy: -1, seen: 4), "after the grace the menu takes them for the analyzer's")
    XCTAssertFalse(wait(fed: true, goneBy: 5, seen: 0), "none on the screen: the app's peaks at once")
  }

  func testAGraceBeginsWhenAFeederStartsOrStartsOver() {
    XCTAssertTrue(MarkersWait.graceBegins(wasFed: false, said: nil, fed: true, says: nil), "its first pictures")
    XCTAssertTrue(MarkersWait.graceBegins(wasFed: false, said: nil, fed: true, says: "on"), "its first, following")
    XCTAssertTrue(
      MarkersWait.graceBegins(wasFed: true, said: nil, fed: true, says: "on"),
      "holding again after a lend to another program (no word while lent), its markers on until it reads the choice")
    XCTAssertTrue(
      MarkersWait.graceBegins(wasFed: true, said: "off", fed: true, says: "on"), "holding again after a lend to the app")
    XCTAssertFalse(MarkersWait.graceBegins(wasFed: true, said: "on", fed: true, says: "on"), "still on: no new grace")
    XCTAssertFalse(MarkersWait.graceBegins(wasFed: true, said: "on", fed: true, says: "off"), "off")
    XCTAssertFalse(MarkersWait.graceBegins(wasFed: true, said: nil, fed: true, says: nil), "one that says nothing")
    XCTAssertFalse(MarkersWait.graceBegins(wasFed: true, said: "off", fed: false, says: nil), "over USB (lent to it)")
    XCTAssertFalse(MarkersWait.graceBegins(wasFed: false, said: nil, fed: false, says: nil), "USB")
  }

  /// The monitor holding the analyzer again after lending it to another program: its markers, back on, are waited
  /// for (the grace begun as it says "on"), however long ago its first pictures came.
  func testAfterALendTheFollowingFeedersMarkersAreWaitedForAgain() {
    XCTAssertFalse(wait(fed: true, says: "on", goneBy: -3_600), "the grace from its first pictures long over")
    XCTAssertTrue(wait(fed: true, says: "on", goneBy: 10), "a grace begun again as it said on")
    XCTAssertFalse(wait(fed: true, says: "off", goneBy: 10), "its off ends it")
  }

  func testAFeederThatSaysNothingAndShowsNoneNeverWaits() {
    XCTAssertFalse(wait(fed: true, goneBy: 10, seen: 0), "its first pictures (from before 1.6.0)")
  }
}
