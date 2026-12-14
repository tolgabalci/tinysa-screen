import XCTest

@testable import TinySAKit

/// The peaks' sounds: one a picture, the enter sound over the leave sound, a sound cutting its own kind to play
/// again (`PeakSoundRules`), and which labels went for good (`NewLabels.gone`).
final class PeakSoundRulesTests: XCTestCase {
  private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

  private func peak(_ number: Int, column: Int, time: TimeInterval, byHand: Bool = false) -> PeakHold.Peak {
    var peak = PeakHold.Peak(column: column, row: 100, time: t0 + time)
    peak.number = number
    peak.byHand = byHand
    return peak
  }

  /// Sounds 1 s long each.
  private func next(_ rules: inout PeakSoundRules, entered: Bool = false, left: Bool = false, at now: TimeInterval)
    -> PeakSoundRules.Sound?
  {
    rules.next(entered: entered, left: left, enter: 1, leave: 1, now: now)
  }

  func testEnterWinsOverLeave() {
    var rules = PeakSoundRules()
    XCTAssertEqual(next(&rules, entered: true, left: true, at: 0), .enter, "both in one picture: enter only")
    XCTAssertNil(next(&rules, left: true, at: 0.5), "a leave never cuts an enter")
    XCTAssertEqual(next(&rules, left: true, at: 1), .leave, "once the enter is done")
    XCTAssertEqual(next(&rules, entered: true, at: 1.4), .enter, "an enter cuts a leave")
    XCTAssertNil(next(&rules, at: 3))
  }

  func testASoundCutsItsOwnKindAndPlaysAgain() {
    var rules = PeakSoundRules()
    XCTAssertEqual(next(&rules, entered: true, at: 0), .enter)
    XCTAssertEqual(next(&rules, entered: true, at: 0.3), .enter, "again from its start")
    XCTAssertNil(next(&rules, left: true, at: 1.2), "the second enter plays to 1.3")
    XCTAssertEqual(next(&rules, left: true, at: 1.3), .leave)
    XCTAssertEqual(next(&rules, left: true, at: 1.5), .leave, "a leave cuts a leave")
  }

  func testNoneChosenPlaysNothingAndLeavesTheOtherAlone() {
    var rules = PeakSoundRules()
    XCTAssertNil(rules.next(entered: true, left: false, enter: nil, leave: 1, now: 0))
    XCTAssertEqual(rules.next(entered: true, left: true, enter: nil, leave: 1, now: 0.1), .leave, "no enter sound")
    XCTAssertNil(rules.next(entered: false, left: true, enter: 1, leave: nil, now: 0.2))
  }

  /// Labels that come in one picture are one sound: the picture's `new`, however many.
  func testLabelsThatComeAndGoTogetherAreOnePicture() {
    var labels = NewLabels()
    let old = [peak(1, column: 40, time: -100), peak(2, column: 200, time: -50)]
    _ = labels.next(old, nearby: 7, continuing: false, now: t0, since: t0)
    let three = [peak(3, column: 100, time: 1), peak(4, column: 300, time: 1), peak(5, column: 400, time: 1)]
    let came = labels.next(old + three, nearby: 7, now: t0 + 1, since: t0)
    XCTAssertEqual(came.new, [3, 4, 5])
    XCTAssertEqual(came.gone, 0)
    // Two go in one picture: gone once away a sweep, none before.
    _ = labels.next([old[0], three[0]], nearby: 7, now: t0 + 2, since: t0)
    XCTAssertEqual(labels.leaving, t0 + 2 + NewLabels.back)
    XCTAssertEqual(labels.gone(now: t0 + 3), 0, "may come back")
    XCTAssertEqual(labels.gone(now: t0 + 3.5), 3, "one old and two of the three, together")
    XCTAssertNil(labels.leaving)
    // One away a moment, back as itself: never gone.
    _ = labels.next([old[0]], nearby: 7, now: t0 + 4, since: t0)
    XCTAssertEqual(labels.next([old[0], three[0]], nearby: 7, now: t0 + 4.5, since: t0).gone, 0)
    XCTAssertEqual(labels.gone(now: t0 + 9), 0)
  }

  /// A label added by hand isn't counted as it goes, nor the labels of a hold started over (Clear Peaks, another
  /// span) or hidden.
  func testNoLeaveForAHandLabelAHoldStartedOverOrHidden() {
    var labels = NewLabels()
    let shown = [peak(1, column: 40, time: -100), peak(2, column: 200, time: -50, byHand: true)]
    _ = labels.next(shown, nearby: 7, continuing: false, now: t0, since: t0)
    _ = labels.next([shown[0]], nearby: 7, now: t0 + 1, since: t0)
    XCTAssertEqual(labels.gone(now: t0 + 3), 0, "by hand")
    _ = labels.next(shown, nearby: 7, now: t0 + 4, since: t0)
    let over = labels.next([peak(1, column: 300, time: 5)], nearby: 7, now: t0 + 5, since: t0 + 5)
    XCTAssertEqual(over.new, [1], "the new hold's labels come")
    XCTAssertEqual(labels.gone(now: t0 + 9), 0, "the old hold's didn't go")
    labels.reset()
    XCTAssertEqual(labels.gone(now: t0 + 20), 0, "hidden")
  }
}
