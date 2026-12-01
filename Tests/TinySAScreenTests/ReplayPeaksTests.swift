import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// A replay's peaks: each picture's drawn the way the window showed them when it came (Labels, a Box, the List's
/// numbers), and a row of the list ringing its own peak in a replayed picture, not another with its number. No window.
@MainActor
final class ReplayPeaksTests: XCTestCase {
  let graph = Graph(left: 30, right: 480, top: 0, bottom: 240, gridRows: [0, 120, 240])

  private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: 1_000_000 + seconds) }

  func testEachPictureIsReplayedWithItsPeaksShownAsTheyWereThen() {
    var shown = PeaksShown(.labels)
    shown.note(.box, at: at(10))
    shown.note(.box, at: at(12))  // the same again: no change
    shown.note(.list, at: at(20))
    XCTAssertEqual(shown.changes.map(\.display), [.labels, .box, .list])
    XCTAssertEqual(shown.readouts(at: at(5), listBeside: true), .labels)
    XCTAssertEqual(shown.readouts(at: at(10), listBeside: true), .box)
    XCTAssertEqual(shown.readouts(at: at(19.9), listBeside: false), .box)
    XCTAssertEqual(shown.readouts(at: at(25), listBeside: true), .numbers, "The list beside the screen: its numbers")
    XCTAssertEqual(shown.readouts(at: at(25), listBeside: false), .box, "No list now: numbers alone say nothing")
  }

  func testWhatCameBeforeTheLongestReplayIsForgotten() {
    var shown = PeaksShown(.labels)
    shown.note(.box, at: at(0))
    shown.note(.list, at: at(100))
    shown.note(.labels, at: at(1000))
    // 360 s back from 1000 the list was shown (from 100 on): kept, the two before it not needed.
    XCTAssertEqual(shown.changes.map(\.display), [.list, .labels])
    XCTAssertEqual(shown.display(at: at(700)), .list)
    XCTAssertEqual(shown.display(at: at(1000)), .labels)
  }

  func testARowRingsItsOwnPeakInAReplayedPicture() {
    let peak = PeakHold.Peak(number: 2, column: 200, row: 50)
    XCTAssertTrue(PeakOverlay.Ring(number: 2, column: 203).matches(peak, in: graph), "Moved a little: the same")
    XCTAssertFalse(PeakOverlay.Ring(number: 2, column: 300).matches(peak, in: graph), "Another peak numbered 2 then")
    XCTAssertFalse(PeakOverlay.Ring(number: 1, column: 200).matches(peak, in: graph))
    XCTAssertTrue(PeakOverlay.Ring(number: 2).matches(peak, in: graph), "Wherever it is")
  }
}
