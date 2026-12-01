import TinySAKit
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
        "Until cleared", "10 seconds", "30 seconds", "1 minute", "2 minutes", "3 minutes", "5 minutes", "10 minutes",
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

/// The waterfall button's asking: presses of the analyzer's DISPLAY › WATERFALL until a picture drawn after the last
/// press shows the waterfall as asked.
final class WaterfallAskingTests: XCTestCase {
  private let t0 = Date(timeIntervalSinceReferenceDate: 1000)
  private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

  func testOnIsOnePress() {
    var asking = WaterfallAsking(on: true, at: t0)
    asking.pressSent()
    XCTAssertEqual(asking.next(seen: .off, at: at(0.5), now: at(0.5)), .wait, "the press under way")
    asking.pressDone(at: at(0.6))
    XCTAssertEqual(asking.next(seen: .off, at: at(0.7), now: at(0.7)), .wait, "a picture from before it came")
    XCTAssertEqual(asking.next(seen: .small, at: at(1.5), now: at(1.5)), .done)
  }

  func testOffFromSmallIsThreePresses() {
    var asking = WaterfallAsking(on: false, at: t0)
    var time = 0.0
    for seen: Waterfall in [.big, .biggest] {
      asking.pressSent()
      asking.pressDone(at: at(time + 0.1))
      time += 1
      XCTAssertEqual(asking.next(seen: seen, at: at(time), now: at(time)), .press, "\(seen): the next size, not off")
    }
    asking.pressSent()
    asking.pressDone(at: at(time + 0.1))
    XCTAssertEqual(asking.next(seen: .off, at: at(time + 1), now: at(time + 1)), .done)
  }

  /// The review's case: with the waterfall off, two clicks in quick succession. The second, while the first press is
  /// under way, asks for off; a picture from before the press (off) mustn't end the asking, or the press turns it on.
  func testASecondClickDuringAPressTurnsItBack() {
    var asking = WaterfallAsking(on: true, at: t0)
    asking.pressSent()
    asking.clickedAgain(at: at(0.2))
    XCTAssertFalse(asking.on)
    XCTAssertEqual(asking.next(seen: .off, at: at(0.3), now: at(0.3)), .wait, "the press still under way")
    asking.pressDone(at: at(0.5))
    XCTAssertEqual(asking.next(seen: .off, at: at(0.6), now: at(0.6)), .wait, "drawn before the press took")
    XCTAssertEqual(asking.next(seen: .small, at: at(1.2), now: at(1.2)), .press, "the press turned it on: on round")
    let sizes: [Waterfall] = [.big, .biggest]
    for (k, seen) in sizes.enumerated() {
      asking.pressSent()
      asking.pressDone(at: at(1.3 + Double(k)))
      XCTAssertEqual(asking.next(seen: seen, at: at(2 + Double(k)), now: at(2 + Double(k))), .press)
    }
    asking.pressSent()
    asking.pressDone(at: at(3.3))
    XCTAssertEqual(asking.next(seen: .off, at: at(4), now: at(4)), .done, "off, as the last click asked")
  }

  func testItGivesUpAfterFourPressesOrTenSeconds() {
    var asking = WaterfallAsking(on: true, at: t0)
    for k in 0..<4 {
      asking.pressSent()
      asking.pressDone(at: at(Double(k)))
    }
    XCTAssertEqual(asking.next(seen: .off, at: at(4), now: at(4)), .giveUp, "four presses and still off")
    var slow = WaterfallAsking(on: true, at: t0)
    slow.pressSent()
    slow.pressDone(at: at(9))
    XCTAssertEqual(slow.next(seen: .off, at: at(10.5), now: at(10.5)), .giveUp, "ten seconds")
  }
}
