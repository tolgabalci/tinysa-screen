import TinySAKit
import XCTest

@testable import TinySAScreen

/// Whether the recommended set-up hides the tinySA's Trace 2, as the app's settings have it: the Peaks menu's choice
/// (Peak hold, tinySA Markers or None) and Peak hold time. Read from a defaults suite of the test's own, never the
/// app's.
final class TraceTwoRuleTests: XCTestCase {
  func testTheSettingsHideTraceTwoOnlyForPeaksKeptUnderAMinute() throws {
    let suite = "tinysa-screen-tests-\(UUID().uuidString)"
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
    let suite = "tinysa-screen-tests-\(UUID().uuidString)"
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

  /// Where Peak hold time is set, its tooltip says so (Settings, and each View › Hold Peaks For item).
  func testPeakHoldTimesTooltipNamesTheRule() {
    XCTAssertTrue(SettingsView.peakHoldTimeTip.contains("Under 1 minute, the tinySA's Trace 2 (Max Decay) is hidden"))
  }
}
