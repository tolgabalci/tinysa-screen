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

  /// A span set while the readings are being read (2026-12-25, 1.9.0: the RBW said was the span before's for 38 s).
  func testReadingsAskedForBeforeASpanWasSetArentKept() {
    let keeper = SetupKeeper(session: Session())
    var lost = 0
    keeper.onReadingsLost = { lost += 1 }
    let before = AnalyzerSetup.Readings(rbw: 100_000, sweepTime: 0.48, externalGain: -20)
    XCTAssertTrue(keeper.merge(before, from: "a test"))
    let asked = keeper.spansSetSoFar
    keeper.spanSet()
    XCTAssertNil(keeper.state.rbw, "the span before's RBW isn't said for the new one")
    XCTAssertNil(keeper.state.sweepTime)
    XCTAssertEqual(keeper.state.externalGain, -20, "a span leaves the gain")
    XCTAssertEqual(lost, 1, "read again")
    XCTAssertFalse(keeper.merge(before, from: "a test", asked: asked), "asked for before the span")
    XCTAssertNil(keeper.state.rbw)
    let after = AnalyzerSetup.Readings(rbw: 300_000, sweepTime: 0.538, externalGain: -20)
    XCTAssertTrue(keeper.merge(after, from: "a test", asked: keeper.spansSetSoFar))
    XCTAssertEqual(keeper.state.rbw, 300_000)
    keeper.spanSet()
    keeper.spanSet()
    XCTAssertEqual(lost, 3, "each span is read, the second set before the first was read too")
  }

  /// The tinySA says an estimate in the first sweep after a change: 0.249 s for a sweep of 0.538 s (v1.4-345).
  func testASweepTimeThatMayBeAnEstimateIsReadAgain() {
    XCTAssertTrue(SetupKeeper.mayBeEstimate(0.249, known: 0.538))
    XCTAssertTrue(SetupKeeper.mayBeEstimate(0.538, known: 0.249), "and once more as it's right again, no further")
    XCTAssertFalse(SetupKeeper.mayBeEstimate(0.535, known: 0.538), "a sweep's own few milliseconds")
    XCTAssertFalse(SetupKeeper.mayBeEstimate(0.538, known: nil), "none known: the panel first seen has it read")
    XCTAssertFalse(SetupKeeper.mayBeEstimate(nil, known: 0.538))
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
