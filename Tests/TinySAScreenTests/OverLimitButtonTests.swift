import XCTest

@testable import TinySAScreen

/// The message over the analyzer's input limit offers its attenuation button only where it can't fight the attenuation
/// hold: for a +10 dBm burst at 0 dB, the hold sets 24 dB on the first sweep, and the button would have offered 21.
final class OverLimitButtonTests: XCTestCase {
  func testTheButtonIsntOfferedWhileTheHoldHolds() {
    XCTAssertTrue(AppDelegate.offersAttenuation(settable: true, lna: false, holding: false))
    XCTAssertFalse(AppDelegate.offersAttenuation(settable: true, lna: false, holding: true), "the hold raised it already")
    XCTAssertFalse(AppDelegate.offersAttenuation(settable: true, lna: true, holding: false), "no attenuator with the LNA")
    XCTAssertFalse(AppDelegate.offersAttenuation(settable: false, lna: false, holding: false), "a program holds it")
  }
}
