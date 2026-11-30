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

/// A GIF's peak hold: a minute to five or the entire recording, starting at the window's period where it's one of them.
final class GIFHoldTests: XCTestCase {
  func testTheChoicesAndTheirNames() {
    XCTAssertEqual(GIFHold.choices, [60, 120, 180, 240, 300, 0])
    XCTAssertEqual(GIFHold.choices.map(GIFHold.name), ["1 min", "2 min", "3 min", "4 min", "5 min", "Entire recording"])
    XCTAssertEqual(GIFHold.spoken(60), "1 minute")
    XCTAssertEqual(GIFHold.spoken(240), "4 minutes")
    XCTAssertEqual(GIFHold.spoken(0), "Entire recording")
  }

  func testAGIFStartsAtTheChoiceNearestTheWindowsPeriod() {
    XCTAssertEqual(GIFHold.choice(for: 10), 60, "the window's 10 seconds: a minute")
    XCTAssertEqual(GIFHold.choice(for: 30), 60)
    XCTAssertEqual(GIFHold.choice(for: 60), 60)
    XCTAssertEqual(GIFHold.choice(for: 90), 120)
    XCTAssertEqual(GIFHold.choice(for: 300), 300)
    XCTAssertEqual(GIFHold.choice(for: 0), 0, "until cleared: the entire recording")
    XCTAssertEqual(GIFHold.choice(for: 600), 0, "longer than any: the entire recording")
  }
}

/// The window's peak hold: until cleared, or 10 seconds to 24 hours.
final class WindowHoldTests: XCTestCase {
  func testTheChoicesAndTheirNames() {
    XCTAssertEqual(
      Preferences.peakWindows.map(SettingsView.holding),
      [
        "Until Cleared", "10 seconds", "30 seconds", "1 minute", "2 minutes", "3 minutes", "5 minutes", "10 minutes",
        "15 minutes", "30 minutes", "1 hour", "2 hours", "4 hours", "8 hours", "12 hours", "24 hours",
      ])
    XCTAssertEqual(SettingsView.holdingTitle(0), "Until Cleared")
    XCTAssertEqual(SettingsView.holdingTitle(10), "10 Seconds")
    XCTAssertEqual(SettingsView.holdingTitle(60), "1 Minute")
    XCTAssertEqual(SettingsView.holdingTitle(3600), "1 Hour")
    XCTAssertEqual(SettingsView.holdingTitle(7200), "2 Hours")
    XCTAssertTrue(Preferences.peakWindows.contains(60), "the default")
  }

  func testAGIFOfALongHoldHoldsTheEntireRecording() {
    XCTAssertEqual(GIFHold.choice(for: 600), 0)
    XCTAssertEqual(GIFHold.choice(for: 24 * 3600), 0)
    XCTAssertEqual(GIFHold.choice(for: 120), 120)
  }
}
