import Foundation
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The check at launch never asks to hide or show Max Decay's trace while it's in Max Decay: the window does it as
/// the tinySA is found, as its switch does when Peak hold time changes (1.8.0: it asked to hide a Trace 2 shown under
/// a 30 s hold, and Set Up hid it). Max Decay's trace in another mode, or off with CALC OFF, is still asked about.
/// Settings come from a defaults suite of the test's own, never the app's.
final class LaunchCheckDecayTests: XCTestCase {
  private typealias Trace = AnalyzerTraces.Trace

  private func state(_ two: Trace, three: Trace = Trace(on: false, mode: .live)) -> AnalyzerSetup.State {
    var state = AnalyzerSetup.State(
      traces: AnalyzerTraces.State([Trace(on: true, mode: .live), two, three, Trace(on: false, mode: .live)]),
      markers: [], paused: false)
    state.panel = AnalyzerSetup.Panel(manualReference: false, manualAttenuation: false)
    state.waterfall = .small
    state.output = false
    state.unit = "dBm"
    return state
  }

  /// What the check at launch asks, and what the window's switch sends, with `seconds` of Peak hold time: as
  /// `offerSetUp` and `applyDecayRule` work them out.
  private func launch(_ found: AnalyzerSetup.State, holding seconds: Int, kept: Int? = nil) throws
    -> (asked: [String], sent: [[String]])
  {
    let suite = "tinysa-screen-tests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    Preferences.register(in: defaults)
    defaults.set(seconds, forKey: Preferences.Key.peakWindow)
    let hidden = Preferences.decayHidden(in: defaults)
    let differences = AnalyzerSetup.differences(
      found, items: Set(AnalyzerSetup.Item.allCases), keeping: kept, hidingDecay: hidden)
    let asked = AppDelegate.launchCheck(differences, state: found, keeping: kept).asked.map(\.now)
    // Its latest picture not a tinySA's screen: no panel to read, no wait for one.
    let session = Session()
    session.recorder.add(Snapshot(width: 8, height: 8, pixels: Array(repeating: 0xFF00_0000, count: 64)), at: Date())
    let keeper = SetupKeeper(session: session)
    keeper.know(found, stale: false)
    let sent = LockedValue<[[String]]>([])
    keeper.standIn = { commands in
      sent.value.append(commands)
      return .success(commands.map { _ in "" })
    }
    _ = keeper.decay(hidden: hidden, keeping: kept, for: "the tinySA found")
    return (asked, sent.value)
  }

  /// A 30 s hold with Trace 2 shown in Max Decay: no question, and the window hides it.
  func testAShortHoldHidesAShownTraceTwoWithoutAsking() throws {
    let found = try launch(state(Trace(on: true, mode: .maxDecay)), holding: 30)
    XCTAssertEqual(found.asked, [], "not asked")
    XCTAssertEqual(found.sent, [["trace 2 freeze off", "trace 2 view off"]], "hidden by the window")
  }

  /// A 1-minute hold with Trace 2 hidden in Max Decay: no question, and the window shows it.
  func testALongHoldShowsAHiddenTraceTwoWithoutAsking() throws {
    let found = try launch(state(Trace(on: false, mode: .maxDecay)), holding: 60)
    XCTAssertEqual(found.asked, [], "not asked")
    XCTAssertEqual(found.sent, [["trace 2 view on", "trace 2 freeze off"]], "shown by the window")
  }

  /// Trace 2 off with CALC OFF (the tinySA's defaults), or on in another mode: still asked, and the switch leaves it.
  func testTraceTwoNotInMaxDecayIsStillAsked() throws {
    let off = try launch(state(Trace(on: false, mode: .live)), holding: 60)
    XCTAssertEqual(off.asked, ["Trace 2 is off"])
    XCTAssertEqual(off.sent, [], "not the switch's: left for Set Up")
    let offShort = try launch(state(Trace(on: false, mode: .live)), holding: 30)
    XCTAssertEqual(offShort.asked, ["Trace 2 is off with CALC OFF"])
    let averaged = try launch(state(Trace(on: true, mode: .average16)), holding: 60)
    XCTAssertEqual(averaged.asked.count, 1, "\(averaged.asked)")
    XCTAssertEqual(averaged.sent, [])
  }

  /// With tinySA Markers holding their peaks on Trace 2, Max Decay's trace is Trace 3: the same, there.
  func testUnderTheMarkersItsTraceThree() throws {
    let held = AnalyzerMarkers.holdTrace
    let found = try launch(
      state(Trace(on: true, mode: .maxHold), three: Trace(on: true, mode: .maxDecay)), holding: 30, kept: held)
    XCTAssertEqual(found.asked, [])
    XCTAssertEqual(found.sent, [["trace 3 freeze off", "trace 3 view off"]])
  }
}
