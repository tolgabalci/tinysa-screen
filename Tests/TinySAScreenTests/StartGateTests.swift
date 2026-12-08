import XCTest

@testable import TinySAScreen

/// The set-up made as the tinySA is found goes first: the reference level hold, the markers and the unit's listing
/// wait for its read and the check at launch's question.
final class StartGateTests: XCTestCase {
  func testItOpensOnceTheFoundSetUpAndItsQuestionAreDone() {
    let gate = StartGate()
    XCTAssertTrue(gate.waiting, "no tinySA yet")
    // Found: its set-up read under way, the check's question to follow.
    XCTAssertFalse(gate.update { $0.analyzerReady = true; $0.settingUp = true; $0.foundOpen = true; $0.launchCheckOpen = true })
    XCTAssertTrue(gate.waiting)
    XCTAssertFalse(gate.update { $0.settingUp = false })
    XCTAssertTrue(gate.waiting, "the markers moved and the check still to come")
    XCTAssertFalse(gate.update { $0.foundOpen = false })
    XCTAssertTrue(gate.waiting, "the question is open")
    XCTAssertTrue(gate.update { $0.launchCheckOpen = false })
    XCTAssertFalse(gate.waiting)
    // Reset, or the analyzer found while a program held it: shut again meanwhile.
    XCTAssertFalse(gate.update { $0.settingUp = true })
    XCTAssertTrue(gate.waiting)
    XCTAssertTrue(gate.update { $0.settingUp = false })
    XCTAssertFalse(gate.update { $0.foundWaiting = true })
    XCTAssertTrue(gate.waiting)
    XCTAssertTrue(gate.update { $0.foundWaiting = false })
    // The tinySA gone: shut until it's found and set up again.
    XCTAssertFalse(gate.update { $0.analyzerReady = false })
    XCTAssertTrue(gate.waiting)
  }
}
