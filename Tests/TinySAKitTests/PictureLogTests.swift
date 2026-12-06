import XCTest

@testable import TinySAKit

/// When the live picture stopped and came back, kept as it happens, so that every recording and capture over those
/// seconds says so in its notes.
final class PictureLogTests: XCTestCase {
  private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: 1_795_000_000 + seconds) }
  private let clock: (Date) -> String = { "t\(Int($0.timeIntervalSince1970 - 1_795_000_000))" }
  private let gone = "No tinySA found. Connect it with a USB cable and switch it on."

  /// A recording over a stop and a return says both, with their times, and one over neither says nothing.
  func testARecordingSaysWhenThePictureStoppedAndCameBack() {
    var log = PictureLog()
    log.add(nil, at: at(0))
    log.add(gone, at: at(10))
    log.add(gone, at: at(11))  // the same note again is no change
    log.add(nil, at: at(14))
    XCTAssertEqual(
      log.notes(from: at(5), to: at(20), clock: clock), ["t10: \(gone)", "t14: The picture came back."])
    XCTAssertEqual(log.notes(from: at(0), to: at(9), clock: clock), [], "before it stopped")
    XCTAssertEqual(log.notes(from: at(15), to: at(30), clock: clock), [], "after it came back")
    XCTAssertEqual(log.notes(from: at(5), to: at(12), clock: clock), ["t10: \(gone)"], "ended while it was stopped")
  }

  /// The seconds a capture saves can begin with the picture stopped: its notes say since when.
  func testACaptureThatBeginsWithThePictureStoppedSaysSinceWhen() {
    var log = PictureLog()
    log.add(gone, at: at(10))
    log.add(nil, at: at(14))
    XCTAssertEqual(
      log.notes(from: at(12), to: at(20), clock: clock), ["t10: \(gone)", "t14: The picture came back."])
    XCTAssertEqual(log.notes(from: at(12), to: at(13), clock: clock), ["t10: \(gone)"])
  }

  /// The reason changing while the picture is stopped is a note of its own, as the window's words change.
  func testEachReasonIsNoted() {
    var log = PictureLog()
    log.add("survey.py is using the tinySA. Its screen appears here when that program is done.", at: at(3))
    log.add("Waiting for the tinySA. Check that it's switched on and connected by USB.", at: at(6))
    log.add(nil, at: at(8))
    XCTAssertEqual(
      log.notes(from: at(0), to: at(10), clock: clock),
      [
        "t3: survey.py is using the tinySA. Its screen appears here when that program is done.",
        "t6: Waiting for the tinySA. Check that it's switched on and connected by USB.",
        "t8: The picture came back.",
      ])
  }

  /// It keeps the latest changes only. A recording that goes back further than it does says so.
  func testALongRecordingSaysWhenEarlierStopsArentListed() {
    var log = PictureLog()
    for n in 0..<(PictureLog.most + 10) { log.add(n % 2 == 0 ? gone : nil, at: at(Double(n))) }
    let notes = log.notes(from: at(0), to: at(Double(PictureLog.most + 10)), clock: clock)
    XCTAssertEqual(notes.count, PictureLog.most + 1)
    XCTAssertEqual(notes.first, "The picture stopped and came back more often than listed here, before t10.")
    XCTAssertEqual(notes.last, "t\(PictureLog.most + 9): The picture came back.")
    let late = log.notes(from: at(500), to: at(600), clock: clock)
    XCTAssertEqual(late.count, 101, "one that began after those let go lists every change it saw")
    XCTAssertEqual(late.first, "t500: \(gone)")
  }

  /// A session keeps the log as its status changes, for the recordings and captures of every program.
  func testASessionWithNoStatusYetHasNothingToSay() {
    XCTAssertEqual(Session().pictureNotes(from: at(0), to: at(100)), [])
  }
}
