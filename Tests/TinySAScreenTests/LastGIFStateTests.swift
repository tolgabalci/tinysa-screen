import XCTest

@testable import TinySAScreen

/// The toolbar's link to the last GIF: "Saving…" while a GIF is being made, never a link to the one before then.
final class LastGIFStateTests: XCTestCase {
  private let first = URL(fileURLWithPath: "/tmp/first.gif")
  private let second = URL(fileURLWithPath: "/tmp/second.gif")
  private let third = URL(fileURLWithPath: "/tmp/third.gif")

  func testTheFirstGIFShowsSavingThenItsLink() {
    var state = LastGIFState()
    XCTAssertEqual(state.shown, .none)
    XCTAssertFalse(state.making("Saving…"))
    XCTAssertEqual(state.shown, .busy("Saving…"))
    XCTAssertFalse(state.made(first), "shown once nothing is in the making")
    XCTAssertEqual(state.shown, .busy("Saving…"))
    XCTAssertTrue(state.making(nil), "written meanwhile: the link pulses as it comes")
    XCTAssertEqual(state.shown, .link(first))
  }

  func testWhileSavingTheLinkToTheGIFBeforeIsGone() {
    var state = LastGIFState()
    XCTAssertTrue(state.made(first))
    XCTAssertEqual(state.shown, .link(first))
    XCTAssertFalse(state.making("Saving…"))
    XCTAssertEqual(state.shown, .busy("Saving…"), "a click now would open the GIF before")
    XCTAssertFalse(state.made(second))
    XCTAssertTrue(state.making(nil))
    XCTAssertEqual(state.shown, .link(second))
  }

  func testAFailedSaveLeavesTheLinkAsItWas() {
    var state = LastGIFState()
    XCTAssertFalse(state.making("Saving…"))
    XCTAssertFalse(state.making(nil), "nothing written: no pulse")
    XCTAssertEqual(state.shown, .none)
    XCTAssertTrue(state.made(first))
    XCTAssertFalse(state.making("Saving…"))
    XCTAssertFalse(state.making(nil))
    XCTAssertEqual(state.shown, .link(first))
  }

  func testGIFsMadeTogetherShowTheLatestOnceAllAreWritten() {
    var state = LastGIFState()
    XCTAssertTrue(state.made(first))
    XCTAssertFalse(state.making("Saving…"))
    XCTAssertFalse(state.making("Copying…"))
    XCTAssertEqual(state.shown, .busy("Copying…"))
    XCTAssertFalse(state.made(second))
    XCTAssertEqual(state.shown, .busy("Copying…"), "the other one still in the making")
    XCTAssertFalse(state.made(third))
    XCTAssertTrue(state.making(nil))
    XCTAssertEqual(state.shown, .link(third))
  }

  func testAGIFMadeWithNothingInTheMakingIsLinkedAtOnce() {
    var state = LastGIFState()
    XCTAssertTrue(state.made(first))
    XCTAssertEqual(state.shown, .link(first))
    XCTAssertFalse(state.making(nil), "nothing was in the making")
    XCTAssertEqual(state.shown, .link(first))
  }
}

/// The editor's note under Peak hold time: the hold counts the recording's time, so a GIF played faster shows each peak
/// that many times shorter.
final class HoldOnScreenTests: XCTestCase {
  func testTheNoteSaysHowLongAPeakStaysOnScreen() {
    XCTAssertEqual(RecordingEditor.holdOnScreen(seconds: 30, speed: 20), "At 20×, a peak stays 1.5 s on screen")
    XCTAssertEqual(RecordingEditor.holdOnScreen(seconds: 10, speed: 20), "At 20×, a peak stays 0.5 s on screen")
    XCTAssertEqual(RecordingEditor.holdOnScreen(seconds: 60, speed: 2), "At 2×, a peak stays 30 s on screen")
    XCTAssertEqual(RecordingEditor.holdOnScreen(seconds: 300, speed: 3), "At 3×, a peak stays 1:40 on screen")
    XCTAssertNil(RecordingEditor.holdOnScreen(seconds: 30, speed: 1), "at 1× the hold is as long on screen")
    XCTAssertNil(RecordingEditor.holdOnScreen(seconds: 0, speed: 20), "until cleared: no time to say")
  }
}
