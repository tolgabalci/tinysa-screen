import XCTest

@testable import TinySAScreen

/// What becomes of a click on the picture: typed on the tinySA, or kept from it with a note.
final class ClickGateTests: XCTestCase {
  func testClicksGoThroughOnAnyOtherScreen() {
    var gate = ClickGate()
    XCTAssertNil(gate.picture(calibrating: false))
    XCTAssertEqual(gate.press(), .send)
    XCTAssertEqual(gate.release(x: 240, y: 160), .send)
  }

  /// A click on the touch calibration screen would be stored as a calibration point: neither its touch nor its
  /// release is typed, and the window says to calibrate on the tinySA itself.
  func testAClickOnTheTouchCalibrationScreenIsNeverTyped() {
    var gate = ClickGate()
    XCTAssertNil(gate.picture(calibrating: true))
    XCTAssertEqual(gate.press(), .refuse(ClickGate.calibratingNote))
    XCTAssertEqual(gate.release(x: 16, y: 16), .drop, "its release goes nowhere either")
    XCTAssertNil(gate.picture(calibrating: false), "nothing was kept back")
    XCTAssertEqual(gate.press(), .send, "the screen gone: clicks go through again")
    XCTAssertEqual(gate.release(x: 16, y: 16), .send)
  }

  /// A long press on CONFIG › TOUCH CAL: the screen comes up with the touch still down, and its release would be
  /// taken as the first point. It's kept back until the screen is gone, then typed, so no touch stays down.
  func testAReleaseIsKeptBackWhileTheCalibrationScreenShows() {
    var gate = ClickGate()
    XCTAssertEqual(gate.press(), .send)
    XCTAssertNil(gate.picture(calibrating: true))
    XCTAssertEqual(gate.release(x: 440, y: 20), .refuse(ClickGate.calibratingNote))
    XCTAssertNil(gate.picture(calibrating: true), "still showing")
    XCTAssertEqual(gate.press(), .refuse(ClickGate.calibratingNote), "another click meanwhile")
    XCTAssertEqual(gate.release(x: 16, y: 16), .drop)
    XCTAssertEqual(gate.picture(calibrating: false), ClickGate.Point(x: 440, y: 20), "typed once it's gone")
    XCTAssertNil(gate.picture(calibrating: false), "once")
  }

  /// A press refused as the screen showed, released after it went: the release has no touch to end.
  func testAReleaseOfARefusedPressIsDroppedEvenAfterTheScreenGoes() {
    var gate = ClickGate()
    _ = gate.picture(calibrating: true)
    XCTAssertEqual(gate.press(), .refuse(ClickGate.calibratingNote))
    XCTAssertNil(gate.picture(calibrating: false))
    XCTAssertEqual(gate.release(x: 16, y: 16), .drop)
  }

  /// A click that can't reach the tinySA says why: Send Clicks to the tinySA off said nothing until 1.6.5.
  func testAClickThatCantBeSentSaysWhy() {
    func why(clicksOn: Bool, controllable: Bool, noteShown: Bool = false, feeder: String? = nil) -> String? {
      ClickGate.untappable(
        clicksOn: clicksOn, controllable: controllable, noteShown: noteShown, feeder: feeder, shortcut: "⌘K")
    }
    XCTAssertEqual(why(clicksOn: false, controllable: true), "Send Clicks to the tinySA is off. Press ⌘K to turn it on.")
    XCTAssertNil(why(clicksOn: false, controllable: false), "turning clicks on wouldn't help")
    XCTAssertNil(why(clicksOn: false, controllable: true, noteShown: true), "the note over the picture says why")
    XCTAssertEqual(
      why(clicksOn: true, controllable: false, feeder: "Monitor"),
      "Monitor is using the tinySA and doesn't pass clicks on.")
    XCTAssertNil(why(clicksOn: true, controllable: false), "no tinySA: the window's note says so")
    XCTAssertNil(why(clicksOn: true, controllable: true), "nothing in the way")
    XCTAssertEqual(Shortcut.sendClicks.text, "⌘K")
  }

  /// Send Clicks to the tinySA turned on or off says so over the picture, as nothing else there shows it: ⌘K changed
  /// nothing to be seen until 1.6.5. Turned off, it says what a click on the picture then says.
  func testTurningClicksOnOrOffSaysSo() {
    XCTAssertEqual(ClickGate.turned(on: true, shortcut: "⌘K"), "Send Clicks to the tinySA is on.")
    XCTAssertEqual(
      ClickGate.turned(on: false, shortcut: "⌘K"),
      ClickGate.untappable(clicksOn: false, controllable: true, noteShown: false, feeder: nil, shortcut: "⌘K"))
  }
}
