import XCTest

@testable import TinySAKit

/// The panel's readings read again as often as what they say changes, not the panel's every redraw (zero span's Scan
/// line is the time each sweep took), and keys typed while clicks are on their way kept for the keypad they open.
final class PanelRereadsTests: XCTestCase {
  func testAPanelThatChangesOnlyItsSweepTimeIsReadEvery30Seconds() {
    var rereads = PanelRereads()
    let t0 = Date(timeIntervalSince1970: 1000)
    var before = AnalyzerSetup.State()
    before.rbw = 600_000
    before.externalGain = -20
    XCTAssertNil(rereads.wait(now: t0), "read at once")
    let zeroSpan = AnalyzerSetup.Readings(rbw: 600_000, sweepTime: 0.014, externalGain: -20)
    XCTAssertNil(rereads.read(before: before, read: zeroSpan, now: t0))
    XCTAssertEqual(rereads.wait(now: t0.addingTimeInterval(3)) ?? 0, 27, accuracy: 0.001, "the next change waits")
    XCTAssertNil(rereads.wait(now: t0.addingTimeInterval(31)))

    let rbwChanged = AnalyzerSetup.Readings(rbw: 300_000, sweepTime: 0.5, externalGain: -20)
    XCTAssertNil(rereads.read(before: before, read: rbwChanged, now: t0.addingTimeInterval(31)))
    XCTAssertNil(rereads.wait(now: t0.addingTimeInterval(32)), "the RBW changed: the next change read at once")

    XCTAssertEqual(rereads.read(before: before, read: nil, now: t0), PanelRereads.retry, "gave way: asked again")
    _ = rereads.read(before: before, read: zeroSpan, now: t0)
    rereads.spanSet()
    XCTAssertNil(rereads.wait(now: t0.addingTimeInterval(1)), "another span: read at once")
  }

  func testKeysTypedWhileClicksAreOnTheirWayWaitForTheKeypad() {
    var held = HeldKeys()
    XCTAssertFalse(held.typed(.character("5"), keypadShown: true, clicksOnTheirWay: true), "the keypad shows: typed")
    XCTAssertFalse(held.typed(.character("5"), keypadShown: false, clicksOnTheirWay: false), "no clicks: the window's")
    XCTAssertTrue(held.typed(.character("M"), keypadShown: false, clicksOnTheirWay: true))
    XCTAssertTrue(held.typed(.character("M"), keypadShown: false, clicksOnTheirWay: true, repeated: true))
    XCTAssertTrue(held.typed(.enter, keypadShown: true, clicksOnTheirWay: false), "after the held ones, in order")
    XCTAssertEqual(held.keys, [.character("M"), .enter])
    XCTAssertEqual(held.picture(keypadShown: true, clicksShown: false, clicksLongGone: false), .wait, "clicks to go")
    XCTAssertEqual(held.picture(keypadShown: false, clicksShown: true, clicksLongGone: false), .wait, "not shown yet")
    XCTAssertEqual(held.picture(keypadShown: true, clicksShown: true, clicksLongGone: false), .type([.character("M"), .enter]))
    XCTAssertTrue(held.keys.isEmpty)

    _ = held.typed(.character("7"), keypadShown: false, clicksOnTheirWay: true)
    XCTAssertEqual(held.picture(keypadShown: false, clicksShown: true, clicksLongGone: true), .drop(1), "no keypad came")
    XCTAssertTrue(held.keys.isEmpty)
  }
}
