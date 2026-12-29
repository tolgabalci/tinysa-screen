import TinySAKit
import XCTest

@testable import TinySAScreen

/// Whether the recommended set-up hides the tinySA's Trace 2, as the app's settings have it: the Peaks menu's choice
/// (Peak hold, tinySA Markers or None) and Peak hold time. Read from a defaults suite of the test's own, never the
/// app's.
final class TraceTwoRuleTests: XCTestCase {
  func testTheSettingsHideTraceTwoOnlyForPeaksKeptUnderAMinute() throws {
    let suite = ownSettings()
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    Preferences.register(in: defaults)
    XCTAssertFalse(Preferences.hidesDecay(in: defaults), "the defaults: Labels held for a minute")
    defaults.set(30, forKey: Preferences.Key.peakWindow)
    XCTAssertTrue(Preferences.hidesDecay(in: defaults), "Labels held for 30 s")
    defaults.set(10, forKey: Preferences.Key.peakWindow)
    XCTAssertTrue(Preferences.hidesDecay(in: defaults))
    // Peaks › None: nothing kept.
    defaults.set(false, forKey: Preferences.Key.peakHold)
    XCTAssertFalse(Preferences.hidesDecay(in: defaults))
    // The window's peaks off only while Trace 1 isn't live: still kept, as they come back.
    XCTAssertTrue(Preferences.hidesDecay(in: defaults, alsoKept: true))
    // Peaks › tinySA Markers: their held trace restarts every Peak hold time, so the same rule.
    defaults.set(true, forKey: Preferences.Key.analyzerMarkers)
    XCTAssertTrue(Preferences.hidesDecay(in: defaults))
    defaults.set(0, forKey: Preferences.Key.peakWindow)
    XCTAssertFalse(Preferences.hidesDecay(in: defaults), "until cleared")
    defaults.set(120, forKey: Preferences.Key.peakWindow)
    XCTAssertFalse(Preferences.hidesDecay(in: defaults))
    // Of the hold times offered, 10 and 30 seconds hide it.
    XCTAssertEqual(
      Preferences.peakWindows.filter { AnalyzerTraces.hidesDecay(peaksKept: true, holdSeconds: $0) }, [10, 30])
  }

  /// The trace the tinySA's markers hold their peaks on, as kept across launches: Trace 2 from 1.7.0, Trace 3 when a
  /// version before it set the hold (no trace written), none when they don't hold.
  func testTheMarkersHeldTraceAcrossVersions() throws {
    let suite = ownSettings()
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    XCTAssertNil(Preferences.markersHeldOn(in: defaults))
    defaults.set(true, forKey: Preferences.Key.markersHoldTrace)
    XCTAssertEqual(Preferences.markersHeldOn(in: defaults), AnalyzerMarkers.formerHoldTrace, "from before 1.7.0")
    defaults.set(AnalyzerMarkers.holdTrace, forKey: Preferences.Key.markersHeldOn)
    XCTAssertEqual(Preferences.markersHeldOn(in: defaults), 2)
    defaults.set(false, forKey: Preferences.Key.markersHoldTrace)
    XCTAssertNil(Preferences.markersHeldOn(in: defaults))
  }

  /// Put back on a failure: a move from Trace 3 that failed still reads as Trace 3 (moved at a later find, its restarts
  /// on Trace 3 meanwhile), and a turn-on that failed as nothing held (markers turned on at the tinySA later aren't
  /// taken for kept on Trace 2).
  func testTheHeldTraceIsPutBackOnAFailure() throws {
    let suite = ownSettings()
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(true, forKey: Preferences.Key.markersHoldTrace)  // a hold from before 1.7.0
    let before = Preferences.markersHeldOn(in: defaults)
    XCTAssertEqual(before, 3)
    Preferences.setMarkersHeldOn(AnalyzerMarkers.holdTrace, in: defaults)
    XCTAssertEqual(Preferences.markersHeldOn(in: defaults), 2)
    Preferences.setMarkersHeldOn(before, in: defaults)
    XCTAssertEqual(Preferences.markersHeldOn(in: defaults), 3, "not taken for Trace 2")
    Preferences.setMarkersHeldOn(nil, in: defaults)
    XCTAssertNil(Preferences.markersHeldOn(in: defaults))
  }

  /// A program holds the tinySA while the person changes Peak hold time from 30 s to 10 minutes: not acted on then,
  /// and Trace 2 shown once the program lets go, said in the window. A failure, or the markers' commands moving Max
  /// Decay meanwhile, waits the same way.
  func testTheRuleWaitsForWhatKeptItFromActing() {
    var rule = DecayRule()
    XCTAssertEqual(rule.look(hidden: true, markers: false), .nothing, "at launch: noted")
    XCTAssertEqual(rule.look(hidden: true, markers: false), .nothing)
    XCTAssertEqual(rule.look(hidden: false, markers: false), .act(hidden: false, announce: true))
    rule.waits()  // a program holds the tinySA
    XCTAssertEqual(rule.look(hidden: false, markers: false), .act(hidden: false, announce: true), "it let go")
    rule.done(hidden: false, markers: false)
    XCTAssertEqual(rule.look(hidden: false, markers: false), .nothing)
    // tinySA Markers chosen: their commands put Max Decay right, noted here; one that waited is acted on all the same.
    XCTAssertEqual(rule.look(hidden: true, markers: true), .noted)
    XCTAssertEqual(rule.look(hidden: false, markers: true), .act(hidden: false, announce: true))
    rule.waits()  // superseded by the markers going off
    XCTAssertEqual(
      rule.look(hidden: false, markers: false), .act(hidden: false, announce: true),
      "pending, though the markers went: still a change from what was last acted on")
    rule.done(hidden: false, markers: false)
    XCTAssertEqual(rule.look(hidden: false, markers: false), .nothing)
  }

  /// The markers' Peaks goes back because the person turned their Trace 2 off at the tinySA: Trace 2 stays off, though
  /// a longer hold would show Max Decay. Deleted markers, or Trace 3's from before 1.7.0 turned off, don't stop it.
  func testATraceTwoThePersonTurnedOffStaysOff() {
    XCTAssertFalse(DecayRule.afterMarkersOff(hidByPerson: true, held: AnalyzerMarkers.holdTrace))
    XCTAssertTrue(DecayRule.afterMarkersOff(hidByPerson: false, held: AnalyzerMarkers.holdTrace))
    XCTAssertTrue(DecayRule.afterMarkersOff(hidByPerson: true, held: AnalyzerMarkers.formerHoldTrace))
    XCTAssertTrue(DecayRule.afterMarkersOff(hidByPerson: false, held: nil))
    XCTAssertFalse(DecayRule.afterMarkersOff(hidByPerson: true, held: nil), "the marker a measurement left on")
    var rule = DecayRule()
    _ = rule.look(hidden: false, markers: true)
    rule.done(hidden: false, markers: false)  // as the window notes it, not acted on
    XCTAssertEqual(rule.look(hidden: false, markers: false), .nothing, "no `trace 2 view on` later")
  }

  /// Where Peak hold time is set, its tooltip says so (Settings, and each View › Hold Peaks For item), right for both
  /// traces Max Decay can be on.
  func testPeakHoldTimesTooltipNamesTheRule() {
    let tip = SettingsView.peakHoldTimeTip
    XCTAssertTrue(tip.contains("Under 1 minute, the tinySA's Max Decay trace is hidden"), tip)
    XCTAssertTrue(tip.contains("Trace 2, or Trace 3 while tinySA Markers hold their peaks on Trace 2"), tip)
  }
}
