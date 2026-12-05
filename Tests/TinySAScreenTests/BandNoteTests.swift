import TinySAKit
import XCTest

@testable import TinySAScreen

/// What the window says for a band chosen while the tinySA's MULTI BAND stays on.
final class BandNoteTests: XCTestCase {
  /// A band has no effect while MULTI BAND is on. Where its button isn't pressed (a firmware whose menus aren't known),
  /// the window says what happened and what to do in place of the band's name.
  func testABandChosenWhileMultiBandStaysOnSaysWhatToDo() {
    XCTAssertEqual(
      BandController.bandWaits(AnalyzerSetup.multiBandLeftOn(firmware: "v1.4-346")),
      "MULTI BAND was left on, because the place of its button isn't known on firmware v1.4-346. Turn it off on the "
        + "tinySA with FREQUENCY › MULTI BAND, then choose the band again.")
  }
}
